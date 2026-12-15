///|
// T020 白盒测试：/audit 审计链断裂告警与无签名记录输出（FR-024/SC-003）。
// 黑盒行为见 engine_test.mbt；本文件通过包内访问构造链异常，
// 覆盖 commands_audit.mbt 的 ChainBroken 头部与 None 签名两个分支。

///|
/// 抹除记录签名 → 链校验定位断裂点；分页仍逐条输出，
/// 无签名记录显示「无签名」而非空白/崩溃。
test "wb_cmd_audit_reports_broken_chain_and_unsigned" {
  let engine = Engine::new(1_700_000_000_000L)
  engine.audit_log("REGISTER", "a-1", "接入 Agent a-1")
  let records = engine.audit.all()
  records[1] = { ..records[1], signature: None, }
  engine.audit.restore(records)
  let events = engine.execute(submit("/audit"))
  assert_eq(events.length(), 1)
  match events[0] {
    @types.EngineEvent::MessageShown(role, text) => {
      assert_true(role == @types.MsgRole::System)
      assert_true(text.contains("审计链校验：失败"))
      assert_true(text.contains("断裂点 #1"))
      assert_true(text.contains("记录缺少签名"))
      assert_true(text.contains("无签名"))
      assert_true(text.contains("REGISTER"))
    }
    _ => fail("expected MessageShown(System, ...)")
  }
}

///|
/// 协同失败文案（用户可见）三个 CollabError 变体须逐一可区分，
/// 避免错误处理把「超时」误报成「僵局」。
test "wb_collab_error_text_covers_all_variants" {
  assert_true(
    collab_error_text(@types.CollabError::RoundLimitExceeded("r")).contains(
      "超轮次",
    ),
  )
  assert_true(
    collab_error_text(@types.CollabError::Deadlock("d")).contains("僵局"),
  )
  assert_true(
    collab_error_text(@types.CollabError::Timeout("t")).contains("超时"),
  )
}

///|
/// D2 契约接线回归：check_nested_depth 此前只在单测里被调用，生产执行路径
/// 从不校验。本用例经 Engine::execute_plan（真实执行入口）构造深度 4 计划，
/// 断言被拒绝且返回深度提示——确保契约真正进入执行链，而非仅函数可工作。
test "wb_execute_plan_enforces_nested_depth_in_production_path" {
  let engine = Engine::new(0L)
  let root = engine.tasks.create_root("超深嵌套任务")
  let events : Array[@types.EngineEvent] = []
  let mk_plan = (tid : @types.TaskId, subs : Array[@types.CollabPlan]) => {
    let p : @types.CollabPlan = {
      task_id: tid,
      collab_type: @types.CollabType::NestedGroup,
      participants: [@types.AgentId("a-1")],
      leader: None,
      speaking_policy: @types.SpeakingPolicy::Auto,
      max_rounds: 3,
      timeout_ms: 1_000L,
      disagreement_threshold: 1,
      sub_plans: subs,
    }
    p
  }
  let tid = @types.TaskId("t-deep")
  let leaf = mk_plan(tid, [])
  let level3 = mk_plan(tid, [leaf])
  let level2 = mk_plan(tid, [level3])
  let deep = mk_plan(tid, [level2])
  assert_eq(deep.depth(), 4)
  let result = engine.execute_plan(events, root, deep)
  match result {
    // check_nested_depth 用 Deadlock 变体表达「边界拒绝」→ 文案前缀「僵局：」，
    // 内含 nested plan depth 4 exceeds limit 3。
    Err(reason) => {
      assert_true(reason.contains("僵局"))
      assert_true(reason.contains("exceeds limit"))
    }
    Ok(_) =>
      fail("生产执行路径必须拒绝超过 MAX_PLAN_DEPTH 的计划")
  }
}
