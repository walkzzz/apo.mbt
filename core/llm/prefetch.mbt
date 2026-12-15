///|
// T038 异步预取（第二十轮）：把「任务解析」这一次 LLM 调用从同步 XHR 里摘出来。
//
// 为什么只做解析：引擎是同步推进的（execute 一路走到聚合交付），解析是**进入引擎
// 之前**唯一可以提前做的 LLM 调用。把它做成「先异步取回结构化结果，再带着结果
// 进引擎」，最贵的那一次往返（本机 qwen3:8b 实测 4–5s）就不再压住主线程。
// 研讨收敛判断仍在引擎内部同步调用——这条留在诚实边界里。

///|
/// 一次待发送的 chat/completions 请求：端点 + 请求头（已是 JSON 文本）+ 请求体。
///
/// 请求头用 JSON 文本而不是数组：这层要交给 js 胶水（fetch），
/// 跨语言边界上 JSON 文本比结构化数组稳（元组桥接在本宿主里实测会丢）。
pub(all) struct ChatRequest {
  endpoint : String
  headers_json : String
  body : String
}

///|
/// 请求是否成形（端点为空视为不可用，调用方应直接跳过预取）。
pub fn ChatRequest::is_ready(self : ChatRequest) -> Bool {
  self.endpoint != ""
}

///|
/// Ollama 本地解析请求（免鉴权，带 reasoning_effort=none）。
pub fn ollama_parse_request(
  endpoint : String,
  model : String,
  task_text : String,
  vocabulary : Array[String],
) -> ChatRequest {
  {
    endpoint,
    headers_json: "{\"Content-Type\":\"application/json\"}",
    body: chat_body(
      model,
      task_parse_prompt_with_vocab(task_text, vocabulary),
      Some("none"),
    ).stringify(),
  }
}

///|
/// OpenAI 兼容远程解析请求（Bearer 鉴权，不带 reasoning_effort）。
pub fn openai_parse_request(
  endpoint : String,
  api_key : String,
  model : String,
  task_text : String,
  vocabulary : Array[String],
) -> ChatRequest {
  {
    endpoint,
    headers_json: @json.Json::object(
      Map([
        ("Content-Type", @json.Json::string("application/json")),
        ("Authorization", @json.Json::string("Bearer " + api_key)),
      ]),
    ).stringify(),
    body: chat_body(
      model,
      task_parse_prompt_with_vocab(task_text, vocabulary),
      None,
    ).stringify(),
  }
}

///|
/// 响应体文本 → 任务解析（与同步路径同一套解码：缺字段/非法 JSON 一律 BadResponse）。
///
/// 入参是 HTTP 响应体原文，不是已解析的 Json——异步路径拿到的就是字符串。
pub fn decode_parse_body(body_text : String) -> Result[TaskParse, LlmError] {
  let parsed : Result[@json.Json, @json.ParseError] = Ok(@json.parse(body_text)) catch {
    e => Err(e)
  }
  match parsed {
    Err(_) => Err(LlmError::BadResponse("响应体非合法 JSON"))
    Ok(resp) =>
      match extract_chat_content(resp) {
        Err(e) => Err(e)
        Ok(content) => {
          let inner : Result[@json.Json, @json.ParseError] = Ok(
            @json.parse(content),
          ) catch {
            e => Err(e)
          }
          match inner {
            Err(_) =>
              Err(LlmError::BadResponse("content 非合法 JSON：" + content))
            Ok(j) => decode_task_parse(j)
          }
        }
      }
  }
}
