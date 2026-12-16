///|
// T062：「慢」与「坏」必须是两句话。
//
// 这一组用例守的就一件事：超时提示里不能出现「降级」这个判断，也不能把人引去查
// CORS/白名单——那些是 T060 那堵墙的排查方向。预取超时的真因只是模型没加载完，
// 引擎随后会用同步通道再试一次。文案一旦把两者混掉，用户就会拿着错误的指南去改
// 环境变量，改完还是慢，然后怀疑是产品坏了。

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
