///|
// L1 规范补测（FR-008 主从拓扑 / FR-011 失败上报 / SC-005）：
// 主从拓扑的失败语义此前只测了全成功路径——
// 部分从属失败应「记录告警 + 主控仲裁继续」，
// 全员失败应「不伪造结果 + 逐级上报到人工」。

///|
test "leader_slave_partial_failure_still_arbitrates" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 汇总员A 汇总数据"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 汇总员B 汇总数据"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-3 汇总员C 汇总数据"),
  )
  // 只让 a-2 失败（超时）
  engine.set_runner(@types.AgentId("a-2"), fn(_input) {
    Err(@types.CollabError::Timeout("从属执行超时"))
  })
  let events = engine.execute(@engine.submit("汇总数据"))
  // 失败从属上报告警
  let mut has_alarm = false
  let mut has_arbitration = false
  let mut has_done = false
  for e in events {
    match e {
      @types.EngineEvent::MessageShown(role, text) => {
        if role == @types.MsgRole::Alert && text.contains("a-2") {
          has_alarm = true
        }
        if text.contains("[仲裁]") {
          has_arbitration = true
        }
        if text.contains("任务完成") {
          has_done = true
        }
      }
      _ => ()
    }
  }
  assert_true(has_alarm)
  assert_true(has_arbitration)
  assert_true(has_done)
}

///|
test "leader_slave_all_failed_escalates_without_fake_result" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 汇总员A 汇总数据"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 汇总员B 汇总数据"),
  )
  // 两个从属全部失败
  engine.set_runner(@types.AgentId("a-2"), fn(_input) {
    Err(@types.CollabError::Deadlock("从属无法完成"))
  })
  let events = engine.execute(@engine.submit("汇总数据"))
  let mut has_escalation = false
  let mut awaiting = false
  let mut fake_done = false
  for e in events {
    match e {
      @types.EngineEvent::MessageShown(role, text) => {
        if role == @types.MsgRole::Alert && text.contains("全部从属") {
          has_escalation = true
        }
        if text.contains("任务完成") {
          fake_done = true
        }
      }
      @types.EngineEvent::AwaitHuman(_, _) => awaiting = true
      _ => ()
    }
  }
  assert_true(has_escalation)
  assert_true(awaiting)
  assert_false(fake_done)
}
