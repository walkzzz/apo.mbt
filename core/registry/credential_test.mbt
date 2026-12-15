///|
// T008 集成测试：注册时凭证签发（GB/Z 185 身份码 + 凭证编号 + Ed25519 密钥对）、
// 完整注册链路（凭证 → 自签 REGISTER → 入表可见）、重复/伪造注册拒绝。

///|
const CRED_NOW_MS : Int64 = 1_700_000_000_000L

///|
/// 签发格式：身份码 `G185-AG-*`、凭证编号 `CRED-*`、状态 Issued、套件对应；
/// 同一 Agent 身份码稳定，不同时刻凭证编号不同。
test "credential_issue_format_and_determinism" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let agent = @types.AgentId("a-doc")
  let c1 = @registry.issue_credential(suite, agent, CRED_NOW_MS)
  // 身份码格式
  assert_true(c1.credential.identity_code.length() > "G185-AG-".length())
  assert_eq(c1.credential.identity_code[:8], "G185-AG-")
  // 凭证编号格式
  assert_eq(c1.credential.credential_id.text()[:5], "CRED-")
  // 状态与套件
  assert_true(c1.credential.status is @types.CredentialStatus::Issued)
  assert_true(c1.credential.suite is @types.CipherSuite::LEGACY)
  assert_eq(c1.credential.issued_at_ms, CRED_NOW_MS)
  // 同一 Agent 不同时刻：身份码稳定，凭证编号变化
  let c2 = @registry.issue_credential(suite, agent, CRED_NOW_MS + 1_000L)
  assert_eq(c2.credential.identity_code, c1.credential.identity_code)
  assert_true(!(c2.credential.credential_id == c1.credential.credential_id))
  // 公钥可从种子复现
  assert_eq(suite.public_key(c1.seed), c1.public_key)
}

///|
/// 完整链路：凭证签发 → 自签 REGISTER → handle_register 入表 → /list 可见；
/// 摘要携带身份码/凭证编号；后续以签发密钥签名的心跳通过验签。
test "full_flow_credential_register_visible" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let reg = @registry.Registry::new()
  let agent = @types.AgentId("a-doc")
  let (issued, msg) = @registry.build_credential_register(
    suite,
    agent,
    "Doc Agent",
    "business",
    [@types.Capability("doc"), @types.Capability("write")],
    "apo://agent/a-doc",
    CRED_NOW_MS,
    1L,
  )
  let registered = reg.handle_register(suite, msg) catch {
    _ => abort("credential register should succeed")
  }
  assert_eq(registered.agent_id, agent)
  assert_eq(registered.identity_code, issued.credential.identity_code)
  assert_eq(registered.credential_id, issued.credential.credential_id)
  assert_eq(reg.len(), 1)
  // /list 可见且身份字段齐全
  let listed = reg.summaries()
  assert_eq(listed[0].identity_code, issued.credential.identity_code)
  // 以签发密钥签名心跳 → 注册表按自带公钥验签通过
  let beat_unsigned = @messaging.new_message(
    msg_id=@types.MsgId("beat-1"),
    task_id=@types.TaskId("t-reg"),
    session_id=@types.SessionId("s-reg"),
    group_id=@types.GroupId("g-reg"),
    sender_id=agent,
    sender_identity_code=issued.credential.identity_code,
    receiver=@types.AgentId("a-orchestrator"),
    role=@types.MsgRole::System,
    msg_type=@types.MsgType::HEARTBEAT,
    collab_type=@types.CollabType::FreeDiscuss,
    converge_status=@types.ConvergeStatus::DISCUSSING,
    timestamp_ms=CRED_NOW_MS + 1_000L,
    seq=2L,
    payload="beat",
    session_nonce="nonce-reg",
  )
  let beat = @messaging.sign_message(suite, issued.seed, beat_unsigned)
  let refreshed = reg.handle_heartbeat(suite, beat, CRED_NOW_MS + 1_000L) catch {
    _ => abort("heartbeat with issued key should succeed")
  }
  assert_eq(refreshed.last_heartbeat_ms, CRED_NOW_MS + 1_000L)
}

///|
/// 重复注册拒绝：同 ID 二次凭证注册 → DuplicateRegistration，表不变化。
test "duplicate_credential_register_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let reg = @registry.Registry::new()
  let agent = @types.AgentId("a-doc")
  let (_, msg1) = @registry.build_credential_register(
    suite,
    agent,
    "Doc Agent",
    "business",
    [@types.Capability("doc")],
    "apo://agent/a-doc",
    CRED_NOW_MS,
    1L,
  )
  let _ = reg.handle_register(suite, msg1) catch {
    _ => abort("first register should succeed")
  }
  // 第二次（哪怕重新签发凭证）仍拒绝：ID 冲突
  let (_, msg2) = @registry.build_credential_register(
    suite,
    agent,
    "Doc Agent Again",
    "business",
    [@types.Capability("doc")],
    "apo://agent/a-doc",
    CRED_NOW_MS + 1_000L,
    2L,
  )
  let r = Ok(reg.handle_register(suite, msg2)) catch { e => Err(e) }
  assert_true(r is Err(@types.RegistryError::DuplicateRegistration(_)))
  assert_eq(reg.len(), 1)
}

///|
/// 伪造注册拒绝：报文签名钥与载荷声明公钥不符 → SignFailure，表为空。
test "forged_credential_register_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let reg = @registry.Registry::new()
  let agent = @types.AgentId("a-doc")
  // 合法签发
  let (issued, _) = @registry.build_credential_register(
    suite,
    agent,
    "Doc Agent",
    "business",
    [@types.Capability("doc")],
    "apo://agent/a-doc",
    CRED_NOW_MS,
    1L,
  )
  // 攻击者：用自己的密钥签名，但载荷冒用他人公钥与身份
  let attacker_seed = suite.generate_key(b"apo-t008-attacker")
  let payload : @registry.RegisterPayload = {
    summary: {
      agent_id: agent,
      name: "Doc Agent",
      agent_type: "business",
      online: @types.OnlineStatus::Online,
      last_heartbeat_ms: CRED_NOW_MS,
      capabilities: [@types.Capability("doc")],
      identity_code: issued.credential.identity_code,
      credential_id: issued.credential.credential_id,
      endpoint: "apo://evil/a-doc",
    },
    public_key: issued.public_key,
  }
  let unsigned = @messaging.new_message(
    msg_id=@types.MsgId("forged-1"),
    task_id=@types.TaskId("t-reg"),
    session_id=@types.SessionId("s-reg"),
    group_id=@types.GroupId("g-reg"),
    sender_id=agent,
    sender_identity_code=issued.credential.identity_code,
    receiver=@types.AgentId("a-orchestrator"),
    role=@types.MsgRole::System,
    msg_type=@types.MsgType::REGISTER,
    collab_type=@types.CollabType::FreeDiscuss,
    converge_status=@types.ConvergeStatus::DISCUSSING,
    timestamp_ms=CRED_NOW_MS,
    seq=1L,
    payload=@json.to_json(payload).stringify(),
    session_nonce="nonce-reg",
  )
  let forged = @messaging.sign_message(suite, attacker_seed, unsigned)
  let r = Ok(reg.handle_register(suite, forged)) catch { e => Err(e) }
  assert_true(r is Err(@types.RegistryError::SignFailure(_)))
  assert_eq(reg.len(), 0)
}
