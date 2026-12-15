///|
/// 加密套件端口（plan.md Contracts：CryptoSuite）。
///
/// FR-023：V1.0 采用真实算法实现——Ed25519 签名（RFC 8032）、ML-KEM-768 KEM、
/// SHA-256 哈希、HMAC-SHA256 归档，统一经纯 MoonBit 库调用，不依赖平台加密 API。
///
/// 四类套件实现同一接口，供注册表签发凭证与审计链归档：
///
/// - `generate_key(entropy)`：由注入熵派生 32 字节私钥种子（SHA-256 压缩）；
/// - `public_key(seed)`：由种子推导验签公钥；
/// - `sign(seed, payload) -> SignatureBlock`：签名（算法标签 + 签名字节）；
/// - `verify(public_key, payload, signature)`：验签；
/// - `archive_hash(records)`：对字节记录序列做顺序敏感的归档哈希。
///
/// 除 plan.md 契约的四方法外，扩展 `generate_key` / `public_key` 两个方法，
/// 供 T008 注册表签发 `AgentCredential`（密钥对生成）使用。
pub(open) trait CryptoSuite {
  fn suite_id(Self) -> String
  fn generate_key(Self, entropy : Bytes) -> Bytes
  fn public_key(Self, seed : Bytes) -> Bytes
  fn sign(Self, seed : Bytes, payload : Bytes) -> @types.SignatureBlock
  fn verify(
    Self,
    public_key : Bytes,
    payload : Bytes,
    signature : @types.SignatureBlock,
  ) -> Bool
  fn archive_hash(Self, records : Array[Bytes]) -> Bytes
}

///|
/// 传统套件：Ed25519 签名，SHA-256 归档（spec.md FR-011）。
pub(all) struct LegacySuite {}

///|
/// 混合套件：Ed25519 签名 + ML-KEM-768 密钥封装（KEM 见 kem.mbt；
/// spec.md FR-012）。
pub(all) struct HybridSuite {}

///|
/// 纯后量子套件：ML-KEM-768 KEM + 签名占位。
///
/// V1 无 PQC 签名实现（mooncry 0.95.0 无 ML-DSA），签名以
/// HMAC-SHA256(种子, 载荷) 占位：**不具备抗伪造性**，仅作接口预留，
/// V2 接入 ML-DSA/Falcon 后替换（spec.md FR-013）。
pub(all) struct PqOnlySuite {}

///|
/// 归档套件：HMAC-SHA256 密钥化归档哈希，用于长期审计链防篡改
/// （spec.md FR-014）。
pub(all) struct ArchiveSuite {
  archive_key : Bytes
}

///|
/// 传统套件构造。
pub fn legacy_suite() -> LegacySuite {
  LegacySuite::{ }
}

///|
/// 混合套件构造。
pub fn hybrid_suite() -> HybridSuite {
  HybridSuite::{ }
}

///|
/// 纯后量子套件构造。
pub fn pq_only_suite() -> PqOnlySuite {
  PqOnlySuite::{ }
}

///|
/// 归档套件构造；`archive_key` 为 HMAC 归档密钥（32 字节）。
pub fn archive_suite(archive_key : Bytes) -> ArchiveSuite {
  { archive_key, }
}

///|
pub impl CryptoSuite for LegacySuite with fn suite_id(_self : LegacySuite) -> String {
  "LEGACY"
}

///|
pub impl CryptoSuite for LegacySuite with fn generate_key(
  _self : LegacySuite,
  entropy : Bytes,
) -> Bytes {
  derive_seed(entropy)
}

///|
pub impl CryptoSuite for LegacySuite with fn public_key(
  _self : LegacySuite,
  seed : Bytes,
) -> Bytes {
  @mooncry.ed25519_public_key(seed)
}

///|
pub impl CryptoSuite for LegacySuite with fn sign(
  _self : LegacySuite,
  seed : Bytes,
  payload : Bytes,
) -> @types.SignatureBlock {
  { algorithm: "Ed25519", signature: @mooncry.ed25519_sign(seed, payload), }
}

///|
pub impl CryptoSuite for LegacySuite with fn verify(
  _self : LegacySuite,
  public_key : Bytes,
  payload : Bytes,
  signature : @types.SignatureBlock,
) -> Bool {
  signature.algorithm == "Ed25519" &&
  @mooncry.ed25519_verify(public_key, payload, signature.signature)
}

///|
pub impl CryptoSuite for LegacySuite with fn archive_hash(
  _self : LegacySuite,
  records : Array[Bytes],
) -> Bytes {
  sha256(concat_records(records))
}

///|
pub impl CryptoSuite for HybridSuite with fn suite_id(_self : HybridSuite) -> String {
  "HYBRID_1"
}

///|
pub impl CryptoSuite for HybridSuite with fn generate_key(
  _self : HybridSuite,
  entropy : Bytes,
) -> Bytes {
  derive_seed(entropy)
}

///|
pub impl CryptoSuite for HybridSuite with fn public_key(
  _self : HybridSuite,
  seed : Bytes,
) -> Bytes {
  @mooncry.ed25519_public_key(seed)
}

///|
pub impl CryptoSuite for HybridSuite with fn sign(
  _self : HybridSuite,
  seed : Bytes,
  payload : Bytes,
) -> @types.SignatureBlock {
  { algorithm: "Ed25519", signature: @mooncry.ed25519_sign(seed, payload), }
}

///|
pub impl CryptoSuite for HybridSuite with fn verify(
  _self : HybridSuite,
  public_key : Bytes,
  payload : Bytes,
  signature : @types.SignatureBlock,
) -> Bool {
  signature.algorithm == "Ed25519" &&
  @mooncry.ed25519_verify(public_key, payload, signature.signature)
}

///|
pub impl CryptoSuite for HybridSuite with fn archive_hash(
  _self : HybridSuite,
  records : Array[Bytes],
) -> Bytes {
  sha256(concat_records(records))
}

///|
pub impl CryptoSuite for PqOnlySuite with fn suite_id(_self : PqOnlySuite) -> String {
  "PQ_ONLY_1"
}

///|
/// 占位语义：PQC 签名缺失，公钥即种子（对称占位），V2 替换。
pub impl CryptoSuite for PqOnlySuite with fn generate_key(
  _self : PqOnlySuite,
  entropy : Bytes,
) -> Bytes {
  derive_seed(entropy)
}

///|
/// 占位语义：公钥 = 种子（对称占位）。
pub impl CryptoSuite for PqOnlySuite with fn public_key(
  _self : PqOnlySuite,
  seed : Bytes,
) -> Bytes {
  seed
}

///|
pub impl CryptoSuite for PqOnlySuite with fn sign(
  _self : PqOnlySuite,
  seed : Bytes,
  payload : Bytes,
) -> @types.SignatureBlock {
  { algorithm: "PQ-PLACEHOLDER", signature: hmac_sha256(seed, payload), }
}

///|
pub impl CryptoSuite for PqOnlySuite with fn verify(
  _self : PqOnlySuite,
  public_key : Bytes,
  payload : Bytes,
  signature : @types.SignatureBlock,
) -> Bool {
  signature.algorithm == "PQ-PLACEHOLDER" &&
  hmac_sha256(public_key, payload) == signature.signature
}

///|
pub impl CryptoSuite for PqOnlySuite with fn archive_hash(
  _self : PqOnlySuite,
  records : Array[Bytes],
) -> Bytes {
  sha256(concat_records(records))
}

///|
pub impl CryptoSuite for ArchiveSuite with fn suite_id(_self : ArchiveSuite) -> String {
  "ARCHIVE"
}

///|
pub impl CryptoSuite for ArchiveSuite with fn generate_key(
  _self : ArchiveSuite,
  entropy : Bytes,
) -> Bytes {
  derive_seed(entropy)
}

///|
pub impl CryptoSuite for ArchiveSuite with fn public_key(
  _self : ArchiveSuite,
  seed : Bytes,
) -> Bytes {
  seed
}

///|
pub impl CryptoSuite for ArchiveSuite with fn sign(
  _self : ArchiveSuite,
  seed : Bytes,
  payload : Bytes,
) -> @types.SignatureBlock {
  { algorithm: "HMAC-SHA256", signature: hmac_sha256(seed, payload), }
}

///|
pub impl CryptoSuite for ArchiveSuite with fn verify(
  _self : ArchiveSuite,
  public_key : Bytes,
  payload : Bytes,
  signature : @types.SignatureBlock,
) -> Bool {
  signature.algorithm == "HMAC-SHA256" &&
  hmac_sha256(public_key, payload) == signature.signature
}

///|
/// 归档套件哈希带密钥（HMAC），与前三套件的明文 SHA-256 归档区分。
pub impl CryptoSuite for ArchiveSuite with fn archive_hash(
  _self : ArchiveSuite,
  records : Array[Bytes],
) -> Bytes {
  hmac_sha256(_self.archive_key, concat_records(records))
}
