///|
// T038 异步预取的纯函数部分：请求成形与响应解码。
// 这两端必须与同步路径同源（都走 chat_body / extract_chat_content / decode_task_parse），
// 否则「异步预取」会变成一个行为不同的第二条解析路径。

///|
/// 本地解析请求：端点/模型/提示词/思考开关齐全，且请求体可当 JSON 解析。
test "ollama_parse_request_is_ready_and_carries_prompt" {
  let req = @llm.ollama_parse_request(
    "http://localhost:11434/v1/chat/completions",
    "qwen3:8b",
    "撰写季度技术方案",
    ["撰写技术方案"],
  )
  assert_true(req.is_ready())
  assert_true(req.headers_json.contains("Content-Type"))
  assert_true(req.body.contains("qwen3:8b"))
  assert_true(req.body.contains("撰写季度技术方案"))
  assert_true(req.body.contains("reasoning_effort"))
  assert_true(req.body.contains("撰写技术方案"))
}

///|
/// 端点为空 → 不可用（调用方据此跳过预取，直接同步/规则路径）。
test "chat_request_without_endpoint_is_not_ready" {
  let req = @llm.ollama_parse_request("", "qwen3:8b", "任务", [])
  assert_false(req.is_ready())
}

///|
/// 远程请求带 Bearer 鉴权头（与同步路径的 OpenAiAdapter 一致）。
test "openai_parse_request_carries_bearer" {
  let req = @llm.openai_parse_request(
    "https://api.example.com/v1/chat/completions",
    "sk-test",
    "gpt-4o-mini",
    "任务",
    [],
  )
  assert_true(req.headers_json.contains("Bearer sk-test"))
  assert_false(req.body.contains("reasoning_effort"))
}

///|
/// 响应体原文 → TaskParse：与同步路径同一套解码（choices[0].message.content 再解析）。
test "decode_parse_body_decodes_choices_content" {
  let content = "{\"description\":\"写季度报告\",\"hint\":\"sequential\",\"capabilities\":[\"撰写技术方案\"]}"
  let resp : @json.Json = @json.Json::object(
    Map([
      (
        "choices",
        @json.Json::array([
          @json.Json::object(
            Map([
              (
                "message",
                @json.Json::object(
                  Map([("content", @json.Json::string(content))]),
                ),
              ),
            ]),
          ),
        ]),
      ),
    ]),
  )
  match @llm.decode_parse_body(resp.stringify()) {
    Ok(parse) => {
      assert_eq(parse.description, "写季度报告")
      assert_eq(parse.capabilities.length(), 1)
      assert_eq(parse.capabilities[0], "撰写技术方案")
    }
    Err(_) => fail("应当解析成功")
  }
}

///|
/// 坏响应体 → BadResponse，不留半解析状态（异步路径同样要能降级）。
test "decode_parse_body_rejects_garbage" {
  match @llm.decode_parse_body("not-json") {
    Ok(_) => fail("非 JSON 响应体不该被接受")
    Err(_) => ()
  }
}
