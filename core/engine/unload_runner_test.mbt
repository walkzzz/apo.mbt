///|
// T074：「卸载」要名副其实。
//
// `cmd_unload` 只做 `registry.unregister`，不动 `self.runners`（Agent 行为注入表）。
// 于是同一个 id 卸载后重新接入，会带着上一个实例的行为回来：
//   ① 用户以为拿到一个干净的 Agent，实际直接继承了旧执行体；
//   ② `sweep_heartbeats_at` 的跳过判据是 `!self.runners.contains(...)`，
//      有残留 runner 的条目不参与心跳判定——于是「注册 → 60s → 离线」这条规范行为
//      对它是失效的，而同样的命令在别的 Agent 上照常生效。同一个命令，两种命运。

///|
fn texts_of(events : Array[@types.EngineEvent]) -> String {
  let buf = StringBuilder()
  for event in events {
    if event is @types.EngineEvent::MessageShown(_, text) {
      buf.write_string(text)
      buf.write_string("\n")
    }
  }
  buf.to_string()
}

///|
test "unload_drops_injected_runner_so_re_register_is_clean" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(@engine.submit("/register a-1 文档AgentA 写文档"))
  // 给 a-1 注入一个可识别的旧行为
  engine.set_runner(@types.AgentId("a-1"), fn(_input) {
    Ok("STALE-RUNNER：旧执行体")
  })
  let _ = engine.execute(@engine.submit("/unload a-1"))
  let _ = engine.execute(@engine.submit("/register a-1 文档AgentA 写文档"))
  // 新接入的 a-1 应当是干净的：走虚拟执行，而不是继承上一个实例的行为
  let events = engine.execute(@engine.submit("写文档"))
  let text = texts_of(events)
  assert_false(text.contains("STALE-RUNNER"))
  assert_true(text.contains("已虚拟执行"))
}

///|
test "unloaded_agent_does_not_keep_skipping_heartbeat" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(@engine.submit("/register a-1 运维Agent 巡检"))
  engine.set_runner(@types.AgentId("a-1"), fn(_input) {
    Ok("人工注入行为")
  })
  let _ = engine.execute(@engine.submit("/unload a-1"))
  let _ = engine.execute(@engine.submit("/register a-1 运维Agent 巡检"))
  // 重新接入的条目没有执行体了：心跳超时照常判离线（US-2 AC2 对每个本地 Agent 一致）
  engine.set_clock(120_000L)
  let marked = engine.sweep_heartbeats()
  assert_eq(marked.length(), 1)
  let status = texts_of(engine.execute(@engine.submit("/status")))
  assert_true(status.contains("离线 1"))
}
