///|
// T006 黑盒测试：签名/验签管线 + 篡改拒绝 + 防重放（spec.md US-5 AC1-3）。
// FR-018 公共报文十七字段；FR-020 发送签名 / 接收验签 / seq + 时间戳 + 会话随机数防重放。

///|
fn sample_message(seq_ : Int64) -> @messaging.Message {
  @messaging.new_message(
    msg_id=@types.MsgId("m-" + seq_.to_string()),
    task_id=@types.TaskId("t-1"),
    session_id=@types.SessionId("s-1"),
    group_id=@types.GroupId("g-1"),
    sender_id=@types.AgentId("a-doc"),
    sender_identity_code="G185-AG-0001",
    receiver=@types.AgentId("a-orchestrator"),
    role=@types.MsgRole::BusinessAgent,
    msg_type=@types.MsgType::GROUP_CHAT,
    collab_type=@types.CollabType::FreeDiscuss,
    converge_status=@types.ConvergeStatus::DISCUSSING,
    timestamp_ms=1_700_000_000_000L,
    seq=seq_,
    payload="doc draft ready",
    session_nonce="nonce-abc",
  )
}

///|
/// 发送前签名 → 接收先验签：完整往返通过（US-5 AC1）。
test "sign_then_verify_roundtrip" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t006-seed")
  let public_key = suite.public_key(seed)
  let signed = @messaging.sign_message(suite, seed, sample_message(5L))
  // 签名块回填：算法标识 + 签名值存在
  assert_true(signed.signature is Some(_))
  let sig = match signed.signature {
    Some(s) => s
    None => abort("unreachable: signed above")
  }
  assert_eq(sig.algorithm, "Ed25519")
  assert_eq(sig.signature.length(), 64)
  // 验签通过
  assert_true(@messaging.verify_message(suite, public_key, signed))
}

///|
/// 篡改拒绝：签名后改载荷，验签失败（US-5 AC2）。
test "tampered_payload_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t006-seed")
  let public_key = suite.public_key(seed)
  let signed = @messaging.sign_message(suite, seed, sample_message(5L))
  let tampered = { ..signed, payload: "tampered content", }
  assert_false(@messaging.verify_message(suite, public_key, tampered))
  // 接收管线拒绝并给出 SignatureMismatch（供审计告警留痕）
  let ctx = @messaging.new_replay_context(
    session_nonce="nonce-abc",
    last_seq=4L,
    now_ms=1_700_000_000_000L,
    max_clock_skew_ms=@messaging.DEFAULT_MAX_CLOCK_SKEW_MS,
  )
  let r = Ok(@messaging.validate_message(suite, public_key, ctx, tampered)) catch {
    e => Err(e)
  }
  assert_true(r is Err(@types.VerifyError::SignatureMismatch(_)))
}

///|
/// 未签名报文拒绝：无签名块 → 验签 false、管线 SignatureMismatch。
test "unsigned_message_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t006-seed")
  let public_key = suite.public_key(seed)
  let unsigned = sample_message(5L)
  assert_false(@messaging.verify_message(suite, public_key, unsigned))
  let ctx = @messaging.new_replay_context(
    session_nonce="nonce-abc",
    last_seq=4L,
    now_ms=1_700_000_000_000L,
    max_clock_skew_ms=@messaging.DEFAULT_MAX_CLOCK_SKEW_MS,
  )
  let r = Ok(@messaging.validate_message(suite, public_key, ctx, unsigned)) catch {
    e => Err(e)
  }
  assert_true(r is Err(@types.VerifyError::SignatureMismatch(_)))
}

///|
/// 密钥隔离：他人公钥验签失败。
test "wrong_key_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed_a = suite.generate_key(b"apo-t006-seed-a")
  let seed_b = suite.generate_key(b"apo-t006-seed-b")
  let public_key_b = suite.public_key(seed_b)
  let signed_by_a = @messaging.sign_message(suite, seed_a, sample_message(5L))
  assert_false(@messaging.verify_message(suite, public_key_b, signed_by_a))
}

///|
/// 接收管线通过：新鲜报文（seq 递增、随机数一致、时间戳在窗口内）原样返回。
test "validate_accepts_fresh_message" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t006-seed")
  let public_key = suite.public_key(seed)
  let signed = @messaging.sign_message(suite, seed, sample_message(5L))
  let ctx = @messaging.new_replay_context(
    session_nonce="nonce-abc",
    last_seq=4L,
    now_ms=1_700_000_000_000L,
    max_clock_skew_ms=@messaging.DEFAULT_MAX_CLOCK_SKEW_MS,
  )
  let accepted = @messaging.validate_message(suite, public_key, ctx, signed) catch {
    _ => abort("unreachable: fresh message should validate")
  }
  assert_eq(accepted, signed)
}

///|
/// 重放拒绝：同 seq（历史重放）与 seq 回退均拒绝（US-5 AC3）。
test "replayed_seq_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t006-seed")
  let public_key = suite.public_key(seed)
  let signed = @messaging.sign_message(suite, seed, sample_message(5L))
  // 同 seq：last_seq == 5 → 拒绝
  let ctx_same = @messaging.new_replay_context(
    session_nonce="nonce-abc",
    last_seq=5L,
    now_ms=1_700_000_000_000L,
    max_clock_skew_ms=@messaging.DEFAULT_MAX_CLOCK_SKEW_MS,
  )
  let r_same = Ok(
    @messaging.validate_message(suite, public_key, ctx_same, signed),
  ) catch {
    e => Err(e)
  }
  assert_true(r_same is Err(@types.VerifyError::ReplayDetected(_)))
  // seq 回退：last_seq = 6 → 拒绝
  let ctx_back = @messaging.new_replay_context(
    session_nonce="nonce-abc",
    last_seq=6L,
    now_ms=1_700_000_000_000L,
    max_clock_skew_ms=@messaging.DEFAULT_MAX_CLOCK_SKEW_MS,
  )
  let r_back = Ok(
    @messaging.validate_message(suite, public_key, ctx_back, signed),
  ) catch {
    e => Err(e)
  }
  assert_true(r_back is Err(@types.VerifyError::ReplayDetected(_)))
}

///|
/// 跨会话重放：会话随机数不匹配 → 拒绝。
test "session_nonce_mismatch_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t006-seed")
  let public_key = suite.public_key(seed)
  let signed = @messaging.sign_message(suite, seed, sample_message(5L))
  let ctx = @messaging.new_replay_context(
    session_nonce="nonce-other-session",
    last_seq=4L,
    now_ms=1_700_000_000_000L,
    max_clock_skew_ms=@messaging.DEFAULT_MAX_CLOCK_SKEW_MS,
  )
  let r = Ok(@messaging.validate_message(suite, public_key, ctx, signed)) catch {
    e => Err(e)
  }
  assert_true(r is Err(@types.VerifyError::ReplayDetected(_)))
}

///|
/// 时间戳新鲜度：过期（远过去）与超窗（远未来）均拒绝。
test "stale_timestamp_rejected" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t006-seed")
  let public_key = suite.public_key(seed)
  let signed = @messaging.sign_message(suite, seed, sample_message(5L))
  // 远过去：now - timestamp = 60s > 10s 窗口
  let ctx_past = @messaging.new_replay_context(
    session_nonce="nonce-abc",
    last_seq=4L,
    now_ms=1_700_000_060_000L,
    max_clock_skew_ms=@messaging.DEFAULT_MAX_CLOCK_SKEW_MS,
  )
  let r_past = Ok(
    @messaging.validate_message(suite, public_key, ctx_past, signed),
  ) catch {
    e => Err(e)
  }
  assert_true(r_past is Err(@types.VerifyError::ReplayDetected(_)))
  // 远未来：timestamp - now = 60s > 10s 窗口
  let ctx_future = @messaging.new_replay_context(
    session_nonce="nonce-abc",
    last_seq=4L,
    now_ms=1_699_999_940_000L,
    max_clock_skew_ms=@messaging.DEFAULT_MAX_CLOCK_SKEW_MS,
  )
  let r_future = Ok(
    @messaging.validate_message(suite, public_key, ctx_future, signed),
  ) catch {
    e => Err(e)
  }
  assert_true(r_future is Err(@types.VerifyError::ReplayDetected(_)))
}

///|
/// 规范化确定性：同内容同规范化字节；改内容即变；签名块不参与规范化。
test "canonical_form_deterministic" {
  let m1 = sample_message(5L)
  let m1_copy = sample_message(5L)
  // 同内容 → 同规范化字节
  assert_eq(@messaging.canonical_bytes(m1), @messaging.canonical_bytes(m1_copy))
  // 改 payload → 规范化字节改变
  let m2 = { ..m1, payload: "changed", }
  assert_not_eq(@messaging.canonical_bytes(m1), @messaging.canonical_bytes(m2))
  // 签名块不参与规范化（未签名与已签名同输入）
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t006-seed")
  let signed = @messaging.sign_message(suite, seed, m1)
  assert_eq(@messaging.canonical_bytes(m1), @messaging.canonical_bytes(signed))
}

///|
/// JSON 往返（持久化通道）：to_json → from_json 报文等价，签名块无损。
test "message_json_roundtrip" {
  let suite : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = suite.generate_key(b"apo-t006-seed")
  let signed = @messaging.sign_message(suite, seed, sample_message(5L))
  let restored : @messaging.Message = @json.from_json(@json.to_json(signed))
  assert_eq(restored, signed)
  // 未签名报文同样可往返
  let unsigned = sample_message(6L)
  let restored2 : @messaging.Message = @json.from_json(@json.to_json(unsigned))
  assert_eq(restored2, unsigned)
}
