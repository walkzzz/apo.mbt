///|
// T011 主编排器（FR-007）：任务分解 → 注册表能力检索（在线 + 能力标签匹配）
// → 拓扑选择（强顺序→流水线 / 并行汇总→主从 / 交叉校验→研讨 / 混合→嵌套）
// → 协同计划生成 → 结果聚合。

///|
/// 协同计划默认参数。
pub const DEFAULT_MAX_ROUNDS : Int32 = 10

///|
pub const DEFAULT_TIMEOUT_MS : Int64 = 60_000L

///|
pub const DEFAULT_DISAGREEMENT_THRESHOLD : Int32 = 3

///|
/// 任务分解提示（解析层产出）：决定拓扑选择的四类需求形态。
pub(all) enum TopologyHint {
  Sequential // 强顺序依赖 → 流水线 `|>`
  ParallelAggregate // 并行汇总 → 主从 `<=`
  CrossCheck // 交叉校验 → 自由研讨 `|`
  Mixed // 混合 → 嵌套 `[=]`
}

///|
/// 分解后的步骤（能力需求粒度）。
pub struct StepSpec {
  name : String
  capability : @types.Capability
}

///|
/// 构造步骤。
pub fn StepSpec::make(
  name : String,
  capability : @types.Capability,
) -> StepSpec {
  { name, capability, }
}

///|
/// 任务分解结果（LLM/规则解析的产物）。
pub struct TaskBreakdown {
  description : String
  hint : TopologyHint
  steps : Array[StepSpec]
}

///|
/// 构造任务分解。
pub fn TaskBreakdown::make(
  description : String,
  hint : TopologyHint,
  steps : Array[StepSpec],
) -> TaskBreakdown {
  { description, hint, steps, }
}

///|
/// 拓扑选择规则（FR-007）：强顺序→流水线、并行汇总→主从、
/// 交叉校验→研讨、混合→嵌套。
pub fn select_topology(hint : TopologyHint) -> @types.CollabType {
  match hint {
    Sequential => @types.CollabType::Pipeline
    ParallelAggregate => @types.CollabType::LeaderSlave
    CrossCheck => @types.CollabType::FreeDiscuss
    Mixed => @types.CollabType::NestedGroup
  }
}

///|
/// 编排产出：成功带协同计划；能力缺口带缺失清单（提示注册，不伪造结果）。
pub struct OrchestrationOutcome {
  topology : @types.CollabType
  plan : @types.CollabPlan?
  participants : Array[@types.AgentId]
  missing_capabilities : Array[@types.Capability]
}

///|
/// 编排主流程：能力检索 → 拓扑选择 → 计划生成。
/// 任一步骤能力缺口（无在线 Agent 匹配）→ 计划为 None 并返回缺失能力清单。
pub fn orchestrate_plan(
  registry : @registry.Registry,
  task_id : @types.TaskId,
  breakdown : TaskBreakdown,
) -> OrchestrationOutcome {
  let topology = select_topology(breakdown.hint)
  // 能力检索：每步按能力标签匹配在线 Agent，保持步骤顺序去重合并
  let participants : Array[@types.AgentId] = []
  let seen : Map[String, Bool] = Map([], capacity=8)
  let missing : Array[@types.Capability] = []
  for step in breakdown.steps {
    let matched = registry.find_by_capability([step.capability])
    if matched.is_empty() {
      missing.push(step.capability)
    }
    for summary in matched {
      let key = summary.agent_id.text()
      if !seen.contains(key) {
        seen.set(key, true)
        participants.push(summary.agent_id)
      }
    }
  }
  if !missing.is_empty() || participants.is_empty() {
    return {
      topology,
      plan: None,
      participants,
      missing_capabilities: missing,
    }
  }
  let plan = build_plan(task_id, topology, breakdown, participants)
  { topology, plan: Some(plan), participants, missing_capabilities: [], }
}

///|
/// 协同计划生成：主从选 Leader（首位参与者），混合拓扑生成嵌套子计划
/// （顺序部分→流水线子计划 + 收尾校验→研讨子计划，深度 ≤ MAX_PLAN_DEPTH）。
pub fn build_plan(
  task_id : @types.TaskId,
  topology : @types.CollabType,
  breakdown : TaskBreakdown,
  participants : Array[@types.AgentId],
) -> @types.CollabPlan {
  let base : @types.CollabPlan = {
    task_id,
    collab_type: topology,
    participants,
    leader: match topology {
      LeaderSlave => Some(participants[0])
      _ => None
    },
    speaking_policy: @types.SpeakingPolicy::Auto,
    max_rounds: DEFAULT_MAX_ROUNDS,
    timeout_ms: DEFAULT_TIMEOUT_MS,
    disagreement_threshold: DEFAULT_DISAGREEMENT_THRESHOLD,
    sub_plans: [],
  }
  match topology {
    NestedGroup =>
      // 混合：前面步骤为强顺序流水线，最后一步收尾交叉校验（研讨）
      if breakdown.steps.length() > 1 {
        let pipeline : @types.CollabPlan = {
          task_id,
          collab_type: @types.CollabType::Pipeline,
          participants,
          leader: None,
          speaking_policy: @types.SpeakingPolicy::Auto,
          max_rounds: DEFAULT_MAX_ROUNDS,
          timeout_ms: DEFAULT_TIMEOUT_MS,
          disagreement_threshold: DEFAULT_DISAGREEMENT_THRESHOLD,
          sub_plans: [],
        }
        let cross_check : @types.CollabPlan = {
          task_id,
          collab_type: @types.CollabType::FreeDiscuss,
          participants,
          leader: None,
          speaking_policy: @types.SpeakingPolicy::Auto,
          max_rounds: DEFAULT_MAX_ROUNDS,
          timeout_ms: DEFAULT_TIMEOUT_MS,
          disagreement_threshold: DEFAULT_DISAGREEMENT_THRESHOLD,
          sub_plans: [],
        }
        { ..base, sub_plans: [pipeline, cross_check], }
      } else {
        base
      }
    _ => base
  }
}

///|
/// 结果聚合（FR-007）：按拓扑聚合各段产出。
/// 流水线取末段输出；主从/研讨/嵌套拼接全部产出。
pub fn aggregate_results(
  topology : @types.CollabType,
  pieces : Array[String],
) -> String {
  if pieces.is_empty() {
    return ""
  }
  match topology {
    Pipeline => pieces[pieces.length() - 1]
    LeaderSlave => "[仲裁] " + pieces.join("\n")
    FreeDiscuss => "[共识] " + pieces.join("\n")
    NestedGroup => "[嵌套汇总] " + pieces.join("\n")
  }
}
