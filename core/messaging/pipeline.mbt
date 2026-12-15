///|
// ==================== T006 签名/验签管线 + 防重放校验 ====================

///|
/// 默认时钟偏差容忍窗口（毫秒）：10 秒（FR-020 时间戳新鲜度下界）。
pub const DEFAULT_MAX_CLOCK_SKEW_MS : Int64 = 10_000L

///|
/// netstring 式字段编码：`长度:内容`。
///
/// 长度前缀消除 `0x1F` 分隔符歧义——自由文本（payload 等）即便包含
/// 分隔符也不会造成规范化碰撞，保证「不同报文 → 不同签名输入」。
fn netstring(s : String) -> String {
  s.length().to_string() + ":" + s
}

///|
/// 确定性规范化序列化（签名输入，spec.md FR-020）。
///
/// - 固定版本头 `APO1`（防跨协议签名移植）；
/// - 固定字段序 = FR-018 声明序，顶层 15 字段，**排除 signature**；
/// - `0x1F`（单元分隔符）连接，netstring 长度前缀防碰撞；
/// - 枚举以其 JSON 符号（如 `"GROUP_CHAT"`）参与规范化。
pub fn canonical_string(msg : Message) -> String {
  let fields : Array[String] = []
  fields.push("APO1")
  fields.push(netstring(msg.msg_id.text()))
  fields.push(netstring(msg.task_id.text()))
  fields.push(netstring(msg.session_id.text()))
  fields.push(netstring(msg.group_id.text()))
  fields.push(netstring(msg.sender_id.text()))
  fields.push(netstring(msg.sender_identity_code))
  fields.push(netstring(msg.receiver.text()))
  fields.push(netstring(@json.to_json(msg.role).stringify()))
  fields.push(netstring(@json.to_json(msg.msg_type).stringify()))
  fields.push(netstring(@json.to_json(msg.collab_type).stringify()))
  fields.push(netstring(@json.to_json(msg.converge_status).stringify()))
  fields.push(netstring(msg.timestamp_ms.to_string()))
  fields.push(netstring(msg.seq.to_string()))
  fields.push(netstring(msg.payload))
  fields.push(netstring(msg.session_nonce))
  fields.join("\u{1f}")
}

///|
/// 规范化字节数据（UTF-8 编码）：`CryptoSuite::sign / verify` 的载荷。
pub fn canonical_bytes(msg : Message) -> Bytes {
  @utf8.encode(canonical_string(msg))
}

///|
/// 发送前签名（FR-020）：套件私钥种子对规范化字节签名，回填签名块。
///
/// 返回携带签名的新报文；原报文不可变（未被签名版本留档用）。
pub fn sign_message(
  suite : &@crypto.CryptoSuite,
  seed : Bytes,
  msg : Message,
) -> Message {
  let signature = suite.sign(seed, canonical_bytes(msg))
  { ..msg, signature: Some(signature), }
}

///|
/// 接收先验签（FR-020）：无签名或签名不匹配 → false。
pub fn verify_message(
  suite : &@crypto.CryptoSuite,
  public_key : Bytes,
  msg : Message,
) -> Bool {
  match msg.signature {
    None => false
    Some(sig) => suite.verify(public_key, canonical_bytes(msg), sig)
  }
}

///|
/// 防重放上下文（接收方视角的会话状态，FR-020）：
/// 会话随机数（跨会话重放绑定）、已收最大 seq、当前墙钟与时钟偏差窗口。
pub(all) struct ReplayContext {
  session_nonce : String
  last_seq : Int64
  now_ms : Int64
  max_clock_skew_ms : Int64
}

///|
/// 防重放上下文构造。
pub fn new_replay_context(
  session_nonce~ : String,
  last_seq~ : Int64,
  now_ms~ : Int64,
  max_clock_skew_ms~ : Int64,
) -> ReplayContext {
  { session_nonce, last_seq, now_ms, max_clock_skew_ms, }
}

///|
/// 接收管线（US-5 AC1-3）：先验签，再防重放。
///
/// 校验顺序：
/// 1. 验签（无签名/算法不符/签名不匹配 → `SignatureMismatch`）；
/// 2. 会话随机数绑定（跨会话重放/注入 → `ReplayDetected`）；
/// 3. seq 严格递增（同 seq 或回退，即历史重放 → `ReplayDetected`）；
/// 4. 时间戳新鲜度（超出时钟偏差窗口 → `ReplayDetected`）。
///
/// 通过则原样返回报文；任一失败即拒绝（raise，供调用方审计告警留痕）。
pub fn validate_message(
  suite : &@crypto.CryptoSuite,
  public_key : Bytes,
  ctx : ReplayContext,
  msg : Message,
) -> Message raise @types.VerifyError {
  if !verify_message(suite, public_key, msg) {
    raise @types.VerifyError::SignatureMismatch(
      "msg=" + msg.msg_id.text() + ": signature missing or mismatch",
    )
  }
  if msg.session_nonce != ctx.session_nonce {
    raise @types.VerifyError::ReplayDetected(
      "msg=" +
      msg.msg_id.text() +
      ": session nonce mismatch (cross-session replay)",
    )
  }
  if msg.seq <= ctx.last_seq {
    raise @types.VerifyError::ReplayDetected(
      "msg=" +
      msg.msg_id.text() +
      ": seq " +
      msg.seq.to_string() +
      " <= last_seq " +
      ctx.last_seq.to_string(),
    )
  }
  let diff = msg.timestamp_ms - ctx.now_ms
  let abs_diff = if diff < 0L { -diff } else { diff }
  if abs_diff > ctx.max_clock_skew_ms {
    raise @types.VerifyError::ReplayDetected(
      "msg=" +
      msg.msg_id.text() +
      ": timestamp outside clock skew window (|diff|=" +
      abs_diff.to_string() +
      "ms)",
    )
  }
  msg
}
