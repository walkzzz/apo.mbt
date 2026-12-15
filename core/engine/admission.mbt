///|
// 消息准入链（D2 契约接线的收口，测试系统理论 §8「局部最优」失效模式）。
//
// 背景：`validate_message`（防重放）、`enforce_suite_policy`（套件降级）、
// `verify_allowed`（凭证状态）三处安全断言此前只被单测调用——函数是绿的，
// 但不在任何真实执行路径上，等于没有防护。本模块把它们串成一条准入链，
// 挂在引擎的报文入口，使「函数能工作」升级为「路径上生效、越权即拒」：
//
//   ① 套件策略（FR-022）：L3/L4 高风险操作禁止降级到纯传统算法；
//   ② 凭据状态（SC-006）：已冻结/吊销主体的报文一律拒绝；
//   ③ 验签 + 防重放（FR-020）：签名、会话随机数、seq 严格递增、时间戳新鲜度。
//
// 顺序刻意如此：先用低成本的策略与状态判断拦截，最后才做签名验算；
// 无论哪步失败都返回具体原因，供告警上屏与审计留痕（可追溯、可归因）。

///|
/// 人工操作会话随机数（人工通道绑定；跨会话重放因随机数不符被拒）。
const HUMAN_SESSION_NONCE : String = "nonce-human"

///|
/// 准入拒绝原因：策略 / 凭证 / 验签重放三类，文案直接上屏。
#derive(Eq, @debug.Debug)
pub(all) enum AdmissionReject {
  SuitePolicy(String)
  CredentialBlocked(String)
  ReplayOrForgery(String)
}

///|
/// 拒绝原因文案（告警与审计留痕共用）。
pub fn AdmissionReject::text(self : AdmissionReject) -> String {
  match self {
    SuitePolicy(m) => m
    CredentialBlocked(m) => m
    ReplayOrForgery(m) => m
  }
}

///|
/// 套件标识字符串 → 枚举：策略校验以枚举口径判定，未知标识视为策略违规。
fn cipher_suite_of(suite_id : String) -> @types.CipherSuite? {
  match suite_id {
    "LEGACY" => Some(@types.CipherSuite::LEGACY)
    "HYBRID_1" => Some(@types.CipherSuite::HYBRID_1)
    "PQ_ONLY_1" => Some(@types.CipherSuite::PQ_ONLY_1)
    "ARCHIVE" => Some(@types.CipherSuite::ARCHIVE)
    _ => None
  }
}

///|
/// 人工操作风险等级（FR-022）：批准与强制升级属 L3（高），必须 HYBRID_1 /
/// PQ_ONLY_1；组内插话属 L2（中），传统算法可用；未知动作保守按 L3 处理。
fn human_op_risk(msg_type : @types.MsgType) -> @crypto.RiskLevel {
  match msg_type {
    HUMAN_APPROVE => @crypto.RiskLevel::L3
    ESCALATE => @crypto.RiskLevel::L3
    GROUP_CHAT => @crypto.RiskLevel::L2
    _ => @crypto.RiskLevel::L3
  }
}

///|
/// 验签/重放错误转文案（区分「伪造」与「重放」，便于定位）。
fn verify_error_text(e : @types.VerifyError) -> String {
  match e {
    SignatureMismatch(m) => "验签失败：" + m
    ReplayDetected(m) => "重放拒绝：" + m
    CredentialRevoked(m) => "凭证不可用：" + m
  }
}

///|
/// 凭据状态判定：None = 放行，Some(原因) = 拒绝。
///
/// 判定口径：已登记但状态不可放行（Frozen/Revoked）→ 拒绝；
/// 从未登记 → 放行。后者不是漏洞，而是「历史快照」的迁移口径——
/// 凭证体系落盘前生成的快照里没有档案，若一律拒绝，
/// 一次恢复就会让全部历史 Agent 失去调度资格（见 persist.mbt 兼容说明）。
fn Engine::credential_gate(
  self : Engine,
  credential_id : @types.CredentialId,
) -> String? {
  match self.lifecycle.verify_allowed(credential_id) {
    Ok(_) => None
    Err(e) =>
      match self.lifecycle.status_of(credential_id) {
        None => None
        Some(_) => Some(verify_error_text(e))
      }
  }
}

///|
/// 调度准入（SC-006）：方案参与者的凭证必须处于可放行状态。
///
/// 吊销会同步移除注册表表项（`revoke_and_sync`），但**冻结**不移除——
/// 冻结的 Agent 仍然在线、仍会被选进方案。若不在此拦截，
/// 「冻结即停用」只是一条审计记录，生产调度照跑。
/// 递归覆盖嵌套子计划；未登记主体不在此报错（由编排边界判定负责）。
fn Engine::schedulable_issue(
  self : Engine,
  plan : @types.CollabPlan,
) -> String? {
  for participant in plan.participants {
    let found : Result[@registry.RegistryEntry, Error] = Ok(
      self.registry.find(participant),
    ) catch {
      e => Err(e)
    }
    match found {
      Ok(entry) =>
        match self.credential_gate(entry.summary.credential_id) {
          Some(reason) =>
            return Some(
              "Agent " +
              participant.text() +
              " 凭据不允许调度（" +
              reason +
              "）",
            )
          None => ()
        }
      Err(_) => ()
    }
  }
  for sub_plan in plan.sub_plans {
    match self.schedulable_issue(sub_plan) {
      Some(reason) => return Some(reason)
      None => ()
    }
  }
  None
}

///|
/// 消息准入链（FR-020 / FR-022 / SC-006）：三段校验依次执行，
/// 任一段失败即拒绝并返回原因；全通过才推进接收侧 seq 水位。
///
/// 说明：seq 水位只在放行后推进——拒绝的报文不会把水位推高，
/// 避免攻击者用一条畸形报文提前占位、把我们自己的后续合法报文挡掉。
fn Engine::admit_message(
  self : Engine,
  suite : &@crypto.CryptoSuite,
  public_key : Bytes,
  risk : @crypto.RiskLevel,
  msg : @messaging.Message,
) -> Result[Unit, AdmissionReject] {
  // ① 套件策略（FR-022）：高风险操作禁止降级到纯传统算法
  let cipher = match cipher_suite_of(suite.suite_id()) {
    Some(c) => c
    None =>
      return Err(
        AdmissionReject::SuitePolicy("未知加密套件：" + suite.suite_id()),
      )
  }
  match @crypto.enforce_suite_policy(risk, cipher) {
    Err(reason) => return Err(AdmissionReject::SuitePolicy(reason))
    Ok(_) => ()
  }
  // ② 凭据状态（SC-006）：已登记主体的报文必须凭证有效；
  // 未登记主体（人工通道）不走此分支，由会话随机数 + 签名绑定兜底。
  let found : Result[@registry.RegistryEntry, Error] = Ok(
    self.registry.find(msg.sender_id),
  ) catch {
    e => Err(e)
  }
  match found {
    Ok(entry) =>
      match self.credential_gate(entry.summary.credential_id) {
        Some(reason) =>
          return Err(
            AdmissionReject::CredentialBlocked(
              "凭据状态不允许该主体发报：" + reason,
            ),
          )
        None => ()
      }
    Err(_) => ()
  }
  // ③ 验签 + 防重放（FR-020）：会话随机数绑定、seq 严格递增、时间戳新鲜
  let ctx = @messaging.new_replay_context(
    session_nonce=HUMAN_SESSION_NONCE,
    last_seq=self.replay_last_seq,
    now_ms=self.now_ms,
    max_clock_skew_ms=@messaging.DEFAULT_MAX_CLOCK_SKEW_MS,
  )
  let checked : Result[@messaging.Message, @types.VerifyError] = Ok(
    @messaging.validate_message(suite, public_key, ctx, msg),
  ) catch {
    e => Err(e)
  }
  match checked {
    Ok(admitted) => {
      self.replay_last_seq = admitted.seq
      Ok(())
    }
    Err(e) => Err(AdmissionReject::ReplayOrForgery(verify_error_text(e)))
  }
}
