///|
// T020 签名审计链（US-6/FR-024）：逐事件哈希链记录（前条哈希 + 本条签名）、
//   链完整性校验与篡改定位、时间序分页查询；归档签名走 ARCHIVE 套件
//   （HMAC-SHA256，FR-022）；链首为创世记录（前条哈希为 GENESIS_PREV_HASH
//   哨兵值）。记录哈希与签名覆盖规范化体：
//   事件类型|时间戳|主体|内容摘要|前条哈希。

///|
/// 链校验结果：完整通过 / 首处断裂（记录下标 + 原因文案）。
#derive(Eq, @debug.Debug)
pub(all) enum ChainCheck {
  ChainOk
  ChainBroken(Int32, String)
}

///|
/// 签名审计链（追加式哈希链，FR-024）：records[0] 为创世记录。
pub struct AuditChain {
  suite : &@crypto.CryptoSuite // 归档签名套件（ARCHIVE：HMAC-SHA256）
  key : Bytes // 签名密钥（ARCHIVE 归档密钥）
  records : Array[@types.AuditRecord] // 时间序记录（追加式）
}

///|
/// 构造审计链：注入签名套件与密钥；链首追加创世记录（哨兵前哈希）。
pub fn AuditChain::new(suite : &@crypto.CryptoSuite, key : Bytes) -> AuditChain {
  let chain : AuditChain = { suite, key, records: [], }
  chain.records.push(
    chain.make_record(
      "GENESIS",
      0L,
      "apo",
      "apo:audit:genesis",
      @types.GENESIS_PREV_HASH,
    ),
  )
  chain
}

///|
/// 记录规范化体（哈希与签名的覆盖范围，FR-024）。
fn record_body(
  event_type : String,
  timestamp_ms : Int64,
  subject_id : String,
  content_digest : Bytes,
  prev_hash : Bytes,
) -> Bytes {
  @utf8.encode(
    event_type +
    "|" +
    timestamp_ms.to_string() +
    "|" +
    subject_id +
    "|" +
    @crypto.bytes_to_hex(content_digest) +
    "|" +
    @crypto.bytes_to_hex(prev_hash),
  )
}

///|
/// 构建链记录：内容摘要（SHA-256）→ 记录哈希（规范化体）→ 套件签名。
fn AuditChain::make_record(
  self : AuditChain,
  event_type : String,
  timestamp_ms : Int64,
  subject_id : String,
  content : String,
  prev_hash : Bytes,
) -> @types.AuditRecord {
  let content_digest = @crypto.sha256(@utf8.encode(content))
  let body = record_body(
    event_type, timestamp_ms, subject_id, content_digest, prev_hash,
  )
  let record_hash = @crypto.sha256(body)
  let signature = self.suite.sign(self.key, body)
  {
    event_type,
    timestamp_ms,
    subject_id,
    content_digest,
    prev_hash,
    record_hash,
    signature: Some(signature),
  }
}

///|
/// 追加事件记录：前条哈希 = 尾记录哈希（空链为创世哨兵）；
/// 返回已入链记录（含哈希与签名块）。
pub fn AuditChain::append(
  self : AuditChain,
  event_type : String,
  timestamp_ms : Int64,
  subject_id : String,
  content : String,
) -> @types.AuditRecord {
  let prev : Bytes = if self.records.is_empty() {
    @types.GENESIS_PREV_HASH
  } else {
    self.records[self.records.length() - 1].record_hash
  }
  let record = self.make_record(
    event_type, timestamp_ms, subject_id, content, prev,
  )
  self.records.push(record)
  record
}

///|
/// 链完整性校验与篡改定位（FR-024）：逐记录重算哈希（内容篡改）、
/// 验签（签名替换）、校验前条链接与链首哨兵（删改/乱序）；
/// 首处断裂返回下标与原因。
pub fn AuditChain::verify(self : AuditChain) -> ChainCheck {
  for i in 0..<self.records.length() {
    let record = self.records[i]
    let body = record_body(
      record.event_type,
      record.timestamp_ms,
      record.subject_id,
      record.content_digest,
      record.prev_hash,
    )
    // 1. 记录哈希重算：任何覆盖字段被篡改 → 哈希不匹配
    if @crypto.sha256(body) != record.record_hash {
      return ChainBroken(i, "记录哈希不匹配（内容被篡改）")
    }
    // 2. 归档签名校验
    match record.signature {
      Some(sig) =>
        if !self.suite.verify(self.key, body, sig) {
          return ChainBroken(i, "记录签名不匹配")
        }
      None => return ChainBroken(i, "记录缺少签名")
    }
    // 3. 前条哈希链接：链首必须为创世哨兵，其后逐条相接
    if i == 0 {
      if !record.is_genesis() {
        return ChainBroken(0, "链首前条哈希非创世哨兵")
      }
    } else if record.prev_hash != self.records[i - 1].record_hash {
      return ChainBroken(i, "前条哈希链接断裂")
    }
  }
  ChainOk
}

///|
/// 时间序分页（/audit [limit]）：None 全量；Some(n) 取最近 n 条
/// （时间序保留）；返回记录副本（外部篡改需经 restore 回填方可生效）。
pub fn AuditChain::page(
  self : AuditChain,
  limit : Int32?,
) -> Array[@types.AuditRecord] {
  let total = self.records.length()
  let start : Int32 = match limit {
    None => 0
    Some(n) => if n >= total { 0 } else { total - n }
  }
  let out : Array[@types.AuditRecord] = []
  for i in start..<total {
    out.push(self.records[i])
  }
  out
}

///|
/// 全量记录（时间序副本，含创世记录）。
pub fn AuditChain::all(self : AuditChain) -> Array[@types.AuditRecord] {
  self.page(None)
}

///|
/// 记录数（含创世记录）。
pub fn AuditChain::len(self : AuditChain) -> Int32 {
  self.records.length()
}

///|
/// 整链回填（持久化恢复/篡改检测入口）：清空后按序替换。
pub fn AuditChain::restore(
  self : AuditChain,
  records : Array[@types.AuditRecord],
) -> Unit {
  self.records.clear()
  for record in records {
    self.records.push(record)
  }
}
