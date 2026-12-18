///|
// T021 持久化与恢复（US-8/FR-022~FR-025/FR-030/SC-007/FR-030，Edge"页面关闭"）：
// 引擎挂接 StoragePort 存储适配器（types 包：本地/远端实现可插拔），
// 每次命令执行后把五大命名空间（注册表/任务/审计链/协同组留档/引擎配置）
// 以"单命名空间单快照键"方式整体落盘（覆盖写，无残留键/排序问题）；
// Engine::restore 从端口整体重建引擎状态：
// 注册表/任务历史/审计链 0 丢失（SC-007），
// 未完成任务标记为可重试的中断态（ABORTED，页面关闭中断 → /retry 可重试），
// 恢复前校验审计链完整性（FR-025 存储篡改检测），
// 协同组状态仅留档不重建（进行中任务已转中断态）。

///|
/// 注册表快照（条目 = 摘要 + 验签公钥；credentials = 凭证生命周期档案）。
///
/// credentials 为 Optional：D7 之前的快照没有该键，恢复时按「未登记历史」
/// 处理（准入链对未登记凭证只告警不拒绝），保证旧快照仍可恢复。
#derive(@json.FromJson, @json.ToJson)
struct PersistedRegistry {
  entries : Array[@registry.RegistryEntry]
  credentials : Array[@registry.CredentialRecord]?
}

///|
/// 任务库快照（任务节点全量）。
#derive(@json.FromJson, @json.ToJson)
struct PersistedTasks {
  nodes : Array[@types.TaskNode]
}

///|
/// 审计链快照（带签名记录全量）。
///
/// suite：归档套件标识。恢复时用 `enforce_audit_suite` 校验必须是 ARCHIVE——
/// 快照可被本地改写，若接受任意套件标识，篡改者只需换掉套件声明就能让
/// 「签名链」变成装饰；Optional 兼容此字段引入之前的旧快照。
#derive(@json.FromJson, @json.ToJson)
struct PersistedAudit {
  records : Array[@types.AuditRecord]
  suite : String?
}

///|
/// 协同组状态留档快照（恢复时不重建协同组，仅满足 FR-025 留档要求）。
#derive(@json.FromJson, @json.ToJson)
struct PersistedSessions {
  sessions : Array[@types.GroupState]
}

///|
/// 引擎配置快照：协同组号 + 人工操作序号 + 人工操作签名报文留痕 +
/// LLM 接入配置（T023：Optional 兼容旧版快照——缺失键视作未配置）。
#derive(@json.FromJson, @json.ToJson)
struct PersistedConfig {
  group_seq : Int32
  human_seq : Int64
  human_ops : Array[@messaging.Message]
  llm : LlmConfig?
}

///|
/// 快照键：单命名空间单键整体覆盖写（避免 list() 排序与残留键问题）。
const SNAPSHOT_KEY : String = "snapshot"

///|
/// 挂接持久化端口（FR-030/SC-007）：此后每次命令执行结束自动落盘；
/// 生产由外壳启动时挂接（并在页面卸载前触发落盘），测试挂接内存端口。
pub fn Engine::attach_storage(
  self : Engine,
  port : &@types.StoragePort,
) -> Unit {
  self.storage = Some(port)
}

///|
/// 快照解码辅助：缺失/坏数据 → None（容忍半写或损坏，跳过该命名空间）。
fn[T : @json.FromJson] decode_snapshot(json : @json.Json?) -> T? {
  match json {
    None => None
    Some(payload) => {
      let decoded : Result[T, Error] = Ok(@json.from_json(payload)) catch {
        e => Err(e)
      }
      match decoded {
        Ok(value) => Some(value)
        Err(_) => None
      }
    }
  }
}

///|
/// 落盘（FR-030）：五大命名空间整体快照（单键覆盖写）。
/// 未挂接端口时静默跳过（纯内存运行）；落盘不产生引擎事件（静默留痕）。
pub fn Engine::persist_snapshot(self : Engine) -> Unit {
  let port : &@types.StoragePort = match self.storage {
    None => return
    Some(p) => p
  }
  // 注册表：条目（摘要 + 验签公钥）
  let entries : Array[@registry.RegistryEntry] = []
  for summary in self.registry.summaries() {
    let found : Result[@registry.RegistryEntry, Error] = Ok(
      self.registry.find(summary.agent_id),
    ) catch {
      e => Err(e)
    }
    match found {
      Ok(entry) => entries.push(entry)
      Err(_) => ()
    }
  }
  port.save(
    @types.NS_REGISTRY,
    SNAPSHOT_KEY,
    @json.to_json(PersistedRegistry::{
      entries,
      credentials: Some(self.lifecycle.snapshot()),
    }),
  )
  // 任务库：任务节点全量
  port.save(
    @types.NS_TASKS,
    SNAPSHOT_KEY,
    @json.to_json(PersistedTasks::{ nodes: self.tasks.all(), }),
  )
  // 审计链：带签名记录全量
  port.save(
    @types.NS_AUDIT,
    SNAPSHOT_KEY,
    @json.to_json(PersistedAudit::{
      records: self.audit.all(),
      suite: Some(self.audit_suite.suite_id()),
    }),
  )
  // 协同组状态留档（FR-025：不参与恢复重建）
  let sessions : Array[@types.GroupState] = []
  for _, session in self.groups {
    sessions.push(session.state())
  }
  port.save(
    @types.NS_SESSIONS,
    SNAPSHOT_KEY,
    @json.to_json(PersistedSessions::{ sessions, }),
  )
  // 引擎配置：组号/人工操作序号/人工操作签名留痕
  port.save(
    @types.NS_CONFIG,
    SNAPSHOT_KEY,
    @json.to_json(PersistedConfig::{
      group_seq: self.group_seq,
      human_seq: self.human_seq,
      human_ops: self.human_ops.copy(),
      llm: Some(self.llm_config),
    }),
  )
}

///|
/// 从持久层整体恢复（SC-007/FR-030，Edge"页面关闭"）：
// 1. 审计链优先恢复并校验完整性（FR-025 存储篡改检测——断裂即放弃恢复）；
// 2. 注册表/任务历史 0 丢失重建（条目/节点原样回填）；
// 3. 未完成任务标记为可重试的中断态（ABORTED，可 /retry 重试）；
// 4. 引擎配置（组号/人工操作序号/人工操作留痕）回填；
// 5. 协同组状态留档不重建（进行中任务已转中断态）；
// 6. 恢复即重拍快照（中断标记后的新状态落盘）。

///|
/// 未挂接端口 → Alert 提示；空存储 → 视作首次启动（全空重建 + 摘要回报）。
pub fn Engine::restore(self : Engine) -> Array[@types.EngineEvent] {
  let port : &@types.StoragePort = match self.storage {
    None =>
      return [
        @types.EngineEvent::MessageShown(
          @types.MsgRole::Alert,
          "未挂接持久化端口：无法恢复（生产由外壳启动时挂接存储适配器）",
        ),
      ]
    Some(p) => p
  }
  // 解码五大命名空间快照（缺失/坏数据 → None，容忍半写）
  let persisted_registry : PersistedRegistry? = decode_snapshot(
    port.load(@types.NS_REGISTRY, SNAPSHOT_KEY),
  )
  let persisted_tasks : PersistedTasks? = decode_snapshot(
    port.load(@types.NS_TASKS, SNAPSHOT_KEY),
  )
  let persisted_audit : PersistedAudit? = decode_snapshot(
    port.load(@types.NS_AUDIT, SNAPSHOT_KEY),
  )
  let _persisted_sessions : PersistedSessions? = decode_snapshot(
    port.load(@types.NS_SESSIONS, SNAPSHOT_KEY),
  )
  let persisted_config : PersistedConfig? = decode_snapshot(
    port.load(@types.NS_CONFIG, SNAPSHOT_KEY),
  )
  // 审计链优先恢复 + 完整性校验（FR-025：存储篡改检测）
  match persisted_audit {
    Some(snapshot) => {
      // FR-022 审计归档套件校验：套件声明不合规 → 拒绝恢复整条链。
      // 这一处是 enforce_audit_suite 的真实判定点：套件标识来自存储，
      // 不再由引擎自证；旧快照无该字段时按 ARCHIVE 口径兼容。
      match snapshot.suite {
        Some(suite_id) =>
          match cipher_suite_of(suite_id) {
            Some(cipher) =>
              match @crypto.enforce_audit_suite(cipher) {
                Err(reason) =>
                  return [
                    @types.EngineEvent::MessageShown(
                      @types.MsgRole::Alert,
                      "审计快照套件不合规（" +
                      suite_id +
                      "）：" +
                      reason +
                      "，已拒绝恢复审计链",
                    ),
                  ]
                Ok(_) => ()
              }
            None =>
              return [
                @types.EngineEvent::MessageShown(
                  @types.MsgRole::Alert,
                  "审计快照套件标识未知（" +
                  suite_id +
                  "），已拒绝恢复审计链",
                ),
              ]
          }
        None => ()
      }
      self.audit.restore(snapshot.records)
      match self.audit.verify() {
        @audit.ChainCheck::ChainBroken(idx, reason) =>
          return [
            @types.EngineEvent::MessageShown(
              @types.MsgRole::Alert,
              "审计链校验失败——断裂点 #" +
              idx.to_string() +
              "（" +
              reason +
              "）：持久层数据可能被篡改，已放弃恢复",
            ),
          ]
        @audit.ChainCheck::ChainOk => ()
      }
    }
    None => ()
  }
  // 注册表 0 丢失重建（条目原样回填，不改写在线状态/心跳时间）
  match persisted_registry {
    Some(snapshot) => {
      self.registry.restore(snapshot.entries)
      // 凭证生命周期同步恢复（SC-006）：状态是准入真值，丢了等于没吊销过
      match snapshot.credentials {
        Some(records) => self.lifecycle.restore(records)
        None => ()
      }
    }
    None => ()
  }
  // 任务历史 0 丢失重建 + 未完成任务标记可重试中断态（Edge"页面关闭"）
  let mut interrupted = 0
  // 其中「原本在等你裁决」的那几条，要单独说出来（T076）。
  // 恢复把 WAIT_HUMAN 与 WORKING 一并标成 ABORTED——这是规范（FR-025：协同组不重建，
  // 批准后没有组可以继续跑）。但两者对人是两件事：一个是「你还没决定」，
  // 一个是「它跑了一半被打断」。摘要里只报总数，等于把「有件事等你」这句话吞掉了。
  let mut interrupted_waiting = 0
  match persisted_tasks {
    Some(snapshot) => {
      self.tasks.restore(snapshot.nodes)
      for node in snapshot.nodes {
        if !is_terminal(node.status) {
          if node.status is @types.TaskStatus::WAIT_HUMAN {
            interrupted_waiting = interrupted_waiting + 1
          }
          let scratch : Array[@types.EngineEvent] = []
          ignore(
            self.advance_push(scratch, node.task_id, @types.TaskStatus::ABORTED),
          )
          self.audit_log(
            "TASK_INTERRUPTED",
            node.task_id.text(),
            "页面关闭中断：状态 " +
            status_text(node.status) +
            " → 已中止（可 /retry 重试）",
          )
          interrupted = interrupted + 1
        }
      }
    }
    None => ()
  }
  // 引擎配置回填：组号/人工操作序号/人工操作签名留痕/LLM 接入配置
  let mut human_ops_count = 0
  match persisted_config {
    Some(snapshot) => {
      self.group_seq = snapshot.group_seq
      self.human_seq = snapshot.human_seq
      for message in snapshot.human_ops {
        self.human_ops.push(message)
        human_ops_count = human_ops_count + 1
      }
      // LLM 配置回填（旧版快照缺失键 → 视作未配置，保持空配置）
      match snapshot.llm {
        Some(config) => self.llm_config = config
        None => ()
      }
    }
    None => ()
  }
  // 恢复摘要（FR-030：恢复结果上屏）+ 审计留痕 + 恢复即重拍
  let registry_count = self.registry.summaries().length()
  let task_count = self.tasks.len()
  let audit_count = self.audit.len()
  let waiting_note = if interrupted_waiting > 0 {
    "；含 " +
    interrupted_waiting.to_string() +
    " 条原本在等你裁决：刷新不会替你批准，/task 查看后 /retry 重跑"
  } else {
    ""
  }
  let summary = "注册表 " +
    registry_count.to_string() +
    " 项｜任务 " +
    task_count.to_string() +
    " 条（其中 " +
    interrupted.to_string() +
    " 条标记为可重试中断态" +
    waiting_note +
    "）｜审计链 " +
    audit_count.to_string() +
    " 条｜人工操作留痕 " +
    human_ops_count.to_string() +
    " 条｜协同组留档见 sessions 命名空间（不重建）"
  self.audit_log("RESTORE", "apo", "从持久层恢复：" + summary)
  self.persist_snapshot()
  [
    @types.EngineEvent::MessageShown(
      @types.MsgRole::System,
      "已从持久层恢复：" + summary,
    ),
  ]
}
