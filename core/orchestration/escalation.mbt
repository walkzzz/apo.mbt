///|
/// 逐级上报链路（FR-015/FR-016，US4）：固定四级——
/// 成员/研讨组 → 小组 Leader → 顶层主编排 → 人工（HumanAgent）。
/// 能自动收敛的流程不进入本链路（“人工不是常规流程节点”）。
/// SC-005：构造的冲突/超时场景 100% 触发该链路，`/approve` 后流程恢复——
/// 由 escalation_test 与 commands_human_test 双侧守护。
#derive(Debug, Eq)
pub(all) enum EscalationLevel {
  Member
  GroupLeader
  TopOrchestrator
  Human
}

///|
pub extend EscalationLevel with Eq::{equal, not_equal}

///|
/// 层级展示名（聊天流/审计文案用）。
pub fn EscalationLevel::label(self : EscalationLevel) -> String {
  match self {
    Member => "成员/研讨组"
    GroupLeader => "小组 Leader"
    TopOrchestrator => "顶层主编排"
    Human => "人工"
  }
}

///|
/// 下一层级；Human 为链路终点，返回 None。
pub fn EscalationLevel::next(self : EscalationLevel) -> EscalationLevel? {
  match self {
    Member => Some(GroupLeader)
    GroupLeader => Some(TopOrchestrator)
    TopOrchestrator => Some(Human)
    Human => None
  }
}

///|
/// 升级触发条件（FR-016 全覆盖）：
/// 研讨超最大轮次 / 关键参数无法收敛 / 任务超时重试失败 /
/// 高风险操作需审批 / 编排器无法确定方案。
#derive(Debug, Eq)
pub(all) enum EscalationTrigger {
  MaxRoundsExceeded
  KeyParamsNotConverged
  TimeoutRetryFailed
  HighRiskNeedsApproval
  NoPlanAvailable
}

///|
pub extend EscalationTrigger with Eq::{equal, not_equal}

///|
/// 触发条件展示名。
pub fn EscalationTrigger::label(self : EscalationTrigger) -> String {
  match self {
    MaxRoundsExceeded => "研讨超过最大轮次"
    KeyParamsNotConverged => "关键参数无法收敛"
    TimeoutRetryFailed => "任务超时重试失败"
    HighRiskNeedsApproval => "高风险操作需审批"
    NoPlanAvailable => "编排器无法确定方案"
  }
}

///|
/// 是否强制直达人工审批点（US4-AC3：高风险操作未审批不执行，
/// 不允许在链路中逐级“消化”）。
pub fn EscalationTrigger::requires_direct_human(
  self : EscalationTrigger,
) -> Bool {
  self is HighRiskNeedsApproval
}

///|
/// 一次升级记录：从哪一级、升到哪一级、因何触发、详情。
pub(all) struct EscalationRecord {
  from : EscalationLevel
  to : EscalationLevel
  trigger : EscalationTrigger
  detail : String
}

///|
pub fn EscalationRecord::make(
  from : EscalationLevel,
  to : EscalationLevel,
  trigger : EscalationTrigger,
  detail : String,
) -> EscalationRecord {
  { from, to, trigger, detail, }
}

///|
/// 任务级上报链状态：记录当前所处层级与全部升级历史。
pub(all) struct EscalationChain {
  task_id : @types.TaskId
  mut current : EscalationLevel
  history : Array[EscalationRecord]
}

///|
/// 新链路从“成员/研讨组”层级起步。
pub fn EscalationChain::new(task_id : @types.TaskId) -> EscalationChain {
  { task_id, current: Member, history: [], }
}

///|
/// 当前所处层级。
pub fn EscalationChain::current_level(
  self : EscalationChain,
) -> EscalationLevel {
  self.current
}

///|
/// 是否已到达人工层级（对应任务态 WAIT_HUMAN，等待人工介入）。
pub fn EscalationChain::awaiting_human(self : EscalationChain) -> Bool {
  self.current is Human
}

///|
/// 升级一步：普通触发逐级前进；高风险审批触发直达人工。
/// 已在人工层级时的再次升级视为追加请求，层级保持人工不变。
pub fn EscalationChain::escalate(
  self : EscalationChain,
  trigger : EscalationTrigger,
  detail : String,
) -> EscalationRecord {
  let from = self.current
  let to : EscalationLevel = match self.current.next() {
    Some(next_level) =>
      if trigger.requires_direct_human() {
        Human
      } else {
        next_level
      }
    None => Human
  }
  let record = EscalationRecord::make(from, to, trigger, detail)
  self.current = to
  self.history.push(record)
  record
}

///|
/// 升级历史（按发生顺序）。
pub fn EscalationChain::records(
  self : EscalationChain,
) -> Array[EscalationRecord] {
  self.history
}

///|
/// ESCALATE 消息文案：上报流转提示（聊天流 Alert 着色）。
pub fn escalate_message(record : EscalationRecord) -> String {
  "ESCALATE：" +
  record.trigger.label() +
  "——" +
  record.detail +
  "（" +
  record.from.label() +
  " → " +
  record.to.label() +
  "）"
}

///|
/// HUMAN_REQUEST 消息文案：到达人工层级的等待提示
/// （红色告警 + 任务态 WAIT_HUMAN）。
pub fn human_request_message(
  task_id : @types.TaskId,
  trigger : EscalationTrigger,
  detail : String,
) -> String {
  "HUMAN_REQUEST：任务 " +
  task_id.text() +
  " " +
  trigger.label() +
  "，等待人工处理——" +
  detail
}

///|
/// HUMAN_APPROVE 消息文案：人工决策回执（人工操作带签名入审计）。
pub fn human_approve_message(
  task_id : @types.TaskId,
  decision : String,
) -> String {
  "HUMAN_APPROVE：任务 " + task_id.text() + " 人工已介入：" + decision
}
