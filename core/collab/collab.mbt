///|
// T010 三大协同范式（FR-008）：流水线 `|>`（强顺序链式）、主从 `<=`（Leader
// 统筹分发/收集/仲裁）、自由研讨 `|`（GroupSession：Auto/RoundRobin 发言
// 策略、DISCUSSING/AGREED/DEADLOCK 收敛、轮次/超时/分歧阈值强制上报钩子）。
//
// FR-010：研讨必须可配置最大轮次、超时、分歧阈值；任一越界即强制上报，
// 不允许无限闲聊（参数在 CollabPlan 与 GroupSession 双向传递，越界判定在执行侧）。

///|
/// 单个参与者的执行步：行为经闭包注入（`Ok` 产出 / `Err` 失败上报），
/// engine/agents 层接管真实 Agent。
pub struct CollabStep {
  agent_id : @types.AgentId
  run : (String) -> Result[String, @types.CollabError]
}

///|
/// 构造执行步。
pub fn CollabStep::make(
  agent_id : @types.AgentId,
  run : (String) -> Result[String, @types.CollabError],
) -> CollabStep {
  { agent_id, run, }
}

///|
/// 流水线单段轨迹（输入→输出）。
pub struct PipelineTrace {
  agent_id : @types.AgentId
  input : String
  output : String
}

///|
/// 流水线结果：全段轨迹 + 末段输出 + 失败节点（任一失败终止上报，FR-008）。
pub struct PipelineResult {
  traces : Array[PipelineTrace]
  final_output : String
  failed_agent : @types.AgentId?
}

///|
/// 流水线执行：强顺序，前序输出为后序输入；节点失败立即终止并上报失败节点。
pub fn run_pipeline(
  steps : Array[CollabStep],
  initial_input : String,
) -> PipelineResult {
  let traces : Array[PipelineTrace] = []
  let mut current = initial_input
  for step in steps {
    let out = (step.run)(current)
    match out {
      Ok(text) => {
        traces.push({ agent_id: step.agent_id, input: current, output: text, })
        current = text
      }
      Err(_) =>
        // 任一节点失败：终止上报（保留已完成轨迹）
        return { traces, final_output: "", failed_agent: Some(step.agent_id), }
    }
  }
  { traces, final_output: current, failed_agent: None, }
}

///|
/// 从属执行结果（主从范式中单个 worker 的应答）。
pub struct WorkerOutcome {
  agent_id : @types.AgentId
  output : String
  failed : Bool
}

///|
/// 主从结果：Leader 分发 → 收集 → 仲裁（拼接有效产出）。
/// 全员失败时 `all_failed = true` 且仲裁结果为 `ESCALATE`（上报，不伪造结果）。
pub struct LeaderSlaveResult {
  leader_id : @types.AgentId
  outcomes : Array[WorkerOutcome]
  arbitration : String
  all_failed : Bool
}

///|
/// 主从执行：Leader 统筹——同一输入分发所有从属，收集应答，
/// 对成功应答仲裁拼接；失败从属逐一记录，全员失败则强制上报。
pub fn run_leader_slave(
  leader_id : @types.AgentId,
  workers : Array[CollabStep],
  task_input : String,
) -> LeaderSlaveResult {
  let outcomes : Array[WorkerOutcome] = []
  let good : Array[String] = []
  for worker in workers {
    let out = (worker.run)(task_input)
    match out {
      Ok(text) => {
        outcomes.push({
          agent_id: worker.agent_id,
          output: text,
          failed: false,
        })
        good.push(text)
      }
      Err(_) =>
        outcomes.push({ agent_id: worker.agent_id, output: "", failed: true, })
    }
  }
  if good.length() == 0 {
    return { leader_id, outcomes, arbitration: "ESCALATE", all_failed: true, }
  }
  { leader_id, outcomes, arbitration: good.join("\n"), all_failed: false, }
}

///|
/// 研讨发言记录。
pub struct GroupUtterance {
  agent_id : @types.AgentId
  text : String
  round : Int32
}

///|
/// 自由研讨会话：发言策略、轮次/分歧计数、收敛判定与强制上报钩子。
/// - Auto：任意成员发言；全员各发言一次记一轮。
/// - RoundRobin：严格按成员序发言，越序拒绝；一整轮记一轮。
/// - 分歧阈值达限 → `judge()` 判 DEADLOCK（needs_escalate 上报钩子）；
///   超最大轮次发言 → RoundLimitExceeded；超时发言 → Timeout。
pub struct GroupSession {
  group_id : @types.GroupId
  members : Array[@types.AgentId]
  speaking_policy : @types.SpeakingPolicy
  max_rounds : Int32
  timeout_ms : Int64
  disagreement_threshold : Int32
  started_ms : Int64
  mut converge : @types.ConvergeStatus
  mut current_round : Int32
  mut disagreement_count : Int32
  mut turn_index : Int32
  last_vote : Map[String, Bool]
  mut spoken_this_round : Map[String, Bool]
  utterances : Array[GroupUtterance]
}

///|
/// 新建研讨会话（DISCUSSING 起始，第 1 轮）。
pub fn GroupSession::new(
  group_id : @types.GroupId,
  members : Array[@types.AgentId],
  speaking_policy : @types.SpeakingPolicy,
  max_rounds : Int32,
  timeout_ms : Int64,
  disagreement_threshold : Int32,
  started_ms : Int64,
) -> GroupSession {
  {
    group_id,
    members,
    speaking_policy,
    max_rounds,
    timeout_ms,
    disagreement_threshold,
    started_ms,
    converge: @types.ConvergeStatus::DISCUSSING,
    current_round: 1,
    disagreement_count: 0,
    turn_index: 0,
    last_vote: Map([], capacity=8),
    spoken_this_round: Map([], capacity=8),
    utterances: [],
  }
}

///|
/// 成员发言：策略校验 → 超时/轮次校验 → 记票与轨迹。
/// 非成员或 RoundRobin 越序 → `Deadlock`；超时 → `Timeout`；
/// 超最大轮次 → `RoundLimitExceeded`。
pub fn GroupSession::speak(
  self : GroupSession,
  agent_id : @types.AgentId,
  text : String,
  agree : Bool,
  now_ms : Int64,
) -> Unit raise @types.CollabError {
  // 超时（时间注入点，测试可用固定时钟）
  if now_ms - self.started_ms > self.timeout_ms {
    raise @types.CollabError::Timeout(
      "discussion timeout at " + now_ms.to_string(),
    )
  }
  // 成员校验
  let mut is_member = false
  for m in self.members {
    if m == agent_id {
      is_member = true
    }
  }
  if !is_member {
    raise @types.CollabError::Deadlock(
      "non-member attempted to speak: " + agent_id.text(),
    )
  }
  // 策略校验
  match self.speaking_policy {
    RoundRobin => {
      let expected = self.members[self.turn_index]
      if !(expected == agent_id) {
        raise @types.CollabError::Deadlock(
          "out of turn: expected " +
          expected.text() +
          " but got " +
          agent_id.text(),
        )
      }
    }
    Auto => ()
  }
  // 记录发言与投票
  self.utterances.push({ agent_id, text, round: self.current_round, })
  self.last_vote.set(agent_id.text(), agree)
  if !agree {
    self.disagreement_count = self.disagreement_count + 1
  }
  // 轮次推进
  match self.speaking_policy {
    RoundRobin => {
      self.turn_index = self.turn_index + 1
      if self.turn_index >= self.members.length() {
        self.turn_index = 0
        self.advance_round()
      }
    }
    Auto => {
      self.spoken_this_round.set(agent_id.text(), true)
      if self.spoken_this_round.length() >= self.members.length() {
        self.advance_round()
      }
    }
  }
}

///|
/// 收敛判定（可重复调用）：全员最新票同意 → AGREED；
/// 分歧计数达阈值 → DEADLOCK（强制上报钩子入口）；否则 DISCUSSING。
pub fn GroupSession::judge(self : GroupSession) -> @types.ConvergeStatus {
  let all_agree = self.members
    .iter()
    .all(fn(m) {
      match self.last_vote.get(m.text()) {
        Some(v) => v
        None => false
      }
    })
  if all_agree {
    self.converge = @types.ConvergeStatus::AGREED
  } else if self.disagreement_count >= self.disagreement_threshold {
    self.converge = @types.ConvergeStatus::DEADLOCK
  } else {
    self.converge = @types.ConvergeStatus::DISCUSSING
  }
  self.converge
}

///|
/// 强制上报钩子：DEADLOCK 或轮次超限（研讨无法自行收敛，交编排层升级）。
pub fn GroupSession::needs_escalate(self : GroupSession) -> Bool {
  self.converge is @types.ConvergeStatus::DEADLOCK ||
  self.current_round > self.max_rounds
}

///|
/// 当前轮次。
pub fn GroupSession::round(self : GroupSession) -> Int32 {
  self.current_round
}

///|
/// 当前分歧计数。
pub fn GroupSession::disagreements(self : GroupSession) -> Int32 {
  self.disagreement_count
}

///|
/// 研讨轨迹副本。
pub fn GroupSession::history(self : GroupSession) -> Array[GroupUtterance] {
  self.utterances.copy()
}

///|
/// 状态快照（GroupState，UI/持久化用；成员默认研讨角色 Discussion）。
pub fn GroupSession::state(self : GroupSession) -> @types.GroupState {
  {
    session_id: @types.SessionId("session-" + self.group_id.text()),
    group_id: self.group_id,
    member_roles: self.members.map(fn(m) { (m, @types.MsgRole::Discussion) }),
    speaking_policy: self.speaking_policy,
    converge: self.converge,
    session_nonce: "nonce-" + self.group_id.text(),
    current_round: self.current_round,
    disagreement_count: self.disagreement_count,
  }
}

///|
/// 内部：进入下一轮（重置轮内发言表与分歧计数）。
fn GroupSession::advance_round(
  self : GroupSession,
) -> Unit raise @types.CollabError {
  self.spoken_this_round = Map([], capacity=8)
  self.disagreement_count = 0
  self.current_round = self.current_round + 1
  if self.current_round > self.max_rounds {
    raise @types.CollabError::RoundLimitExceeded(
      "round limit exceeded: " + self.current_round.to_string(),
    )
  }
}
