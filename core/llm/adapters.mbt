///|
// T022 适配器实现一：Mock（单测）与规则降级（兜底）。
// Mock 预设结果 + 调用计数，编排流程可确定性验证、无外部依赖（FR-026）；
// 规则适配器在无 LLM 时按关键词解析（与引擎种子规则一致）。

///|
/// Mock 适配器（FR-026 单元测试用）：预设解析/收敛结果 + 调用计数。
pub struct MockAdapter {
  adapter_name : String
  parse_result : Result[TaskParse, LlmError]
  convergence_result : Result[Bool, LlmError]
  mut parse_count : Int32
  mut convergence_count : Int32
}

///|
/// 构造 Mock 适配器：预设 parse_task / judge_convergence 返回值。
pub fn MockAdapter::new(
  name : String,
  parse_result : Result[TaskParse, LlmError],
  convergence_result : Result[Bool, LlmError],
) -> MockAdapter {
  {
    adapter_name: name,
    parse_result,
    convergence_result,
    parse_count: 0,
    convergence_count: 0,
  }
}

///|
/// parse_task 被调用次数（降级路径断言用）。
pub fn MockAdapter::parse_calls(self : MockAdapter) -> Int32 {
  self.parse_count
}

///|
/// judge_convergence 被调用次数（降级路径断言用）。
pub fn MockAdapter::convergence_calls(self : MockAdapter) -> Int32 {
  self.convergence_count
}

///|
pub impl LlmAdapter for MockAdapter with fn name(self) {
  self.adapter_name
}

///|
pub impl LlmAdapter for MockAdapter with fn parse_task(self, _task_text) {
  self.parse_count = self.parse_count + 1
  self.parse_result
}

///|
pub impl LlmAdapter for MockAdapter with fn parse_task_with_vocab(
  self,
  _task_text,
  _vocabulary,
) {
  self.parse_count = self.parse_count + 1
  self.parse_result
}

///|
pub impl LlmAdapter for MockAdapter with fn judge_convergence(self, _utterances) {
  self.convergence_count = self.convergence_count + 1
  self.convergence_result
}

///|
/// 规则降级适配器（FR-026 兜底）：无 LLM 时的关键词解析——
/// 关键词规则与引擎种子规则一致（研讨/评审/校验→交叉校验；
/// 并行/汇总/各自→并行汇总；混合/复杂→混合；其余→强顺序）；
/// 研讨收敛采用保守启发式（两轮以上且末轮无反对关键词 → 收敛）。
/// 永不返回错误（链尾兜底）。
pub struct RuleAdapter {
  label : String
}

///|
/// 构造规则降级适配器。
pub fn RuleAdapter::new() -> RuleAdapter {
  { label: "规则降级适配器", }
}

///|
pub impl LlmAdapter for RuleAdapter with fn name(self) {
  self.label
}

///|
pub impl LlmAdapter for RuleAdapter with fn parse_task(_self, task_text) {
  Ok(rule_parse(task_text))
}

///|
/// 规则解析本体（无 LLM 的确定性兜底，供带词表版本复用）。
fn rule_parse(task_text : String) -> TaskParse {
  let hint : TopologyHint = if task_text.contains("研讨") ||
    task_text.contains("评审") ||
    task_text.contains("校验") {
    TopologyHint::CrossCheck
  } else if task_text.contains("并行") ||
    task_text.contains("汇总") ||
    task_text.contains("各自") {
    TopologyHint::ParallelAggregate
  } else if task_text.contains("混合") || task_text.contains("复杂") {
    TopologyHint::Mixed
  } else {
    TopologyHint::Sequential
  }
  // 规则解析不提取能力标签（capabilities 置空，调用方走默认检索策略）
  TaskParse::make(task_text, hint, [])
}

///|
/// 规则适配器忽略能力词表：其能力标签恒为空（由调用方走默认检索策略），
/// 这样「LLM 失败回退规则」与「本就没接 LLM」的行为完全一致。
pub impl LlmAdapter for RuleAdapter with fn parse_task_with_vocab(
  _self,
  task_text,
  _vocabulary,
) {
  Ok(rule_parse(task_text))
}

///|
pub impl LlmAdapter for RuleAdapter with fn judge_convergence(_self, utterances) {
  if utterances.length() < 2 {
    return Ok(false)
  }
  let last = utterances[utterances.length() - 1]
  Ok(
    !last.contains("异议") &&
    !last.contains("反对") &&
    !last.contains("不同意"),
  )
}
