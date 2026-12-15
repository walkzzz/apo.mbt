///|
// T014 黑盒测试：套件策略校验（FR-022）——
// L1-L4 风险等级 × 四类套件矩阵、高风险禁止纯传统算法、审计归档强制 ARCHIVE。

///|
/// 风险 × 套件矩阵：L1/L2 全放行；L3/L4 仅 HYBRID_1/PQ_ONLY_1。
test "risk_suite_policy_matrix" {
  let legacy = @types.CipherSuite::LEGACY
  let hybrid = @types.CipherSuite::HYBRID_1
  let pq = @types.CipherSuite::PQ_ONLY_1
  let archive = @types.CipherSuite::ARCHIVE
  // 低风险：四类套件均可
  assert_true(@crypto.suite_allowed_for(@crypto.RiskLevel::L1, legacy))
  assert_true(@crypto.suite_allowed_for(@crypto.RiskLevel::L1, hybrid))
  assert_true(@crypto.suite_allowed_for(@crypto.RiskLevel::L1, pq))
  assert_true(@crypto.suite_allowed_for(@crypto.RiskLevel::L1, archive))
  assert_true(@crypto.suite_allowed_for(@crypto.RiskLevel::L2, legacy))
  assert_true(@crypto.suite_allowed_for(@crypto.RiskLevel::L2, hybrid))
  // 高风险：禁止纯传统算法与归档套件
  assert_false(@crypto.suite_allowed_for(@crypto.RiskLevel::L3, legacy))
  assert_true(@crypto.suite_allowed_for(@crypto.RiskLevel::L3, hybrid))
  assert_true(@crypto.suite_allowed_for(@crypto.RiskLevel::L3, pq))
  assert_false(@crypto.suite_allowed_for(@crypto.RiskLevel::L3, archive))
  assert_false(@crypto.suite_allowed_for(@crypto.RiskLevel::L4, legacy))
  assert_true(@crypto.suite_allowed_for(@crypto.RiskLevel::L4, hybrid))
  assert_true(@crypto.suite_allowed_for(@crypto.RiskLevel::L4, pq))
}

///|
/// 强制校验：违规返回可留痕原因，合规放行。
test "enforce_suite_policy_messages" {
  // 合规：L4 + HYBRID_1
  assert_true(
    @crypto.enforce_suite_policy(
      @crypto.RiskLevel::L4,
      @types.CipherSuite::HYBRID_1,
    )
    is Ok(_),
  )
  // 违规：L3 + LEGACY → 拒绝并给出告警原因
  let r = @crypto.enforce_suite_policy(
    @crypto.RiskLevel::L3,
    @types.CipherSuite::LEGACY,
  )
  match r {
    Err(reason) => {
      assert_true(reason.contains("L3"))
      assert_true(reason.contains("禁止"))
      assert_true(reason.contains("HYBRID_1"))
    }
    Ok(_) => abort("expected policy violation")
  }
  // 风险等级文案
  assert_eq(@crypto.RiskLevel::L4.label(), "L4（极高）")
}

///|
/// 审计归档强制 ARCHIVE：其他套件拒绝。
test "audit_archive_suite_enforced" {
  assert_true(@crypto.enforce_audit_suite(@types.CipherSuite::ARCHIVE) is Ok(_))
  let r = @crypto.enforce_audit_suite(@types.CipherSuite::HYBRID_1)
  match r {
    Err(reason) => assert_true(reason.contains("ARCHIVE"))
    Ok(_) => abort("expected archive violation")
  }
  assert_true(@crypto.enforce_audit_suite(@types.CipherSuite::LEGACY) is Err(_))
  assert_true(
    @crypto.enforce_audit_suite(@types.CipherSuite::PQ_ONLY_1) is Err(_),
  )
}

///|
/// 不变量：风险等级标签四级全覆盖（告警文案不得出现空串/遗漏分支）。
test "risk_level_labels_are_total" {
  assert_eq(@crypto.RiskLevel::L1.label(), "L1（低）")
  assert_eq(@crypto.RiskLevel::L2.label(), "L2（中）")
  assert_eq(@crypto.RiskLevel::L3.label(), "L3（高）")
  assert_eq(@crypto.RiskLevel::L4.label(), "L4（极高）")
}

///|
/// 不变量：违规原因必须点名具体套件；ARCHIVE 分支不得被策略文案遗漏。
test "policy_reason_names_archive_suite" {
  let r = @crypto.enforce_suite_policy(
    @crypto.RiskLevel::L4,
    @types.CipherSuite::ARCHIVE,
  )
  match r {
    Err(reason) => assert_true(reason.contains("ARCHIVE"))
    Ok(_) => abort("expected policy violation for ARCHIVE at L4")
  }
}
