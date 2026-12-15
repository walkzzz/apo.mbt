///|
// T014 套件策略校验（FR-022，US-5）：
//   操作风险等级 L1-L4 建模；
//   L3/L4 高风险操作禁止降级到纯传统算法（强制 HYBRID_1/PQ_ONLY_1）；
//   审计归档强制 ARCHIVE 套件。

///|
/// 操作风险等级：L1（最低）～ L4（最高）。
#derive(Eq, @debug.Debug)
pub(all) enum RiskLevel {
  L1
  L2
  L3
  L4
}

///|
pub extend RiskLevel with Eq::{equal, not_equal}

///|
/// 风险等级中文名（告警/提示文案用）。
pub fn RiskLevel::label(self : RiskLevel) -> String {
  match self {
    L1 => "L1（低）"
    L2 => "L2（中）"
    L3 => "L3（高）"
    L4 => "L4（极高）"
  }
}

///|
/// 套件是否满足指定风险等级的安全要求（FR-022）：
/// - L1/L2：四类套件均可（允许传统算法）；
/// - L3/L4：仅 HYBRID_1 / PQ_ONLY_1（禁止降级到纯传统算法）。
pub fn suite_allowed_for(risk : RiskLevel, suite : @types.CipherSuite) -> Bool {
  match risk {
    L1 | L2 => true
    L3 | L4 =>
      match suite {
        HYBRID_1 | PQ_ONLY_1 => true
        LEGACY | ARCHIVE => false
      }
  }
}

///|
/// 套件策略强制校验：高风险操作使用纯传统套件 → 拒绝（返回违规原因，供告警留痕）。
pub fn enforce_suite_policy(
  risk : RiskLevel,
  suite : @types.CipherSuite,
) -> Result[Unit, String] {
  if suite_allowed_for(risk, suite) {
    Ok(())
  } else {
    Err(
      risk.label() +
      " 高风险操作禁止降级到纯传统算法（当前套件 " +
      suite_label(suite) +
      "），必须使用 HYBRID_1 或 PQ_ONLY_1",
    )
  }
}

///|
/// 审计归档套件强制：非 ARCHIVE 套件的归档请求 → 拒绝。
pub fn enforce_audit_suite(suite : @types.CipherSuite) -> Result[Unit, String] {
  if suite is @types.CipherSuite::ARCHIVE {
    Ok(())
  } else {
    Err(
      "审计归档必须使用 ARCHIVE 套件（当前 " +
      suite_label(suite) +
      "）",
    )
  }
}

///|
/// 套件标识字符串（提示文案用）。
fn suite_label(suite : @types.CipherSuite) -> String {
  match suite {
    LEGACY => "LEGACY"
    HYBRID_1 => "HYBRID_1"
    PQ_ONLY_1 => "PQ_ONLY_1"
    ARCHIVE => "ARCHIVE"
  }
}
