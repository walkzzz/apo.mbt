///|
// T062：「慢」与「坏」必须是两句话。
// T065：口径变了——超时之后**不再**进同步通道，所以文案也说「按规则解析」，
// 而不是「改走同步通道继续等」。不变的是那两条不许：不说「降级」、不把人引去查 CORS。
//
// 这一组用例守的就是这件事：超时提示里不能出现「降级」这个判断，也不能把人引去查
// CORS/白名单——那些是 T060 那堵墙的排查方向。预取超时的真因只是模型没加载完。
// 文案一旦把两者混掉，用户就会拿着错误的指南去改环境变量，改完还是慢，
// 然后怀疑是产品坏了。

///|
test "llm_slow_notice：说「不是降级」，不说失败" {
  let text = llm_slow_notice(
    "http://localhost:11434/v1/chat/completions", "本地 Ollama（qwen3:8b）",
    "qwen3:8b", 30,
  )
  assert_true(text.contains("不是降级"))
  assert_false(text.contains("请求失败"))
  // 不能把人引去查 CORS / 白名单：那是「坏」的排查方向，这里的问题是「慢」。
  assert_false(text.contains("OLLAMA_ORIGINS"))
  assert_false(text.contains("Failed to fetch"))
}

///|
// T065：这条钉的是「别再承诺一次同步等待」。
// 承诺了却做不到（同步通道没有超时、界面会冻住）比不说更糟——用户会等，
// 而且会以为那三分钟的冻结是产品挂了。
test "llm_slow_notice：不再承诺「改走同步通道继续等」" {
  let text = llm_slow_notice(
    "http://localhost:11434/v1/chat/completions", "本地 Ollama（qwen3:8b）",
    "qwen3:8b", 240,
  )
  assert_true(text.contains("按规则解析"))
  assert_false(text.contains("改走同步通道"))
  // 必须说清「这一条按规则走」之后还能干什么，否则用户只能干等。
  assert_true(text.contains("再提交一次"))
}

///|
test "llm_slow_notice：给出可执行的下一步（换小模型 / 预热）" {
  let text = llm_slow_notice(
    "http://localhost:11434/v1/chat/completions", "本地 Ollama（qwen3:8b）",
    "qwen3:8b", 30,
  )
  // 预热命令要带**模型名**，不是带「本地 Ollama（qwen3:8b）」这串展示文案。
  assert_true(text.contains("ollama run qwen3:8b"))
  assert_true(text.contains("qwen3:0.6b"))
  // 等待秒数要如实写进去，否则「30 秒」只活在代码里。
  assert_true(text.contains("30 秒"))
}

///|
test "llm_downgrade_notice：真失败仍然指向白名单，且不复用「慢」的措辞" {
  let text = llm_downgrade_notice(
    "http://localhost:11434/v1/chat/completions", "本地 Ollama（qwen3:8b）",
    "HTTP 403 ",
  )
  assert_true(text.contains("按规则解析"))
  assert_true(text.contains("OLLAMA_ORIGINS"))
  assert_false(text.contains("不是降级"))
}

///|
// T063：等待要看得见。
//
// 240 秒的等待和「卡死」在用户眼里没有区别，而两者的处置完全相反——一个该等，
// 一个该去查。进度文案唯一的职责就是把这件区别说出来，所以它必须自己带上
// 「界面可用」这个事实，而不是只报一个数字。

///|
test "llm_waiting_notice：报秒数，并明说界面可用" {
  let text = llm_waiting_notice("本地 Ollama（qwen3:8b）", 15)
  assert_true(text.contains("已等 15 秒"))
  assert_true(text.contains("界面可用"))
  // 这不是错误，不能出现降级/失败的字眼，否则又变成「一句话盖两件事」。
  assert_false(text.contains("降级"))
  assert_false(text.contains("失败"))
}

///|
test "llm_waiting_notice：三档随等待时长变化，不会一直说同一句话" {
  let early = llm_waiting_notice("本地 Ollama（qwen3:8b）", 15)
  let mid = llm_waiting_notice("本地 Ollama（qwen3:8b）", 60)
  let late = llm_waiting_notice("本地 Ollama（qwen3:8b）", 150)
  // 15s 还在「加载到显存」的阶段。
  assert_true(early.contains("加载到显存"))
  // 60s 已经进入生成阶段，不该还停在「正在加载」。
  assert_false(mid.contains("加载到显存"))
  assert_true(mid.contains("生成"))
  // 150s 该指向真正的嫌疑：显存装不下、部分层跑 CPU——并给出怎么确认。
  assert_true(late.contains("PROCESSOR"))
  assert_true(late.contains("ollama ps"))
}

///|
test "llm_waiting_notice：慢提示与进度提示不会互相冒充" {
  let waiting = llm_waiting_notice("本地 Ollama（qwen3:8b）", 150)
  let slow = llm_slow_notice(
    "http://localhost:11434/v1/chat/completions", "本地 Ollama（qwen3:8b）",
    "qwen3:8b", 240,
  )
  // 「仍在等」是进度（还会继续），「没有在 N 秒内返回」是结论（已放弃预取）。
  assert_true(waiting.contains("仍在等"))
  assert_false(waiting.contains("没有在"))
  assert_true(slow.contains("没有在"))
  assert_false(slow.contains("仍在等"))
}
