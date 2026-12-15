///|
// 第六轮白盒测试（测试系统理论 §8「局部最优」失效模式）：
// D2 剩下三处安全契约接入生产路径后，用「真实入口 + 坏报文」逐条验证拒绝，
// 而不是只验证函数返回值——这正是上一轮遗留的缺口形态：
// 函数单测全绿、覆盖率好看，但生产路径不调用，等于没有防护。
//
// 覆盖：重放 / 时钟越界 / 会话随机数不符 / L3 降级套件 / 冻结凭证发报 /
//       冻结凭证调度 / 冻结状态跨恢复存活（D7）。

///|
/// 取 Agent 凭证号（测试准备；未注册直接失败，避免用例假绿）。
fn wb_credential_of(engine : Engine, agent_id : String) -> @types.CredentialId {
  engine.registry.find(@types.AgentId(agent_id)).summary.credential_id catch {
    _ => abort("测试准备失败：Agent 未注册 " + agent_id)
  }
}

///|
/// 冻结凭证（测试准备）。
fn wb_freeze(
  engine : Engine,
  credential_id : @types.CredentialId,
  now_ms : Int64,
) -> Unit {
  engine.lifecycle.freeze(credential_id, now_ms) catch {
    _ => abort("测试准备失败：冻结凭证 " + credential_id.text())
  }
}

///|
/// 事件流里是否存在包含指定文案的消息（断言用）。
fn wb_has_text(events : Array[@types.EngineEvent], needle : String) -> Bool {
  for event in events {
    if event is @types.EngineEvent::MessageShown(_, text) &&
      text.contains(needle) {
      return true
    }
  }
  false
}

///|
/// 事件流里是否有待人工事件（断言用）。
fn wb_has_await(events : Array[@types.EngineEvent]) -> Bool {
  for event in events {
    if event is @types.EngineEvent::AwaitHuman(_, _) {
      return true
    }
  }
  false
}

///|
/// 取首条消息文案（拒绝路径断言用；角色断言在用例内进行，
/// 因为 assert 带错误类型，不能放进无错误签名的辅助函数）。
fn wb_first_alert(events : Array[@types.EngineEvent]) -> String {
  match events[0] {
    @types.EngineEvent::MessageShown(_, text) => text
    _ => abort("拒绝路径应产生告警消息")
  }
}

///|
/// 构造一条人工通道报文（未签名，供各用例按需签名/直接送准入）。
fn wb_human_message(
  msg_id : String,
  msg_type : @types.MsgType,
  timestamp_ms : Int64,
  seq : Int64,
  session_nonce : String,
) -> @messaging.Message {
  @messaging.new_message(
    msg_id=@types.MsgId(msg_id),
    task_id=@types.TaskId("t-1"),
    session_id=@types.SessionId("s-human"),
    group_id=@types.GroupId("g-1"),
    sender_id=@types.AgentId("human"),
    sender_identity_code="G185-HUMAN",
    receiver=@types.AgentId("a-orchestrator"),
    role=@types.MsgRole::Human,
    msg_type~,
    collab_type=@types.CollabType::FreeDiscuss,
    converge_status=@types.ConvergeStatus::DISCUSSING,
    timestamp_ms~,
    seq~,
    payload="批准，继续执行",
    session_nonce~,
  )
}

///|
/// 防重放接线：同一条人工指令重发第二次必须被拒。
/// 此前只验签——签名正确、seq 重复的报文会被当成有效指令再执行一次。
test "wb_human_op_replay_rejected_on_production_path" {
  let engine = Engine::new(1_700_000_000_000L)
  let op = engine.signed_human_op(
    @types.MsgType::HUMAN_APPROVE,
    @types.GroupId("g-1"),
    @types.TaskId("t-1"),
    "批准，继续执行",
  )
  let first : Array[@types.EngineEvent] = []
  assert_true(engine.record_human_op(first, op))
  assert_eq(engine.human_operations().length(), 1)
  // 原封不动再发一次：seq 未递增 → 重放
  let replay : Array[@types.EngineEvent] = []
  assert_false(engine.record_human_op(replay, op))
  assert_eq(engine.human_operations().length(), 1)
  let text = wb_first_alert(replay)
  match replay[0] {
    @types.EngineEvent::MessageShown(role, _) =>
      assert_true(role == @types.MsgRole::Alert)
    _ => abort("重放拒绝应为告警消息")
  }
  assert_true(text.contains("人工操作准入拒绝"))
  assert_true(text.contains("重放"))
}

///|
/// 时钟越界：签名正确但时间戳过旧的人工指令不得执行（FR-020 新鲜度）。
test "wb_human_op_stale_timestamp_rejected" {
  let now = 1_700_000_000_000L
  let engine = Engine::new(now)
  let stale = wb_human_message(
    "human-stale",
    @types.MsgType::HUMAN_APPROVE,
    now - 60_000L,
    0L,
    HUMAN_SESSION_NONCE,
  )
  let signed = @messaging.sign_message(engine.op_suite, human_seed(), stale)
  let events : Array[@types.EngineEvent] = []
  assert_false(engine.record_human_op(events, signed))
  assert_eq(engine.human_operations().length(), 0)
  let text = wb_first_alert(events)
  assert_true(text.contains("重放拒绝"))
  assert_true(text.contains("timestamp"))
}

///|
/// 会话随机数绑定：跨会话重放（随机数不符）必须被拒。
test "wb_human_op_cross_session_nonce_rejected" {
  let now = 1_700_000_000_000L
  let engine = Engine::new(now)
  let foreign = wb_human_message(
    "human-foreign",
    @types.MsgType::HUMAN_APPROVE,
    now,
    0L,
    "nonce-other-session",
  )
  let signed = @messaging.sign_message(engine.op_suite, human_seed(), foreign)
  let events : Array[@types.EngineEvent] = []
  assert_false(engine.record_human_op(events, signed))
  let text = wb_first_alert(events)
  assert_true(text.contains("session nonce mismatch"))
}

///|
/// 套件策略（FR-022）：L3 高风险操作不得使用 LEGACY 套件——
/// 契约进入准入链后，降级不再是「文档约定」，而是被拒绝的调用。
test "wb_admission_rejects_legacy_suite_for_high_risk" {
  let now = 1_700_000_000_000L
  let engine = Engine::new(now)
  let message = wb_human_message(
    "human-legacy",
    @types.MsgType::HUMAN_APPROVE,
    now,
    0L,
    HUMAN_SESSION_NONCE,
  )
  let legacy : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let public_key = legacy.public_key(human_seed())
  let verdict = engine.admit_message(
    legacy,
    public_key,
    @crypto.RiskLevel::L3,
    message,
  )
  match verdict {
    Err(AdmissionReject::SuitePolicy(reason)) => {
      assert_true(reason.contains("禁止降级"))
      assert_true(reason.contains("HYBRID_1"))
    }
    Ok(_) => abort("L3 高风险操作必须拒绝 LEGACY 套件")
    Err(_) => abort("拒绝原因应归为套件策略")
  }
}

///|
/// 凭证状态接线（SC-006）：冻结凭证的 Agent 发报必须被拒，
/// 且拒绝发生在验签之前（先判状态、后算签名，成本从低到高）。
test "wb_frozen_credential_sender_blocked_at_admission" {
  let now = 1_700_000_000_000L
  let engine = Engine::new(now)
  let _ = engine.execute(submit("/register a-1 文档Agent 写技术文档"))
  let credential_id = wb_credential_of(engine, "a-1")
  wb_freeze(engine, credential_id, now)
  let forged = @messaging.new_message(
    msg_id=@types.MsgId("a-1-hb"),
    task_id=@types.TaskId("t-1"),
    session_id=@types.SessionId("s-1"),
    group_id=@types.GroupId("g-1"),
    sender_id=@types.AgentId("a-1"),
    sender_identity_code="G185-AG-demo",
    receiver=@types.AgentId("a-orchestrator"),
    role=@types.MsgRole::BusinessAgent,
    msg_type=@types.MsgType::HEARTBEAT,
    collab_type=@types.CollabType::FreeDiscuss,
    converge_status=@types.ConvergeStatus::DISCUSSING,
    timestamp_ms=now,
    seq=0L,
    payload="心跳",
    session_nonce=HUMAN_SESSION_NONCE,
  )
  let verdict = engine.admit_message(
    engine.suite,
    b"",
    @crypto.RiskLevel::L1,
    forged,
  )
  match verdict {
    Err(AdmissionReject::CredentialBlocked(reason)) =>
      assert_true(reason.contains("frozen"))
    Ok(_) => abort("冻结凭证的 Agent 不得通过准入")
    Err(_) => abort("拒绝原因应归为凭据状态")
  }
}

///|
/// 调度准入：冻结凭证的 Agent 仍在注册表在线，但不得被调度——
/// 经真实执行入口（Engine::execute 自然语言任务）验证，
/// 失败逐级上报到等待人工，而不是照常产出结果。
test "wb_frozen_credential_agent_not_schedulable" {
  let now = 1_700_000_000_000L
  let engine = Engine::new(now)
  let _ = engine.execute(submit("/register a-1 文档Agent 写技术文档"))
  let credential_id = wb_credential_of(engine, "a-1")
  wb_freeze(engine, credential_id, now)
  let events = engine.execute(submit("写技术文档"))
  assert_true(wb_has_text(events, "凭据不允许调度"))
  assert_true(wb_has_await(events))
}

///|
/// 映射表与文案（策略真值来源，错一格就是安全口径错）：
/// 风险映射决定套件下限，套件映射决定策略判定，拒绝文案决定可追溯性。
test "wb_suite_mapping_and_risk_labels" {
  assert_true(
    AdmissionReject::SuitePolicy("策略原因").text().contains("策略原因"),
  )
  assert_true(
    AdmissionReject::CredentialBlocked("凭证原因")
    .text()
    .contains("凭证原因"),
  )
  assert_true(
    AdmissionReject::ReplayOrForgery("重放原因")
    .text()
    .contains("重放原因"),
  )
  // 风险等级：批准/强制升级 L3，组内插话 L2，其余保守 L3
  assert_true(
    human_op_risk(@types.MsgType::HUMAN_APPROVE) == @crypto.RiskLevel::L3,
  )
  assert_true(human_op_risk(@types.MsgType::ESCALATE) == @crypto.RiskLevel::L3)
  assert_true(
    human_op_risk(@types.MsgType::GROUP_CHAT) == @crypto.RiskLevel::L2,
  )
  assert_true(human_op_risk(@types.MsgType::HEARTBEAT) == @crypto.RiskLevel::L3)
  let engine = Engine::new(0L)
  let message = wb_human_message(
    "human-suite",
    @types.MsgType::HUMAN_APPROVE,
    0L,
    0L,
    HUMAN_SESSION_NONCE,
  )
  // PQ_ONLY_1 在 L3 合规：策略放行，落到验签（占位签名）失败
  let pq : &@crypto.CryptoSuite = @crypto.pq_only_suite()
  match engine.admit_message(pq, b"", @crypto.RiskLevel::L3, message) {
    Err(AdmissionReject::ReplayOrForgery(_)) => ()
    _ => abort("PQ_ONLY_1 应通过套件策略、在验签段被拒")
  }
  // ARCHIVE 在 L3 不合规：归档套件不是抗伪造签名套件
  let archive : &@crypto.CryptoSuite = @crypto.archive_suite(
    @crypto.sha256(b"wb-archive-key"),
  )
  match engine.admit_message(archive, b"", @crypto.RiskLevel::L3, message) {
    Err(AdmissionReject::SuitePolicy(_)) => ()
    _ => abort("ARCHIVE 套件不得用于 L3 高风险操作")
  }
}

///|
/// 旧快照兼容（D7 迁移口径）：凭证体系落盘之前生成的快照没有 credentials，
/// 恢复后不得因此把全部历史 Agent 判为「不可调度」——否则升级一次就全瘫。
test "wb_legacy_snapshot_without_credentials_still_schedulable" {
  let mem = @types.MemStorage::new()
  let engine = Engine::new(1_000L)
  engine.attach_storage(mem)
  let _ = engine.execute(submit("/register a-1 文档Agent 写技术文档"))
  let entry = engine.registry.find(@types.AgentId("a-1")) catch {
    _ => abort("测试准备失败：注册后应可查到条目")
  }
  // 手工写入旧版快照：只有 entries，没有 credentials 键
  let port : &@types.StoragePort = mem
  port.save(
    @types.NS_REGISTRY,
    SNAPSHOT_KEY,
    @json.to_json(PersistedRegistry::{ entries: [entry], credentials: None, }),
  )
  let restarted = Engine::new(2_000L)
  restarted.attach_storage(mem)
  let _ = restarted.restore()
  assert_true(
    restarted.lifecycle.status_of(entry.summary.credential_id) is None,
  )
  // 旧快照口径下仍可调度（未登记 ≠ 已吊销）
  let events = restarted.execute(submit("写技术文档"))
  assert_true(wb_has_text(events, "任务完成："))
}

///|
/// 嵌套子计划的凭据准入：外层参与者合法、子计划参与者被冻结 → 整体拒绝，
/// 不能因为「外层过了」就把子计划里的冻结 Agent 放进去执行。
test "wb_nested_subplan_credential_blocked" {
  let engine = Engine::new(1_000L)
  let _ = engine.execute(submit("/register a-1 文档Agent 写技术文档"))
  wb_freeze(engine, wb_credential_of(engine, "a-1"), 1_000L)
  let root = engine.tasks.create_root("嵌套任务")
  let leaf : @types.CollabPlan = {
    task_id: root.task_id,
    collab_type: @types.CollabType::Pipeline,
    participants: [@types.AgentId("a-1")],
    leader: None,
    speaking_policy: @types.SpeakingPolicy::Auto,
    max_rounds: 3,
    timeout_ms: 1_000L,
    disagreement_threshold: 1,
    sub_plans: [],
  }
  let outer : @types.CollabPlan = {
    ..leaf,
    collab_type: @types.CollabType::NestedGroup,
    sub_plans: [leaf],
  }
  let events : Array[@types.EngineEvent] = []
  match engine.execute_plan(events, root, outer) {
    Err(reason) => assert_true(reason.contains("凭据不允许调度"))
    Ok(_) => abort("子计划内的冻结凭证参与者必须被拒绝")
  }
}

///|
/// 刷新页面后冻结/吊销状态归零，准入链一恢复就形同虚设。
/// 本用例：冻结 → 落盘 → 新引擎恢复 → 状态仍为 Frozen 且不可调度。
test "wb_credential_state_survives_restore" {
  let mem = @types.MemStorage::new()
  let engine = Engine::new(1_000L)
  engine.attach_storage(mem)
  let _ = engine.execute(submit("/register a-1 文档Agent 写技术文档"))
  let credential_id = wb_credential_of(engine, "a-1")
  wb_freeze(engine, credential_id, 1_000L)
  // 快照落盘（execute 末尾已静默落盘，此处显式再拍一次，语义更直白）
  engine.persist_snapshot()
  let restarted = Engine::new(2_000L)
  restarted.attach_storage(mem)
  let _ = restarted.restore()
  assert_true(
    restarted.lifecycle.status_of(credential_id) ==
    Some(@types.CredentialStatus::Frozen),
  )
  let events = restarted.execute(submit("写技术文档"))
  assert_true(wb_has_text(events, "凭据不允许调度"))
  assert_true(wb_has_await(events))
}

///|
/// FR-022 审计归档套件（最后一个 D2 契约）：`enforce_audit_suite` 此前没有真实判定点。
/// 判定点落在「从存储恢复审计链」——套件声明来自可改写的快照，
/// 声明成 LEGACY 的链一律拒绝恢复，否则签名链可被换壳绕过。
test "wb_audit_snapshot_with_non_archive_suite_rejected" {
  let mem = @types.MemStorage::new()
  let engine = Engine::new(1_000L)
  engine.attach_storage(mem)
  let _ = engine.execute(submit("/register a-1 文档Agent 写技术文档"))
  let records = engine.audit.all()
  assert_true(records.length() > 1)
  let port : &@types.StoragePort = mem
  port.save(
    @types.NS_AUDIT,
    SNAPSHOT_KEY,
    @json.to_json(PersistedAudit::{ records, suite: Some("LEGACY"), }),
  )
  let restarted = Engine::new(2_000L)
  restarted.attach_storage(mem)
  let events = restarted.restore()
  assert_true(wb_has_text(events, "套件不合规"))
  // 拒绝恢复：链回到创世态，不把不合规记录当成权威历史
  assert_eq(restarted.audit.all().length(), 1)
}
