///|
// T071 重复注册的文案（D19 裁决的产品化）：
// 「重注册 ≠ 心跳」是第十八轮 D19 的裁决——复活入口在 registry 层，引擎层没有也不该有。
// 该裁决此前只活在一个用例的名字里，用户照上一轮文案操作时漏了 /unload，
// 撞上的是一句与状态无关的裸输出「注册失败：a-1——重复注册」。
// 本轮只补文案，不动语义：仍然拒绝、仍然不复活；但同时告诉用户
// 「你现在是重复」以及「重新接入要走哪条路」。

///|
fn dup_texts(events : Array[@types.EngineEvent]) -> String {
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
test "duplicate_register_hint_names_the_way_back" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(@engine.submit("/register a-1 运维Agent 巡检"))
  let dup = dup_texts(
    engine.execute(@engine.submit("/register a-1 运维Agent 巡检")),
  )
  // 仍按重复注册拒绝（语义未变）
  assert_true(dup.contains("注册失败：a-1"))
  assert_true(dup.contains("重复注册"))
  // 补上的两句：状态不会被这次注册改变 + 重新接入该走哪条路
  assert_true(dup.contains("不会刷新状态"))
  assert_true(dup.contains("先 /unload 再 /register"))
  // 在线状态确实没被这次注册碰过
  let status = dup_texts(engine.execute(@engine.submit("/status")))
  assert_true(status.contains("Agent 1 个"))
}

///|
// 注：「只有重复注册才挂这句话」由白盒用例 `dup_register_wbtest.mbt` 直接验
// ——黑盒拿不到一个「非重复」的 RegistryError（`/register` 少参数走的是用法告警，
// 根本不进 cmd_register 的 Err 分支）。
