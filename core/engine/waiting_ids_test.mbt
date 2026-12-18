///|
// T076：`waiting_human_ids` 是「有没有事在等人」的唯一真值出口。
//
// `/status` 的计数与界面红色横幅都从它派生。这里钉三件事：
// 没有等待时是空、失败上报后能报出任务号、批准复执后自己变空。
// 另外钉一条「报全部」——只报第一件会让「还有两件在等」看不见。

///|
test "waiting_human_ids_is_empty_when_nothing_waits" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 文档AgentB 写技术文档"),
  )
  let _ = engine.execute(@engine.submit("写技术文档"))
  assert_eq(engine.waiting_human_ids().length(), 0)
}

///|
test "waiting_human_ids_names_the_failed_task_and_clears_after_approve" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 文档AgentB 写技术文档"),
  )
  engine.set_runner(@types.AgentId("a-1"), failing_runner("30s"))
  let _ = engine.execute(@engine.submit("写技术文档"))
  let ids = engine.waiting_human_ids()
  assert_eq(ids.length(), 1)
  assert_eq(ids[0], "task-1")
  // 批准复执后任务跑完：这条事实自己消失，不需要谁来顺手清一次
  engine.set_runner(@types.AgentId("a-1"), fixed_runner("初稿完成"))
  let _ = engine.execute(@engine.submit("/approve task-1"))
  assert_eq(engine.waiting_human_ids().length(), 0)
}

///|
test "waiting_human_ids_lists_every_task_not_just_the_first" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 文档AgentB 写技术文档"),
  )
  engine.set_runner(@types.AgentId("a-1"), failing_runner("30s"))
  let _ = engine.execute(@engine.submit("写技术文档"))
  let _ = engine.execute(@engine.submit("写技术文档"))
  let ids = engine.waiting_human_ids()
  assert_eq(ids.length(), 2)
  assert_eq(ids[0], "task-1")
  // 第二次提交的父任务号是 task-3：第一次那条任务自己还占着 task-2（父 + 子都进任务表，
  // 号是同一个序列发下去的）。这条断言读出来的，不是推出来的。
  assert_eq(ids[1], "task-3")
}
