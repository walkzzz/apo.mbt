///|
// T072：`/status` 的三态口径 + 「吊销不等于掉线」的运行时事实。
//
// 白盒原因：需要造一个 `OnlineStatus::Revoked` 条目，而运行时造不出来——
// 吊销走的是「吊销凭证 + 把表项移出注册表」，注册表只产出 Online / Offline。
// 这条用例守的不是今天的行为，而是「Revoked 一旦可达，不能算进离线」这条判据。

///|
fn system_status_text(engine : Engine) -> String {
  let buf = StringBuilder()
  for event in engine.execute(submit("/status")) {
    if event is @types.EngineEvent::MessageShown(_, text) {
      buf.write_string(text)
    }
  }
  buf.to_string()
}

///|
fn engine_message_text(engine : Engine, command : String) -> String {
  let buf = StringBuilder()
  for event in engine.execute(submit(command)) {
    if event is @types.EngineEvent::MessageShown(_, text) {
      buf.write_string(text)
      buf.write_string("\n")
    }
  }
  buf.to_string()
}

///|
test "status_counts_revoked_separately_from_offline" {
  let engine = Engine::new(0L)
  let _ = engine.execute(submit("/register a-1 评审员A 评审方案"))
  let aid = @types.AgentId("a-1")
  let entry = engine.registry.find(aid) catch { _ => abort("应已注册") }
  // 直接把表项改成 Revoked：这是唯一能在运行时造出该状态的路径
  let revoked_summary : @types.AgentSummary = {
    ..entry.summary,
    online: @types.OnlineStatus::Revoked,
  }
  engine.registry.entries.set(aid.text(), { ..entry, summary: revoked_summary, })
  let text = system_status_text(engine)
  // 吊销单独成栏：不能被算进「离线」（离线是「可以接回来」，吊销是「不能再接」）
  assert_true(text.contains("在线 0"))
  assert_true(text.contains("离线 0"))
  assert_true(text.contains("吊销 1"))
}

///|
test "status_hides_revoked_column_when_zero" {
  let engine = Engine::new(0L)
  let _ = engine.execute(submit("/register a-1 评审员A 评审方案"))
  let text = system_status_text(engine)
  // 恒为 0 的一栏不出现：读数不为变长而变长
  assert_true(text.contains("在线 1｜离线 0，心跳阈值"))
  assert_false(text.contains("吊销"))
}

///|
test "revoke_removes_entry_so_status_never_reports_revoked" {
  let engine = Engine::new(0L)
  let _ = engine.execute(submit("/register a-1 评审员A 评审方案"))
  let aid = @types.AgentId("a-1")
  let entry = engine.registry.find(aid) catch { _ => abort("应已注册") }
  engine.lifecycle.revoke_and_sync(
    engine.registry,
    aid,
    entry.summary.credential_id,
    1_000L,
  )
  // 吊销 = 撤销接入：表项被移出，不是标记成某个状态
  assert_false(d1_has(engine.registry, aid))
  let text = system_status_text(engine)
  assert_true(text.contains("Agent 0 个"))
  assert_false(text.contains("吊销"))
  // 于是对组队来说它是「没有这个人」，而不是「这个人掉线了」
  let task = engine_message_text(engine, "评审方案")
  assert_true(task.contains("注册表为空"))
  assert_false(task.contains("a-1"))
  assert_false(task.contains("都不在线"))
}
