// T003 黑盒测试：Json 往返与错误族（tasks.md 要求）。
// 实体往返覆盖任务（FR-012）、公共报文（FR-018）、十种消息类型（FR-019）；
// 全部用例在 native 下运行、不触碰浏览器 API（SC-010 / FR-028）。
// 通过 @types. 限定引用被测包符号（避免 test_unqualified_package 警告）。

///|
fn[T : FromJson + ToJson] roundtrip(x : T) -> T raise @json.JsonDecodeError {
  @json.from_json(@json.to_json(x))
}

///|
fn registry_fail(mode : Int32) -> @types.AgentId raise @types.RegistryError {
  match mode {
    0 => raise @types.RegistryError::DuplicateRegistration("agent-1")
    1 => raise @types.RegistryError::AgentNotFound("agent-2")
    _ => raise @types.RegistryError::SignFailure("sign boom")
  }
}

///|
fn task_fail(mode : Int32) -> @types.TaskId raise @types.TaskError {
  match mode {
    0 => raise @types.TaskError::IllegalTransition("WORKING->COMPLETED")
    _ => raise @types.TaskError::TaskNotFound("task-404")
  }
}

///|
fn collab_fail(mode : Int32) -> @types.GroupId raise @types.CollabError {
  match mode {
    0 => raise @types.CollabError::RoundLimitExceeded("round 10/10")
    1 => raise @types.CollabError::Deadlock("no convergence")
    _ => raise @types.CollabError::Timeout("30s elapsed")
  }
}

///|
fn verify_fail(mode : Int32) -> @types.MsgId raise @types.VerifyError {
  match mode {
    0 => raise @types.VerifyError::SignatureMismatch("bad sig")
    1 => raise @types.VerifyError::ReplayDetected("seq=42 replayed")
    _ => raise @types.VerifyError::CredentialRevoked("cred-9")
  }
}

///|
fn llm_fail(mode : Int32) -> @types.TaskId raise @types.LlmError {
  match mode {
    0 => raise @types.LlmError::NetworkFailure("conn refused")
    1 => raise @types.LlmError::ParseFailure("not json")
    _ => raise @types.LlmError::Timeout("llm 60s")
  }
}

///|
test "id_roundtrip_and_eq" {
  let ids : Array[String] = ["a", "任务-1", "G185-AG-0001"]
  for s in ids {
    let id = @types.AgentId(s)
    let back = roundtrip(id)
    assert_eq(back, id)
    assert_eq(back.text(), s)
    let tid = @types.TaskId(s)
    assert_eq(roundtrip(tid), tid)
    let gid = @types.GroupId(s)
    assert_eq(roundtrip(gid), gid)
    let sid = @types.SessionId(s)
    assert_eq(roundtrip(sid), sid)
    let mid = @types.MsgId(s)
    assert_eq(roundtrip(mid), mid)
    let cid = @types.CredentialId(s)
    assert_eq(roundtrip(cid), cid)
  }
  // ID 作 Map 键（Hash + Eq）
  let m : Map[@types.AgentId, Int32] = Map([])
  m.set(@types.AgentId("a"), 1)
  assert_eq(m.get(@types.AgentId("a")), Some(1))
  // 不同 ID 类型互不相等（编译期已由类型隔离，此处仅验证同类型相等语义）
  assert_true(@types.AgentId("x") != @types.AgentId("y"))
}

///|
test "capability_match_semantics" {
  let caps = [@types.Capability("math"), @types.Capability("code")]
  assert_true(capabilities_match_proxy(caps, [@types.Capability("math")]))
  assert_true(
    capabilities_match_proxy(caps, [
      @types.Capability("code"),
      @types.Capability("art"),
    ]),
  )
  assert_false(capabilities_match_proxy(caps, [@types.Capability("art")]))
  let tag = @types.Capability("写作")
  assert_eq(roundtrip(tag), tag)
  assert_eq(tag.text(), "写作")
}

///|
fn capabilities_match_proxy(
  a : Array[@types.Capability],
  b : Array[@types.Capability],
) -> Bool {
  @types.capabilities_match(a, b)
}

///|
test "enum_roundtrip_all_variants" {
  // TaskStatus 十三态
  let statuses = [
    @types.TaskStatus::INIT,
    @types.TaskStatus::PLANNING,
    @types.TaskStatus::CREATE_GROUP,
    @types.TaskStatus::WORKING,
    @types.TaskStatus::CONVERGED,
    @types.TaskStatus::AGGREGATE,
    @types.TaskStatus::COMPLETED,
    @types.TaskStatus::CONFLICT_ESCALATE,
    @types.TaskStatus::ESCALATE_TO_TOP,
    @types.TaskStatus::WAIT_HUMAN,
    @types.TaskStatus::HUMAN_RESOLVED,
    @types.TaskStatus::ABORTED,
    @types.TaskStatus::AUDIT_PERSIST,
  ]
  assert_eq(statuses.length(), 13)
  for s in statuses {
    assert_eq(roundtrip(s), s)
  }
  // MsgType 十种
  let msg_types = [
    @types.MsgType::REGISTER,
    @types.MsgType::HEARTBEAT,
    @types.MsgType::UNREGISTER,
    @types.MsgType::TASK_ASSIGN,
    @types.MsgType::GROUP_CHAT,
    @types.MsgType::RESPONSE,
    @types.MsgType::ESCALATE,
    @types.MsgType::HUMAN_REQUEST,
    @types.MsgType::HUMAN_APPROVE,
    @types.MsgType::AUDIT_LOG,
  ]
  assert_eq(msg_types.length(), 10)
  for t in msg_types {
    assert_eq(roundtrip(t), t)
  }
  // MsgRole 六类
  let roles = [
    @types.MsgRole::System,
    @types.MsgRole::Orchestrator,
    @types.MsgRole::BusinessAgent,
    @types.MsgRole::Discussion,
    @types.MsgRole::Alert,
    @types.MsgRole::Human,
  ]
  assert_eq(roles.length(), 6)
  for r in roles {
    assert_eq(roundtrip(r), r)
  }
  // 其余枚举
  let suites = [
    @types.CipherSuite::LEGACY,
    @types.CipherSuite::HYBRID_1,
    @types.CipherSuite::PQ_ONLY_1,
    @types.CipherSuite::ARCHIVE,
  ]
  assert_eq(suites.length(), 4)
  for s in suites {
    assert_eq(roundtrip(s), s)
  }
  assert_eq(roundtrip(@types.OnlineStatus::Online), @types.OnlineStatus::Online)
  assert_eq(
    roundtrip(@types.OnlineStatus::Offline),
    @types.OnlineStatus::Offline,
  )
  assert_eq(
    roundtrip(@types.OnlineStatus::Revoked),
    @types.OnlineStatus::Revoked,
  )
  assert_eq(
    roundtrip(@types.CredentialStatus::Issued),
    @types.CredentialStatus::Issued,
  )
  assert_eq(
    roundtrip(@types.CredentialStatus::Updated),
    @types.CredentialStatus::Updated,
  )
  assert_eq(
    roundtrip(@types.CredentialStatus::Frozen),
    @types.CredentialStatus::Frozen,
  )
  assert_eq(
    roundtrip(@types.CredentialStatus::Revoked),
    @types.CredentialStatus::Revoked,
  )
  assert_eq(roundtrip(@types.CollabType::Pipeline), @types.CollabType::Pipeline)
  assert_eq(
    roundtrip(@types.CollabType::LeaderSlave),
    @types.CollabType::LeaderSlave,
  )
  assert_eq(
    roundtrip(@types.CollabType::FreeDiscuss),
    @types.CollabType::FreeDiscuss,
  )
  assert_eq(
    roundtrip(@types.CollabType::NestedGroup),
    @types.CollabType::NestedGroup,
  )
  assert_eq(roundtrip(@types.SpeakingPolicy::Auto), @types.SpeakingPolicy::Auto)
  assert_eq(
    roundtrip(@types.SpeakingPolicy::RoundRobin),
    @types.SpeakingPolicy::RoundRobin,
  )
  assert_eq(
    roundtrip(@types.ConvergeStatus::DISCUSSING),
    @types.ConvergeStatus::DISCUSSING,
  )
  assert_eq(
    roundtrip(@types.ConvergeStatus::AGREED),
    @types.ConvergeStatus::AGREED,
  )
  assert_eq(
    roundtrip(@types.ConvergeStatus::DEADLOCK),
    @types.ConvergeStatus::DEADLOCK,
  )
}

///|
test "enum_json_name_fidelity" {
  // 枚举 JSON 序列化保持构造器名（持久化格式稳定）
  let j = @json.to_json(@types.TaskStatus::WAIT_HUMAN)
  assert_eq(j.stringify(), "\"WAIT_HUMAN\"")
  let j2 = @json.to_json(@types.CipherSuite::PQ_ONLY_1)
  assert_eq(j2.stringify(), "\"PQ_ONLY_1\"")
  let j3 = @json.to_json(@types.MsgType::HUMAN_APPROVE)
  assert_eq(j3.stringify(), "\"HUMAN_APPROVE\"")
  let j4 = @json.to_json(@types.MsgRole::BusinessAgent)
  assert_eq(j4.stringify(), "\"BusinessAgent\"")
}

///|
test "collab_type_symbol" {
  assert_eq(@types.collab_type_symbol(@types.CollabType::Pipeline), "|>")
  assert_eq(@types.collab_type_symbol(@types.CollabType::LeaderSlave), "<=")
  assert_eq(@types.collab_type_symbol(@types.CollabType::FreeDiscuss), "|")
  assert_eq(@types.collab_type_symbol(@types.CollabType::NestedGroup), "[=]")
}

///|
test "agent_summary_roundtrip" {
  let e : @types.AgentSummary = {
    agent_id: @types.AgentId("agent-1"),
    name: "文档助手",
    agent_type: "doc-agent",
    online: @types.OnlineStatus::Online,
    last_heartbeat_ms: 1733300000000L,
    capabilities: [@types.Capability("写作"), @types.Capability("总结")],
    identity_code: "G185-AG-0001",
    credential_id: @types.CredentialId("cred-1"),
    endpoint: "builtin://doc-agent",
  }
  let back = roundtrip(e)
  assert_eq(back, e)
  assert_eq(back.agent_id.text(), "agent-1")
  assert_eq(back.capabilities.length(), 2)
}

///|
test "agent_credential_roundtrip" {
  let e : @types.AgentCredential = {
    identity_code: "G185-AG-0001",
    credential_id: @types.CredentialId("cred-1"),
    suite: @types.CipherSuite::HYBRID_1,
    status: @types.CredentialStatus::Issued,
    issued_at_ms: 1733200000000L,
    updated_at_ms: 1733200000000L,
  }
  assert_eq(roundtrip(e), e)
}

///|
test "collab_plan_roundtrip_and_depth" {
  // 三层嵌套：depth = 3（≤ MAX_PLAN_DEPTH）
  let leaf : @types.CollabPlan = {
    task_id: @types.TaskId("t-3"),
    collab_type: @types.CollabType::FreeDiscuss,
    participants: [@types.AgentId("agent-2"), @types.AgentId("agent-3")],
    leader: None,
    speaking_policy: @types.SpeakingPolicy::Auto,
    max_rounds: 5,
    timeout_ms: 30000L,
    disagreement_threshold: 2,
    sub_plans: [],
  }
  let mid : @types.CollabPlan = {
    task_id: @types.TaskId("t-2"),
    collab_type: @types.CollabType::LeaderSlave,
    participants: [@types.AgentId("agent-1"), @types.AgentId("agent-2")],
    leader: Some(@types.AgentId("agent-1")),
    speaking_policy: @types.SpeakingPolicy::RoundRobin,
    max_rounds: 6,
    timeout_ms: 60000L,
    disagreement_threshold: 3,
    sub_plans: [leaf],
  }
  let root : @types.CollabPlan = {
    task_id: @types.TaskId("t-1"),
    collab_type: @types.CollabType::NestedGroup,
    participants: [@types.AgentId("agent-1")],
    leader: Some(@types.AgentId("agent-1")),
    speaking_policy: @types.SpeakingPolicy::Auto,
    max_rounds: 8,
    timeout_ms: 120000L,
    disagreement_threshold: 3,
    sub_plans: [mid],
  }
  assert_eq(root.depth(), 3)
  assert_eq(mid.depth(), 2)
  assert_eq(leaf.depth(), 1)
  assert_true(root.depth() <= @types.MAX_PLAN_DEPTH)
  let back = roundtrip(root)
  assert_eq(back, root)
  assert_eq(back.sub_plans[0].task_id.text(), "t-2")
}

///|
test "task_node_roundtrip" {
  let e : @types.TaskNode = {
    task_id: @types.TaskId("task-1"),
    parent_id: None,
    request: "写一份季度报告",
    status: @types.TaskStatus::CREATE_GROUP,
    plan: None,
    group_id: Some(@types.GroupId("group-1")),
    decision_refs: ["decision-1"],
    deliverable_refs: ["report.md"],
  }
  let back = roundtrip(e)
  assert_eq(back, e)
  // 子任务
  let child : @types.TaskNode = {
    task_id: @types.TaskId("task-2"),
    parent_id: Some(@types.TaskId("task-1")),
    request: "收集数据",
    status: @types.TaskStatus::WORKING,
    plan: None,
    group_id: None,
    decision_refs: [],
    deliverable_refs: [],
  }
  assert_eq(roundtrip(child), child)
}

///|
test "group_state_roundtrip" {
  let e : @types.GroupState = {
    session_id: @types.SessionId("session-1"),
    group_id: @types.GroupId("group-1"),
    member_roles: [
      (@types.AgentId("agent-1"), @types.MsgRole::BusinessAgent),
      (@types.AgentId("human-1"), @types.MsgRole::Human),
    ],
    speaking_policy: @types.SpeakingPolicy::RoundRobin,
    converge: @types.ConvergeStatus::DISCUSSING,
    session_nonce: "nonce-abc123",
    current_round: 2,
    disagreement_count: 1,
  }
  let back = roundtrip(e)
  assert_eq(back, e)
  assert_eq(back.member_roles.length(), 2)
}

///|
test "audit_record_genesis_and_roundtrip" {
  let sig : @types.SignatureBlock = {
    algorithm: "Ed25519",
    signature: b"\x01\x02\x03",
  }
  assert_eq(roundtrip(sig), sig)
  let genesis : @types.AuditRecord = {
    event_type: "GENESIS",
    timestamp_ms: 0L,
    subject_id: "system",
    content_digest: b"\xaa\xbb",
    prev_hash: @types.GENESIS_PREV_HASH,
    record_hash: b"\x11\x22",
    signature: None,
  }
  assert_true(genesis.is_genesis())
  let back = roundtrip(genesis)
  assert_eq(back, genesis)
  assert_true(back.is_genesis())
  // 非创世记录
  let next : @types.AuditRecord = {
    event_type: "REGISTER",
    timestamp_ms: 1733300000000L,
    subject_id: "agent-1",
    content_digest: b"\x01",
    prev_hash: b"\x11\x22",
    record_hash: b"\x33\x44",
    signature: Some(sig),
  }
  assert_false(next.is_genesis())
  assert_eq(roundtrip(next), next)
}

///|
test "engine_event_roundtrip_all_six" {
  let events : Array[@types.EngineEvent] = [
    @types.EngineEvent::MessageShown(
      @types.MsgRole::Orchestrator,
      "任务已创建",
    ),
    @types.EngineEvent::RegistryChanged,
    @types.EngineEvent::TaskStatusChanged(
      @types.TaskId("task-1"),
      @types.TaskStatus::WORKING,
    ),
    @types.EngineEvent::AwaitHuman(@types.TaskId("task-1"), "请审批方案 A"),
    @types.EngineEvent::AuditAppended,
    @types.EngineEvent::DegradeNotice(
      "LLM 不可用，已降级为规则模式",
    ),
  ]
  assert_eq(events.length(), 6)
  for e in events {
    assert_eq(roundtrip(e), e)
  }
  assert_true(
    events[0]
    is @types.EngineEvent::MessageShown(@types.MsgRole::Orchestrator, _),
  )
  assert_true(
    events[3] is @types.EngineEvent::AwaitHuman(_, "请审批方案 A"),
  )
}

///|
test "error_family_registry" {
  let r0 = Ok(registry_fail(0)) catch { e => Err(e) }
  assert_true(r0 is Err(@types.RegistryError::DuplicateRegistration("agent-1")))
  let r1 = Ok(registry_fail(1)) catch { e => Err(e) }
  assert_true(r1 is Err(@types.RegistryError::AgentNotFound("agent-2")))
  let r2 = Ok(registry_fail(2)) catch { e => Err(e) }
  assert_true(r2 is Err(@types.RegistryError::SignFailure("sign boom")))
}

///|
test "error_family_task" {
  let r0 = Ok(task_fail(0)) catch { e => Err(e) }
  assert_true(
    r0 is Err(@types.TaskError::IllegalTransition("WORKING->COMPLETED")),
  )
  let r1 = Ok(task_fail(1)) catch { e => Err(e) }
  assert_true(r1 is Err(@types.TaskError::TaskNotFound("task-404")))
}

///|
test "error_family_collab" {
  let r0 = Ok(collab_fail(0)) catch { e => Err(e) }
  assert_true(r0 is Err(@types.CollabError::RoundLimitExceeded("round 10/10")))
  let r1 = Ok(collab_fail(1)) catch { e => Err(e) }
  assert_true(r1 is Err(@types.CollabError::Deadlock("no convergence")))
  let r2 = Ok(collab_fail(2)) catch { e => Err(e) }
  assert_true(r2 is Err(@types.CollabError::Timeout("30s elapsed")))
}

///|
test "error_family_verify" {
  let r0 = Ok(verify_fail(0)) catch { e => Err(e) }
  assert_true(r0 is Err(@types.VerifyError::SignatureMismatch("bad sig")))
  let r1 = Ok(verify_fail(1)) catch { e => Err(e) }
  assert_true(r1 is Err(@types.VerifyError::ReplayDetected("seq=42 replayed")))
  let r2 = Ok(verify_fail(2)) catch { e => Err(e) }
  assert_true(r2 is Err(@types.VerifyError::CredentialRevoked("cred-9")))
}

///|
test "error_family_llm" {
  let r0 = Ok(llm_fail(0)) catch { e => Err(e) }
  assert_true(r0 is Err(@types.LlmError::NetworkFailure("conn refused")))
  let r1 = Ok(llm_fail(1)) catch { e => Err(e) }
  assert_true(r1 is Err(@types.LlmError::ParseFailure("not json")))
  let r2 = Ok(llm_fail(2)) catch { e => Err(e) }
  assert_true(r2 is Err(@types.LlmError::Timeout("llm 60s")))
}

///|
test "mem_storage_port_crud" {
  let mem = @types.MemStorage::new()
  let port : &@types.StoragePort = mem
  // 空
  assert_eq(port.count(@types.NS_REGISTRY), 0)
  assert_true(port.load(@types.NS_REGISTRY, "a1") is None)
  assert_true(port.list(@types.NS_REGISTRY) is [])
  // 写入（经端口）
  port.save(@types.NS_REGISTRY, "a1", @json.Json::string("agent-1"))
  port.save(@types.NS_REGISTRY, "a2", @json.Json::boolean(true))
  assert_eq(port.count(@types.NS_REGISTRY), 2)
  assert_true(
    port.load(@types.NS_REGISTRY, "a1") is Some(@json.Json::String("agent-1")),
  )
  // list
  let items = port.list(@types.NS_REGISTRY)
  assert_eq(items.length(), 2)
  // 删除
  port.delete(@types.NS_REGISTRY, "a1")
  assert_true(port.load(@types.NS_REGISTRY, "a1") is None)
  assert_eq(port.count(@types.NS_REGISTRY), 1)
  // 命名空间隔离
  port.save(@types.NS_TASKS, "a2", @json.Json::boolean(false))
  assert_eq(port.count(@types.NS_TASKS), 1)
  assert_true(port.load(@types.NS_TASKS, "a2") is Some(@json.Json::False))
  assert_true(port.load(@types.NS_TASKS, "missing") is None)
  assert_eq(port.count(@types.NS_TASKS), 1)
  // 第二个端口视图指向同一存储（trait object 共享可变性）
  let port2 : &@types.StoragePort = mem
  assert_eq(port2.count(@types.NS_TASKS), 1)
  assert_eq(port2.count(@types.NS_AUDIT), 0)
}
