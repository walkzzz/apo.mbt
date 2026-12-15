///|
// T024 黑盒测试（US-8）：示例 Agent 走真实链路的三条路径。
//
// 锚点：SC-004（注册后 /list 即时变化）、SC-005（超时/冲突 100% 上报）、
// FR-008（流水线与自由研讨两种范式）、FR-010（轮次上限/分歧阈值生效）。
//
// 断言口径是「用户能看到什么」：交付物形态、上报提示、任务终态事件，
// 不检查内部字段——保持黑盒，避免把实现细节写进验收。

///|
/// 安装演示团队后，注册结果必须即时可见（/list），且无告警。
test "demo_team_registers_and_lists_both_agents" {
  let engine = @engine.Engine::new(1_000L)
  let install = @demo.install_demo_team(
    engine,
    @demo.DemoAgent::doc(@demo.DemoBehavior::Normal),
    @demo.DemoAgent::modeling(@demo.DemoBehavior::Normal),
  )
  assert_true(@demo.events_contain_text(install, "Agent 已接入：doc-agent"))
  assert_true(
    @demo.events_contain_text(install, "Agent 已接入：model-agent"),
  )
  assert_false(@demo.events_contain_text(install, "告警"))
  let list = engine.execute(@engine.submit("/list"))
  assert_true(@demo.events_contain_text(list, "doc-agent"))
  assert_true(@demo.events_contain_text(list, "model-agent"))
  assert_true(@demo.events_contain_text(list, "文档Agent"))
}

///|
/// 正常模式（流水线）：两段结构化交付物依次产出，末段聚合交付，任务收尾无人工介入。
test "demo_normal_mode_completes_pipeline_with_structured_deliverables" {
  let engine = @engine.Engine::new(1_000L)
  ignore(
    @demo.install_demo_team(
      engine,
      @demo.DemoAgent::doc(@demo.DemoBehavior::Normal),
      @demo.DemoAgent::modeling(@demo.DemoBehavior::Normal),
    ),
  )
  let events = engine.execute(@engine.submit(@demo.DEMO_PIPELINE_TASK))
  // 第一段：文档 Agent 的交付物（含固定字段）
  assert_true(
    @demo.events_contain_text(events, "【交付物】技术文档草案"),
  )
  assert_true(
    @demo.events_contain_text(
      events, "责任 Agent：doc-agent（文档Agent）",
    ),
  )
  // 第二段：建模 Agent 接过文档产出，继续产出自己的交付物
  assert_true(
    @demo.events_contain_text(events, "【交付物】建模与工具方案"),
  )
  assert_true(@demo.events_contain_text(events, "质量自检"))
  // 收尾：任务完成，全程无人工介入
  assert_true(@demo.events_contain_text(events, "任务完成："))
  assert_false(@demo.events_await_human(events))
}

///|
/// 正常模式（自由研讨）：交叉校验拓扑收敛后交付共识。
test "demo_normal_mode_converges_discussion" {
  let engine = @engine.Engine::new(1_000L)
  ignore(
    @demo.install_demo_team(
      engine,
      @demo.DemoAgent::doc(@demo.DemoBehavior::Normal),
      @demo.DemoAgent::modeling(@demo.DemoBehavior::Normal),
    ),
  )
  let events = engine.execute(@engine.submit(@demo.DEMO_DISCUSSION_TASK))
  assert_true(@demo.events_contain_text(events, "协同组已建立"))
  assert_true(@demo.events_contain_text(events, "【交付物】"))
  assert_true(@demo.events_contain_text(events, "任务完成："))
  assert_false(@demo.events_await_human(events))
}

///|
/// 超时模式：节点失败立即终止并逐级上报，不留半成品、不伪造结果。
test "demo_timeout_mode_escalates_to_human" {
  let engine = @engine.Engine::new(1_000L)
  ignore(
    @demo.install_demo_team(
      engine,
      @demo.DemoAgent::doc(@demo.DemoBehavior::Timeout),
      @demo.DemoAgent::modeling(@demo.DemoBehavior::Normal),
    ),
  )
  let events = engine.execute(@engine.submit(@demo.DEMO_PIPELINE_TASK))
  assert_true(
    @demo.events_contain_text(events, "示例 Agent 模拟超时：文档Agent"),
  )
  assert_true(@demo.events_await_human(events))
  // 失败路径不得产出「任务完成」，也不得留下建模段的交付物
  assert_false(@demo.events_contain_text(events, "任务完成："))
  assert_false(
    @demo.events_contain_text(events, "【交付物】建模与工具方案"),
  )
}

///|
/// 冲突模式：研讨持续异议 → 不收敛（僵局或达到轮次上限）→ 逐级上报人工。
/// 同时守住观测层底线：上屏文案里不得出现 `CollabError.XXX` 这类枚举名（D8）。
test "demo_conflict_mode_escalates_when_discussion_does_not_converge" {
  let engine = @engine.Engine::new(1_000L)
  ignore(
    @demo.install_demo_team(
      engine,
      @demo.DemoAgent::doc(@demo.DemoBehavior::Conflict),
      @demo.DemoAgent::modeling(@demo.DemoBehavior::Conflict),
    ),
  )
  let events = engine.execute(@engine.submit(@demo.DEMO_DISCUSSION_TASK))
  assert_true(@demo.events_contain_text(events, "不同意该方案"))
  assert_true(
    @demo.events_contain_text(events, "检测到僵局") ||
    @demo.events_contain_text(events, "达到轮次上限"),
  )
  assert_true(@demo.events_await_human(events))
  assert_false(@demo.events_contain_text(events, "任务完成："))
  assert_false(@demo.events_contain_text(events, "CollabError."))
}
