///|
// T023 白盒测试：remote 解码器的结构化输出格式诊断（FR-026）。
// 直接构造 JSON 验证 BadResponse 文案，不依赖传输层 mock。
// 黑盒适配器行为见 llm_test.mbt。

///|
fn wb_obj(fields : Map[String, @json.Json]) -> @json.Json {
  @json.Json::object(fields)
}

///|
fn[T] wb_expect_bad(r : Result[T, LlmError], keyword : String) -> Unit raise {
  match r {
    Err(LlmError::BadResponse(msg)) => assert_true(msg.contains(keyword))
    _ => fail("expected BadResponse containing " + keyword)
  }
}

///|
/// chat 响应格式错误：每处缺失/类型错误都给出可诊断文案（降级链据此判定）。
test "wb_extract_chat_content_diagnoses_malformed" {
  wb_expect_bad(extract_chat_content(wb_obj(Map([]))), "choices")
  wb_expect_bad(
    extract_chat_content(wb_obj(Map([("choices", @json.Json::string("x"))]))),
    "非数组",
  )
  wb_expect_bad(
    extract_chat_content(wb_obj(Map([("choices", @json.Json::array([]))]))),
    "为空",
  )
  let no_message = wb_obj(
    Map([("choices", @json.Json::array([wb_obj(Map([]))]))]),
  )
  wb_expect_bad(extract_chat_content(no_message), "缺少 message")
  let no_content = wb_obj(
    Map([
      (
        "choices",
        @json.Json::array([wb_obj(Map([("message", wb_obj(Map([])))]))]),
      ),
    ]),
  )
  wb_expect_bad(extract_chat_content(no_content), "缺少 content")
  let bad_content = wb_obj(
    Map([
      (
        "choices",
        @json.Json::array([
          wb_obj(
            Map([
              ("message", wb_obj(Map([("content", @json.Json::number(1.0))]))),
            ]),
          ),
        ]),
      ),
    ]),
  )
  wb_expect_bad(extract_chat_content(bad_content), "content 非字符串")
  // 正常响应：逐层齐备时返回 content 原文（防止只测坏路径漏掉成功路径）
  let good = wb_obj(
    Map([
      (
        "choices",
        @json.Json::array([
          wb_obj(
            Map([
              ("message", wb_obj(Map([("content", @json.Json::string("ok"))]))),
            ]),
          ),
        ]),
      ),
    ]),
  )
  match extract_chat_content(good) {
    Ok(text) => assert_eq(text, "ok")
    Err(_) => fail("逐层齐备的正常响应应返回 content 原文")
  }
}

///|
/// 任务解析 hint 错误：未知枚举/类型错误/字段缺失均可定位。
test "wb_decode_task_parse_diagnoses_hint" {
  let desc = ("description", @json.Json::string("任务"))
  wb_expect_bad(decode_task_parse(wb_obj(Map([desc]))), "缺少字段 hint")
  wb_expect_bad(
    decode_task_parse(wb_obj(Map([desc, ("hint", @json.Json::number(1.0))]))),
    "hint 非字符串",
  )
  wb_expect_bad(
    decode_task_parse(
      wb_obj(Map([desc, ("hint", @json.Json::string("unknown"))])),
    ),
    "未知拓扑提示",
  )
}

///|
/// capabilities 可选字段：非数组按未提取处理；数组内非字符串元素被忽略。
test "wb_decode_task_parse_filters_capabilities" {
  let parsed = decode_task_parse(
    wb_obj(
      Map([
        ("hint", @json.Json::string("crosscheck")),
        ("description", @json.Json::string("交叉校验")),
        (
          "capabilities",
          @json.Json::array([
            @json.Json::string("写作"),
            @json.Json::number(1.0),
            @json.Json::string("检索"),
          ]),
        ),
      ]),
    ),
  )
  match parsed {
    Ok(p) => {
      assert_true(p.hint is TopologyHint::CrossCheck)
      assert_eq(p.capabilities.length(), 2)
      assert_eq(p.capabilities[0], "写作")
      assert_eq(p.capabilities[1], "检索")
    }
    Err(_) => fail("expected valid task parse")
  }
  let not_array = decode_task_parse(
    wb_obj(
      Map([
        ("hint", @json.Json::string("mixed")),
        ("description", @json.Json::string("任务")),
        ("capabilities", @json.Json::string("x")),
      ]),
    ),
  )
  assert_true(not_array is Ok(_))
}

///|
/// 收敛判定格式错误：converged 非布尔/字段缺失均须返回 BadResponse。
test "wb_decode_converged_diagnoses_fields" {
  wb_expect_bad(decode_converged(wb_obj(Map([]))), "缺少字段 converged")
  wb_expect_bad(
    decode_converged(wb_obj(Map([("converged", @json.Json::string("yes"))]))),
    "converged 非布尔",
  )
  assert_true(
    decode_converged(wb_obj(Map([("converged", @json.Json::boolean(true))])))
    is Ok(true),
  )
  assert_true(
    decode_converged(wb_obj(Map([("converged", @json.Json::boolean(false))])))
    is Ok(false),
  )
}

///|
/// 四种拓扑 hint 全覆盖：确保解码器与 CollabType 枚举映射不漂移。
test "wb_decode_task_parse_accepts_all_hints" {
  let cases = ["sequential", "parallel", "crosscheck", "mixed"]
  for hint_text in cases {
    let parsed = decode_task_parse(
      wb_obj(
        Map([
          ("description", @json.Json::string("任务")),
          ("hint", @json.Json::string(hint_text)),
        ]),
      ),
    )
    match parsed {
      // TopologyHint 未实现 Eq，用 pattern match 锁定四种映射不漂移。
      Ok(p) =>
        match hint_text {
          "sequential" => assert_true(p.hint is TopologyHint::Sequential)
          "parallel" => assert_true(p.hint is TopologyHint::ParallelAggregate)
          "crosscheck" => assert_true(p.hint is TopologyHint::CrossCheck)
          "mixed" => assert_true(p.hint is TopologyHint::Mixed)
          _ => fail("用例 hint_text 未在预期集合内")
        }
      Err(_) => fail("hint " + hint_text + " 应解析成功")
    }
  }
}

///|
/// 端到端信任边界：content 非 JSON 必须返回 BadResponse 进入降级链，
/// 不能留下半解析态（spec Edge / FR-026）。
struct RawTransport {
  raw : String
}

///|
fn RawTransport::new(raw : String) -> RawTransport {
  { raw, }
}

///|
impl HttpTransport for RawTransport with fn post_json(
  self,
  _url,
  _headers,
  _body,
) {
  let parsed : Result[@json.Json, Error] = Ok(@json.parse(self.raw)) catch {
    e => Err(e)
  }
  match parsed {
    Ok(v) => Ok(v)
    Err(_) =>
      Err(LlmError::BadResponse("测试传输桩的夹具不是合法 JSON"))
  }
}

///|
test "wb_adapter_rejects_non_json_content_end_to_end" {
  let transport = RawTransport::new(
    "{\"choices\":[{\"message\":{\"content\":\"not json\"}}]}",
  )
  let adapter : &LlmAdapter = OpenAiAdapter::new(
    transport, "https://example.invalid/v1/chat/completions", "k", "m",
  )
  match adapter.parse_task("写一份技术文档") {
    Err(LlmError::BadResponse(_)) => ()
    _ => fail("content 非 JSON 应返回 BadResponse 进入降级链")
  }
}

///|
/// 抓包传输桩：记录每次请求体，供「词表是否真的进了提示词」取证。
struct CaptureTransport {
  bodies : Array[String]
}

///|
fn CaptureTransport::new() -> CaptureTransport {
  { bodies: [], }
}

///|
impl HttpTransport for CaptureTransport with fn post_json(
  self,
  _url,
  _headers,
  body,
) {
  self.bodies.push(body.stringify())
  let content = "{\"description\":\"撰写技术方案\",\"hint\":\"sequential\",\"capabilities\":[\"撰写技术方案\"]}"
  Ok(
    wb_obj(
      Map([
        (
          "choices",
          @json.Json::array([
            wb_obj(
              Map([
                (
                  "message",
                  wb_obj(Map([("content", @json.Json::string(content))])),
                ),
              ]),
            ),
          ]),
        ),
      ]),
    ),
  )
}

///|
/// D10：带词表解析必须把已注册能力写进提示词，并要求模型只在词表内挑选。
test "wb_parse_task_with_vocab_injects_registry_vocabulary" {
  let transport = CaptureTransport::new()
  let adapter : &LlmAdapter = OllamaAdapter::new(transport, model="m")
  let parsed = adapter.parse_task_with_vocab("撰写技术方案", [
    "撰写技术方案", "撰写评审文档",
  ])
  assert_true(parsed is Ok(_))
  assert_eq(transport.bodies.length(), 1)
  let prompt = transport.bodies[0]
  assert_true(prompt.contains("已注册 Agent 的能力标签"))
  assert_true(prompt.contains("撰写评审文档"))
  assert_true(prompt.contains("不得新造"))
}

///|
/// D10：词表为空时提示词退回原样（不多塞一段空词表指令）。
test "wb_parse_task_with_vocab_empty_vocabulary_keeps_plain_prompt" {
  let transport = CaptureTransport::new()
  let adapter : &LlmAdapter = OllamaAdapter::new(transport, model="m")
  ignore(adapter.parse_task_with_vocab("撰写技术方案", []))
  assert_true(!transport.bodies[0].contains("已注册 Agent 的能力标签"))
}
