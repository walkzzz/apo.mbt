///|
// T020 审计链黑盒测试：链构建（创世+追加+前哈希相接）、完整性校验、
// 篡改定位（内容篡改/签名替换/记录删除/链首乱序）、时间序分页。

///|
test "audit_chain_builds_genesis_and_appends" {
  let key = @crypto.sha256(b"apo:test:archive-key")
  let chain = @audit.AuditChain::new(@crypto.archive_suite(key), key)
  // 创世记录：哨兵前哈希 + 带归档签名
  assert_eq(chain.len(), 1)
  let genesis = chain.all()[0]
  assert_eq(genesis.event_type, "GENESIS")
  assert_true(genesis.is_genesis())
  assert_true(genesis.signature is Some(_))
  // 追加：前条哈希逐条相接，逐条带签名
  let r1 = chain.append("REGISTER", 1000L, "a-1", "接入 Agent a-1")
  let r2 = chain.append(
    "TASK_STATUS", 1001L, "task-1", "状态流转 → 规划中",
  )
  assert_eq(chain.len(), 3)
  assert_true(r1.prev_hash == genesis.record_hash)
  assert_true(r2.prev_hash == r1.record_hash)
  assert_true(r1.signature is Some(_))
  assert_true(r2.signature is Some(_))
  assert_true(chain.verify() is @audit.ChainCheck::ChainOk)
}

///|
test "audit_chain_localizes_tampered_content" {
  let key = @crypto.sha256(b"apo:test:archive-key")
  let chain = @audit.AuditChain::new(@crypto.archive_suite(key), key)
  let _ = chain.append("REGISTER", 1000L, "a-1", "接入 Agent a-1")
  let _ = chain.append(
    "TASK_STATUS", 1001L, "task-1", "状态流转 → 规划中",
  )
  // 篡改 #1 内容摘要 → 记录哈希重算不匹配，断裂点定位 #1（SC-003）
  let records = chain.all()
  records[1] = { ..records[1], content_digest: @crypto.sha256(b"tampered"), }
  chain.restore(records)
  match chain.verify() {
    @audit.ChainCheck::ChainBroken(idx, reason) => {
      assert_eq(idx, 1)
      assert_true(reason.contains("记录哈希不匹配"))
    }
    @audit.ChainCheck::ChainOk => fail("期望检测到内容篡改")
  }
}

///|
test "audit_chain_localizes_tampered_signature" {
  let key = @crypto.sha256(b"apo:test:archive-key")
  let chain = @audit.AuditChain::new(@crypto.archive_suite(key), key)
  let _ = chain.append("REGISTER", 1000L, "a-1", "接入 Agent a-1")
  let _ = chain.append(
    "TASK_STATUS", 1001L, "task-1", "状态流转 → 规划中",
  )
  // #2 签名块替换为 #1 的签名（哈希可重算通过 → 验签失败定位 #2）
  let records = chain.all()
  let sig1 = match records[1].signature {
    Some(sig) => sig
    None => fail("期望 #1 带签名")
  }
  records[2] = { ..records[2], signature: Some(sig1), }
  chain.restore(records)
  match chain.verify() {
    @audit.ChainCheck::ChainBroken(idx, reason) => {
      assert_eq(idx, 2)
      assert_true(reason.contains("记录签名不匹配"))
    }
    @audit.ChainCheck::ChainOk => fail("期望检测到签名篡改")
  }
  // 签名整体抹除 → 缺少签名定位同一下标
  let stripped = chain.all()
  stripped[2] = { ..stripped[2], signature: None, }
  chain.restore(stripped)
  match chain.verify() {
    @audit.ChainCheck::ChainBroken(idx, reason) => {
      assert_eq(idx, 2)
      assert_true(reason.contains("记录缺少签名"))
    }
    @audit.ChainCheck::ChainOk => fail("期望检测到签名缺失")
  }
}

///|
test "audit_chain_localizes_removed_record" {
  let key = @crypto.sha256(b"apo:test:archive-key")
  let chain = @audit.AuditChain::new(@crypto.archive_suite(key), key)
  let _ = chain.append("REGISTER", 1000L, "a-1", "接入 Agent a-1")
  let _ = chain.append("TASK_ACCEPT", 1001L, "task-1", "受理任务")
  let _ = chain.append(
    "TASK_STATUS", 1002L, "task-1", "状态流转 → 规划中",
  )
  // 删除中间记录 → 后继前哈希链接断裂，定位被删记录的后一条
  let records = chain.all()
  let spliced = [records[0], records[1], records[3]]
  chain.restore(spliced)
  match chain.verify() {
    @audit.ChainCheck::ChainBroken(idx, reason) => {
      assert_eq(idx, 2)
      assert_true(reason.contains("前条哈希链接断裂"))
    }
    @audit.ChainCheck::ChainOk => fail("期望检测到记录删除")
  }
}

///|
test "audit_chain_localizes_reordered_head" {
  let key = @crypto.sha256(b"apo:test:archive-key")
  let chain = @audit.AuditChain::new(@crypto.archive_suite(key), key)
  let _ = chain.append("REGISTER", 1000L, "a-1", "接入 Agent a-1")
  let _ = chain.append("TASK_ACCEPT", 1001L, "task-1", "受理任务")
  // 链首换为非创世记录 → 哨兵校验失败，定位 #0
  let records = chain.all()
  let reordered = [records[1], records[0], records[2]]
  chain.restore(reordered)
  match chain.verify() {
    @audit.ChainCheck::ChainBroken(idx, reason) => {
      assert_eq(idx, 0)
      assert_true(reason.contains("创世哨兵"))
    }
    @audit.ChainCheck::ChainOk => fail("期望检测到链首乱序")
  }
}

///|
test "audit_chain_pages_recent_records_in_time_order" {
  let key = @crypto.sha256(b"apo:test:archive-key")
  let chain = @audit.AuditChain::new(@crypto.archive_suite(key), key)
  let _ = chain.append("E1", 1000L, "s-1", "事件一")
  let _ = chain.append("E2", 1001L, "s-1", "事件二")
  let _ = chain.append("E3", 1002L, "s-2", "事件三")
  let _ = chain.append("E4", 1003L, "s-2", "事件四")
  let _ = chain.append("E5", 1004L, "s-2", "事件五")
  // 全量：创世 + 5 条（时间序，创世在首）
  let all = chain.page(None)
  assert_eq(all.length(), 6)
  assert_eq(all[0].event_type, "GENESIS")
  assert_eq(all[5].event_type, "E5")
  // 最近 3 条：时间序保留
  let last3 = chain.page(Some(3))
  assert_eq(last3.length(), 3)
  assert_eq(last3[0].event_type, "E3")
  assert_eq(last3[2].event_type, "E5")
  // limit 超过总数 → 全量；limit 0 → 空
  assert_eq(chain.page(Some(99)).length(), 6)
  assert_eq(chain.page(Some(0)).length(), 0)
}
