///|
// T008 凭证初始化集成：注册时签发 GB/Z 185 身份凭证（身份码 + 凭证编号），
// 经 CryptoSuite 生成 Ed25519 密钥对。非法/重复注册报文拒绝：错误经
// RegistryError 上抛给调用方（engine → audit 管线负责审计留痕，T015/T017）。

///|
/// 签发结果：凭证 + 密钥对。`seed` 为私钥种子，仅 Agent 自持，总线/注册表不留存。
#derive(Eq, @debug.Debug)
pub(all) struct IssuedCredential {
  credential : @types.AgentCredential
  seed : Bytes
  public_key : Bytes
}

///|
/// 签发身份凭证（US-2 AC1）：
/// - 身份码 `G185-AG-XXXX`：按 agent_id 哈希派生（同一 Agent 稳定可复现）；
/// - 凭证编号 `CRED-XXXXXXXX`：按 agent_id + 签发时刻派生（每次签发唯一）；
/// - Ed25519 密钥对：种子经 SHA-256 派生，公钥随注册报文上送。
pub fn issue_credential(
  suite : &@crypto.CryptoSuite,
  agent_id : @types.AgentId,
  now_ms : Int64,
) -> IssuedCredential {
  let id_text = agent_id.text()
  let id_hash_hex = @crypto.bytes_to_hex(@crypto.sha256(@utf8.encode(id_text)))
  let identity_code = "G185-AG-" + id_hash_hex[:4].to_owned()
  let cred_hash_hex = @crypto.bytes_to_hex(
    @crypto.sha256(
      @utf8.encode(id_text + ":" + now_ms.to_string() + ":apo-credential"),
    ),
  )
  let credential_id = "CRED-" + cred_hash_hex[:8].to_owned()
  let seed = @crypto.sha256(
    @utf8.encode(id_text + ":" + now_ms.to_string() + ":apo-credential-key"),
  )
  let public_key = suite.public_key(seed)
  let credential : @types.AgentCredential = {
    identity_code,
    credential_id: @types.CredentialId(credential_id),
    suite: cipher_suite_of(suite),
    status: @types.CredentialStatus::Issued,
    issued_at_ms: now_ms,
    updated_at_ms: now_ms,
  }
  { credential, seed, public_key, }
}

///|
/// Agent 侧一键身份引导：签发凭证 → 组装摘要 → 自签 REGISTER 报文。
/// 调用方随后经 `Registry::handle_register` 入表（签名校验后入表，FR-005）。
pub fn build_credential_register(
  suite : &@crypto.CryptoSuite,
  agent_id : @types.AgentId,
  name : String,
  agent_type : String,
  capabilities : Array[@types.Capability],
  endpoint : String,
  now_ms : Int64,
  seq_ : Int64,
) -> (IssuedCredential, @messaging.Message) {
  let issued = issue_credential(suite, agent_id, now_ms)
  let summary : @types.AgentSummary = {
    agent_id,
    name,
    agent_type,
    online: @types.OnlineStatus::Online,
    last_heartbeat_ms: now_ms,
    capabilities,
    identity_code: issued.credential.identity_code,
    credential_id: issued.credential.credential_id,
    endpoint,
  }
  let payload : RegisterPayload = { summary, public_key: issued.public_key, }
  let unsigned = @messaging.new_message(
    msg_id=@types.MsgId("reg-" + seq_.to_string()),
    task_id=@types.TaskId("t-reg"),
    session_id=@types.SessionId("s-reg"),
    group_id=@types.GroupId("g-reg"),
    sender_id=agent_id,
    sender_identity_code=issued.credential.identity_code,
    receiver=@types.AgentId("a-orchestrator"),
    role=@types.MsgRole::System,
    msg_type=@types.MsgType::REGISTER,
    collab_type=@types.CollabType::FreeDiscuss,
    converge_status=@types.ConvergeStatus::DISCUSSING,
    timestamp_ms=now_ms,
    seq=seq_,
    payload=@json.to_json(payload).stringify(),
    session_nonce="nonce-reg",
  )
  (issued, @messaging.sign_message(suite, issued.seed, unsigned))
}

///|
/// 内部：套件标识字符串 → 套件枚举（与 core/crypto 套件 ID 一一对应）。
fn cipher_suite_of(suite : &@crypto.CryptoSuite) -> @types.CipherSuite {
  match suite.suite_id() {
    "HYBRID_1" => @types.CipherSuite::HYBRID_1
    "PQ_ONLY_1" => @types.CipherSuite::PQ_ONLY_1
    "ARCHIVE" => @types.CipherSuite::ARCHIVE
    _ => @types.CipherSuite::LEGACY
  }
}
