///|
// T013 凭证全生命周期（US-5，FR-021）：
//   状态机 Issued → Updated → Frozen → Revoked（Revoked 终态）；
//   全程留痕（LifecycleEvent 轨迹可回放）；
//   吊销后注册表状态同步（注销表项 → 验签立即失败）；
//   冻结/吊销凭证消息经验证门拒绝（VerifyError::CredentialRevoked）。

///|
/// 生命周期事件（全程留痕，可回放审计）。
#derive(Eq, @debug.Debug, @json.FromJson, @json.ToJson)
pub(all) struct LifecycleEvent {
  action : String // "issue" | "update" | "freeze" | "revoke"
  from_status : @types.CredentialStatus
  to_status : @types.CredentialStatus
  timestamp_ms : Int64
}

///|
/// 生命周期事件构造。
pub fn LifecycleEvent::make(
  action : String,
  from_status : @types.CredentialStatus,
  to_status : @types.CredentialStatus,
  timestamp_ms : Int64,
) -> LifecycleEvent {
  { action, from_status, to_status, timestamp_ms, }
}

///|
/// 凭证生命周期档案：凭证 + 公钥 + 事件轨迹。
///
/// 需参与快照：凭证状态是安全判定（SC-006）的真值来源，
/// 不落盘就意味着「刷新一次页面，冻结/吊销状态归零」。
#derive(Eq, @debug.Debug, @json.FromJson, @json.ToJson)
pub(all) struct CredentialRecord {
  credential : @types.AgentCredential
  public_key : Bytes
  trail : Array[LifecycleEvent]
}

///|
/// 凭证生命周期管理器：签发入册 / 更新 / 冻结 / 吊销 + 留痕。
pub struct CredentialLifecycle {
  records : Map[String, CredentialRecord] // key = credential_id.text()
}

///|
pub fn CredentialLifecycle::new() -> CredentialLifecycle {
  { records: Map([], capacity=16), }
}

///|
/// 内部：取档案（不存在 → CredentialNotFound）。
fn CredentialLifecycle::record_of(
  self : CredentialLifecycle,
  credential_id : @types.CredentialId,
) -> CredentialRecord raise @types.LifecycleError {
  let key = credential_id.text()
  match self.records.get(key) {
    Some(record) => record
    None =>
      raise @types.LifecycleError::CredentialNotFound(
        "credential not tracked: " + key,
      )
  }
}

///|
/// 内部：应用状态迁移并留痕（非法迁移 → IllegalTransition）。
fn CredentialLifecycle::apply_transition(
  self : CredentialLifecycle,
  credential_id : @types.CredentialId,
  action : String,
  to_status : @types.CredentialStatus,
  now_ms : Int64,
) -> Unit raise @types.LifecycleError {
  let key = credential_id.text()
  let record = self.record_of(credential_id)
  let from_status = record.credential.status
  // 状态机（Revoked 为终态）：
  //   Issued/Updated/Frozen → Updated（更新轮换）
  //   Issued/Updated → Frozen；Issued/Updated/Frozen → Revoked
  let legal : Bool = match action {
    "update" =>
      match from_status {
        Issued | Updated | Frozen => true
        Revoked => false
      }
    "freeze" =>
      match from_status {
        Issued | Updated => true
        Frozen | Revoked => false
      }
    "revoke" => true // 任一非终态均可吊销（Frozen 亦可直接吊销）
    _ => false
  }
  if !legal {
    raise @types.LifecycleError::IllegalTransition(
      "cannot " +
      action +
      " credential " +
      key +
      " in status " +
      debug_string(from_status),
    )
  }
  let event : LifecycleEvent = {
    action,
    from_status,
    to_status,
    timestamp_ms: now_ms,
  }
  let updated_credential : @types.AgentCredential = {
    ..record.credential,
    status: to_status,
    updated_at_ms: now_ms,
  }
  let new_trail = record.trail.copy()
  new_trail.push(event)
  self.records.set(key, {
    credential: updated_credential,
    public_key: record.public_key,
    trail: new_trail,
  })
}

///|
/// 内部：状态枚举 → 字符串（错误信息用）。
fn debug_string(status : @types.CredentialStatus) -> String {
  match status {
    Issued => "Issued"
    Updated => "Updated"
    Frozen => "Frozen"
    Revoked => "Revoked"
  }
}

///|
/// 签发入册：登记凭证档案并留痕（重复入册 → IllegalTransition）。
pub fn CredentialLifecycle::track(
  self : CredentialLifecycle,
  issued : IssuedCredential,
) -> Unit raise @types.LifecycleError {
  let key = issued.credential.credential_id.text()
  if self.records.contains(key) {
    raise @types.LifecycleError::IllegalTransition(
      "credential already tracked: " + key,
    )
  }
  let event : LifecycleEvent = {
    action: "issue",
    from_status: @types.CredentialStatus::Issued,
    to_status: @types.CredentialStatus::Issued,
    timestamp_ms: issued.credential.issued_at_ms,
  }
  self.records.set(key, {
    credential: issued.credential,
    public_key: issued.public_key,
    trail: [event],
  })
}

///|
/// 更新（轮换/续期）：Issued/Updated/Frozen → Updated。
pub fn CredentialLifecycle::update(
  self : CredentialLifecycle,
  credential_id : @types.CredentialId,
  now_ms : Int64,
) -> Unit raise @types.LifecycleError {
  self.apply_transition(
    credential_id,
    "update",
    @types.CredentialStatus::Updated,
    now_ms,
  )
}

///|
/// 冻结：Issued/Updated → Frozen（冻结期间消息拒绝）。
pub fn CredentialLifecycle::freeze(
  self : CredentialLifecycle,
  credential_id : @types.CredentialId,
  now_ms : Int64,
) -> Unit raise @types.LifecycleError {
  self.apply_transition(
    credential_id,
    "freeze",
    @types.CredentialStatus::Frozen,
    now_ms,
  )
}

///|
/// 吊销：非终态 → Revoked（终态；不可再迁移）。
pub fn CredentialLifecycle::revoke(
  self : CredentialLifecycle,
  credential_id : @types.CredentialId,
  now_ms : Int64,
) -> Unit raise @types.LifecycleError {
  let record = self.record_of(credential_id)
  if record.credential.status is @types.CredentialStatus::Revoked {
    raise @types.LifecycleError::IllegalTransition(
      "credential already revoked: " + credential_id.text(),
    )
  }
  self.apply_transition(
    credential_id,
    "revoke",
    @types.CredentialStatus::Revoked,
    now_ms,
  )
}

///|
/// 当前凭证状态。
pub fn CredentialLifecycle::status(
  self : CredentialLifecycle,
  credential_id : @types.CredentialId,
) -> @types.CredentialStatus raise @types.LifecycleError {
  self.record_of(credential_id).credential.status
}

///|
/// 身份吊销查询：同一身份码（由 agent_id 确定性派生）名下是否存在已吊销凭证。
/// D1 修复：吊销只清当下不够，重注册会再签发新凭证号——必须按身份判定
/// 「该主体已被吊销」，否则 SC-006「吊销后验签失败」可被 /register 绕过。
pub fn CredentialLifecycle::identity_revoked(
  self : CredentialLifecycle,
  identity_code : String,
) -> Bool {
  let mut found = false
  for _, record in self.records {
    let same_identity = record.credential.identity_code == identity_code
    let revoked = record.credential.status == @types.CredentialStatus::Revoked
    if same_identity && revoked {
      found = true
    }
  }
  found
}

///|
/// 全程留痕：完整事件轨迹（issue → update/freeze/revoke，可回放审计）。
pub fn CredentialLifecycle::trail(
  self : CredentialLifecycle,
  credential_id : @types.CredentialId,
) -> Array[LifecycleEvent] raise @types.LifecycleError {
  self.record_of(credential_id).trail
}

///|
/// 验证门：冻结/吊销/未知凭证 → 拒绝（CredentialRevoked）。
/// Result 为刻意设计：调用方以 `is Ok(_)` 将放行/拒绝当作普通数据消费
/// （准入判定的真值来源），故保留 Result 而非改为 raise。
#warnings("-result_error_return")
pub fn CredentialLifecycle::verify_allowed(
  self : CredentialLifecycle,
  credential_id : @types.CredentialId,
) -> Result[Unit, @types.VerifyError] {
  let key = credential_id.text()
  let record = match self.records.get(key) {
    Some(r) => r
    None =>
      return Err(
        @types.VerifyError::CredentialRevoked("unknown credential: " + key),
      )
  }
  match record.credential.status {
    Revoked =>
      Err(@types.VerifyError::CredentialRevoked("credential revoked: " + key))
    Frozen =>
      Err(@types.VerifyError::CredentialRevoked("credential frozen: " + key))
    Issued | Updated => Ok(())
  }
}

///|
/// 吊销 + 注册表状态同步：凭证置 Revoked 并从注册表注销表项，
/// 使后续报文验签立即失败（表项不存在 → AgentNotFound）。
pub fn CredentialLifecycle::revoke_and_sync(
  self : CredentialLifecycle,
  registry : Registry,
  agent_id : @types.AgentId,
  credential_id : @types.CredentialId,
  now_ms : Int64,
) -> Unit raise @types.LifecycleError {
  self.revoke(credential_id, now_ms)
  // 表项可能已离线清除：同步幂等
  try {
    let _ = registry.unregister(agent_id)
  } catch {
    _ => ()
  }
}

///|
/// 凭证状态查询（可空版）：未登记凭证 → None。
///
/// 与 `verify_allowed` 的区别在于「未知」与「拒绝」可区分：
/// 生产准入需要它来解释旧快照（凭证体系尚未落盘时代）留下的未登记主体，
/// 否则一次恢复就会让全部历史 Agent 失去调度资格。
pub fn CredentialLifecycle::status_of(
  self : CredentialLifecycle,
  credential_id : @types.CredentialId,
) -> @types.CredentialStatus? {
  match self.records.get(credential_id.text()) {
    Some(record) => Some(record.credential.status)
    None => None
  }
}

///|
/// 生命周期快照（落盘用）：全部档案按凭证号排序，保证同一状态序列化稳定。
pub fn CredentialLifecycle::snapshot(
  self : CredentialLifecycle,
) -> Array[CredentialRecord] {
  let sorted = self.records.keys().to_array()
  // 排序：凭证号即主键，稳定序避免快照抖动（便于 diff 与回归）
  sorted.sort()
  let out : Array[CredentialRecord] = []
  for key in sorted {
    match self.records.get(key) {
      Some(record) => out.push(record)
      None => ()
    }
  }
  out
}

///|
/// 生命周期恢复（读盘用）：档案原样回填，含事件轨迹（可回放审计）。
/// 恢复是幂等覆盖：同一凭证号以快照为准。
pub fn CredentialLifecycle::restore(
  self : CredentialLifecycle,
  records : Array[CredentialRecord],
) -> Unit {
  for record in records {
    self.records.set(record.credential.credential_id.text(), record)
  }
}
