///|
// T022 LLM 适配层（US-7/FR-026）：LlmAdapter 端口 + 四实现
// （OpenAI 兼容远程 / Ollama 本地 / 规则降级 / Mock，remote.mbt、adapters.mbt）
// + 远程→本地→规则自动降级链（chain.mbt 的 LlmChain）。
// LLM 仅用于编排决策辅助（任务解析、拓扑选择辅助、研讨收敛判断），
// 框架核心逻辑不依赖任何适配器（Edge：端点断开自动降级规则解析）。

///|
/// LLM 适配器错误：均触发降级链回退，不留半解析状态。
pub(all) enum LlmError {
  Unreachable(String) // 端点不可达（网络失败/连接拒绝/超时）→ 降级下一适配器
  BadResponse(String) // 非法结构化输出（非 JSON/缺字段/未知枚举）→ 降级下一适配器
}

///|
/// 拓扑选择提示（与 @orchestration.TopologyHint 同构；
/// core/llm 不依赖兄弟编排包，由 T023 的 orchestration/llm_hook.mbt 做映射）。
pub(all) enum TopologyHint {
  Sequential // 强顺序依赖 → 流水线
  ParallelAggregate // 并行汇总 → 主从
  CrossCheck // 交叉校验 → 自由研讨
  Mixed // 混合 → 嵌套
}

///|
/// 任务解析结果（LLM 意图理解产出；规则适配器为关键词兜底解析）。
pub struct TaskParse {
  description : String // 任务一句话概述
  hint : TopologyHint // 拓扑选择提示
  capabilities : Array[String] // 提取的能力标签（空 = 未提取，调用方走默认检索）
}

///|
/// 构造任务解析结果。
pub fn TaskParse::make(
  description : String,
  hint : TopologyHint,
  capabilities : Array[String],
) -> TaskParse {
  { description, hint, capabilities, }
}

///|
/// LLM 适配器端口（FR-026 可替换接口）：编排决策辅助查询点——
/// 任务解析（含拓扑选择辅助 hint）与研讨收敛判断。
pub(open) trait LlmAdapter {
  /// 适配器名（降级来源提示/审计用）。
  fn name(Self) -> String
  /// 任务解析：任务文本 → 结构化分解（概述 + 拓扑提示 + 能力标签）。
  fn parse_task(Self, task_text : String) -> Result[TaskParse, LlmError]
  /// 带能力词表的任务解析（语义路由，D10）：
  /// 把「已注册 Agent 的能力标签」交给模型，要求优先复用，
  /// 避免模型凭空造标签、导致编排边界误判「能力缺口」。
  /// 规则/模拟适配器忽略词表、直接按任务文本给能力（与无 LLM 时一致）。
  fn parse_task_with_vocab(Self, task_text : String, vocabulary : Array[String]) -> Result[
    TaskParse,
    LlmError,
  ]
  /// 研讨收敛判断：研讨发言序列 → 是否已达成共识。
  fn judge_convergence(Self, utterances : Array[String]) -> Result[
    Bool,
    LlmError,
  ]
}

///|
/// HTTP POST JSON 传输端口（目标平台无关，js 由 shell/js 的
/// fetch_post_json 绑定注入；网络失败返回 Unreachable 触发降级）。
pub(open) trait HttpTransport {
  /// POST JSON：URL + 请求头 + 请求体 → JSON 响应。
  fn post_json(
    Self,
    url : String,
    headers : Array[(String, String)],
    body : @json.Json,
  ) -> Result[@json.Json, LlmError]
}
