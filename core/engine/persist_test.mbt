///|
// T021 持久化与恢复黑盒测试（US-8/SC-007/FR-022~025/FR-030，Edge"页面关闭"）：
// 全链路 0 丢失回放（注册表/任务历史/审计链）、未完成任务恢复为可重试
// 中断态（ABORTED → /retry → /approve 闭环）、卸载同步快照（恢复后不可见）、
// 未挂接端口/空存储（首次启动）边界、持久层篡改检测（审计链校验失败）。

///|
/// 篡改审计链快照：交换前两条记录（创世记录移位 → 链首校验失败），
/// 模拟持久层被篡改。Json 构造子跨包只读，
/// 故经模式匹配解构后原地交换数组元素、整体回存同一快照值实现。
fn tamper_audit_snapshot(mem : @types.MemStorage) -> Unit {
  let port : &@types.StoragePort = mem
  match port.load(@types.NS_AUDIT, "snapshot") {
    Some(snapshot) =>
      match snapshot {
        @json.Json::Object(fields) =>
          match fields.get("records") {
            Some(@json.Json::Array(records)) =>
              if records.length() >= 2 {
                records.swap(0, 1) // 原地交换：首条不再是创世记录 → 断链
                port.save(@types.NS_AUDIT, "snapshot", snapshot)
              }
            _ => ()
          }
        _ => ()
      }
    None => ()
  }
}

///|
/// 未挂接端口：restore 拒绝并 Alert 提示（生产由外壳挂接存储适配器）。
test "restore_without_storage_alerts" {
  let engine = @engine.Engine::new(1_000L)
  let events = engine.restore()
  assert_true(
    has_shown(events, @types.MsgRole::Alert, "未挂接持久化端口"),
  )
}

///|
/// 空存储（首次启动）：全空重建不崩溃，恢复摘要回报 0 基线，引擎功能正常。
test "restore_empty_storage_first_boot" {
  let mem = @types.MemStorage::new()
  let engine = @engine.Engine::new(1_000L)
  engine.attach_storage(mem)
  let events = engine.restore()
  assert_true(
    has_shown(
      events,
      @types.MsgRole::System,
      "已从持久层恢复：注册表 0 项｜任务 0 条",
    ),
  )
  // 首次启动后引擎功能正常
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  let list = engine.execute(@engine.submit("/list"))
  assert_true(has_shown(list, @types.MsgRole::System, "已注册 Agent（1）"))
}

///|
/// 全链路 0 丢失回放（SC-007）：注册表条目、任务历史（含完成态）、
/// 签名审计链（含原始记录与创世链）恢复后逐项可查、校验通过。
test "full_roundtrip_restore_zero_loss" {
  let mem = @types.MemStorage::new()
  let engine = @engine.Engine::new(1_000L)
  engine.attach_storage(mem)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 文档AgentB 写技术文档"),
  )
  engine.set_runner(@types.AgentId("a-1"), fixed_runner("初稿完成"))
  engine.set_runner(@types.AgentId("a-2"), fixed_runner("复核完成"))
  let _ = engine.execute(@engine.submit("写技术文档"))
  // 落盘前基线：任务已完成、审计链校验通过
  let tree = engine.execute(@engine.submit("/task"))
  assert_true(
    has_shown(
      tree,
      @types.MsgRole::System,
      "「写技术文档」（task-1）[已完成]",
    ),
  )
  let audit = engine.execute(@engine.submit("/audit"))
  assert_true(
    has_shown(audit, @types.MsgRole::System, "审计链校验：通过"),
  )
  // 重启：新引擎实例挂接同一存储 → 整体恢复
  let engine2 = @engine.Engine::new(2_000L)
  engine2.attach_storage(mem)
  let restored = engine2.restore()
  assert_true(
    has_shown(
      restored,
      @types.MsgRole::System,
      "已从持久层恢复：注册表 2 项｜任务 3 条",
    ),
  )
  // 注册表 0 丢失：两个 Agent 摘要原样回填
  let list2 = engine2.execute(@engine.submit("/list"))
  assert_true(
    has_shown(list2, @types.MsgRole::System, "已注册 Agent（2）"),
  )
  assert_true(has_shown(list2, @types.MsgRole::System, "a-1（文档AgentA）"))
  assert_true(has_shown(list2, @types.MsgRole::System, "a-2（文档AgentB）"))
  // 任务历史 0 丢失：完成态原样回填（不误标为中断态）
  let tree2 = engine2.execute(@engine.submit("/task"))
  assert_true(
    has_shown(
      tree2,
      @types.MsgRole::System,
      "「写技术文档」（task-1）[已完成]",
    ),
  )
  // 审计链 0 丢失：原始记录（注册/受理/状态迁移）可查 + 校验通过 + RESTORE 留痕
  let audit2 = engine2.execute(@engine.submit("/audit"))
  assert_true(
    has_shown(audit2, @types.MsgRole::System, "审计链校验：通过"),
  )
  assert_true(has_shown(audit2, @types.MsgRole::System, "REGISTER"))
  assert_true(has_shown(audit2, @types.MsgRole::System, "TASK_ACCEPT"))
  assert_true(has_shown(audit2, @types.MsgRole::System, "RESTORE"))
}

///|
/// 未完成任务恢复为可重试中断态（Edge"页面关闭"）：
/// 高风险挂起（等待人工）→ 页面关闭 → 恢复后已中止（可 /retry）→
/// /retry 原请求重提 → /approve 放行 → 完成闭环。
test "interrupted_task_marked_retryable_after_restore" {
  let mem = @types.MemStorage::new()
  let engine = @engine.Engine::new(1_000L)
  engine.attach_storage(mem)
  let _ = engine.execute(
    @engine.submit("/register a-1 运维Agent 高风险删除生产库"),
  )
  // FR-013/Edge：高风险任务受理即挂起（等待人工）→ 页面关闭（未落终态）
  let _ = engine.execute(@engine.submit("高风险删除生产库"))
  let tree = engine.execute(@engine.submit("/task"))
  assert_true(has_shown(tree, @types.MsgRole::System, "[等待人工]"))
  // 重启恢复：进行中任务标记为可重试中断态（已中止）
  let engine2 = @engine.Engine::new(2_000L)
  engine2.attach_storage(mem)
  let restored = engine2.restore()
  assert_true(
    has_shown(
      restored,
      @types.MsgRole::System,
      "其中 1 条标记为可重试中断态",
    ),
  )
  // T076：光说「1 条中断」不够——这条原本是「在等你裁决」的。
  // 刷新不会替人批准，摘要得把这句话说出来，否则「有件事等你」在刷新后被吞掉。
  assert_true(
    has_shown(
      restored,
      @types.MsgRole::System,
      "含 1 条原本在等你裁决",
    ),
  )
  let tree2 = engine2.execute(@engine.submit("/task"))
  assert_true(
    has_shown(
      tree2,
      @types.MsgRole::System,
      "「高风险删除生产库」（task-1）[已中止]",
    ),
  )
  // /retry：原请求重新提交（新任务）→ 再次高风险挂起
  let retried = engine2.execute(@engine.submit("/retry task-1"))
  assert_true(
    has_shown(retried, @types.MsgRole::System, "任务重试：task-1"),
  )
  let tree3 = engine2.execute(@engine.submit("/task"))
  assert_true(
    has_shown(tree3, @types.MsgRole::System, "（task-2）[等待人工]"),
  )
  // /approve 放行 → 完成（中断恢复闭环）
  engine2.set_runner(@types.AgentId("a-1"), fixed_runner("删除完成"))
  let approved = engine2.execute(@engine.submit("/approve task-2"))
  assert_true(
    has_shown(approved, @types.MsgRole::Orchestrator, "任务完成：task-2"),
  )
  let tree4 = engine2.execute(@engine.submit("/task"))
  assert_true(
    has_shown(
      tree4,
      @types.MsgRole::System,
      "「高风险删除生产库」（task-2）[已完成]",
    ),
  )
}

///|
/// 卸载同步快照：/unload 后注册表条目从快照移除，恢复后不可见（0 残留）。
test "unload_persisted_then_restore_shows_removal" {
  let mem = @types.MemStorage::new()
  let engine = @engine.Engine::new(1_000L)
  engine.attach_storage(mem)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 文档AgentB 写技术文档"),
  )
  let _ = engine.execute(@engine.submit("/unload a-1"))
  let engine2 = @engine.Engine::new(2_000L)
  engine2.attach_storage(mem)
  let _ = engine2.restore()
  let list2 = engine2.execute(@engine.submit("/list"))
  assert_true(
    has_shown(list2, @types.MsgRole::System, "已注册 Agent（1）"),
  )
  assert_true(has_shown(list2, @types.MsgRole::System, "a-2（文档AgentB）"))
  // 卸载的 a-1 不在恢复后的注册表
  let info = engine2.execute(@engine.submit("/info a-1"))
  assert_true(has_shown(info, @types.MsgRole::Alert, "Agent 未注册：a-1"))
}

///|
/// 持久层篡改检测（FR-025）：审计链快照被篡改（创世记录丢弃）→
/// 恢复时链校验失败 → Alert 定位断裂点并放弃恢复。
test "restore_detects_storage_tampering" {
  let mem = @types.MemStorage::new()
  let engine = @engine.Engine::new(1_000L)
  engine.attach_storage(mem)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  // 篡改持久层审计链快照（丢弃创世记录）
  tamper_audit_snapshot(mem)
  let engine2 = @engine.Engine::new(2_000L)
  engine2.attach_storage(mem)
  let events = engine2.restore()
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Alert,
      "审计链校验失败——断裂点 #",
    ),
  )
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Alert,
      "持久层数据可能被篡改，已放弃恢复",
    ),
  )
  // 放弃恢复：注册表保持空（未应用被篡改的持久层状态）
  let list2 = engine2.execute(@engine.submit("/list"))
  assert_true(
    has_shown(list2, @types.MsgRole::System, "注册表为空：/register"),
  )
}
