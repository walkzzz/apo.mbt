///|
// L1 规范补测（spec.md Edge「LLM 返回非法结构化输出 → 解析失败进入规则降级，
// 不留半解析状态」/ FR-026）：
// 远程适配器的解码层是「外部输入的信任边界」，每条畸形分支都要有断言，
// 否则模型返回半截 JSON 时可能出现静默错解。原测试只覆盖正常响应与
// content 非 JSON，本测试补齐 choices/message/content 逐层缺失与非类型分支。

///|
/// JSON 夹具解析（非法夹具直接 abort，避免静默通过）。
fn fixture(s : String) -> @json.Json {
  @json.parse(s) catch {
    _ => abort("测试夹具不是合法 JSON：" + s)
  }
}

///|
test "extract_chat_content_defensive_branches" {
  // 缺 choices
  match extract_chat_content(fixture("{}")) {
    Err(LlmError::BadResponse(msg)) => assert_true(msg.contains("choices"))
    _ => abort("缺 choices 应返回 BadResponse")
  }
  // choices 非数组
  match extract_chat_content(fixture("{\"choices\":{}}")) {
    Err(LlmError::BadResponse(msg)) => assert_true(msg.contains("非数组"))
    _ => abort("choices 非数组应返回 BadResponse")
  }
  // choices 空数组
  match extract_chat_content(fixture("{\"choices\":[]}")) {
    Err(LlmError::BadResponse(msg)) => assert_true(msg.contains("为空"))
    _ => abort("choices 为空应返回 BadResponse")
  }
  // choices[0] 缺 message
  match extract_chat_content(fixture("{\"choices\":[{}]}")) {
    Err(LlmError::BadResponse(msg)) => assert_true(msg.contains("message"))
    _ => abort("缺 message 应返回 BadResponse")
  }
  // message 缺 content
  match extract_chat_content(fixture("{\"choices\":[{\"message\":{}}]}")) {
    Err(LlmError::BadResponse(msg)) => assert_true(msg.contains("content"))
    _ => abort("缺 content 应返回 BadResponse")
  }
  // content 非字符串
  match
    extract_chat_content(fixture("{\"choices\":[{\"message\":{\"content\":123}}]}")) {
    Err(LlmError::BadResponse(msg)) => assert_true(msg.contains("非字符串"))
    _ => abort("content 非字符串应返回 BadResponse")
  }
  // 正常
  match
    extract_chat_content(fixture("{\"choices\":[{\"message\":{\"content\":\"ok\"}}]}")) {
    Ok(text) => assert_eq(text, "ok")
    Err(_) => abort("正常响应不应失败")
  }
}

///|
test "decode_task_parse_rejects_half_parsed_payloads" {
  // 缺 description
  assert_true(decode_task_parse(fixture("{\"hint\":\"sequential\"}")) is Err(_))
  // 缺 hint
  assert_true(
    decode_task_parse(fixture("{\"description\":\"d\"}")) is Err(_),
  )
  // hint 非字符串
  assert_true(
    decode_task_parse(fixture("{\"description\":\"d\",\"hint\":1}")) is Err(_),
  )
  // 未知拓扑枚举
  assert_true(
    decode_task_parse(fixture("{\"description\":\"d\",\"hint\":\"bogus\"}")) is Err(
      _,
    ),
  )
  // description 非字符串
  assert_true(
    decode_task_parse(fixture("{\"description\":5,\"hint\":\"sequential\"}")) is Err(
      _,
    ),
  )
}

///|
test "decode_task_parse_accepts_all_hints_and_tolerates_optional_caps" {
  match
    decode_task_parse(
      fixture("{\"description\":\"d\",\"hint\":\"sequential\",\"capabilities\":[]}"),
    ) {
    Ok(parsed) => assert_true(parsed.hint is TopologyHint::Sequential)
    Err(_) => abort("sequential 应解析成功")
  }
  match
    decode_task_parse(
      fixture("{\"description\":\"d\",\"hint\":\"parallel\",\"capabilities\":[]}"),
    ) {
    Ok(parsed) => assert_true(parsed.hint is TopologyHint::ParallelAggregate)
    Err(_) => abort("parallel 应解析成功")
  }
  match
    decode_task_parse(
      fixture("{\"description\":\"d\",\"hint\":\"crosscheck\",\"capabilities\":[]}"),
    ) {
    Ok(parsed) => assert_true(parsed.hint is TopologyHint::CrossCheck)
    Err(_) => abort("crosscheck 应解析成功")
  }
  match
    decode_task_parse(
      fixture("{\"description\":\"d\",\"hint\":\"mixed\",\"capabilities\":[]}"),
    ) {
    Ok(parsed) => assert_true(parsed.hint is TopologyHint::Mixed)
    Err(_) => abort("mixed 应解析成功")
  }
  // capabilities 缺失 → 空数组
  match
    decode_task_parse(fixture("{\"description\":\"d\",\"hint\":\"sequential\"}")) {
    Ok(parsed) => assert_eq(parsed.capabilities.length(), 0)
    Err(_) => abort("capabilities 缺失应容忍")
  }
  // capabilities 非数组 → 空数组
  match
    decode_task_parse(
      fixture("{\"description\":\"d\",\"hint\":\"sequential\",\"capabilities\":\"x\"}"),
    ) {
    Ok(parsed) => assert_eq(parsed.capabilities.length(), 0)
    Err(_) => abort("capabilities 非数组应容忍")
  }
  // capabilities 含非字符串项 → 跳过该项，保留字符串项
  match
    decode_task_parse(
      fixture(
        "{\"description\":\"d\",\"hint\":\"parallel\",\"capabilities\":[\"a\",1,\"b\"]}",
      ),
    ) {
    Ok(parsed) => {
      assert_eq(parsed.capabilities.length(), 2)
      assert_eq(parsed.capabilities[0], "a")
      assert_eq(parsed.capabilities[1], "b")
    }
    Err(_) => abort("混合类型 capabilities 应部分保留")
  }
}

///|
test "decode_converged_branches" {
  match decode_converged(fixture("{\"converged\":true}")) {
    Ok(v) => assert_true(v)
    Err(_) => abort("true 应解析成功")
  }
  match decode_converged(fixture("{\"converged\":false}")) {
    Ok(v) => assert_false(v)
    Err(_) => abort("false 应解析成功")
  }
  assert_true(decode_converged(fixture("{\"converged\":\"yes\"}")) is Err(_))
  assert_true(decode_converged(fixture("{}")) is Err(_))
}

///|
test "adapter_rejects_non_json_content_end_to_end" {
  // content 不是合法 JSON：必须 BadResponse（进入降级链），不能半解析
  let transport : RawTransport = { raw: "{\"choices\":[{\"message\":{\"content\":\"not json\"}}]}" }
  let adapter : &LlmAdapter = OpenAiAdapter::new(
    transport, "https://example.invalid/v1/chat/completions", "k", "m",
  )
  match adapter.parse_task("写一份技术文档") {
    Err(LlmError::BadResponse(_)) => ()
    _ => abort("content 非 JSON 应返回 BadResponse")
  }
}

///|
/// 原样返回预设响应文本的传输桩（用于驱动真实解码路径）。
struct RawTransport {
  raw : String
}

///|
impl HttpTransport for RawTransport with fn post_json(
  self,
  _url,
  _headers,
  _body,
) {
  Ok(fixture(self.raw))
}