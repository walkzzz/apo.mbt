///|
// T026：同步 HttpTransport —— 把引擎的同步 post_json 契约桥到浏览器 XHR。
//
// 为什么不用 fetch：fetch 只有异步接口，而引擎整体是同步推进的（execute 直接
// 返回事件数组）。这里选择同步 XHR，代价是请求期间阻塞主线程；V1 单用户本地
// 演示可接受（本机 qwen3:8b 实测 4–5s/次，已关思考）。等引擎支持异步适配器后
// 应整体替换为 fetch，这条取舍写进 quality-log 与报告。

///|
/// 同步 HTTP 传输端口实现。
pub struct SyncTransport {}

///|
pub fn SyncTransport::new() -> SyncTransport {
  SyncTransport::{ }
}

///|
/// 请求头数组 → JSON 对象字符串（宿主胶水按对象设置 XHR 头）。
fn headers_json(headers : Array[(String, String)]) -> String {
  let fields : Array[(String, @json.Json)] = []
  for header in headers {
    fields.push((header.0, @json.Json::string(header.1)))
  }
  @json.Json::object(Map::from_array(fields)).stringify()
}

///|
pub impl @llm.HttpTransport for SyncTransport with fn post_json(
  _self,
  url,
  headers,
  body,
) {
  let payload = @js.http_post_json_sync(
    url,
    headers_json(headers),
    body.stringify(),
  )
  let (flag, text) = match payload.find("\n") {
    Some(i) => (payload[:i].to_owned(), payload[i + 1:].to_owned())
    None => (payload, "")
  }
  if flag != "1" {
    @js.console_error(
      "[apo] LLM 同步请求失败：" + url + "｜原因=" + text,
    )
    return Err(
      @llm.LlmError::Unreachable(
        "本地/远程 LLM 请求失败：" + url + "（" + text + "）",
      ),
    )
  }
  let parsed : Result[@json.Json, @json.ParseError] = Ok(@json.parse(text)) catch {
    e => Err(e)
  }
  match parsed {
    Ok(j) => Ok(j)
    Err(_) => Err(@llm.LlmError::BadResponse("响应不是合法 JSON"))
  }
}
