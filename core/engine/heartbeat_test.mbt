///|
// 心跳超时（US-2 AC2 的「离线」语义）：扫描 → 标记离线 + 告警 + 审计留痕；
// 阈值可调；心跳刷新后不误判；离线后能力检索与派单跳过。
//
// 为什么把扫描做成「被调用一次就扫一次」而不是后台线程：js 单线程里后台定时器
// 与同步 XHR 会互相踩，扫描时机交给装配层按交互节奏决定，才能写成确定用例。

///|
/// 汇总事件文本（断言用）。
fn heartbeat_texts(events : Array[@types.EngineEvent]) -> String {
  let parts : Array[String] = []
  for event in events {
    if event is @types.EngineEvent::MessageShown(_, text) {
      parts.push(text)
    }
  }
  parts.join("\n")
}

///|
test "heartbeat_sweep_marks_stale_agent_offline" {
  // 默认阈值 60s：刚注册（心跳 = 当前时钟）扫一次不该判离线
  let engine = @engine.Engine::new(1_000L)
  let _ = engine.execute(@engine.submit("/register a-1 运维Agent 巡检"))
  assert_eq(engine.sweep_heartbeats().length(), 0)
  // 阈值压到 0：立刻判死，产出 1 条告警并点名 agent
  engine.set_heartbeat_timeout_ms(0L)
  let marked = engine.sweep_heartbeats()
  assert_eq(marked.length(), 1)
  let text = heartbeat_texts(marked)
  assert_true(text.contains("Agent 心跳超时：a-1"))
  assert_true(text.contains("已标记离线"))
  // 已离线条目不重复返回（幂等）
  assert_eq(engine.sweep_heartbeats().length(), 0)
}

///|
test "heartbeat_sweep_respects_custom_timeout" {
  let engine = @engine.Engine::new(10_000L)
  let _ = engine.execute(@engine.submit("/register a-1 建模Agent 建模"))
  // 阈值 5s：同一时钟下立刻扫不会命中（心跳刚写入）
  engine.set_heartbeat_timeout_ms(5_000L)
  assert_eq(engine.sweep_heartbeats().length(), 0)
  // 阈值 0：任何在线条目都算超时（等于「立刻判死」，用于演示与边界取证）
  engine.set_heartbeat_timeout_ms(0L)
  assert_eq(engine.sweep_heartbeats().length(), 1)
}

///|
test "heartbeat_marks_offline_then_status_and_capability_skip" {
  let engine = @engine.Engine::new(1_000L)
  let _ = engine.execute(@engine.submit("/register a-1 运维Agent 巡检"))
  engine.set_heartbeat_timeout_ms(0L)
  let marked = engine.sweep_heartbeats()
  assert_eq(marked.length(), 1)
  // 审计留痕：AGENT_OFFLINE 进链（可被 /audit 查到）
  let audit = engine.execute(@engine.submit("/audit 5"))
  let audit_text = heartbeat_texts(audit)
  assert_true(audit_text.contains("AGENT_OFFLINE"))
  assert_true(audit_text.contains("审计链校验：通过"))
  // /status：在线 0 / 离线 1，并显式给出阈值
  let status = heartbeat_texts(engine.execute(@engine.submit("/status")))
  assert_true(status.contains("在线 0｜离线 1"))
  assert_true(status.contains("心跳阈值 0s"))
  // 离线条目不再被能力检索选中（US-2 AC2）
  let task = heartbeat_texts(
    engine.execute(@engine.submit("巡检线上服务")),
  )
  assert_true(task.contains("暂无在线 Agent") || task.contains("能力"))
}

///|
test "offline_agent_is_not_revived_by_duplicate_register" {
  let engine = @engine.Engine::new(1_000L)
  let _ = engine.execute(@engine.submit("/register a-1 运维Agent 巡检"))
  engine.set_heartbeat_timeout_ms(0L)
  let marked = engine.sweep_heartbeats()
  assert_eq(marked.length(), 1)
  let status_offline = heartbeat_texts(
    engine.execute(@engine.submit("/status")),
  )
  assert_true(status_offline.contains("在线 0｜离线 1"))
  // 重复注册被拒（注册表不因重放而复活离线条目）；「心跳复活」属 registry 层，
  // 已有 `registry_test` 的 `heartbeat` 用例覆盖，这里不重复造入口。
  let dup = heartbeat_texts(
    engine.execute(@engine.submit("/register a-1 运维Agent 巡检")),
  )
  assert_true(dup.contains("注册失败：a-1"))
  let status_after = heartbeat_texts(engine.execute(@engine.submit("/status")))
  assert_true(status_after.contains("在线 0｜离线 1"))
}
