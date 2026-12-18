///|
// T076：待人工横幅的文案由引擎事实派生（T076）。
//
// 横幅此前是「事件记忆」：刷新页面后事件流里没有 WAIT_HUMAN，红条凭空消失，
// 而任务还在等；`/approve` 推进完之后事件流里也没有「解除」，红条又赖着不走。
// 现在文案在装配层按 `engine.waiting_human_ids()` 现算，这里钉它的三句话。

///|
test "awaiting_note_is_none_when_nothing_waits" {
  let empty : Array[String] = []
  assert_eq(awaiting_note(empty), None)
}

///|
test "awaiting_note_names_the_single_waiting_task" {
  assert_eq(awaiting_note(["task-1"]), Some("任务 task-1 等待人工裁决"))
}

///|
test "awaiting_note_says_how_many_more_are_waiting" {
  // 只报第一件、不提「还有几件」，会让人以为批准这一件就收工了。
  assert_eq(
    awaiting_note(["task-1", "task-3"]),
    Some("任务 task-1 等待人工裁决（另有 1 件在等）"),
  )
}
