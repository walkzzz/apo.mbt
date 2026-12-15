///|
// T013 黑盒测试（FR-021）：凭证全生命周期——
// 签发/更新/冻结/吊销状态机与全程留痕、非法迁移拒绝、
// 吊销后注册表状态同步（验签立即失败）、冻结/吊销凭证消息拒绝。

///|
/// 取状态（测试内便捷绑定，规避 postfix catch 链式限制）。
fn lc_status(
  lifecycle : @registry.CredentialLifecycle,
  cid : @types.CredentialId,
) -> @types.CredentialStatus {
  lifecycle.status(cid) catch {
    _ => abort("status failed")
  }
}

///|
/// 完整状态机走查：Issued → Updated → Frozen → Revoked，全程留痕。
test "lifecycle_full_trail" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let lifecycle = @registry.CredentialLifecycle::new()
  let issued = @registry.issue_credential(
    suite,
    @types.AgentId("agent-lc"),
    1_000L,
  )
  lifecycle.track(issued)
  let cid = issued.credential.credential_id
  assert_true(lc_status(lifecycle, cid) is @types.CredentialStatus::Issued)
  // 更新轮换 → Updated
  lifecycle.update(cid, 2_000L)
  assert_true(lc_status(lifecycle, cid) is @types.CredentialStatus::Updated)
  // 冻结 → Frozen
  lifecycle.freeze(cid, 3_000L)
  assert_true(lc_status(lifecycle, cid) is @types.CredentialStatus::Frozen)
  // 吊销 → Revoked（终态）
  lifecycle.revoke(cid, 4_000L)
  assert_true(lc_status(lifecycle, cid) is @types.CredentialStatus::Revoked)
  // 全程留痕：issue → update → freeze → revoke
  let trail = lifecycle.trail(cid) catch { _ => abort("trail failed") }
  assert_eq(trail.length(), 4)
  assert_eq(trail[0].action, "issue")
  assert_eq(trail[1].action, "update")
  assert_eq(trail[2].action, "freeze")
  assert_eq(trail[3].action, "revoke")
  assert_eq(trail[3].timestamp_ms, 4_000L)
}

///|
/// 非法迁移拒绝：重复入册、终态后一切迁移、重复冻结/吊销、未知凭证。
test "lifecycle_illegal_transitions_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let lifecycle = @registry.CredentialLifecycle::new()
  let issued = @registry.issue_credential(
    suite,
    @types.AgentId("agent-bad"),
    1_000L,
  )
  let cid = issued.credential.credential_id
  lifecycle.track(issued)
  // 重复入册
  let r0 = Ok(lifecycle.track(issued)) catch { e => Err(e) }
  assert_true(r0 is Err(@types.LifecycleError::IllegalTransition(_)))
  // 终态后不可迁移：吊销后更新/冻结/再吊销全部拒绝
  lifecycle.revoke(cid, 2_000L)
  let r1 = Ok(lifecycle.update(cid, 3_000L)) catch { e => Err(e) }
  assert_true(r1 is Err(@types.LifecycleError::IllegalTransition(_)))
  let r2 = Ok(lifecycle.freeze(cid, 3_000L)) catch { e => Err(e) }
  assert_true(r2 is Err(@types.LifecycleError::IllegalTransition(_)))
  let r3 = Ok(lifecycle.revoke(cid, 3_000L)) catch { e => Err(e) }
  assert_true(r3 is Err(@types.LifecycleError::IllegalTransition(_)))
  // 未知凭证 → CredentialNotFound
  let unknown = @types.CredentialId("CRED-UNKNOWN")
  let r4 = Ok(lifecycle.update(unknown, 3_000L)) catch { e => Err(e) }
  assert_true(r4 is Err(@types.LifecycleError::CredentialNotFound(_)))
}

///|
/// 吊销后注册表状态同步：注销表项，后续心跳报文验签立即失败。
test "revoke_syncs_registry_verification_fails" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let registry = @registry.Registry::new()
  let lifecycle = @registry.CredentialLifecycle::new()
  // 全流程：签发凭证 → 自签 REGISTER → 入表 → 入册生命周期
  let (issued, register_msg) = @registry.build_credential_register(
    suite,
    @types.AgentId("agent-sync"),
    "Sync Agent",
    "business",
    [@types.Capability("doc")],
    "apo://agent/sync",
    1_000L,
    1L,
  )
  let _ = registry.handle_register(suite, register_msg) catch {
    _ => abort("register failed")
  }
  assert_true(registry.contains(@types.AgentId("agent-sync")))
  lifecycle.track(issued)
  // 吊销前：心跳正常（签名可验）
  let beat_ok = @messaging.sign_message(
    suite,
    issued.seed,
    @messaging.new_message(
      msg_id=@types.MsgId("beat-ok"),
      task_id=@types.TaskId("t-reg"),
      session_id=@types.SessionId("s-reg"),
      group_id=@types.GroupId("g-reg"),
      sender_id=@types.AgentId("agent-sync"),
      sender_identity_code=issued.credential.identity_code,
      receiver=@types.AgentId("a-orchestrator"),
      role=@types.MsgRole::System,
      msg_type=@types.MsgType::HEARTBEAT,
      collab_type=@types.CollabType::FreeDiscuss,
      converge_status=@types.ConvergeStatus::DISCUSSING,
      timestamp_ms=2_000L,
      seq=2L,
      payload="beat",
      session_nonce="nonce-reg",
    ),
  )
  let _ = registry.handle_heartbeat(suite, beat_ok, 2_000L) catch {
    _ => abort("heartbeat should pass before revoke")
  }
  // 吊销 + 同步：表项注销
  lifecycle.revoke_and_sync(
    registry,
    @types.AgentId("agent-sync"),
    issued.credential.credential_id,
    3_000L,
  )
  assert_false(registry.contains(@types.AgentId("agent-sync")))
  // 吊销后：同凭证心跳报文验签立即失败（AgentNotFound）
  let beat_revoked = @messaging.sign_message(
    suite,
    issued.seed,
    @messaging.new_message(
      msg_id=@types.MsgId("beat-revoked"),
      task_id=@types.TaskId("t-reg"),
      session_id=@types.SessionId("s-reg"),
      group_id=@types.GroupId("g-reg"),
      sender_id=@types.AgentId("agent-sync"),
      sender_identity_code=issued.credential.identity_code,
      receiver=@types.AgentId("a-orchestrator"),
      role=@types.MsgRole::System,
      msg_type=@types.MsgType::HEARTBEAT,
      collab_type=@types.CollabType::FreeDiscuss,
      converge_status=@types.ConvergeStatus::DISCUSSING,
      timestamp_ms=4_000L,
      seq=3L,
      payload="beat",
      session_nonce="nonce-reg",
    ),
  )
  let r = Ok(registry.handle_heartbeat(suite, beat_revoked, 4_000L)) catch {
    e => Err(e)
  }
  assert_true(r is Err(@types.RegistryError::AgentNotFound(_)))
}

///|
/// 验证门：Issued/Updated 放行；冻结/吊销/未知凭证拒绝（CredentialRevoked）。
test "frozen_and_revoked_credentials_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let lifecycle = @registry.CredentialLifecycle::new()
  let issued = @registry.issue_credential(
    suite,
    @types.AgentId("agent-gate"),
    1_000L,
  )
  lifecycle.track(issued)
  let cid = issued.credential.credential_id
  // 签发态：放行
  assert_true(lifecycle.verify_allowed(cid) is Ok(_))
  // 冻结：拒绝
  lifecycle.freeze(cid, 2_000L)
  assert_true(
    lifecycle.verify_allowed(cid)
    is Err(@types.VerifyError::CredentialRevoked(_)),
  )
  // 吊销：拒绝
  lifecycle.revoke(cid, 3_000L)
  assert_true(
    lifecycle.verify_allowed(cid)
    is Err(@types.VerifyError::CredentialRevoked(_)),
  )
  // 未知凭证：拒绝
  let unknown = @types.CredentialId("CRED-NONE")
  assert_true(
    lifecycle.verify_allowed(unknown)
    is Err(@types.VerifyError::CredentialRevoked(_)),
  )
}
