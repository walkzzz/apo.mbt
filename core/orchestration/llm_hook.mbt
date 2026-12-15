///|
// T023 LLM 决策接入编排（US-7/FR-026）：把 @llm 适配器的编排决策产物桥接
// 为编排层输入——任务解析（@llm.TaskParse → TaskBreakdown：拓扑提示同构
// 映射 + 能力标签 → 步骤序列）与研讨收敛判断（发言序列 → 收敛裁决）。
// 适配器出错（端点断开/非法结构化输出）返回 None 而不抛错，
// 由调用方决定降级路径（SC-008：LLM 不可用不中断流程）。

///|
/// LLM 拓扑提示 → 编排拓扑提示（四类需求形态同构映射；
/// core/llm 不依赖兄弟包，映射收口在此）。
pub fn map_topology_hint(hint : @llm.TopologyHint) -> TopologyHint {
  match hint {
    @llm.TopologyHint::Sequential => Sequential
    @llm.TopologyHint::ParallelAggregate => ParallelAggregate
    @llm.TopologyHint::CrossCheck => CrossCheck
    @llm.TopologyHint::Mixed => Mixed
  }
}

///|
/// LLM 任务解析 → 编排分解（FR-026 语义解析）：
/// 能力标签非空 → 每个能力一步（步骤名「执行：<能力>」）；
/// 能力为空 → 单步兜底（能力 = 任务全文，交注册表全量匹配语义）；
/// 适配器出错 → None（调用方降级规则解析，不留半解析状态）。
pub fn llm_task_breakdown(
  adapter : &@llm.LlmAdapter,
  task_text : String,
) -> TaskBreakdown? {
  llm_task_breakdown_with_vocab(adapter, task_text, [])
}

///|
/// 带能力词表的解析转接（D10 语义路由）：把「注册表里已有的能力标签」透传给
/// 适配器，模型只需在词表内挑选，产出即可直接命中在线 Agent；
/// 词表为空时行为与 llm_task_breakdown 完全一致。
pub fn llm_task_breakdown_with_vocab(
  adapter : &@llm.LlmAdapter,
  task_text : String,
  vocabulary : Array[String],
) -> TaskBreakdown? {
  let parsed : @llm.TaskParse = match
    adapter.parse_task_with_vocab(task_text, vocabulary) {
    Ok(parse) => parse
    Err(_) => return None
  }
  Some(breakdown_from_parse(parsed, task_text))
}

///|
/// 已解析结果 → 编排分解（T038 异步预取复用同一套映射）：
/// 预取路径拿到的是同一结构的 TaskParse，映射逻辑只能有一份，
/// 否则「先取后跑」会变成行为不同的第二条解析路径。
pub fn breakdown_from_parse(
  parsed : @llm.TaskParse,
  task_text : String,
) -> TaskBreakdown {
  let steps : Array[StepSpec] = []
  if parsed.capabilities.is_empty() {
    steps.push(StepSpec::make("执行任务", @types.Capability(task_text)))
  } else {
    for capability in parsed.capabilities {
      steps.push(
        StepSpec::make("执行：" + capability, @types.Capability(capability)),
      )
    }
  }
  TaskBreakdown::make(parsed.description, map_topology_hint(parsed.hint), steps)
}

///|
/// LLM 收敛判断转接（FR-026 研讨收敛辅助）：
/// 研讨发言序列 → LLM 收敛裁决；适配器出错 → None（调用方回落
/// 会话自身收敛判定，SC-008 不中断研讨流程）。
pub fn llm_converged(
  adapter : &@llm.LlmAdapter,
  utterances : Array[String],
) -> Bool? {
  match adapter.judge_convergence(utterances) {
    Ok(converged) => Some(converged)
    Err(_) => None
  }
}
