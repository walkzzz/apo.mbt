///|
// T038 预取槽位：命中时不发网络请求、结果一次性消费。
// 这两条是「异步预取」不改变语义的全部保证——讲不清这两点，
// 它就只是把同一次调用挪了个地方。

///|
/// 预取命中：引擎直接用预取结果建分解，不再问适配器。
///
/// 用 MockAdapter 的调用计数做证据：预取后 parse_calls 必须还是 0，
/// 而且任务真的跑到完成（说明用的是预取里的能力标签）。
test "prefetched_parse_skips_adapter_call" {
  let engine = @engine.Engine::new(1_000L)
  let _ = engine.execute(
    @engine.submit("/register doc-1 文档Agent 撰写技术方案"),
  )
  let mock = @llm.MockAdapter::new(
    "mock",
    Ok(
      @llm.TaskParse::make("预取描述", @llm.TopologyHint::Sequential, [
        "撰写技术方案",
      ]),
    ),
    Ok(true),
  )
  engine.set_llm(mock)
  assert_true(engine.has_prefetched_parse() == false)
  engine.prefetch_parse(
    @llm.TaskParse::make("写份技术方案", @llm.TopologyHint::Sequential, [
      "撰写技术方案",
    ]),
    "写份技术方案",
    "mock",
  )
  assert_true(engine.has_prefetched_parse())
  let events = engine.execute(@engine.submit("写份技术方案"))
  assert_true(events.length() > 0)
  assert_eq(mock.parse_calls(), 0)
  // 一次性消费：跑完就该清空
  assert_true(engine.has_prefetched_parse() == false)
}

///|
/// 没预取时仍走适配器（回归保护：不能因为加了槽位就绕过原路径）。
test "without_prefetch_engine_still_calls_adapter" {
  let engine = @engine.Engine::new(1_000L)
  let _ = engine.execute(
    @engine.submit("/register doc-1 文档Agent 撰写技术方案"),
  )
  let mock = @llm.MockAdapter::new(
    "mock",
    Ok(
      @llm.TaskParse::make("模型描述", @llm.TopologyHint::Sequential, [
        "撰写技术方案",
      ]),
    ),
    Ok(true),
  )
  engine.set_llm(mock)
  let _ = engine.execute(@engine.submit("写份技术方案"))
  assert_eq(mock.parse_calls(), 1)
}
