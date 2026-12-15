///|
// ==================== T006 消息协议层：公共报文 17 字段封装 ====================

///|
/// 公共报文（spec.md FR-018）：任务/会话/群组绑定 + 十种消息类型 +
/// 协同收敛上下文 + 防重放三要素（seq / 时间戳 / 会话随机数）+ 签名块。
///
/// 字段计数（17）：顶层 15 字段（msg_id ~ session_nonce）+
/// 签名块 2 字段（SignatureBlock.algorithm / .signature；
/// 未签名为 None）。签名块不参与规范化序列（见 pipeline.mbt）。
#derive(Debug, ToJson, FromJson, Eq)
pub(all) struct Message {
  msg_id : @types.MsgId
  task_id : @types.TaskId
  session_id : @types.SessionId
  group_id : @types.GroupId
  sender_id : @types.AgentId
  sender_identity_code : String
  receiver : @types.AgentId
  role : @types.MsgRole
  msg_type : @types.MsgType
  collab_type : @types.CollabType
  converge_status : @types.ConvergeStatus
  timestamp_ms : Int64
  seq : Int64
  payload : String
  session_nonce : String
  signature : @types.SignatureBlock?
}

///|
pub extend Message with ToJson::{to_json}

///|
pub extend Message with FromJson::{from_json}

///|
pub extend Message with Eq::{equal, not_equal}

///|
/// 报文构造（未签名）：`signature` 置 None，由 `sign_message` 回填。
pub fn new_message(
  msg_id~ : @types.MsgId,
  task_id~ : @types.TaskId,
  session_id~ : @types.SessionId,
  group_id~ : @types.GroupId,
  sender_id~ : @types.AgentId,
  sender_identity_code~ : String,
  receiver~ : @types.AgentId,
  role~ : @types.MsgRole,
  msg_type~ : @types.MsgType,
  collab_type~ : @types.CollabType,
  converge_status~ : @types.ConvergeStatus,
  timestamp_ms~ : Int64,
  seq~ : Int64,
  payload~ : String,
  session_nonce~ : String,
) -> Message {
  {
    msg_id,
    task_id,
    session_id,
    group_id,
    sender_id,
    sender_identity_code,
    receiver,
    role,
    msg_type,
    collab_type,
    converge_status,
    timestamp_ms,
    seq,
    payload,
    session_nonce,
    signature: None,
  }
}
