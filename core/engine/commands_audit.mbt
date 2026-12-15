///|
// T020 审计链接线（US-6/FR-024）：引擎事件 → 签名审计链静默留痕
//（不逐条推送引擎事件，避免事件噪声；/audit 命令查询链内容），
// /audit [limit] 链完整性校验 + 时间序分页输出带签名记录。

///|
/// 审计留痕（FR-024）：按引擎时钟静默追加签名链记录。
fn Engine::audit_log(
  self : Engine,
  event_type : String,
  subject_id : String,
  content : String,
) -> Unit {
  let _ = self.audit.append(event_type, self.now_ms, subject_id, content)
}

///|
/// /audit [limit]（FR-024/SC-003）：链完整性校验（通过/断裂点定位）+
/// 时间序分页输出带签名记录（下标｜时间戳｜事件｜主体｜记录哈希前缀｜签名算法）。
fn Engine::cmd_audit(
  self : Engine,
  limit : Int32?,
) -> Array[@types.EngineEvent] {
  let total = self.audit.len()
  let page = self.audit.page(limit)
  let shown = page.length()
  let header : String = match self.audit.verify() {
    @audit.ChainCheck::ChainOk =>
      "审计链校验：通过（共 " +
      total.to_string() +
      " 条，显示最近 " +
      shown.to_string() +
      " 条）"
    @audit.ChainCheck::ChainBroken(idx, reason) =>
      "审计链校验：失败——断裂点 #" +
      idx.to_string() +
      "（" +
      reason +
      "）；共 " +
      total.to_string() +
      " 条，显示最近 " +
      shown.to_string() +
      " 条"
  }
  let lines : Array[String] = []
  let base = total - shown
  for i in 0..<shown {
    let record = page[i]
    let hash_prefix = @crypto.bytes_to_hex(record.record_hash)[:8].to_owned()
    let sig_text = match record.signature {
      Some(sig) => sig.algorithm
      None => "无签名"
    }
    lines.push(
      "#" +
      (base + i).to_string() +
      " [" +
      record.timestamp_ms.to_string() +
      "] " +
      record.event_type +
      " " +
      record.subject_id +
      "｜记录哈希 " +
      hash_prefix +
      "…｜签名 " +
      sig_text,
    )
  }
  [
    @types.EngineEvent::MessageShown(
      @types.MsgRole::System,
      header + "\n" + lines.join("\n"),
    ),
  ]
}
