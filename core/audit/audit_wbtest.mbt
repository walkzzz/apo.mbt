///|
// T020 白盒不变量测试：审计链创世哨兵与前哈希相接（FR-024）。
// 黑盒行为测试见 audit_test.mbt；本文件只验证包内构造不变量。

///|
/// new() 自带创世记录（其 prev_hash 为 GENESIS_PREV_HASH 哨兵）；
/// 其后每条 append 严格链接前一条记录哈希，且记录哈希随内容变化。
test "wb_append_links_genesis_sentinel_then_previous" {
  let key = @crypto.sha256(b"apo:wb:archive-key")
  let chain = AuditChain::new(@crypto.archive_suite(key), key)
  assert_true(chain.records[0].prev_hash == @types.GENESIS_PREV_HASH)
  let r1 = chain.append("E1", 1_000L, "s-1", "first")
  assert_true(r1.prev_hash == chain.records[0].record_hash)
  let r2 = chain.append("E2", 1_001L, "s-1", "second")
  assert_true(r2.prev_hash == r1.record_hash)
  assert_true(r1.record_hash != r2.record_hash)
  assert_true(chain.verify() is ChainCheck::ChainOk)
}
