///|
// T007 黑盒测试：空表启动（FR-004）、动态注册/ID 冲突拒绝（AC1/AC4）、
// 心跳超时离线（AC2）、卸载移除（AC3）、能力检索仅在线。
// FR-005 全生命周期（注册/心跳/摘要/卸载）；FR-006 只缓存轻量摘要；
// SC-004 注册与卸载前后 /list 结果即时变化。

///|
const NOW_MS : Int64 = 1_700_000_000_000L

///|
/// 构造测试摘要。
fn test_summary(
  agent_text : String,
  name : String,
  caps : Array[String],
) -> @types.AgentSummary {
  {
    agent_id: @types.AgentId(agent_text),
    name,
    agent_type: "business",
    online: @types.OnlineStatus::Online,
    last_heartbeat_ms: 0L,
    capabilities: caps.map(c => @types.Capability(c)),
    identity_code: "G185-AG-0001",
    credential_id: @types.CredentialId("cred-" + agent_text),
    endpoint: "apo://agent/" + agent_text,
  }
}

///|
/// 构造并签名一般报文（固定会话随机数与时间戳）。
fn signed_msg(
  suite : &@crypto.CryptoSuite,
  seed : Bytes,
  msg_type : @types.MsgType,
  sender : @types.AgentId,
  payload : String,
  seq_ : Int64,
) -> @messaging.Message {
  let unsigned = @messaging.new_message(
    msg_id=@types.MsgId("m-" + seq_.to_string()),
    task_id=@types.TaskId("t-reg"),
    session_id=@types.SessionId("s-reg"),
    group_id=@types.GroupId("g-reg"),
    sender_id=sender,
    sender_identity_code="G185-AG-0001",
    receiver=@types.AgentId("a-orchestrator"),
    role=@types.MsgRole::System,
    msg_type~,
    collab_type=@types.CollabType::FreeDiscuss,
    converge_status=@types.ConvergeStatus::DISCUSSING,
    timestamp_ms=NOW_MS,
    seq=seq_,
    payload~,
    session_nonce="nonce-reg",
  )
  @messaging.sign_message(suite, seed, unsigned)
}

///|
/// 构造并签名 REGISTER 报文（载荷 = 摘要 + 自带公钥）。
fn signed_register(
  suite : &@crypto.CryptoSuite,
  seed : Bytes,
  summary : @types.AgentSummary,
  seq_ : Int64,
) -> @messaging.Message {
  let payload : @registry.RegisterPayload = {
    summary,
    public_key: suite.public_key(seed),
  }
  signed_msg(
    suite,
    seed,
    @types.MsgType::REGISTER,
    summary.agent_id,
    @json.to_json(payload).stringify(),
    seq_,
  )
}

///|
/// 空表启动：无内置 Agent（FR-004），`/list` 为空、检索为空。
test "empty_registry_starts_empty" {
  let reg = @registry.Registry::new()
  assert_eq(reg.len(), 0)
  assert_true(reg.summaries().length() == 0)
  assert_true(reg.find_by_capability([@types.Capability("doc")]).length() == 0)
}

///|
/// AC1：合法注册 → 入表、`/list` 可见。
test "register_via_handler_visible_in_list" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t007-seed-a")
  let reg = @registry.Registry::new()
  let summary = test_summary("a-doc", "Doc Agent", ["doc", "write"])
  let msg = signed_register(suite, seed, summary, 1L)
  let registered = reg.handle_register(suite, msg) catch {
    _ => abort("register should succeed")
  }
  assert_eq(registered.agent_id, summary.agent_id)
  assert_eq(reg.len(), 1)
  assert_true(reg.contains(@types.AgentId("a-doc")))
  let listed = reg.summaries()
  assert_true(listed.length() == 1)
  assert_eq(listed[0].agent_id, @types.AgentId("a-doc"))
}

///|
/// AC4：重复注册（ID 冲突）拒绝，表不变化。
test "duplicate_registration_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t007-seed-a")
  let reg = @registry.Registry::new()
  let summary = test_summary("a-doc", "Doc Agent", ["doc"])
  let _ = reg.handle_register(suite, signed_register(suite, seed, summary, 1L)) catch {
    _ => abort("first register should succeed")
  }
  let r = Ok(
    reg.handle_register(suite, signed_register(suite, seed, summary, 2L)),
  ) catch {
    e => Err(e)
  }
  assert_true(r is Err(@types.RegistryError::DuplicateRegistration(_)))
  assert_eq(reg.len(), 1)
}

///|
/// AC4：验签失败（他钥签名）拒绝。
test "register_bad_signature_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed_a = suite.generate_key(b"apo-t007-seed-a")
  let seed_b = suite.generate_key(b"apo-t007-seed-b")
  let reg = @registry.Registry::new()
  // 载荷声明 a-doc 公钥，但报文由 b 钥签名
  let payload : @registry.RegisterPayload = {
    summary: test_summary("a-doc", "Doc Agent", ["doc"]),
    public_key: suite.public_key(seed_a),
  }
  let msg = signed_msg(
    suite,
    seed_b,
    @types.MsgType::REGISTER,
    @types.AgentId("a-doc"),
    @json.to_json(payload).stringify(),
    1L,
  )
  let r = Ok(reg.handle_register(suite, msg)) catch { e => Err(e) }
  assert_true(r is Err(@types.RegistryError::SignFailure(_)))
  assert_eq(reg.len(), 0)
}

///|
/// AC4：非法载荷（非 JSON / 结构不符）拒绝。
test "register_malformed_payload_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t007-seed-a")
  let reg = @registry.Registry::new()
  let bad_json = signed_msg(
    suite,
    seed,
    @types.MsgType::REGISTER,
    @types.AgentId("a-doc"),
    "not a json payload",
    1L,
  )
  let r1 = Ok(reg.handle_register(suite, bad_json)) catch { e => Err(e) }
  assert_true(r1 is Err(@types.RegistryError::SignFailure(_)))
  // 合法 JSON 但结构不符
  let bad_schema = signed_msg(
    suite,
    seed,
    @types.MsgType::REGISTER,
    @types.AgentId("a-doc"),
    "{\"unexpected\": true}",
    2L,
  )
  let r2 = Ok(reg.handle_register(suite, bad_schema)) catch { e => Err(e) }
  assert_true(r2 is Err(@types.RegistryError::SignFailure(_)))
  assert_eq(reg.len(), 0)
}

///|
/// AC4：发送者与摘要身份不一致拒绝。
test "register_identity_mismatch_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t007-seed-a")
  let reg = @registry.Registry::new()
  // 报文发送者是 a-doc，载荷摘要却是 a-math
  let payload : @registry.RegisterPayload = {
    summary: test_summary("a-math", "Math Agent", ["calc"]),
    public_key: suite.public_key(seed),
  }
  let msg = signed_msg(
    suite,
    seed,
    @types.MsgType::REGISTER,
    @types.AgentId("a-doc"),
    @json.to_json(payload).stringify(),
    1L,
  )
  let r = Ok(reg.handle_register(suite, msg)) catch { e => Err(e) }
  assert_true(r is Err(@types.RegistryError::SignFailure(_)))
  assert_false(reg.contains(@types.AgentId("a-doc")))
  assert_false(reg.contains(@types.AgentId("a-math")))
}

///|
/// AC4：报文类型闸门——非 REGISTER 报文进注册处理拒绝。
test "register_wrong_msg_type_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t007-seed-a")
  let reg = @registry.Registry::new()
  let msg = signed_msg(
    suite,
    seed,
    @types.MsgType::GROUP_CHAT,
    @types.AgentId("a-doc"),
    "hello",
    1L,
  )
  let r = Ok(reg.handle_register(suite, msg)) catch { e => Err(e) }
  assert_true(r is Err(@types.RegistryError::SignFailure(_)))
}

///|
/// 心跳保活：刷新时间戳；离线后心跳即重新上线。
test "heartbeat_refreshes_and_rejoins_online" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t007-seed-a")
  let reg = @registry.Registry::new()
  let summary = test_summary("a-doc", "Doc Agent", ["doc"])
  let _ = reg.handle_register(suite, signed_register(suite, seed, summary, 1L)) catch {
    _ => abort("register should succeed")
  }
  // 主动离线
  let _ = reg.mark_offline(@types.AgentId("a-doc")) catch {
    _ => abort("mark_offline should succeed")
  }
  // 签名心跳 → 重新上线并刷新心跳时间
  let beat = signed_msg(
    suite,
    seed,
    @types.MsgType::HEARTBEAT,
    @types.AgentId("a-doc"),
    "beat",
    2L,
  )
  let refreshed = reg.handle_heartbeat(suite, beat, NOW_MS + 5_000L) catch {
    _ => abort("heartbeat should succeed")
  }
  assert_true(refreshed.online is @types.OnlineStatus::Online)
  assert_eq(refreshed.last_heartbeat_ms, NOW_MS + 5_000L)
}

///|
/// 未注册 Agent 心跳 → AgentNotFound。
test "unregistered_heartbeat_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t007-seed-a")
  let reg = @registry.Registry::new()
  let beat = signed_msg(
    suite,
    seed,
    @types.MsgType::HEARTBEAT,
    @types.AgentId("a-ghost"),
    "beat",
    1L,
  )
  let r = Ok(reg.handle_heartbeat(suite, beat, NOW_MS)) catch { e => Err(e) }
  assert_true(r is Err(@types.RegistryError::AgentNotFound(_)))
}

///|
/// 心跳伪造：非注册钥签名的心跳拒绝。
test "heartbeat_bad_signature_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed_a = suite.generate_key(b"apo-t007-seed-a")
  let seed_b = suite.generate_key(b"apo-t007-seed-b")
  let reg = @registry.Registry::new()
  let _ = reg.handle_register(
    suite,
    signed_register(suite, seed_a, test_summary("a-doc", "Doc", ["doc"]), 1L),
  ) catch {
    _ => abort("register should succeed")
  }
  let forged = signed_msg(
    suite,
    seed_b,
    @types.MsgType::HEARTBEAT,
    @types.AgentId("a-doc"),
    "beat",
    2L,
  )
  let r = Ok(reg.handle_heartbeat(suite, forged, NOW_MS)) catch { e => Err(e) }
  assert_true(r is Err(@types.RegistryError::SignFailure(_)))
}

///|
/// AC2：心跳超时 → 扫描标记离线；能力检索跳过离线 Agent。
test "heartbeat_timeout_swept_offline" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t007-seed-a")
  let reg = @registry.Registry::new()
  let summary = test_summary("a-doc", "Doc Agent", ["doc", "write"])
  let _ = reg.handle_register(suite, signed_register(suite, seed, summary, 1L)) catch {
    _ => abort("register should succeed")
  }
  // 注册时刻为 NOW_MS；超时阈值 30s，NOW+31s 扫描 → 离线
  let timeout_ms = 30_000L
  let marked = reg.sweep_offline(NOW_MS + timeout_ms + 1L, timeout_ms)
  assert_eq(marked.length(), 1)
  assert_true(marked[0].online is @types.OnlineStatus::Offline)
  // 全量摘要仍可见（侧边面板显示离线）
  let listed = reg.summaries()
  assert_eq(listed.length(), 1)
  assert_true(listed[0].online is @types.OnlineStatus::Offline)
  // 能力检索（编排组队）跳过离线
  assert_true(reg.find_by_capability([@types.Capability("doc")]).length() == 0)
  // 重复扫描不重复标记
  let again = reg.sweep_offline(NOW_MS + timeout_ms + 2L, timeout_ms)
  assert_eq(again.length(), 0)
}

///|
/// 能力检索：标签相交匹配；仅在线 Agent 返回。
test "capability_search_online_only" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed_a = suite.generate_key(b"apo-t007-seed-a")
  let seed_b = suite.generate_key(b"apo-t007-seed-b")
  let reg = @registry.Registry::new()
  let _ = reg.handle_register(
    suite,
    signed_register(
      suite,
      seed_a,
      test_summary("a-doc", "Doc", ["doc", "write"]),
      1L,
    ),
  ) catch {
    _ => abort("register a-doc should succeed")
  }
  let _ = reg.handle_register(
    suite,
    signed_register(
      suite,
      seed_b,
      test_summary("a-math", "Math", ["calc", "math"]),
      2L,
    ),
  ) catch {
    _ => abort("register a-math should succeed")
  }
  // 标签相交：doc 检索命中 a-doc
  let docs = reg.find_by_capability([@types.Capability("doc")])
  assert_eq(docs.length(), 1)
  assert_eq(docs[0].agent_id, @types.AgentId("a-doc"))
  // 任一标签相交：write+calc 检索命中两者
  let both = reg.find_by_capability([
    @types.Capability("write"),
    @types.Capability("calc"),
  ])
  assert_eq(both.length(), 2)
  // 无相交标签
  assert_true(
    reg.find_by_capability([@types.Capability("paint")]).length() == 0,
  )
  // a-doc 离线 → 检索跳过
  let _ = reg.mark_offline(@types.AgentId("a-doc")) catch {
    _ => abort("mark_offline should succeed")
  }
  let docs_after = reg.find_by_capability([@types.Capability("doc")])
  assert_eq(docs_after.length(), 0)
  // 全量列表仍含两者（1 在线 + 1 离线）
  assert_eq(reg.summaries().length(), 2)
}

///|
/// AC3：卸载 → 移除、`/list` 不再显示；被卸载者再查 → AgentNotFound。
test "unregister_removes_and_leaves_trace" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t007-seed-a")
  let reg = @registry.Registry::new()
  let summary = test_summary("a-doc", "Doc Agent", ["doc"])
  let _ = reg.handle_register(suite, signed_register(suite, seed, summary, 1L)) catch {
    _ => abort("register should succeed")
  }
  let bye = signed_msg(
    suite,
    seed,
    @types.MsgType::UNREGISTER,
    @types.AgentId("a-doc"),
    "bye",
    2L,
  )
  let removed = reg.handle_unregister(suite, bye) catch {
    _ => abort("unregister should succeed")
  }
  // 返回被移除条目供审计留痕
  assert_eq(removed.summary.agent_id, @types.AgentId("a-doc"))
  assert_eq(reg.len(), 0)
  assert_false(reg.contains(@types.AgentId("a-doc")))
  assert_true(reg.summaries().length() == 0)
  // 卸载后再查/再卸载 → AgentNotFound
  let r = Ok(reg.find(@types.AgentId("a-doc"))) catch { e => Err(e) }
  assert_true(r is Err(@types.RegistryError::AgentNotFound(_)))
}

///|
/// 卸载伪造：他钥签名的 UNREGISTER 拒绝，条目保留。
test "unregister_bad_signature_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed_a = suite.generate_key(b"apo-t007-seed-a")
  let seed_b = suite.generate_key(b"apo-t007-seed-b")
  let reg = @registry.Registry::new()
  let _ = reg.handle_register(
    suite,
    signed_register(suite, seed_a, test_summary("a-doc", "Doc", ["doc"]), 1L),
  ) catch {
    _ => abort("register should succeed")
  }
  let forged = signed_msg(
    suite,
    seed_b,
    @types.MsgType::UNREGISTER,
    @types.AgentId("a-doc"),
    "bye",
    2L,
  )
  let r = Ok(reg.handle_unregister(suite, forged)) catch { e => Err(e) }
  assert_true(r is Err(@types.RegistryError::SignFailure(_)))
  assert_eq(reg.len(), 1)
}

///|
/// 持久化恢复（T021/SC-007）：留痕条目原样回填（离线状态/心跳时间不改写），
/// 恢复后注册/心跳/检索照常工作。
test "restore_rebuilds_entries_verbatim" {
  let reg = @registry.Registry::new()
  let base = test_summary("a-doc", "Doc", ["doc"])
  // 持久层留痕：离线 + 历史心跳时间（区别于 register 的"注册即在线"）
  let archived : @types.AgentSummary = {
    ..base,
    online: @types.OnlineStatus::Offline,
    last_heartbeat_ms: 12345L,
  }
  reg.restore([{ summary: archived, public_key: b"pk-1", }])
  assert_eq(reg.len(), 1)
  assert_true(reg.contains(@types.AgentId("a-doc")))
  let entry = reg.find(@types.AgentId("a-doc"))
  assert_true(entry.summary.online is @types.OnlineStatus::Offline)
  assert_eq(entry.summary.last_heartbeat_ms, 12345L)
  assert_eq(entry.public_key, b"pk-1")
  // 恢复后能力检索跳过离线条目（US-2 AC2）
  assert_eq(reg.find_by_capability([@types.Capability("doc")]).length(), 0)
  // 心跳重入上线（Edge：离线 Agent 心跳即重新上线）
  let beat = reg.heartbeat(@types.AgentId("a-doc"), 30000L)
  assert_true(beat.online is @types.OnlineStatus::Online)
  assert_eq(beat.last_heartbeat_ms, 30000L)
  // 恢复后新注册照常（编号/摘要语义不受恢复影响）
  let fresh = reg.register(
    test_summary("a-lab", "Lab", ["lab"]),
    b"pk-2",
    31000L,
  )
  assert_true(fresh.online is @types.OnlineStatus::Online)
  assert_eq(reg.len(), 2)
  assert_eq(reg.find_by_capability([@types.Capability("doc")]).length(), 1)
}
