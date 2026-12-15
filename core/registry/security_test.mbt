///|
// T015 安全集成测试（跨 registry/messaging/crypto，US-5 AC2/3/4）：
//   篡改/伪造签名消息拒绝并告警留痕、同 seq 重放识别拒绝、
//   冻结/吊销凭证消息拒绝（吊销后注册表状态同步）。
// 注：本文件置于 core/registry 而非任务原文的 core/messaging——
//   依赖方向为 registry → messaging（messaging 不能反向 import registry），
//   跨三包集成测试在 registry 侧收口；messaging 单包安全行为已在
//   messaging_test.mbt（T006）覆盖，本文件做全链路串联。

///|
/// 构造注册 + 签发完成的测试环境：注册表 / 生命周期 / 凭证三元组。
fn security_env(
  suite : &@crypto.CryptoSuite,
  agent_text : String,
) -> (
  @registry.Registry,
  @registry.CredentialLifecycle,
  @registry.IssuedCredential,
) raise {
  let registry = @registry.Registry::new()
  let lifecycle = @registry.CredentialLifecycle::new()
  let (issued, register_msg) = @registry.build_credential_register(
    suite,
    @types.AgentId(agent_text),
    "Sec Agent",
    "business",
    [@types.Capability("doc")],
    "apo://agent/" + agent_text,
    1_000L,
    1L,
  )
  let _ = registry.handle_register(suite, register_msg)
  lifecycle.track(issued)
  (registry, lifecycle, issued)
}

///|
/// 篡改签名消息拒绝：签名后改载荷 → 验签失败、接收管线 SignatureMismatch 告警（AC2）。
test "tampered_message_rejected_with_alert" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let (registry, _, issued) = security_env(suite, "agent-tamper") catch {
    _ => abort("env failed")
  }
  // 以注册表内真实公钥为验签基准
  let entry = registry.find(@types.AgentId("agent-tamper")) catch {
    _ => abort("registered entry missing")
  }
  let signed = @messaging.sign_message(
    suite,
    issued.seed,
    @messaging.new_message(
      msg_id=@types.MsgId("sec-1"),
      task_id=@types.TaskId("t-sec"),
      session_id=@types.SessionId("s-sec"),
      group_id=@types.GroupId("g-sec"),
      sender_id=@types.AgentId("agent-tamper"),
      sender_identity_code=issued.credential.identity_code,
      receiver=@types.AgentId("a-orchestrator"),
      role=@types.MsgRole::BusinessAgent,
      msg_type=@types.MsgType::GROUP_CHAT,
      collab_type=@types.CollabType::FreeDiscuss,
      converge_status=@types.ConvergeStatus::DISCUSSING,
      timestamp_ms=2_000L,
      seq=1L,
      payload="trusted content",
      session_nonce="nonce-sec",
    ),
  )
  // 原文验签通过
  assert_true(@messaging.verify_message(suite, entry.public_key, signed))
  // 篡改载荷 → 验签失败 + 管线拒绝（SignatureMismatch，供告警留痕）
  let tampered = { ..signed, payload: "injected malicious content", }
  assert_false(@messaging.verify_message(suite, entry.public_key, tampered))
  let ctx = @messaging.new_replay_context(
    session_nonce="nonce-sec",
    last_seq=0L,
    now_ms=2_000L,
    max_clock_skew_ms=@messaging.DEFAULT_MAX_CLOCK_SKEW_MS,
  )
  let r = Ok(
    @messaging.validate_message(suite, entry.public_key, ctx, tampered),
  ) catch {
    e => Err(e)
  }
  assert_true(r is Err(@types.VerifyError::SignatureMismatch(_)))
}

///|
/// 伪造签名拒绝：攻击者用自己的密钥签名冒充他人 → 验签失败（AC2）。
test "forged_message_rejected_with_alert" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let (registry, _, issued) = security_env(suite, "agent-victim") catch {
    _ => abort("env failed")
  }
  let entry = registry.find(@types.AgentId("agent-victim")) catch {
    _ => abort("registered entry missing")
  }
  // 攻击者密钥签名，报文冒用受害者身份
  let attacker_seed = suite.generate_key(b"apo-t015-attacker")
  let forged = @messaging.sign_message(
    suite,
    attacker_seed,
    @messaging.new_message(
      msg_id=@types.MsgId("sec-forged"),
      task_id=@types.TaskId("t-sec"),
      session_id=@types.SessionId("s-sec"),
      group_id=@types.GroupId("g-sec"),
      sender_id=@types.AgentId("agent-victim"),
      sender_identity_code=issued.credential.identity_code,
      receiver=@types.AgentId("a-orchestrator"),
      role=@types.MsgRole::BusinessAgent,
      msg_type=@types.MsgType::GROUP_CHAT,
      collab_type=@types.CollabType::FreeDiscuss,
      converge_status=@types.ConvergeStatus::DISCUSSING,
      timestamp_ms=2_000L,
      seq=1L,
      payload="i am (not) the victim",
      session_nonce="nonce-sec",
    ),
  )
  assert_false(@messaging.verify_message(suite, entry.public_key, forged))
  let ctx = @messaging.new_replay_context(
    session_nonce="nonce-sec",
    last_seq=0L,
    now_ms=2_000L,
    max_clock_skew_ms=@messaging.DEFAULT_MAX_CLOCK_SKEW_MS,
  )
  let r = Ok(@messaging.validate_message(suite, entry.public_key, ctx, forged)) catch {
    e => Err(e)
  }
  assert_true(r is Err(@types.VerifyError::SignatureMismatch(_)))
}

///|
/// 同 seq 重放识别拒绝：已见序列号再次送达 → ReplayDetected（AC3）。
test "replayed_sequence_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let (registry, _, issued) = security_env(suite, "agent-replay") catch {
    _ => abort("env failed")
  }
  let entry = registry.find(@types.AgentId("agent-replay")) catch {
    _ => abort("registered entry missing")
  }
  let signed = @messaging.sign_message(
    suite,
    issued.seed,
    @messaging.new_message(
      msg_id=@types.MsgId("sec-replay"),
      task_id=@types.TaskId("t-sec"),
      session_id=@types.SessionId("s-sec"),
      group_id=@types.GroupId("g-sec"),
      sender_id=@types.AgentId("agent-replay"),
      sender_identity_code=issued.credential.identity_code,
      receiver=@types.AgentId("a-orchestrator"),
      role=@types.MsgRole::BusinessAgent,
      msg_type=@types.MsgType::GROUP_CHAT,
      collab_type=@types.CollabType::FreeDiscuss,
      converge_status=@types.ConvergeStatus::DISCUSSING,
      timestamp_ms=2_000L,
      seq=7L,
      payload="original delivery",
      session_nonce="nonce-sec",
    ),
  )
  // 首次送达（last_seq=6 < 7）：通过
  let ctx_first = @messaging.new_replay_context(
    session_nonce="nonce-sec",
    last_seq=6L,
    now_ms=2_000L,
    max_clock_skew_ms=@messaging.DEFAULT_MAX_CLOCK_SKEW_MS,
  )
  let _ = @messaging.validate_message(
    suite,
    entry.public_key,
    ctx_first,
    signed,
  ) catch {
    _ => abort("first delivery should pass")
  }
  // 重放（last_seq 已到 7，同 seq 再来）：ReplayDetected 拒绝
  let ctx_replay = @messaging.new_replay_context(
    session_nonce="nonce-sec",
    last_seq=7L,
    now_ms=3_000L,
    max_clock_skew_ms=@messaging.DEFAULT_MAX_CLOCK_SKEW_MS,
  )
  let r = Ok(
    @messaging.validate_message(suite, entry.public_key, ctx_replay, signed),
  ) catch {
    e => Err(e)
  }
  assert_true(r is Err(@types.VerifyError::ReplayDetected(_)))
}

///|
/// 冻结凭证消息拒绝：生命周期冻结 → 验证门在处理前拦截（AC4 变体）。
test "frozen_credential_message_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let (registry, lifecycle, issued) = security_env(suite, "agent-frozen") catch {
    _ => abort("env failed")
  }
  // 冻结前：验证门放行
  assert_true(
    lifecycle.verify_allowed(issued.credential.credential_id) is Ok(_),
  )
  // 冻结：后续该凭证消息全部拒绝（CredentialRevoked，供告警留痕）
  lifecycle.freeze(issued.credential.credential_id, 2_000L)
  let gate = lifecycle.verify_allowed(issued.credential.credential_id)
  assert_true(gate is Err(@types.VerifyError::CredentialRevoked(_)))
  // 注册表条目仍在（冻结 ≠ 注销），但引擎侧验证门先行拦截
  assert_true(registry.contains(@types.AgentId("agent-frozen")))
}

///|
/// 吊销凭证消息拒绝：吊销 + 注册表同步注销 → 验签立即失败（AC4）。
test "revoked_credential_message_rejected_with_sync" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let (registry, lifecycle, issued) = security_env(suite, "agent-revoked") catch {
    _ => abort("env failed")
  }
  let beat_unsigned = @messaging.new_message(
    msg_id=@types.MsgId("sec-revoked-beat"),
    task_id=@types.TaskId("t-sec"),
    session_id=@types.SessionId("s-sec"),
    group_id=@types.GroupId("g-sec"),
    sender_id=@types.AgentId("agent-revoked"),
    sender_identity_code=issued.credential.identity_code,
    receiver=@types.AgentId("a-orchestrator"),
    role=@types.MsgRole::System,
    msg_type=@types.MsgType::HEARTBEAT,
    collab_type=@types.CollabType::FreeDiscuss,
    converge_status=@types.ConvergeStatus::DISCUSSING,
    timestamp_ms=2_000L,
    seq=2L,
    payload="beat",
    session_nonce="nonce-sec",
  )
  let beat = @messaging.sign_message(suite, issued.seed, beat_unsigned)
  // 吊销前：心跳通过
  let _ = registry.handle_heartbeat(suite, beat, 2_000L) catch {
    _ => abort("heartbeat should pass before revoke")
  }
  // 吊销 + 同步：凭证拒绝 + 表项注销
  lifecycle.revoke_and_sync(
    registry,
    @types.AgentId("agent-revoked"),
    issued.credential.credential_id,
    3_000L,
  )
  assert_true(
    lifecycle.verify_allowed(issued.credential.credential_id)
    is Err(@types.VerifyError::CredentialRevoked(_)),
  )
  assert_false(registry.contains(@types.AgentId("agent-revoked")))
  // 吊销后：同凭证消息验签立即失败（AgentNotFound）
  let r = Ok(registry.handle_heartbeat(suite, beat, 4_000L)) catch {
    e => Err(e)
  }
  assert_true(r is Err(@types.RegistryError::AgentNotFound(_)))
}
