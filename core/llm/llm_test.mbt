///|
// T022 黑盒测试（US-7/FR-026）：四适配器 + 自动降级链。
// 远程/本地适配器经 FakeTransport（本测试包内实现 @llm.HttpTransport）
// 验证请求构造、协议解析与非法输出降级；降级路径经 Mock + 规则适配器验证。

///|
/// 伪 HTTP 传输：捕获请求（URL/请求头/请求体），返回预设响应或 Unreachable。
struct FakeTransport {
  mut captured_url : String
  mut captured_headers : Array[(String, String)]
  mut captured_body : @json.Json
  response : @json.Json // 预设响应
  offline : Bool // true → 模拟端点断开
}

///|
fn FakeTransport::new(
  response : @json.Json,
  offline~ : Bool = false,
) -> FakeTransport {
  {
    captured_url: "",
    captured_headers: [],
    captured_body: @json.Json::null(),
    response,
    offline,
  }
}

///|
impl @llm.HttpTransport for FakeTransport with fn post_json(
  self,
  url,
  headers,
  body,
) {
  self.captured_url = url
  self.captured_headers = headers.copy()
  self.captured_body = body
  if self.offline {
    return Err(@llm.LlmError::Unreachable("连接被拒绝：" + url))
  }
  Ok(self.response)
}

///|
/// 构造 chat/completions 响应：content 为最终模型文本。
fn chat_response(content : String) -> @json.Json {
  @json.Json::object(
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
}

///|
/// 请求体顶层字符串字段（不存在则 abort——仅测试断言用）。
fn body_string(body : @json.Json, key : String) -> String {
  match body {
    @json.Json::Object(fields) =>
      match fields.get(key) {
        Some(@json.Json::String(s)) => s
        _ => abort("请求体缺少字符串字段：" + key)
      }
    _ => abort("请求体非对象")
  }
}

///|
/// 请求体是否存在数组字段 key。
fn body_has_array(body : @json.Json, key : String) -> Bool {
  if body is @json.Json::Object(fields) {
    fields.get(key) is Some(@json.Json::Array(_))
  } else {
    false
  }
}

///|
/// 请求体是否存在字符串字段 key。
fn body_has_string(body : @json.Json, key : String) -> Bool {
  if body is @json.Json::Object(fields) {
    fields.get(key) is Some(@json.Json::String(_))
  } else {
    false
  }
}

///|
/// 请求体嵌套字符串字段：body[outer][inner]（不存在则 abort）。
fn body_nested_string(
  body : @json.Json,
  outer : String,
  inner : String,
) -> String {
  if body is @json.Json::Object(fields) {
    match fields.get(outer) {
      Some(@json.Json::Object(inner_fields)) =>
        match inner_fields.get(inner) {
          Some(@json.Json::String(s)) => s
          _ => abort("内层字段缺失：" + inner)
        }
      _ => abort("外层字段缺失：" + outer)
    }
  } else {
    abort("请求体非对象")
  }
}

///|
test "mock_adapter_returns_preset_and_counts_calls" {
  let mock = @llm.MockAdapter::new(
    "Mock-A",
    Ok(
      @llm.TaskParse::make("写文档任务", @llm.TopologyHint::Sequential, [
        "文档",
      ]),
    ),
    Ok(true),
  )
  let adapter : &@llm.LlmAdapter = mock
  assert_eq(adapter.name(), "Mock-A")
  assert_eq(mock.parse_calls(), 0)
  let parsed = adapter.parse_task("写技术文档")
  assert_true(parsed is Ok(_))
  let p = parsed.unwrap()
  assert_eq(p.description, "写文档任务")
  assert_true(p.hint is @llm.TopologyHint::Sequential)
  assert_eq(p.capabilities, ["文档"])
  assert_eq(mock.parse_calls(), 1)
  assert_true(adapter.judge_convergence(["第一轮", "第二轮"]).unwrap())
  assert_eq(mock.convergence_calls(), 1)
}

///|
test "rule_adapter_keyword_fallback_parse" {
  let rule : &@llm.LlmAdapter = @llm.RuleAdapter::new()
  assert_eq(rule.name(), "规则降级适配器")
  // 研讨/评审/校验 → 交叉校验
  assert_true(
    rule.parse_task("对报告做交叉校验").unwrap().hint
    is @llm.TopologyHint::CrossCheck,
  )
  assert_true(
    rule.parse_task("文档评审").unwrap().hint
    is @llm.TopologyHint::CrossCheck,
  )
  // 并行/汇总/各自 → 并行汇总
  assert_true(
    rule.parse_task("并行汇总各模块报告").unwrap().hint
    is @llm.TopologyHint::ParallelAggregate,
  )
  // 混合/复杂 → 混合
  assert_true(
    rule.parse_task("复杂混合任务").unwrap().hint
    is @llm.TopologyHint::Mixed,
  )
  // 其余 → 强顺序（默认）
  let p = rule.parse_task("写技术文档").unwrap()
  assert_true(p.hint is @llm.TopologyHint::Sequential)
  // 规则解析不提取能力标签
  assert_true(p.capabilities.is_empty())
  assert_eq(p.description, "写技术文档")
}

///|
test "rule_adapter_convergence_heuristic" {
  let rule : &@llm.LlmAdapter = @llm.RuleAdapter::new()
  // 少于两轮 → 不收敛
  assert_false(rule.judge_convergence(["只有一轮"]).unwrap())
  // 两轮以上且末轮无反对关键词 → 收敛
  assert_true(rule.judge_convergence(["我认为可以", "同意"]).unwrap())
  // 末轮有反对关键词 → 不收敛
  assert_false(
    rule.judge_convergence(["我认为可以", "有异议"]).unwrap(),
  )
  assert_false(
    rule.judge_convergence(["我认为可以", "反对这个方案"]).unwrap(),
  )
}

///|
test "chain_stops_at_first_success" {
  let first = @llm.MockAdapter::new(
    "首级",
    Ok(@llm.TaskParse::make("首级解析", @llm.TopologyHint::CrossCheck, [])),
    Ok(true),
  )
  let second = @llm.MockAdapter::new(
    "次级",
    Ok(@llm.TaskParse::make("次级解析", @llm.TopologyHint::Mixed, [])),
    Ok(false),
  )
  let f : &@llm.LlmAdapter = first
  let s : &@llm.LlmAdapter = second
  let chain = @llm.LlmChain::new([f, s])
  let adapter : &@llm.LlmAdapter = chain
  assert_eq(chain.len(), 2)
  let parsed = adapter.parse_task("任意任务").unwrap()
  assert_eq(parsed.description, "首级解析")
  // 首级成功 → 次级未被调用
  assert_eq(second.parse_calls(), 0)
  assert_eq(chain.last_source(), "首级")
  assert_false(chain.is_degraded())
}

///|
test "chain_degrades_on_unreachable" {
  let remote = @llm.MockAdapter::new(
    "远程",
    Err(@llm.LlmError::Unreachable("连接被拒绝")),
    Err(@llm.LlmError::Unreachable("连接被拒绝")),
  )
  let local_adapter = @llm.MockAdapter::new(
    "本地",
    Ok(
      @llm.TaskParse::make(
        "本地解析",
        @llm.TopologyHint::ParallelAggregate,
        [],
      ),
    ),
    Ok(true),
  )
  let r : &@llm.LlmAdapter = remote
  let l : &@llm.LlmAdapter = local_adapter
  let chain = @llm.LlmChain::new([r, l])
  let adapter : &@llm.LlmAdapter = chain
  let parsed = adapter.parse_task("模糊任务")
  assert_true(parsed is Ok(_))
  assert_eq(parsed.unwrap().description, "本地解析")
  // 两级都被尝试过
  assert_eq(remote.parse_calls(), 1)
  assert_eq(local_adapter.parse_calls(), 1)
  assert_eq(chain.last_source(), "本地")
  assert_true(chain.is_degraded())
  // 收敛判断同样降级
  assert_true(adapter.judge_convergence(["a", "b"]).unwrap())
  assert_eq(remote.convergence_calls(), 1)
  assert_eq(local_adapter.convergence_calls(), 1)
}

///|
test "chain_degrades_on_bad_response" {
  let remote = @llm.MockAdapter::new(
    "远程",
    Err(@llm.LlmError::BadResponse("hint 非字符串")),
    Err(@llm.LlmError::BadResponse("converged 非布尔")),
  )
  let rule : &@llm.LlmAdapter = @llm.RuleAdapter::new()
  let r : &@llm.LlmAdapter = remote
  let chain = @llm.LlmChain::new([r, rule])
  let adapter : &@llm.LlmAdapter = chain
  // 非法结构化输出 → 整体降级到规则解析，不留半解析状态
  let parsed = adapter.parse_task("写技术文档").unwrap()
  assert_true(parsed.hint is @llm.TopologyHint::Sequential)
  assert_false(adapter.judge_convergence(["仅一轮"]).unwrap())
  assert_eq(chain.last_source(), "规则降级适配器")
  assert_true(chain.is_degraded())
}

///|
test "chain_all_fail_returns_last_error" {
  let remote = @llm.MockAdapter::new(
    "远程",
    Err(@llm.LlmError::Unreachable("断网")),
    Err(@llm.LlmError::Unreachable("断网")),
  )
  let local_adapter = @llm.MockAdapter::new(
    "本地",
    Err(@llm.LlmError::Unreachable("本地未启动")),
    Err(@llm.LlmError::Unreachable("本地未启动")),
  )
  let r : &@llm.LlmAdapter = remote
  let l : &@llm.LlmAdapter = local_adapter
  let chain = @llm.LlmChain::new([r, l])
  let adapter : &@llm.LlmAdapter = chain
  let err = adapter.parse_task("任意任务")
  assert_true(err is Err(@llm.LlmError::Unreachable("本地未启动")))
  assert_eq(chain.last_source(), "")
  assert_false(chain.is_degraded())
}

///|
test "chain_empty_returns_unreachable" {
  let chain = @llm.LlmChain::new([])
  let adapter : &@llm.LlmAdapter = chain
  assert_eq(chain.len(), 0)
  assert_true(
    adapter.parse_task("任意任务") is Err(@llm.LlmError::Unreachable(_)),
  )
  assert_true(
    adapter.judge_convergence(["a"]) is Err(@llm.LlmError::Unreachable(_)),
  )
  assert_eq(chain.last_source(), "")
  assert_false(chain.is_degraded())
}

///|
test "openai_adapter_parses_chat_completion" {
  let transport = FakeTransport::new(
    chat_response(
      "{\"description\": \"编写并评审技术文档\", \"hint\": \"crosscheck\", \"capabilities\": [\"文档\", \"评审\"]}",
    ),
  )
  let adapter : &@llm.LlmAdapter = @llm.OpenAiAdapter::new(
    transport, "https://api.openai.com/v1/chat/completions", "sk-test-key", "gpt-test",
  )
  assert_eq(adapter.name(), "远程 LLM（gpt-test）")
  let parsed = adapter.parse_task("编写并评审技术文档").unwrap()
  assert_eq(parsed.description, "编写并评审技术文档")
  assert_true(parsed.hint is @llm.TopologyHint::CrossCheck)
  assert_eq(parsed.capabilities, ["文档", "评审"])
  // 请求构造：端点 + Bearer 鉴权 + chat/completions 协议体
  assert_eq(
    transport.captured_url,
    "https://api.openai.com/v1/chat/completions",
  )
  assert_true(
    transport.captured_headers.contains(("Authorization", "Bearer sk-test-key")),
  )
  assert_eq(body_string(transport.captured_body, "model"), "gpt-test")
  assert_true(body_has_array(transport.captured_body, "messages"))
  assert_eq(
    body_nested_string(transport.captured_body, "response_format", "type"),
    "json_object",
  )
}

///|
test "openai_adapter_judges_convergence" {
  let transport = FakeTransport::new(chat_response("{\"converged\": true}"))
  let adapter : &@llm.LlmAdapter = @llm.OpenAiAdapter::new(
    transport, "https://api.openai.com/v1/chat/completions", "sk-test-key", "gpt-test",
  )
  assert_true(
    adapter.judge_convergence(["方案 A 可行", "同意方案 A"]).unwrap(),
  )
}

///|
test "openai_adapter_unreachable_degrades" {
  let transport = FakeTransport::new(@json.Json::null(), offline=true)
  let adapter : &@llm.LlmAdapter = @llm.OpenAiAdapter::new(
    transport, "https://api.openai.com/v1/chat/completions", "sk-test-key", "gpt-test",
  )
  assert_true(
    adapter.parse_task("任意任务") is Err(@llm.LlmError::Unreachable(_)),
  )
  assert_true(
    adapter.judge_convergence(["a", "b"]) is Err(@llm.LlmError::Unreachable(_)),
  )
}

///|
test "openai_adapter_bad_response_degrades_without_half_state" {
  // content 非合法 JSON → BadResponse
  let t1 = FakeTransport::new(chat_response("这不是 JSON"))
  let a1 : &@llm.LlmAdapter = @llm.OpenAiAdapter::new(
    t1, "https://x/v1/chat/completions", "k", "m",
  )
  assert_true(
    a1.parse_task("任意任务") is Err(@llm.LlmError::BadResponse(_)),
  )
  // 缺 description 字段 → BadResponse
  let t2 = FakeTransport::new(chat_response("{\"hint\": \"sequential\"}"))
  let a2 : &@llm.LlmAdapter = @llm.OpenAiAdapter::new(
    t2, "https://x/v1/chat/completions", "k", "m",
  )
  assert_true(
    a2.parse_task("任意任务") is Err(@llm.LlmError::BadResponse(_)),
  )
  // 未知 hint 枚举 → BadResponse
  let t3 = FakeTransport::new(
    chat_response("{\"description\": \"d\", \"hint\": \"banana\"}"),
  )
  let a3 : &@llm.LlmAdapter = @llm.OpenAiAdapter::new(
    t3, "https://x/v1/chat/completions", "k", "m",
  )
  assert_true(
    a3.parse_task("任意任务") is Err(@llm.LlmError::BadResponse(_)),
  )
  // 响应缺 choices → BadResponse
  let t4 = FakeTransport::new(
    @json.Json::object(Map([("foo", @json.Json::number(1.0))])),
  )
  let a4 : &@llm.LlmAdapter = @llm.OpenAiAdapter::new(
    t4, "https://x/v1/chat/completions", "k", "m",
  )
  assert_true(
    a4.parse_task("任意任务") is Err(@llm.LlmError::BadResponse(_)),
  )
  // 缺 converged 字段 → BadResponse
  let t5 = FakeTransport::new(chat_response("{\"foo\": 1}"))
  let a5 : &@llm.LlmAdapter = @llm.OpenAiAdapter::new(
    t5, "https://x/v1/chat/completions", "k", "m",
  )
  assert_true(a5.judge_convergence(["a"]) is Err(@llm.LlmError::BadResponse(_)))
}

///|
test "ollama_adapter_same_protocol_local_endpoint" {
  let transport = FakeTransport::new(
    chat_response(
      "{\"description\": \"本地解析\", \"hint\": \"sequential\", \"capabilities\": []}",
    ),
  )
  let adapter : &@llm.LlmAdapter = @llm.OllamaAdapter::new(
    transport,
    model="qwen3",
  )
  assert_eq(adapter.name(), "本地 Ollama（qwen3）")
  let parsed = adapter.parse_task("写技术文档").unwrap()
  assert_eq(parsed.description, "本地解析")
  // 默认本地端点 + 免鉴权（无 Authorization 头）
  assert_eq(
    transport.captured_url,
    "http://localhost:11434/v1/chat/completions",
  )
  let mut has_auth = false
  for header in transport.captured_headers {
    if header.0 == "Authorization" {
      has_auth = true
    }
  }
  assert_false(has_auth)
}

///|
test "remote_to_local_to_rule_full_degradation_path" {
  // 完整降级链：远程断网 → 本地返回非法结构 → 规则兜底成功
  let dead_transport = FakeTransport::new(@json.Json::null(), offline=true)
  let bad_transport = FakeTransport::new(chat_response("坏掉的输出"))
  let remote : &@llm.LlmAdapter = @llm.OpenAiAdapter::new(
    dead_transport, "https://api.openai.com/v1/chat/completions", "sk-k", "gpt-test",
  )
  let local_adapter : &@llm.LlmAdapter = @llm.OllamaAdapter::new(bad_transport)
  let rule : &@llm.LlmAdapter = @llm.RuleAdapter::new()
  let chain = @llm.LlmChain::new([remote, local_adapter, rule])
  let adapter : &@llm.LlmAdapter = chain
  let parsed = adapter.parse_task("对各模块报告做交叉校验").unwrap()
  assert_true(parsed.hint is @llm.TopologyHint::CrossCheck)
  assert_eq(chain.last_source(), "规则降级适配器")
  assert_true(chain.is_degraded())
}

///|
// D9（2026-12-14）：本地 thinking 模型兼容。本机实测 qwen3:8b 走 Ollama 的
// OpenAI 兼容层时，全部输出写进 message.reasoning、message.content 为空，
// 适配器只会拿到空串并判「content 非合法 JSON」，用户看不出该关思考。
// 修复后：本地适配器显式声明 reasoning_effort=none，且空 content 给出可执行原因。
test "ollama_adapter_disables_thinking_reasoning_effort" {
  let local_tx = FakeTransport::new(
    chat_response(
      "{\"description\": \"本地解析\", \"hint\": \"sequential\", \"capabilities\": []}",
    ),
  )
  let ollama : &@llm.LlmAdapter = @llm.OllamaAdapter::new(
    local_tx,
    model="qwen3:8b",
  )
  ignore(ollama.parse_task("撰写技术方案"))
  assert_eq(body_string(local_tx.captured_body, "reasoning_effort"), "none")

  // 远程 OpenAI 不传该字段：非推理模型会因未知参数报错
  let remote = FakeTransport::new(
    chat_response(
      "{\"description\": \"远程解析\", \"hint\": \"sequential\", \"capabilities\": []}",
    ),
  )
  let openai : &@llm.LlmAdapter = @llm.OpenAiAdapter::new(
    remote, "https://x/v1/chat/completions", "k", "gpt-test",
  )
  ignore(openai.parse_task("撰写技术方案"))
  assert_false(body_has_string(remote.captured_body, "reasoning_effort"))
}

///|
test "empty_content_from_thinking_model_reports_actionable_cause" {
  // 本机 qwen3:8b 的真实响应形态：content 为空、reasoning 有内容
  let thinking = FakeTransport::new(
    @json.Json::object(
      Map([
        (
          "choices",
          @json.Json::array([
            @json.Json::object(
              Map([
                (
                  "message",
                  @json.Json::object(
                    Map([
                      ("role", @json.Json::string("assistant")),
                      ("content", @json.Json::string("")),
                      ("reasoning", @json.Json::string("用户在测试……")),
                    ]),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ]),
    ),
  )
  let a : &@llm.LlmAdapter = @llm.OllamaAdapter::new(thinking, model="qwen3:8b")
  match a.parse_task("撰写技术方案") {
    Err(@llm.LlmError::BadResponse(msg)) => {
      assert_true(msg.contains("reasoning"))
      assert_true(msg.contains("reasoning_effort=none"))
    }
    _ => abort("思考型空 content 应返回 BadResponse")
  }
  // 非思考模型的空输出：指向 token 预算，而不是思考开关
  let empty = FakeTransport::new(chat_response(""))
  let b : &@llm.LlmAdapter = @llm.OpenAiAdapter::new(
    empty, "https://x/v1/chat/completions", "k", "m",
  )
  match b.parse_task("撰写技术方案") {
    Err(@llm.LlmError::BadResponse(msg)) => assert_true(msg.contains("token"))
    _ => abort("空 content 应返回 BadResponse")
  }
}
