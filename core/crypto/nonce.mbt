///|
/// 会话随机数（moonrand 确定性派生）。
///
/// 核心包不自带熵源：`session_nonce` 从注入熵（shell 层收集的
/// 环境随机字节）确定性派生 16 字节随机数，十六进制输出。
/// 同一熵在同一会话内可复现，便于测试；真实熵由 T005 shell/js
/// extern 提供。

///|
/// 由注入熵派生 16 字节会话随机数（32 位十六进制串）。
pub fn session_nonce(entropy : Bytes) -> String {
  let rng = @moonrand.seeded(entropy.clamped_view())
  bytes_to_hex(@moonrand.randbytes(rng, 16))
}

///|
test "session_nonce_deterministic_and_distinct" {
  let a = session_nonce(b"apo-entropy-1")
  let b = session_nonce(b"apo-entropy-1")
  let c = session_nonce(b"apo-entropy-2")
  assert_eq(a, b)
  assert_not_eq(a, c)
  assert_eq(a.length(), 32)
}
