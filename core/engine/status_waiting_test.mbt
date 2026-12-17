///|
// T075：`/status` 要报「有没有事在等人」。
//
// 「等待人工」是唯一一种「不看不知道、看了必须动手」的任务状态：
// 不处理，任务就一直停在原地；而 `/status` 此前只报任务总数，
// 运维得逐条 `/task` 才知道有没有事等着他。与上一轮的「吊销」栏同一条原则：
// 只在 >0 时出现——恒为 0 的一栏只让读数变长，不变准。

///|
fn status_lines(events : Array[@types.EngineEvent]) -> String {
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
test "status_has_no_waiting_column_when_nothing_waits" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 文档AgentB 写技术文档"),
  )
  let _ = engine.execute(@engine.submit("写技术文档"))
  let text = status_lines(engine.execute(@engine.submit("/status")))
  // 跑完的任务不是「在等人」：不出现这一栏
  assert_true(text.contains("｜任务 "))
  assert_false(text.contains("待人工"))
}

///|
test "status_reports_waiting_human_and_clears_after_approve" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 文档AgentB 写技术文档"),
  )
  // a-1 故障 → 流水线失败上报 → WAIT_HUMAN
  engine.set_runner(@types.AgentId("a-1"), failing_runner("30s"))
  let _ = engine.execute(@engine.submit("写技术文档"))
  let waiting = status_lines(engine.execute(@engine.submit("/status")))
  assert_true(waiting.contains("待人工 1"))
  // 批准复执后任务跑完：这一栏消失
  engine.set_runner(@types.AgentId("a-1"), fixed_runner("初稿完成"))
  let approved = engine.execute(@engine.submit("/approve task-1"))
  assert_true(has_role(approved, @types.MsgRole::Orchestrator))
  let after = status_lines(engine.execute(@engine.submit("/status")))
  assert_false(after.contains("待人工"))
}
