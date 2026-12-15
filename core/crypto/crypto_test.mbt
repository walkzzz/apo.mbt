// T004 黑盒测试：RFC 8032 / NIST / RFC 4231 标准向量 + 四套件行为。
// FR-023：Ed25519 签名、ML-KEM-768 KEM、SHA-256 哈希、HMAC-SHA256 归档均为真实算法实现。
// 白盒内联测试（hash 向量、nonce）见 hash.mbt / nonce.mbt。

///|
/// 测试辅助：十六进制解码（仅用于测试向量，全部合法）。
fn hex(s : String) -> Bytes {
  match @crypto.hex_to_bytes_or(s) {
    Ok(b) => b
    Err(msg) => abort("bad test vector hex: " + msg)
  }
}

///|
/// RFC 8032 §7.1 TEST 1（空消息）——传统套件 Ed25519 标准向量。
test "legacy_ed25519_rfc8032_test1" {
  let s : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let seed = hex(
    "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60",
  )
  let pk_expected = hex(
    "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",
  )
  assert_eq(
    @crypto.bytes_to_hex(s.public_key(seed)),
    @crypto.bytes_to_hex(pk_expected),
  )
  let sig_expected = hex(
    "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b",
  )
  let sig = s.sign(seed, b"")
  assert_eq(sig.algorithm, "Ed25519")
  assert_eq(
    @crypto.bytes_to_hex(sig.signature),
    @crypto.bytes_to_hex(sig_expected),
  )
  assert_true(s.verify(pk_expected, b"", sig))
}

///|
/// 传统/混合套件签名-验签往返 + 篡改拒绝。
test "legacy_and_hybrid_sign_verify_roundtrip" {
  let suites : Array[&@crypto.CryptoSuite] = [
    @crypto.legacy_suite(),
    @crypto.hybrid_suite(),
  ]
  for s in suites {
    let seed = s.generate_key(b"apo-entropy")
    let pk = s.public_key(seed)
    let payload = b"APO orchestrator payload \x00\xff"
    let sig = s.sign(seed, payload)
    assert_true(s.verify(pk, payload, sig))
    // 载荷篡改 → 拒绝
    assert_false(s.verify(pk, payload.add(b"x"), sig))
    // 签名篡改 → 拒绝
    let bad_sig : @types.SignatureBlock = {
      algorithm: sig.algorithm,
      signature: sig.signature.add(b"\x00"),
    }
    assert_false(s.verify(pk, payload, bad_sig))
    // 错误算法标签 → 拒绝
    let wrong_algo : @types.SignatureBlock = {
      algorithm: "NOT-A-REAL-ALGO",
      signature: sig.signature,
    }
    assert_false(s.verify(pk, payload, wrong_algo))
  }
}

///|
/// 纯后量子套件占位签名语义（HMAC 占位，接口预留，非抗伪造）。
test "pq_only_placeholder_sign_verify" {
  let s : &@crypto.CryptoSuite = @crypto.pq_only_suite()
  let seed = s.generate_key(b"apo-pq-entropy")
  let pk = s.public_key(seed)
  assert_eq(@crypto.bytes_to_hex(pk), @crypto.bytes_to_hex(seed)) // 占位：公钥=种子
  let sig = s.sign(seed, b"pq payload")
  assert_eq(sig.algorithm, "PQ-PLACEHOLDER")
  assert_true(s.verify(pk, b"pq payload", sig))
  assert_false(s.verify(pk, b"pq payload X", sig))
}

///|
/// 归档套件：HMAC-SHA256 签名与密钥化归档哈希。
test "archive_suite_keyed_hash" {
  let key = @crypto.derive_seed(b"apo-archive-key")
  let s : &@crypto.CryptoSuite = @crypto.archive_suite(key)
  let seed = s.generate_key(b"apo-archive-entropy")
  let sig = s.sign(seed, b"archive payload")
  assert_eq(sig.algorithm, "HMAC-SHA256")
  assert_true(s.verify(s.public_key(seed), b"archive payload", sig))
  // 归档哈希 = HMAC(archive_key, concat(records))
  let r1 = b"record-1"
  let r2 = b"record-2"
  assert_eq(
    @crypto.bytes_to_hex(s.archive_hash([r1, r2])),
    @crypto.bytes_to_hex(@crypto.hmac_sha256(key, r1.add(r2))),
  )
}

///|
/// 归档哈希：确定性 + 顺序敏感 + 空记录（明文 SHA-256 套件）。
test "archive_hash_deterministic_and_order_sensitive" {
  let s : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let r1 = b"aaa"
  let r2 = b"bbb"
  assert_eq(
    @crypto.bytes_to_hex(s.archive_hash([r1, r2])),
    @crypto.bytes_to_hex(s.archive_hash([r1, r2])),
  )
  // 顺序不同 → 哈希不同
  assert_not_eq(
    @crypto.bytes_to_hex(s.archive_hash([r1, r2])),
    @crypto.bytes_to_hex(s.archive_hash([r2, r1])),
  )
  // 空记录 = sha256(空串)
  assert_eq(
    @crypto.bytes_to_hex(s.archive_hash([])),
    @crypto.bytes_to_hex(@crypto.sha256(b"")),
  )
}

///|
/// 套件 ID 与 types.CipherSuite 枚举符号一一对应。
test "suite_ids_match_cipher_suite_symbols" {
  let legacy : &@crypto.CryptoSuite = @crypto.legacy_suite()
  let hybrid : &@crypto.CryptoSuite = @crypto.hybrid_suite()
  let pq : &@crypto.CryptoSuite = @crypto.pq_only_suite()
  let archive : &@crypto.CryptoSuite = @crypto.archive_suite(
    @crypto.derive_seed(b"k"),
  )
  assert_eq(legacy.suite_id(), "LEGACY")
  assert_eq(hybrid.suite_id(), "HYBRID_1")
  assert_eq(pq.suite_id(), "PQ_ONLY_1")
  assert_eq(archive.suite_id(), "ARCHIVE")
}

///|
/// ML-KEM-768 密钥封装往返：encaps/decaps 共享密钥一致。
test "kem_roundtrip_ml_kem_768" {
  let d = @crypto.derive_seed(b"kem-d")
  let z = @crypto.derive_seed(b"kem-z")
  let kp = @crypto.kem_keypair(d, z) catch { _ => abort("keygen failed") }
  let m = @crypto.derive_seed(b"kem-m")
  let enc = @crypto.kem_encaps(kp.ek, m) catch { _ => abort("encaps failed") }
  let k_sender = enc.shared_secret
  let k_receiver = @crypto.kem_decaps(kp.dk, enc.ct) catch {
    _ => abort("decaps failed")
  }
  assert_eq(@crypto.bytes_to_hex(k_sender), @crypto.bytes_to_hex(k_receiver))
  // ct 长度符合 ML-KEM-768 (FIPS 203)
  assert_eq(enc.ct.length(), 1088)
  assert_eq(kp.ek.length(), 1184)
  assert_eq(kp.dk.length(), 2400)
}

///|
/// KEM 长度校验：非法输入抛 RegistryError::SignFailure 而非中止。
test "kem_rejects_bad_lengths" {
  let r_keygen = Ok(@crypto.kem_keypair(b"short", b"short")) catch {
    e => Err(e)
  }
  assert_true(r_keygen is Err(@types.RegistryError::SignFailure(_)))
  let r_encaps = Ok(@crypto.kem_encaps(b"bad-ek", @crypto.derive_seed(b"m"))) catch {
    e => Err(e)
  }
  assert_true(r_encaps is Err(@types.RegistryError::SignFailure(_)))
  let r_decaps = Ok(@crypto.kem_decaps(b"bad-dk", b"bad-ct")) catch {
    e => Err(e)
  }
  assert_true(r_decaps is Err(@types.RegistryError::SignFailure(_)))
}

///|
/// KEM 长度边界精化：ek/dk 合法但 m/ct 长度非法时仍须抛 SignFailure
/// （防止长度校验只覆盖首参）。
test "kem_rejects_invalid_m_and_ct_lengths" {
  let kp = @crypto.kem_keypair(
    @crypto.derive_seed(b"kem-d2"),
    @crypto.derive_seed(b"kem-z2"),
  ) catch {
    _ => abort("keygen failed")
  }
  let r_m = Ok(@crypto.kem_encaps(kp.ek, b"short")) catch { e => Err(e) }
  assert_true(r_m is Err(@types.RegistryError::SignFailure(_)))
  let r_c = Ok(@crypto.kem_decaps(kp.dk, b"short")) catch { e => Err(e) }
  assert_true(r_c is Err(@types.RegistryError::SignFailure(_)))
}

///|
/// 会话随机数：同熵确定性派生、不同熵互异、32 位十六进制输出。
test "session_nonce_blackbox" {
  let a = @crypto.session_nonce(b"apo-entropy-1")
  assert_eq(a, @crypto.session_nonce(b"apo-entropy-1"))
  assert_not_eq(a, @crypto.session_nonce(b"apo-entropy-2"))
  assert_eq(a.length(), 32)
}
