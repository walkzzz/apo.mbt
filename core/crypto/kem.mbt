///|
/// ML-KEM-768 密钥封装（FIPS 203，mooncry 实现）。
///
/// 供 HybridSuite / PqOnlySuite 做后量子密钥协商：
/// `kem_keypair` 生成 (ek, dk)，`kem_encaps` 用对端 ek 生成
/// (共享密钥, 密文 ct)，`kem_decaps` 用 dk + ct 还原共享密钥。

///|
/// KEM 密钥对：`ek` 封装密钥（公开），`dk` 解封装密钥（私密）。
pub(all) struct KemKeyPair {
  ek : Bytes
  dk : Bytes
}

///|
/// 封装结果：`shared_secret` 共享密钥，`ct` 密文（发送给对端）。
pub(all) struct EncapsResult {
  shared_secret : Bytes
  ct : Bytes
}

///|
/// ML-KEM-768 密钥生成。`d` / `z` 为 32 字节 CSPRNG 输出
/// （可用 `derive_seed` 从注入熵派生）。长度非法时抛
/// `RegistryError::SignFailure`。
pub fn kem_keypair(
  d : Bytes,
  z : Bytes,
) -> KemKeyPair raise @types.RegistryError {
  if d.length() != 32 || z.length() != 32 {
    raise @types.RegistryError::SignFailure(
      "ML-KEM-768 keygen requires 32-byte d and z",
    )
  }
  let kp = @mooncry.ml_kem_768_keygen(d, z)
  { ek: kp.ek, dk: kp.dk, }
}

///|
/// ML-KEM-768 封装。`ek` 为对端封装密钥，`m` 为 32 字节 CSPRNG 输出。
/// 长度非法时抛 `RegistryError::SignFailure`。
pub fn kem_encaps(
  ek : Bytes,
  m : Bytes,
) -> EncapsResult raise @types.RegistryError {
  if ek.length() != 1184 {
    raise @types.RegistryError::SignFailure(
      "ML-KEM-768 encaps requires 1184-byte ek",
    )
  }
  if m.length() != 32 {
    raise @types.RegistryError::SignFailure(
      "ML-KEM-768 encaps requires 32-byte m",
    )
  }
  let r = @mooncry.ml_kem_768_encaps(ek, m)
  { shared_secret: r.shared_secret, ct: r.ct, }
}

///|
/// ML-KEM-768 解封装。`dk` 为本端解封装密钥（2400 字节），
/// `c` 为对端密文（1088 字节）。长度非法时抛
/// `RegistryError::SignFailure`。
pub fn kem_decaps(dk : Bytes, c : Bytes) -> Bytes raise @types.RegistryError {
  if dk.length() != 2400 {
    raise @types.RegistryError::SignFailure(
      "ML-KEM-768 decaps requires 2400-byte dk",
    )
  }
  if c.length() != 1088 {
    raise @types.RegistryError::SignFailure(
      "ML-KEM-768 decaps requires 1088-byte ct",
    )
  }
  match @mooncry.ml_kem_768_decaps_or(dk, c) {
    Ok(k) => k
    Err(msg) => raise @types.RegistryError::SignFailure(msg)
  }
}
