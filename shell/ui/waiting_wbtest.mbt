///|
// T063：进度只留最新一条。
//
// 为什么要有这条用例：进度每 15 秒一条，240 秒就是 16 条。如果照单全收，
// 消息流会被自己的进度刷满，把真正的编排消息挤出屏幕——那是用「看得见的等待」
// 换来「看不见的结果」，得不偿失。所以进度必须**替换**而不是**追加**。
//
// 同时它必须只换自己写的那一条：用户消息、编排消息一概不动。

///|
fn sys_line(text : String) -> UiLine {
  { role: @types.MsgRole::System, text, }
}

///|
test "replace_last_waiting：第一条进度是追加上去的" {
  let lines : Array[UiLine] = [sys_line("任务已提交")]
  let out = replace_last_waiting(
    lines, "仍在等 本地 Ollama：已等 15 秒",
  )
  assert_eq(out.length(), 2)
  assert_true(out[1].text.contains("已等 15 秒"))
}

///|
test "replace_last_waiting：第二条进度替换第一条，不新增" {
  let lines : Array[UiLine] = [
    sys_line("任务已提交"),
    sys_line(
      "仍在等 本地 Ollama：已等 15 秒（界面可用，可以继续操作）。",
    ),
  ]
  let out = replace_last_waiting(
    lines, "仍在等 本地 Ollama：已等 30 秒（界面可用，可以继续操作）。",
  )
  assert_eq(out.length(), 2)
  assert_true(out[1].text.contains("已等 30 秒"))
  // 15 秒那条必须消失，否则「现在等到哪了」就有两个答案。
  for line in out {
    assert_false(line.text.contains("已等 15 秒"))
  }
}

///|
test "replace_last_waiting：别人的消息一条不动" {
  let lines : Array[UiLine] = [
    { role: @types.MsgRole::Human, text: "撰写技术方案", },
    { role: @types.MsgRole::Orchestrator, text: "任务已受理：task-9", },
  ]
  let out = replace_last_waiting(
    lines, "仍在等 本地 Ollama：已等 15 秒",
  )
  // 前两条原样保留，进度追加在末尾。
  assert_eq(out.length(), 3)
  assert_eq(out[0].text, "撰写技术方案")
  assert_eq(out[1].text, "任务已受理：task-9")
}

///|
test "replace_last_waiting：只换「仍在等」那条，中间夹着别的消息也不越界" {
  let lines : Array[UiLine] = [
    sys_line(
      "仍在等 A：已等 15 秒（界面可用，可以继续操作）。",
    ),
    sys_line("任务已受理：task-9"),
  ]
  let out = replace_last_waiting(
    lines, "仍在等 A：已等 30 秒（界面可用，可以继续操作）。",
  )
  assert_eq(out.length(), 2)
  // 进度被换掉，但编排消息仍在原位、顺序不变。
  assert_true(out[0].text.contains("已等 30 秒"))
  assert_eq(out[1].text, "任务已受理：task-9")
}
