///|
/// 哈希工具（mooncry SHA-256 / HMAC-SHA256 封装，供审计链与归档使用）。

///|
/// SHA-256 摘要（FIPS 180-4，mooncry 实现）。
pub fn sha256(data : Bytes) -> Bytes {
  @mooncry.sha256(data)
}

///|
/// HMAC-SHA256（RFC 2104）。
pub fn hmac_sha256(key : Bytes, message : Bytes) -> Bytes {
  @mooncry.hmac_sha256(key, message)
}

///|
/// 字节转小写十六进制串。
pub fn bytes_to_hex(data : Bytes) -> String {
  @mooncry.bytes_to_hex(data)
}

///|
/// 十六进制串转字节；非法输入返回 `Err`（解析外部输入应使用本函数，
/// 而非会中止的 `@mooncry.hex_to_bytes`）。
pub fn hex_to_bytes_or(hex : String) -> Result[Bytes, String] {
  @mooncry.hex_to_bytes_or(hex)
}

///|
/// 由任意长度注入熵派生 32 字节私钥种子（SHA-256 压缩）。
pub fn derive_seed(entropy : Bytes) -> Bytes {
  @mooncry.sha256(entropy)
}

///|
/// 拼接记录字节（archive_hash 内部使用，顺序敏感）。
fn concat_records(records : Array[Bytes]) -> Bytes {
  let mut acc = b""
  for r in records {
    acc = acc.add(r)
  }
  acc
}

///|
test "hash_nist_sha256_vector" {
  // NIST FIPS 180-4 标准向量：SHA-256("abc")
  let digest = sha256(b"abc")
  assert_eq(
    bytes_to_hex(digest),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  // 空串向量
  assert_eq(
    bytes_to_hex(sha256(b"")),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
}

///|
test "hash_hmac_rfc4231_case1" {
  // RFC 4231 Test Case 1：key = 0x0b × 20，data = "Hi There"
  let key = Bytes::make(20, b'\x0b')
  let mac = hmac_sha256(key, b"Hi There")
  assert_eq(
    bytes_to_hex(mac),
    "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7",
  )
}

///|
test "hash_hex_roundtrip" {
  let data = b"\x00\x01\xfe\xffAPO 测试"
  assert_eq(hex_to_bytes_or(bytes_to_hex(data)), Ok(data))
  assert_true(hex_to_bytes_or("xyz") is Err(_))
  assert_true(hex_to_bytes_or("abc") is Err(_)) // 奇数长度
}
