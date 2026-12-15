///|
// T022 自动降级链（FR-026）：按 远程→本地→规则 顺序依次尝试适配器，
// 首个成功即返回；单级 Unreachable/BadResponse 均回退下一级；
// 链自身实现 LlmAdapter（对上层编排透明，T023 直接挂链即可）。
// last_source 记录最近一次成功响应的适配器名：
// 断开端点自动降级到规则解析时，上层可据此提示（Edge：降级提示）。

///|
/// LLM 自动降级链。
pub struct LlmChain {
  adapters : Array[&LlmAdapter]
  mut last_source : String // 最近一次成功响应的适配器名（"" = 尚无成功）
}

///|
/// 构造降级链：按优先级传入适配器（如 [远程, 本地, 规则]）。
pub fn LlmChain::new(adapters : Array[&LlmAdapter]) -> LlmChain {
  { adapters, last_source: "", }
}

///|
/// 链长度（适配器级数）。
pub fn LlmChain::len(self : LlmChain) -> Int32 {
  self.adapters.length()
}

///|
/// 最近一次成功响应的适配器名（"" = 尚无成功响应）。
pub fn LlmChain::last_source(self : LlmChain) -> String {
  self.last_source
}

///|
/// 最近一次成功响应是否来自降级（非链首适配器）：
/// 空链/无成功响应返回 false；首级服务返回 false。
pub fn LlmChain::is_degraded(self : LlmChain) -> Bool {
  match self.adapters.get(0) {
    Some(first) => self.last_source != "" && self.last_source != first.name()
    None => false
  }
}

///|
pub impl LlmAdapter for LlmChain with fn name(self) {
  "降级链（" + self.adapters.length().to_string() + " 级）"
}

///|
pub impl LlmAdapter for LlmChain with fn parse_task(self, task_text) {
  let mut last : Result[TaskParse, LlmError] = Err(
    LlmError::Unreachable("空降级链"),
  )
  for adapter in self.adapters {
    last = adapter.parse_task(task_text)
    match last {
      Ok(parse) => {
        self.last_source = adapter.name()
        return Ok(parse)
      }
      Err(_) => continue // 该级失败（不可达/非法输出），回退下一级
    }
  }
  last
}

///|
/// 降级链的能力词表解析（D10）：逐级尝试并透传词表；
/// 规则兜底适配器忽略词表、按任务文本给能力（与无 LLM 时一致）。
pub impl LlmAdapter for LlmChain with fn parse_task_with_vocab(
  self,
  task_text,
  vocabulary,
) {
  let mut last : Result[TaskParse, LlmError] = Err(
    LlmError::Unreachable("空降级链"),
  )
  for adapter in self.adapters {
    last = adapter.parse_task_with_vocab(task_text, vocabulary)
    match last {
      Ok(parse) => {
        self.last_source = adapter.name()
        return Ok(parse)
      }
      Err(_) => continue
    }
  }
  last
}

///|
pub impl LlmAdapter for LlmChain with fn judge_convergence(self, utterances) {
  let mut last : Result[Bool, LlmError] = Err(
    LlmError::Unreachable("空降级链"),
  )
  for adapter in self.adapters {
    last = adapter.judge_convergence(utterances)
    match last {
      Ok(converged) => {
        self.last_source = adapter.name()
        return Ok(converged)
      }
      Err(_) => continue // 该级失败（不可达/非法输出），回退下一级
    }
  }
  last
}
