// APO 领域类型全集（T003）。
// 数据模型以 spec/apo-orchestrator/plan.md「Data Model」为准：
// 7 实体（AgentSummary/AgentCredential/TaskNode/CollabPlan/GroupState/
// AuditRecord/EngineEvent）、13 态状态机、10 消息类型、6 角色着色、
// 4 套件、发言策略与收敛状态、ApError 错误族、
// StoragePort 端口与 MemStorage 内存实现。
//
// 平台无耦合（FR-028 / SC-010）：本层不引用任何浏览器或目标平台 API，
// native / wasm 下行为一致——`moon test` 无浏览器即可完成全部核心验收。

///|
// ==================== ID 族（字符串包装，防混用） ====================

///|
#derive(Debug, ToJson, FromJson, Eq, Hash)
pub(all) struct AgentId(String)

///|
pub extend AgentId with ToJson::{to_json}

///|
pub extend AgentId with FromJson::{from_json}

///|
pub extend AgentId with Eq::{equal, not_equal}

///|
pub extend AgentId with Hash::{hash}

///|
pub fn AgentId::text(self : AgentId) -> String {
  self.0
}

///|
#derive(Debug, ToJson, FromJson, Eq, Hash)
pub(all) struct TaskId(String)

///|
pub extend TaskId with ToJson::{to_json}

///|
pub extend TaskId with FromJson::{from_json}

///|
pub extend TaskId with Eq::{equal, not_equal}

///|
pub extend TaskId with Hash::{hash}

///|
pub fn TaskId::text(self : TaskId) -> String {
  self.0
}

///|
#derive(Debug, ToJson, FromJson, Eq, Hash)
pub(all) struct GroupId(String)

///|
pub extend GroupId with ToJson::{to_json}

///|
pub extend GroupId with FromJson::{from_json}

///|
pub extend GroupId with Eq::{equal, not_equal}

///|
pub extend GroupId with Hash::{hash}

///|
pub fn GroupId::text(self : GroupId) -> String {
  self.0
}

///|
#derive(Debug, ToJson, FromJson, Eq, Hash)
pub(all) struct SessionId(String)

///|
pub extend SessionId with ToJson::{to_json}

///|
pub extend SessionId with FromJson::{from_json}

///|
pub extend SessionId with Eq::{equal, not_equal}

///|
pub extend SessionId with Hash::{hash}

///|
pub fn SessionId::text(self : SessionId) -> String {
  self.0
}

///|
#derive(Debug, ToJson, FromJson, Eq, Hash)
pub(all) struct MsgId(String)

///|
pub extend MsgId with ToJson::{to_json}

///|
pub extend MsgId with FromJson::{from_json}

///|
pub extend MsgId with Eq::{equal, not_equal}

///|
pub extend MsgId with Hash::{hash}

///|
pub fn MsgId::text(self : MsgId) -> String {
  self.0
}

///|
#derive(Debug, ToJson, FromJson, Eq, Hash)
pub(all) struct CredentialId(String)

///|
pub extend CredentialId with ToJson::{to_json}

///|
pub extend CredentialId with FromJson::{from_json}

///|
pub extend CredentialId with Eq::{equal, not_equal}

///|
pub extend CredentialId with Hash::{hash}

///|
pub fn CredentialId::text(self : CredentialId) -> String {
  self.0
}

///|
// ==================== 能力标签（匹配语义：集合相交） ====================

///|
#derive(Debug, ToJson, FromJson, Eq, Hash)
pub(all) struct Capability(String)

///|
pub extend Capability with ToJson::{to_json}

///|
pub extend Capability with FromJson::{from_json}

///|
pub extend Capability with Eq::{equal, not_equal}

///|
pub extend Capability with Hash::{hash}

///|
pub fn Capability::text(self : Capability) -> String {
  self.0
}

///|
/// 能力匹配：两组标签集合相交即匹配（任一标签相同）。
pub fn capabilities_match(
  agent : Array[Capability],
  required : Array[Capability],
) -> Bool {
  for tag in required {
    if agent.contains(tag) {
      return true
    }
  }
  false
}

///|
// ==================== 枚举：角色 / 套件 / 状态 / 拓扑 / 策略 ====================

///|
/// 消息角色六类（着色依据，FR-003）：
/// System / Orchestrator / BusinessAgent / Discussion / Alert / Human。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) enum MsgRole {
  System
  Orchestrator
  BusinessAgent
  Discussion
  Alert
  Human
}

///|
pub extend MsgRole with ToJson::{to_json}

///|
pub extend MsgRole with FromJson::{from_json}

///|
pub extend MsgRole with Eq::{equal, not_equal}

///|
/// 密码套件四类（FR-023 分级）：LEGACY / HYBRID_1 / PQ_ONLY_1 / ARCHIVE。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) enum CipherSuite {
  LEGACY
  HYBRID_1
  PQ_ONLY_1
  ARCHIVE
}

///|
pub extend CipherSuite with ToJson::{to_json}

///|
pub extend CipherSuite with FromJson::{from_json}

///|
pub extend CipherSuite with Eq::{equal, not_equal}

///|
/// 在线状态：Online / Offline / Revoked。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) enum OnlineStatus {
  Online
  Offline
  Revoked
}

///|
pub extend OnlineStatus with ToJson::{to_json}

///|
pub extend OnlineStatus with FromJson::{from_json}

///|
pub extend OnlineStatus with Eq::{equal, not_equal}

///|
/// 凭证生命周期：Issued / Updated / Frozen / Revoked。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) enum CredentialStatus {
  Issued
  Updated
  Frozen
  Revoked
}

///|
pub extend CredentialStatus with ToJson::{to_json}

///|
pub extend CredentialStatus with FromJson::{from_json}

///|
pub extend CredentialStatus with Eq::{equal, not_equal}

///|
/// 协同拓扑四类（FR-008）：
/// Pipeline（串行 `|>`）/ LeaderSlave（主从 `<=`）/
/// FreeDiscuss（自由研讨 `|`）/ NestedGroup（嵌套编组，深度 ≤3）。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) enum CollabType {
  Pipeline
  LeaderSlave
  FreeDiscuss
  NestedGroup
}

///|
pub extend CollabType with ToJson::{to_json}

///|
pub extend CollabType with FromJson::{from_json}

///|
pub extend CollabType with Eq::{equal, not_equal}

///|
/// 拓扑符号（展示用）：Pipeline `|>`、LeaderSlave `<=`、FreeDiscuss `|`、NestedGroup `[=]`。
pub fn collab_type_symbol(t : CollabType) -> String {
  match t {
    Pipeline => "|>"
    LeaderSlave => "<="
    FreeDiscuss => "|"
    NestedGroup => "[=]"
  }
}

///|
/// 发言策略：Auto（自由发言）/ RoundRobin（轮询发言）。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) enum SpeakingPolicy {
  Auto
  RoundRobin
}

///|
pub extend SpeakingPolicy with ToJson::{to_json}

///|
pub extend SpeakingPolicy with FromJson::{from_json}

///|
pub extend SpeakingPolicy with Eq::{equal, not_equal}

///|
/// 收敛状态：DISCUSSING / AGREED / DEADLOCK。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) enum ConvergeStatus {
  DISCUSSING
  AGREED
  DEADLOCK
}

///|
pub extend ConvergeStatus with ToJson::{to_json}

///|
pub extend ConvergeStatus with FromJson::{from_json}

///|
pub extend ConvergeStatus with Eq::{equal, not_equal}

///|
/// 任务状态机十三态（FR-013）。合法迁移表集中在 core/task 定义（T009）。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) enum TaskStatus {
  INIT
  PLANNING
  CREATE_GROUP
  WORKING
  CONVERGED
  AGGREGATE
  COMPLETED
  CONFLICT_ESCALATE
  ESCALATE_TO_TOP
  WAIT_HUMAN
  HUMAN_RESOLVED
  ABORTED
  AUDIT_PERSIST
}

///|
pub extend TaskStatus with ToJson::{to_json}

///|
pub extend TaskStatus with FromJson::{from_json}

///|
pub extend TaskStatus with Eq::{equal, not_equal}

///|
/// 消息类型十种（FR-019）：REGISTER / HEARTBEAT / UNREGISTER / TASK_ASSIGN /
/// GROUP_CHAT / RESPONSE / ESCALATE / HUMAN_REQUEST / HUMAN_APPROVE / AUDIT_LOG。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) enum MsgType {
  REGISTER
  HEARTBEAT
  UNREGISTER
  TASK_ASSIGN
  GROUP_CHAT
  RESPONSE
  ESCALATE
  HUMAN_REQUEST
  HUMAN_APPROVE
  AUDIT_LOG
}

///|
pub extend MsgType with ToJson::{to_json}

///|
pub extend MsgType with FromJson::{from_json}

///|
pub extend MsgType with Eq::{equal, not_equal}

///|
// ==================== 实体（对应 spec Key Entities） ====================

///|
/// 签名块：算法标识 + 签名值（Message 与 AuditRecord 共用）。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) struct SignatureBlock {
  algorithm : String
  signature : Bytes
}

///|
pub extend SignatureBlock with ToJson::{to_json}

///|
pub extend SignatureBlock with FromJson::{from_json}

///|
pub extend SignatureBlock with Eq::{equal, not_equal}

///|
/// 注册表条目：Agent 摘要（在线状态、能力、GB/Z 185 身份码、凭证、端点）。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) struct AgentSummary {
  agent_id : AgentId
  name : String
  agent_type : String
  online : OnlineStatus
  last_heartbeat_ms : Int64
  capabilities : Array[Capability]
  identity_code : String
  credential_id : CredentialId
  endpoint : String
}

///|
pub extend AgentSummary with ToJson::{to_json}

///|
pub extend AgentSummary with FromJson::{from_json}

///|
pub extend AgentSummary with Eq::{equal, not_equal}

///|
/// Agent 凭证：GB/Z 185 身份码（`G185-AG-*`）、凭证编号、所属套件、
/// 生命周期状态与签发/更新时间戳。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) struct AgentCredential {
  identity_code : String
  credential_id : CredentialId
  suite : CipherSuite
  status : CredentialStatus
  issued_at_ms : Int64
  updated_at_ms : Int64
}

///|
pub extend AgentCredential with ToJson::{to_json}

///|
pub extend AgentCredential with FromJson::{from_json}

///|
pub extend AgentCredential with Eq::{equal, not_equal}

///|
/// 协同计划：拓扑、参与者、组长、发言策略、轮次/超时/分歧阈值、
/// 嵌套子计划（深度 ≤ MAX_PLAN_DEPTH）。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) struct CollabPlan {
  task_id : TaskId
  collab_type : CollabType
  participants : Array[AgentId]
  leader : AgentId?
  speaking_policy : SpeakingPolicy
  max_rounds : Int32
  timeout_ms : Int64
  disagreement_threshold : Int32
  sub_plans : Array[CollabPlan]
}

///|
pub extend CollabPlan with ToJson::{to_json}

///|
pub extend CollabPlan with FromJson::{from_json}

///|
pub extend CollabPlan with Eq::{equal, not_equal}

///|
/// 计划嵌套深度（自身为 1 层）。
pub fn CollabPlan::depth(self : CollabPlan) -> Int32 {
  let mut depth = 1
  for sub in self.sub_plans {
    let sub_depth = sub.depth() + 1
    if sub_depth > depth {
      depth = sub_depth
    }
  }
  depth
}

///|
/// 任务节点：任务树（parent_id）、原始需求、十三态状态、
/// 协同计划引用、所属组、决策与产出物引用。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) struct TaskNode {
  task_id : TaskId
  parent_id : TaskId?
  request : String
  status : TaskStatus
  plan : CollabPlan?
  group_id : GroupId?
  decision_refs : Array[String]
  deliverable_refs : Array[String]
}

///|
pub extend TaskNode with ToJson::{to_json}

///|
pub extend TaskNode with FromJson::{from_json}

///|
pub extend TaskNode with Eq::{equal, not_equal}

///|
/// 会话/组状态：成员角色表、发言策略、收敛状态、
/// 会话随机数（防重放）、轮次与分歧计数。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) struct GroupState {
  session_id : SessionId
  group_id : GroupId
  member_roles : Array[(AgentId, MsgRole)]
  speaking_policy : SpeakingPolicy
  converge : ConvergeStatus
  session_nonce : String
  current_round : Int32
  disagreement_count : Int32
}

///|
pub extend GroupState with ToJson::{to_json}

///|
pub extend GroupState with FromJson::{from_json}

///|
pub extend GroupState with Eq::{equal, not_equal}

///|
/// 审计记录：哈希链节点。链首为创世记录（prev_hash = GENESIS_PREV_HASH）。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) struct AuditRecord {
  event_type : String
  timestamp_ms : Int64
  subject_id : String
  content_digest : Bytes
  prev_hash : Bytes
  record_hash : Bytes
  signature : SignatureBlock?
}

///|
pub extend AuditRecord with ToJson::{to_json}

///|
pub extend AuditRecord with FromJson::{from_json}

///|
pub extend AuditRecord with Eq::{equal, not_equal}

///|
pub fn AuditRecord::is_genesis(self : AuditRecord) -> Bool {
  self.prev_hash == GENESIS_PREV_HASH
}

///|
/// 引擎对壳的输出事件六类（FR-005 / R8）：
/// 消息上屏（含角色，UI 据此着色）、注册表变更、任务状态变更、
/// 等待人工提示、审计追加、降级提示。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) enum EngineEvent {
  MessageShown(MsgRole, String)
  RegistryChanged
  TaskStatusChanged(TaskId, TaskStatus)
  AwaitHuman(TaskId, String)
  AuditAppended
  DegradeNotice(String)
}

///|
pub extend EngineEvent with ToJson::{to_json}

///|
pub extend EngineEvent with FromJson::{from_json}

///|
pub extend EngineEvent with Eq::{equal, not_equal}

///|
// ==================== 常量 ====================

///|
/// 协同计划最大嵌套深度（FR-009：≤3）。
pub const MAX_PLAN_DEPTH : Int32 = 3

///|
/// 审计链首哨兵：创世记录的前条哈希（32 字节全零）。
pub const GENESIS_PREV_HASH : Bytes = b"\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00"

///|
/// 持久化命名空间（IndexedDB，经 StoragePort）。
pub const NS_REGISTRY : String = "registry"

///|
pub const NS_TASKS : String = "tasks"

///|
pub const NS_AUDIT : String = "audit"

///|
pub const NS_SESSIONS : String = "sessions"

///|
pub const NS_CONFIG : String = "config"

///|
// ==================== ApError 错误族（suberror，自动提升 Error） ====================

///|
/// 注册表错误：重复注册 / Agent 未找到 / 签名失败。
pub(all) suberror RegistryError {
  DuplicateRegistration(String)
  AgentNotFound(String)
  SignFailure(String)
}

///|
/// 任务错误：非法状态迁移 / 任务未找到。
pub(all) suberror TaskError {
  IllegalTransition(String)
  TaskNotFound(String)
}

///|
/// 凭证生命周期错误：非法状态迁移 / 凭证未找到。
pub(all) suberror LifecycleError {
  IllegalTransition(String)
  CredentialNotFound(String)
}

///|
/// 协同错误：超轮次 / 死锁 / 超时。
pub(all) suberror CollabError {
  RoundLimitExceeded(String)
  Deadlock(String)
  Timeout(String)
}

///|
/// 验证错误：验签失败 / 重放 / 凭证吊销。
pub(all) suberror VerifyError {
  SignatureMismatch(String)
  ReplayDetected(String)
  CredentialRevoked(String)
}

///|
/// LLM 错误：网络失败 / 解析失败 / 超时。
pub(all) suberror LlmError {
  NetworkFailure(String)
  ParseFailure(String)
  Timeout(String)
}

///|
// ==================== StoragePort 端口与 MemStorage ====================

///|
/// 持久化端口：load / save / delete / list / count。
/// 实现：MemStorage（测试）、IdbStorage（shell/js，T005）。
pub(open) trait StoragePort {
  fn load(Self, ns : String, key : String) -> Json?
  fn save(Self, ns : String, key : String, value : Json) -> Unit
  fn delete(Self, ns : String, key : String) -> Unit
  fn list(Self, ns : String) -> Array[(String, Json)]
  fn count(Self, ns : String) -> Int32
}

///|
/// 内存实现（测试与默认降级用）。
pub struct MemStorage {
  store : Map[String, Map[String, Json]]
}

///|
pub fn MemStorage::new() -> MemStorage {
  { store: {}, }
}

///|
pub impl StoragePort for MemStorage with fn load(self, ns, key) {
  match self.store.get(ns) {
    Some(bucket) => bucket.get(key)
    None => None
  }
}

///|
pub impl StoragePort for MemStorage with fn save(self, ns, key, value) {
  let bucket = match self.store.get(ns) {
    Some(bucket) => bucket
    None => {
      let fresh : Map[String, Json] = Map([])
      self.store.set(ns, fresh)
      fresh
    }
  }
  bucket.set(key, value)
}

///|
pub impl StoragePort for MemStorage with fn delete(self, ns, key) {
  match self.store.get(ns) {
    Some(bucket) => bucket.remove(key)
    None => ()
  }
}

///|
pub impl StoragePort for MemStorage with fn list(self, ns) {
  match self.store.get(ns) {
    Some(bucket) => bucket.to_array()
    None => []
  }
}

///|
pub impl StoragePort for MemStorage with fn count(self, ns) {
  match self.store.get(ns) {
    Some(bucket) => bucket.length()
    None => 0
  }
}
