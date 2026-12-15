///|
// T022 适配器实现二：OpenAI 兼容远程适配器（生产）与 Ollama 本地适配器（测试）。
// 两者共用 chat/completions 协议（JSON 模式），仅端点与鉴权不同；
// 传输经注入的 HttpTransport（js 目标由 shell/js 的 fetch_post_json 实现），
// 网络失败 → Unreachable、结构化输出非法 → BadResponse，均由降级链回退，
// 不留半解析状态（Edge：非法结构化输出降级）。

///|
/// OpenAI 兼容远程适配器（FR-026 生产）：
/// 端点如 https://api.openai.com/v1/chat/completions，Bearer 鉴权。
pub struct OpenAiAdapter {
  transport : &HttpTransport
  endpoint : String
  api_key : String
  model : String
}

///|
/// 构造远程适配器：传输端口 + 端点 + API Key + 模型名
/// （API Key 由 T023 配置注入 config 命名空间，不硬编码）。
pub fn OpenAiAdapter::new(
  transport : &HttpTransport,
  endpoint : String,
  api_key : String,
  model : String,
) -> OpenAiAdapter {
  { transport, endpoint, api_key, model, }
}

///|
pub impl LlmAdapter for OpenAiAdapter with fn name(self) {
  "远程 LLM（" + self.model + "）"
}

///|
pub impl LlmAdapter for OpenAiAdapter with fn parse_task(self, task_text) {
  let headers : Array[(String, String)] = [
    ("Content-Type", "application/json"),
    ("Authorization", "Bearer " + self.api_key),
  ]
  match
    chat_json(
      self.transport,
      self.endpoint,
      headers,
      self.model,
      task_parse_prompt(task_text),
      reasoning_effort=None,
    ) {
    Err(e) => Err(e)
    Ok(j) => decode_task_parse(j)
  }
}

///|
/// 能力词表解析（D10）：把已注册能力写进提示词，模型只需在词表内挑选。
pub impl LlmAdapter for OpenAiAdapter with fn parse_task_with_vocab(
  self,
  task_text,
  vocabulary,
) {
  let headers : Array[(String, String)] = [
    ("Content-Type", "application/json"),
    ("Authorization", "Bearer " + self.api_key),
  ]
  match
    chat_json(
      self.transport,
      self.endpoint,
      headers,
      self.model,
      task_parse_prompt_with_vocab(task_text, vocabulary),
      reasoning_effort=None,
    ) {
    Err(e) => Err(e)
    Ok(j) => decode_task_parse(j)
  }
}

///|
pub impl LlmAdapter for OpenAiAdapter with fn judge_convergence(
  self,
  utterances,
) {
  let headers : Array[(String, String)] = [
    ("Content-Type", "application/json"),
    ("Authorization", "Bearer " + self.api_key),
  ]
  match
    chat_json(
      self.transport,
      self.endpoint,
      headers,
      self.model,
      convergence_prompt(utterances),
      reasoning_effort=None,
    ) {
    Err(e) => Err(e)
    Ok(j) => decode_converged(j)
  }
}

///|
/// Ollama 本地适配器（FR-026 测试）：同协议不同端点，免鉴权。
/// 默认端点 http://localhost:11434/v1/chat/completions（OpenAI 兼容层）。
pub struct OllamaAdapter {
  transport : &HttpTransport
  endpoint : String
  model : String
}

///|
/// 构造 Ollama 本地适配器：传输端口 + 端点 + 模型名。
pub fn OllamaAdapter::new(
  transport : &HttpTransport,
  endpoint~ : String = "http://localhost:11434/v1/chat/completions",
  model~ : String = "qwen3",
) -> OllamaAdapter {
  { transport, endpoint, model, }
}

///|
pub impl LlmAdapter for OllamaAdapter with fn name(self) {
  "本地 Ollama（" + self.model + "）"
}

///|
pub impl LlmAdapter for OllamaAdapter with fn parse_task(self, task_text) {
  let headers : Array[(String, String)] = [("Content-Type", "application/json")]
  match
    chat_json(
      self.transport,
      self.endpoint,
      headers,
      self.model,
      task_parse_prompt(task_text),
      reasoning_effort=Some("none"),
    ) {
    Err(e) => Err(e)
    Ok(j) => decode_task_parse(j)
  }
}

///|
/// 能力词表解析（D10）：本地模型同样按词表挑选，避免造新标签。
pub impl LlmAdapter for OllamaAdapter with fn parse_task_with_vocab(
  self,
  task_text,
  vocabulary,
) {
  let headers : Array[(String, String)] = [("Content-Type", "application/json")]
  match
    chat_json(
      self.transport,
      self.endpoint,
      headers,
      self.model,
      task_parse_prompt_with_vocab(task_text, vocabulary),
      reasoning_effort=Some("none"),
    ) {
    Err(e) => Err(e)
    Ok(j) => decode_task_parse(j)
  }
}

///|
pub impl LlmAdapter for OllamaAdapter with fn judge_convergence(
  self,
  utterances,
) {
  let headers : Array[(String, String)] = [("Content-Type", "application/json")]
  match
    chat_json(
      self.transport,
      self.endpoint,
      headers,
      self.model,
      convergence_prompt(utterances),
      reasoning_effort=Some("none"),
    ) {
    Err(e) => Err(e)
    Ok(j) => decode_converged(j)
  }
}

///|
/// 任务解析提示词（要求模型只输出 JSON 对象）。
fn task_parse_prompt(task_text : String) -> String {
  "你是多智能体编排框架的任务解析器。分析用户任务，只输出一个 JSON 对象，不要输出其他内容，格式：\n" +
  "{\"description\": \"一句话任务概述\", \"hint\": \"sequential|parallel|crosscheck|mixed\", \"capabilities\": [\"能力标签\"]}\n" +
  "hint 取值规则：强顺序依赖的任务=sequential；可并行汇总的任务=parallel；需要交叉校验或评审的任务=crosscheck；混合任务=mixed。\n" +
  "用户任务：" +
  task_text
}

///|
/// 带能力词表的解析提示词（D10 语义路由）：
/// 要求 capabilities 逐项取自已注册能力词表，词表为空时退回原提示词。
fn task_parse_prompt_with_vocab(
  task_text : String,
  vocabulary : Array[String],
) -> String {
  if vocabulary.is_empty() {
    return task_parse_prompt(task_text)
  }
  task_parse_prompt(task_text) +
  "\n已注册 Agent 的能力标签（capabilities 必须逐项从中选择，不得新造）：\n" +
  vocabulary.map(fn(v) { "- " + v }).join("\n") +
  "\n若任务需要的能力不在词表中，才可输出一个新标签，并尽量复用最接近的写法。" +
  "\n再次强调：只输出 JSON 对象。"
}

///|
/// 研讨收敛判断提示词（要求模型只输出 {"converged": true|false}）。
fn convergence_prompt(utterances : Array[String]) -> String {
  "你是多智能体研讨的收敛判断器。判断以下研讨发言是否已达成共识，只输出一个 JSON 对象：{\"converged\": true} 或 {\"converged\": false}\n" +
  "研讨发言：\n" +
  utterances.mapi((i, u) => (i + 1).to_string() + ". " + u).join("\n")
}

///|
/// chat/completions 请求体（同步路径与异步预取共用一份，避免两套提示词/参数分叉）。
fn chat_body(
  model : String,
  prompt : String,
  reasoning_effort : String?,
) -> @json.Json {
  let fields : Map[String, @json.Json] = Map([
    ("model", @json.Json::string(model)),
    (
      "messages",
      @json.Json::array([
        @json.Json::object(
          Map([
            ("role", @json.Json::string("user")),
            ("content", @json.Json::string(prompt)),
          ]),
        ),
      ]),
    ),
    ("temperature", @json.Json::number(0.0)),
    (
      "response_format",
      @json.Json::object(Map([("type", @json.Json::string("json_object"))])),
    ),
  ])
  match reasoning_effort {
    Some(effort) => fields.set("reasoning_effort", @json.Json::string(effort))
    None => ()
  }
  @json.Json::object(fields)
}

///|
/// chat/completions 请求（共享协议）：prompt → 模型返回的 JSON 文本 → 解析为 Json。
/// 请求失败/响应缺 content/content 非合法 JSON 分别返回 Unreachable/BadResponse。
///
/// `reasoning_effort`：仅本地 Ollama 传 `Some("none")`。带思考的模型（qwen3 /
/// deepseek-r1 等）在 OpenAI 兼容层会把全部输出写进 `message.reasoning`，
/// `message.content` 留空——本机实测 qwen3:8b 即如此（17s、64 token、content=""）。
/// 传 `reasoning_effort:"none"` 后实测 3.9s 返回正常 content。远程 OpenAI 不传该字段
/// （非推理模型会报不支持的参数），因此按适配器显式声明，而不是全局默认。
fn chat_json(
  transport : &HttpTransport,
  endpoint : String,
  headers : Array[(String, String)],
  model : String,
  prompt : String,
  reasoning_effort~ : String?,
) -> Result[@json.Json, LlmError] {
  let body : @json.Json = chat_body(model, prompt, reasoning_effort)
  let resp : Result[@json.Json, LlmError] = transport.post_json(
    endpoint, headers, body,
  )
  match resp {
    Err(e) => Err(e)
    Ok(r) => {
      let content : Result[String, LlmError] = extract_chat_content(r)
      match content {
        Err(e) => Err(e)
        Ok(text) => {
          let parsed : Result[@json.Json, @json.ParseError] = Ok(
            @json.parse(text),
          ) catch {
            e => Err(e)
          }
          match parsed {
            Ok(j) => Ok(j)
            Err(_) =>
              Err(LlmError::BadResponse("content 非合法 JSON：" + text))
          }
        }
      }
    }
  }
}

///|
/// 从 chat/completions 响应提取 choices[0].message.content 字符串。
fn extract_chat_content(resp : @json.Json) -> Result[String, LlmError] {
  let choices = match json_field(resp, "choices") {
    Some(c) => c
    None => return Err(LlmError::BadResponse("响应缺少 choices"))
  }
  let arr = match json_array(choices) {
    Some(a) => a
    None => return Err(LlmError::BadResponse("choices 非数组"))
  }
  if arr.is_empty() {
    return Err(LlmError::BadResponse("choices 为空"))
  }
  let message = match json_field(arr[0], "message") {
    Some(m) => m
    None => return Err(LlmError::BadResponse("choices[0] 缺少 message"))
  }
  let content = match json_field(message, "content") {
    Some(c) => c
    None => return Err(LlmError::BadResponse("message 缺少 content"))
  }
  match json_string(content) {
    Some(text) =>
      // 空 content 不能当成「合法 JSON」继续往下走：带思考的本地模型会把全部
      // 输出放进 reasoning，content 为空字符串——此时原文案会退化成
      // 「content 非合法 JSON：」，用户看不出该关思考还是该加 token。
      if text.trim().is_empty() {
        match json_field(message, "reasoning") {
          Some(_) =>
            Err(
              LlmError::BadResponse(
                "content 为空：模型把输出放在 reasoning（思考过程）里——本地 thinking 模型（如 qwen3）需关闭思考（reasoning_effort=none）",
              ),
            )
          None =>
            Err(
              LlmError::BadResponse(
                "content 为空：模型未产出内容（检查 token 预算或提示词）",
              ),
            )
        }
      } else {
        Ok(text)
      }
    None => Err(LlmError::BadResponse("content 非字符串"))
  }
}

///|
/// 模型输出 → TaskParse（整体解析，任一字段非法即 BadResponse，不留半解析状态）。
fn decode_task_parse(j : @json.Json) -> Result[TaskParse, LlmError] {
  let description = match field_string(j, "description") {
    Ok(d) => d
    Err(e) => return Err(e)
  }
  let hint = match json_field(j, "hint") {
    Some(h) =>
      match json_string(h) {
        Some(s) =>
          match s {
            "sequential" => TopologyHint::Sequential
            "parallel" => TopologyHint::ParallelAggregate
            "crosscheck" => TopologyHint::CrossCheck
            "mixed" => TopologyHint::Mixed
            _ => return Err(LlmError::BadResponse("未知拓扑提示：" + s))
          }
        None => return Err(LlmError::BadResponse("hint 非字符串"))
      }
    None => return Err(LlmError::BadResponse("缺少字段 hint"))
  }
  // capabilities 可选：缺失或非数组时按"未提取"处理
  let capabilities : Array[String] = match json_field(j, "capabilities") {
    None => []
    Some(v) =>
      match json_array(v) {
        None => []
        Some(arr) => {
          let out : Array[String] = []
          for item in arr {
            match json_string(item) {
              Some(s) => out.push(s)
              None => ()
            }
          }
          out
        }
      }
  }
  Ok(TaskParse::make(description, hint, capabilities))
}

///|
/// 模型输出 → 收敛判定（{"converged": bool}）。
fn decode_converged(j : @json.Json) -> Result[Bool, LlmError] {
  match json_field(j, "converged") {
    Some(v) =>
      match json_bool(v) {
        Some(b) => Ok(b)
        None => Err(LlmError::BadResponse("converged 非布尔"))
      }
    None => Err(LlmError::BadResponse("缺少字段 converged"))
  }
}

///|
/// 取必填字符串字段。
fn field_string(j : @json.Json, key : String) -> Result[String, LlmError] {
  match json_field(j, key) {
    Some(v) =>
      match json_string(v) {
        Some(s) => Ok(s)
        None => Err(LlmError::BadResponse("字段 " + key + " 非字符串"))
      }
    None => Err(LlmError::BadResponse("缺少字段 " + key))
  }
}

///|
/// Json 对象取字段（非对象 → None；替代已弃用 Json::value）。
fn json_field(j : @json.Json, key : String) -> @json.Json? {
  if j is @json.Json::Object(fields) {
    fields.get(key)
  } else {
    None
  }
}

///|
/// Json 取字符串（非字符串 → None；替代已弃用 Json::as_string）。
fn json_string(v : @json.Json) -> String? {
  if v is @json.Json::String(s) {
    Some(s)
  } else {
    None
  }
}

///|
/// Json 取数组（非数组 → None；替代已弃用 Json::as_array）。
fn json_array(v : @json.Json) -> Array[@json.Json]? {
  if v is @json.Json::Array(a) {
    Some(a)
  } else {
    None
  }
}

///|
/// Json 取布尔（True/False 变体；替代已弃用 Json::as_bool）。
fn json_bool(v : @json.Json) -> Bool? {
  if v is @json.Json::True {
    Some(true)
  } else if v is @json.Json::False {
    Some(false)
  } else {
    None
  }
}
