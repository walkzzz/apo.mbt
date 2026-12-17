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

///|
// T065：预取超时之后不许再进同步通道。
// 这两条钉的是「不再冻第二次」——一条证明跳过真的生效，
// 一条证明它没有顺手把正常路径也跳过（否则模型就永远不被调用了）。

///|
/// 标记命中：引擎不调适配器，按规则分解，且提示如实写「没在限时内返回」。
test "skip_sync_llm_avoids_blocking_second_call" {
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
  engine.skip_sync_llm_for("撰写技术方案")
  let events = engine.execute(@engine.submit("撰写技术方案"))
  assert_true(events.length() > 0)
  // 关键证据：适配器一次都没被调用——同步通道根本没进去
  assert_eq(mock.parse_calls(), 0)
  let texts : Array[String] = []
  for e in events {
    if e is @types.EngineEvent::MessageShown(_, text) {
      texts.push(text)
    }
  }
  let joined = texts.join("\n")
  // 必须说「没等到」，不能说「失败」——失败意味着模型坏了，而这里只是慢
  assert_true(joined.contains("LLM 在限时内没有返回"))
  assert_true(joined.contains("按规则解析"))
}

///|
/// 标记只对触发它的那条任务生效：别的任务照样走适配器。
test "skip_sync_llm_is_scoped_to_its_task_text" {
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
  engine.skip_sync_llm_for("另一条任务")
  let _ = engine.execute(@engine.submit("写份技术方案"))
  assert_eq(mock.parse_calls(), 1)
}

///|
// T066：同步通道的使用次数。这不是进度计数，是「不该发生的事有没有发生」的读数——
// 装配层整条界面路径都应该让它停在 0，而一旦绕过预取，它必须真的加上去
// （否则这条读数就是个永远为 0 的装饰）。

///|
/// 跳过与预取命中都不该计入同步通道。
test "sync_llm_calls_stays_zero_when_prefetched_or_skipped" {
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
  assert_eq(engine.sync_llm_calls(), 0)
  // 预取命中：走的是槽位，不是同步适配器
  engine.prefetch_parse(
    @llm.TaskParse::make("写份技术方案", @llm.TopologyHint::Sequential, [
      "撰写技术方案",
    ]),
    "写份技术方案",
    "mock",
  )
  let _ = engine.execute(@engine.submit("写份技术方案"))
  assert_eq(engine.sync_llm_calls(), 0)
  // 跳过标记：也不该计入
  engine.skip_sync_llm_for("撰写技术方案")
  let _ = engine.execute(@engine.submit("撰写技术方案"))
  assert_eq(engine.sync_llm_calls(), 0)
  assert_eq(mock.parse_calls(), 0)
}

///|
/// 没有任何预取、也没有跳过标记时，计入一次——证明这个读数会动。
test "sync_llm_calls_counts_the_unprefetched_path" {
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
  assert_eq(engine.sync_llm_calls(), 1)
  assert_eq(mock.parse_calls(), 1)
}
