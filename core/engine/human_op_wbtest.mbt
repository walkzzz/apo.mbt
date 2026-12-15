///|
// L1 规范补测（FR-020「接收先验签」/ SC-006 篡改消息被拒并留痕）：
// 人工操作报文必须验签通过才生效。原测试只走「自签自验」的成功路径，
// 拒绝分支（commands_human.mbt 的告警拒绝）无人覆盖——本测试补上。
// 白盒原因：record_human_op 为包内私有函数，篡改报文无法从黑盒构造。

///|
test "tampered_human_op_rejected_and_not_recorded" {
  let engine = Engine::new(0L)
  let op = engine.signed_human_op(
    @types.MsgType::HUMAN_APPROVE,
    @types.GroupId("g-1"),
    @types.TaskId("t-1"),
    "批准，继续执行",
  )
  // 原始签名报文：验签通过 → 留痕 1 条
  let ok_events : Array[@types.EngineEvent] = []
  assert_true(engine.record_human_op(ok_events, op))
  assert_eq(engine.human_operations().length(), 1)
  // 篡改 payload（沿用原签名）→ 必须拒绝
  let tampered = { ..op, payload: "批准，继续执行（已被篡改）", }
  let bad_events : Array[@types.EngineEvent] = []
  assert_false(engine.record_human_op(bad_events, tampered))
  // 留痕条数不变（脏数据不入审计链）
  assert_eq(engine.human_operations().length(), 1)
  // 拒绝上屏为告警
  assert_eq(bad_events.length(), 1)
  match bad_events[0] {
    @types.EngineEvent::MessageShown(role, text) => {
      assert_true(role == @types.MsgRole::Alert)
      // 拒绝口径由「只验签」升级为「准入链」：文案含具体原因（验签/重放/策略）
      assert_true(text.contains("人工操作准入拒绝"))
      assert_true(text.contains("验签失败"))
    }
    _ => abort("拒绝时应产生告警消息")
  }
}

///|
test "unsigned_human_op_rejected" {
  let engine = Engine::new(0L)
  let unsigned = @messaging.new_message(
    msg_id=@types.MsgId("human-raw"),
    task_id=@types.TaskId("t-1"),
    session_id=@types.SessionId("s-human"),
    group_id=@types.GroupId("g-1"),
    sender_id=@types.AgentId("human"),
    sender_identity_code="G185-HUMAN",
    receiver=@types.AgentId("a-orchestrator"),
    role=@types.MsgRole::Human,
    msg_type=@types.MsgType::ESCALATE,
    collab_type=@types.CollabType::FreeDiscuss,
    converge_status=@types.ConvergeStatus::DISCUSSING,
    timestamp_ms=0L,
    seq=0L,
    payload="未签名的伪造操作",
    session_nonce="nonce-human",
  )
  let events : Array[@types.EngineEvent] = []
  assert_false(engine.record_human_op(events, unsigned))
  assert_eq(engine.human_operations().length(), 0)
}

///|
test "human_op_label_fallbacks" {
  // 非三类人工动作的消息类型 → 通用「人工操作」标签
  let engine = Engine::new(0L)
  let op = engine.signed_human_op(
    @types.MsgType::GROUP_CHAT,
    @types.GroupId("g-1"),
    @types.TaskId("t-1"),
    "插话",
  )
  assert_eq(human_op_label(op), "人工插话")
  let generic = { ..op, msg_type: @types.MsgType::HEARTBEAT, }
  assert_eq(human_op_label(generic), "人工操作")
}
