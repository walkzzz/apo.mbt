///|
// T007 REGISTER / HEARTBEAT / UNREGISTER 报文处理（US-2 AC1-4）。
// 约定：传输层（总线/引擎）先经 `@messaging.validate_message` 做防重放；
// 此处处理层独立完成语义校验（签名验真 + 报文类型 + 身份一致性），纵深防御。

///|
/// 注册报文载荷：Agent 自带摘要 + 验签公钥（首次注册信任锚，ToFU 模型）。
/// 公钥随报文自带，注册后以注册表内公钥为后续心跳/注销的验签依据。
#derive(Eq, @debug.Debug, @json.FromJson, @json.ToJson)
pub(all) struct RegisterPayload {
  summary : @types.AgentSummary
  public_key : Bytes
}

///|
/// 处理 REGISTER 报文：载荷解析 → 自带公钥验签 → 发送者/摘要身份一致 → 入表。
/// 拒绝路径（US-2 AC4）：报文类型不符 / 载荷非法 / 验签失败 / 身份不一致 → `SignFailure`；
/// ID 冲突 → `DuplicateRegistration`。
pub fn Registry::handle_register(
  self : Registry,
  suite : &@crypto.CryptoSuite,
  msg : @messaging.Message,
) -> @types.AgentSummary raise @types.RegistryError {
  expect_msg_type(msg, @types.MsgType::REGISTER)
  let payload : RegisterPayload = parse_register_payload(msg.payload)
  if !@messaging.verify_message(suite, payload.public_key, msg) {
    raise @types.RegistryError::SignFailure(
      "register signature verification failed: " + msg.msg_id.text(),
    )
  }
  if !(msg.sender_id == payload.summary.agent_id) {
    raise @types.RegistryError::SignFailure(
      "register sender/summary identity mismatch: " + msg.sender_id.text(),
    )
  }
  // 注册时刻以报文时间戳为准（传输层已保证其在时钟偏移窗口内）。
  self.register(payload.summary, payload.public_key, msg.timestamp_ms)
}

///|
/// 处理 HEARTBEAT 报文：按注册表公钥验签 → 刷新心跳（未注册心跳 → `AgentNotFound`）。
pub fn Registry::handle_heartbeat(
  self : Registry,
  suite : &@crypto.CryptoSuite,
  msg : @messaging.Message,
  now_ms : Int64,
) -> @types.AgentSummary raise @types.RegistryError {
  expect_msg_type(msg, @types.MsgType::HEARTBEAT)
  let entry = self.find(msg.sender_id)
  if !@messaging.verify_message(suite, entry.public_key, msg) {
    raise @types.RegistryError::SignFailure(
      "heartbeat signature verification failed: " + msg.msg_id.text(),
    )
  }
  self.heartbeat(msg.sender_id, now_ms)
}

///|
/// 处理 UNREGISTER 报文：按注册表公钥验签 → 移除条目并返回（供审计留痕）。
pub fn Registry::handle_unregister(
  self : Registry,
  suite : &@crypto.CryptoSuite,
  msg : @messaging.Message,
) -> RegistryEntry raise @types.RegistryError {
  expect_msg_type(msg, @types.MsgType::UNREGISTER)
  let entry = self.find(msg.sender_id)
  if !@messaging.verify_message(suite, entry.public_key, msg) {
    raise @types.RegistryError::SignFailure(
      "unregister signature verification failed: " + msg.msg_id.text(),
    )
  }
  self.unregister(msg.sender_id)
}

///|
/// 内部：报文类型闸门（处理层语义前置校验）。
fn expect_msg_type(
  msg : @messaging.Message,
  expected : @types.MsgType,
) -> Unit raise @types.RegistryError {
  if !(msg.msg_type == expected) {
    raise @types.RegistryError::SignFailure(
      "unexpected message type, expected " +
      @json.to_json(expected).stringify() +
      " but got " +
      @json.to_json(msg.msg_type).stringify(),
    )
  }
}

///|
/// 内部：解析注册载荷；非法 JSON / 结构不符 → `SignFailure`（非法注册报文拒绝）。
fn parse_register_payload(
  payload : String,
) -> RegisterPayload raise @types.RegistryError {
  let parsed : RegisterPayload = @json.from_json(
    @json.parse(payload) catch {
      _ =>
        raise @types.RegistryError::SignFailure(
          "register payload is not valid JSON",
        )
    },
  ) catch {
    _ =>
      raise @types.RegistryError::SignFailure(
        "register payload does not match RegisterPayload schema",
      )
  }
  parsed
}
