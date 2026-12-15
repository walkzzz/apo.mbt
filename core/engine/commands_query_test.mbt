///|
// T017 查询/任务操作命令黑盒测试（FR-014）：
// SC-001 端到端链路（解析→组队→执行→聚合交付）在此可见完整消息流；
// 执行链四拓扑（流水线/主从/研讨/嵌套回退）、
// 任务树/协同方案/协同组查询、失败上报（AwaitHuman）、中止+组解散、重试闭环、
// 缺失 ID 与空态提示（Edge：查不存在的任务/组、中止已结束任务、重试终态任务）。

///|
/// 恒失败行为注入（模拟 Agent 故障：CollabError::Timeout）。
fn failing_runner(
  msg : String,
) -> (String) -> Result[String, @types.CollabError] {
  fn run(_input : String) -> Result[String, @types.CollabError] {
    Err(@types.CollabError::Timeout(msg))
  }
  run
}

///|
/// 恒成功行为注入（固定输出；含「不同意」即投反对票）。
fn fixed_runner(
  text : String,
) -> (String) -> Result[String, @types.CollabError] {
  fn run(_input : String) -> Result[String, @types.CollabError] {
    Ok(text)
  }
  run
}

///|
/// 事件流中是否存在指定角色的含关键词消息。
fn has_shown(
  events : Array[@types.EngineEvent],
  role : @types.MsgRole,
  keyword : String,
) -> Bool {
  for event in events {
    if assert_shown(event, role, keyword) {
      return true
    }
  }
  false
}

///|
test "pipeline_full_flow_and_task_tree_query" {
  let engine = @engine.Engine::new(1_700_000_000_000L)
  // 两 Agent 共享任务能力 → 流水线（|>）链式执行
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 文档AgentB 写技术文档"),
  )
  let events = engine.execute(@engine.submit("写技术文档"))
  assert_true(events.length() > 5)
  assert_true(
    assert_shown(
      events[0],
      @types.MsgRole::Orchestrator,
      "任务已受理：写技术文档",
    ),
  )
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "拓扑 |>"))
  assert_true(has_shown(events, @types.MsgRole::BusinessAgent, "【a-1】"))
  assert_true(has_shown(events, @types.MsgRole::BusinessAgent, "【a-2】"))
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "任务完成"))
  // /task 任务树：根已完成 + 子步骤缩进可见
  let tree = engine.execute(@engine.submit("/task"))
  assert_true(
    has_shown(
      tree,
      @types.MsgRole::System,
      "「写技术文档」（task-1）[已完成]",
    ),
  )
  assert_true(
    has_shown(
      tree,
      @types.MsgRole::System,
      "「步骤：a-1」（task-2）[已完成]",
    ),
  )
  // /collab 详情：拓扑与参与
  let detail = engine.execute(@engine.submit("/collab task-1"))
  assert_true(has_shown(detail, @types.MsgRole::System, "拓扑 流水线"))
  assert_true(has_shown(detail, @types.MsgRole::System, "参与 a-1,a-2"))
  // /collab 概览
  let overview = engine.execute(@engine.submit("/collab"))
  assert_true(
    has_shown(
      overview,
      @types.MsgRole::System,
      "任务 task-1：拓扑 流水线",
    ),
  )
  // /task 详情：决策链/交付物/任务树
  let task_detail = engine.execute(@engine.submit("/task task-1"))
  assert_true(has_shown(task_detail, @types.MsgRole::System, "决策链"))
  assert_true(has_shown(task_detail, @types.MsgRole::System, "交付物"))
  assert_true(has_shown(task_detail, @types.MsgRole::System, "任务树"))
}

///|
test "discussion_converges_and_group_queryable" {
  let engine = @engine.Engine::new(1_700_000_000_000L)
  let _ = engine.execute(
    @engine.submit("/register a-1 评审员A 评审方案"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 评审员B 评审方案"),
  )
  // 「评审」关键词 → CrossCheck → 自由研讨（|）
  let events = engine.execute(@engine.submit("评审方案"))
  assert_true(
    assert_shown(
      events[0],
      @types.MsgRole::Orchestrator,
      "任务已受理：评审方案",
    ),
  )
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "拓扑 |"))
  assert_true(
    has_shown(events, @types.MsgRole::Orchestrator, "协同组已建立：g-1"),
  )
  assert_true(has_shown(events, @types.MsgRole::Discussion, "【a-1】"))
  assert_true(has_shown(events, @types.MsgRole::Discussion, "【a-2】"))
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "任务完成"))
  // /group 详情：成员/收敛/发言记录
  let detail = engine.execute(@engine.submit("/group g-1"))
  assert_true(has_shown(detail, @types.MsgRole::System, "协同组 g-1"))
  assert_true(has_shown(detail, @types.MsgRole::System, "成员 a-1,a-2"))
  assert_true(has_shown(detail, @types.MsgRole::System, "已收敛"))
  assert_true(has_shown(detail, @types.MsgRole::System, "发言记录"))
  // /group 概览
  let overview = engine.execute(@engine.submit("/group"))
  assert_true(
    has_shown(overview, @types.MsgRole::System, "g-1：成员 a-1,a-2"),
  )
  // /task 树：根任务挂协同组
  let tree = engine.execute(@engine.submit("/task"))
  assert_true(
    has_shown(
      tree,
      @types.MsgRole::System,
      "「评审方案」（task-1）[已完成]（组 g-1）",
    ),
  )
}

///|
test "pipeline_agent_failure_escalates_to_human" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 文档AgentB 写技术文档"),
  )
  // a-1 故障 → 流水线首步失败 → 逐级上报 → 等待人工（a-2 子任务不创建）
  engine.set_runner(@types.AgentId("a-1"), failing_runner("30s"))
  let events = engine.execute(@engine.submit("写技术文档"))
  assert_true(
    has_shown(events, @types.MsgRole::Alert, "Agent 执行失败：a-1"),
  )
  assert_true(has_shown(events, @types.MsgRole::Alert, "协同失败"))
  let mut awaited = false
  for event in events {
    if event is @types.EngineEvent::AwaitHuman(_, _) {
      awaited = true
    }
  }
  assert_true(awaited)
  // 任务库：根任务 + 失败子任务 = 2
  let status = engine.execute(@engine.submit("/status"))
  assert_true(has_shown(status, @types.MsgRole::System, "任务 2 个"))
  // 任务树：根等待人工
  let tree = engine.execute(@engine.submit("/task"))
  assert_true(has_shown(tree, @types.MsgRole::System, "[等待人工]"))
}

///|
test "leader_slave_dispatch_and_arbitrate_completes" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 汇总员A 汇总数据"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 汇总员B 汇总数据"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-3 汇总员C 汇总数据"),
  )
  // 「汇总」关键词 → ParallelAggregate → 主从（<=）
  let events = engine.execute(@engine.submit("汇总数据"))
  assert_true(
    assert_shown(
      events[0],
      @types.MsgRole::Orchestrator,
      "任务已受理：汇总数据",
    ),
  )
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "拓扑 <="))
  // Leader 分发与仲裁 + 从属执行回显
  assert_true(
    has_shown(events, @types.MsgRole::BusinessAgent, "【a-1】[分发]"),
  )
  assert_true(has_shown(events, @types.MsgRole::BusinessAgent, "【a-2】"))
  assert_true(has_shown(events, @types.MsgRole::BusinessAgent, "【a-3】"))
  assert_true(
    has_shown(events, @types.MsgRole::BusinessAgent, "【a-1】[仲裁]"),
  )
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "任务完成"))
}

///|
test "abort_escalated_task_dissolves_group_then_retry" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 评审员A 评审方案"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 评审员B 评审方案"),
  )
  // a-1 研讨发言故障 → 上报等待人工（协同组 g-1 留档）
  engine.set_runner(@types.AgentId("a-1"), failing_runner("30s"))
  let _ = engine.execute(@engine.submit("评审方案"))
  let tree = engine.execute(@engine.submit("/task"))
  assert_true(
    has_shown(
      tree,
      @types.MsgRole::System,
      "「评审方案」（task-1）[等待人工]（组 g-1）",
    ),
  )
  // /abort：中止根任务 + 解散协同组
  let aborted = engine.execute(@engine.submit("/abort task-1"))
  assert_eq(aborted.length(), 3)
  assert_true(
    assert_shown(aborted[1], @types.MsgRole::System, "协同组 g-1 已解散"),
  )
  assert_true(
    assert_shown(aborted[2], @types.MsgRole::System, "任务已中止：task-1"),
  )
  // 组已不可查；无进行中协同组
  let gone = engine.execute(@engine.submit("/group g-1"))
  assert_true(
    assert_shown(
      gone[0],
      @types.MsgRole::Alert,
      "协同组不存在或已解散：g-1",
    ),
  )
  let nogroups = engine.execute(@engine.submit("/group"))
  assert_true(
    assert_shown(
      nogroups[0],
      @types.MsgRole::System,
      "当前无进行中的协同组",
    ),
  )
  // /retry：人工恢复 a-1 行为后以原请求重试（新任务走完整链路）
  engine.set_runner(@types.AgentId("a-1"), fixed_runner("同意该方案"))
  let retried = engine.execute(@engine.submit("/retry task-1"))
  assert_true(
    assert_shown(retried[0], @types.MsgRole::System, "任务重试：task-1"),
  )
  assert_true(
    has_shown(
      retried,
      @types.MsgRole::Orchestrator,
      "任务已受理：评审方案",
    ),
  )
  assert_true(has_shown(retried, @types.MsgRole::Orchestrator, "任务完成"))
  // 旧任务保持已中止；新任务已完成
  let after = engine.execute(@engine.submit("/task"))
  assert_true(
    has_shown(after, @types.MsgRole::System, "（task-1）[已中止]"),
  )
  assert_true(
    has_shown(after, @types.MsgRole::System, "（task-2）[已完成]"),
  )
  // 重试终态任务 → 拒绝
  let rejected = engine.execute(@engine.submit("/retry task-2"))
  assert_true(
    assert_shown(
      rejected[0],
      @types.MsgRole::Alert,
      "任务不可重试：task-2",
    ),
  )
  // 重试不存在的任务 → 告警
  let missing = engine.execute(@engine.submit("/retry task-x"))
  assert_true(
    assert_shown(missing[0], @types.MsgRole::Alert, "任务不存在：task-x"),
  )
}

///|
test "abort_completed_task_rejected" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  let _ = engine.execute(@engine.submit("写技术文档"))
  // Edge：中止已结束（已完成）的任务 → 拒绝
  let rejected = engine.execute(@engine.submit("/abort task-1"))
  assert_true(
    assert_shown(rejected[0], @types.MsgRole::Alert, "任务已结束：task-1"),
  )
  assert_true(assert_shown(rejected[0], @types.MsgRole::Alert, "无法中止"))
}

///|
test "nested_single_step_falls_back_to_pipeline" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 综合Agent 混合处理"),
  )
  // 「混合」关键词 → Mixed → NestedGroup；单步无子计划 → 引擎回退流水线
  let events = engine.execute(@engine.submit("混合处理"))
  assert_true(
    assert_shown(
      events[0],
      @types.MsgRole::Orchestrator,
      "任务已受理：混合处理",
    ),
  )
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "拓扑 [=]"))
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "任务完成"))
  let detail = engine.execute(@engine.submit("/collab task-1"))
  assert_true(has_shown(detail, @types.MsgRole::System, "拓扑 嵌套编组"))
}

///|
test "missing_ids_and_empty_states_prompt_hints" {
  let engine = @engine.Engine::new(0L)
  // 空态提示
  let no_tasks = engine.execute(@engine.submit("/task"))
  assert_true(has_shown(no_tasks, @types.MsgRole::System, "暂无任务"))
  let no_plans = engine.execute(@engine.submit("/collab"))
  assert_true(has_shown(no_plans, @types.MsgRole::System, "暂无协同方案"))
  let no_groups = engine.execute(@engine.submit("/group"))
  assert_true(
    has_shown(
      no_groups,
      @types.MsgRole::System,
      "当前无进行中的协同组",
    ),
  )
  // 缺失 ID → 告警
  let bad_task = engine.execute(@engine.submit("/task task-x"))
  assert_true(
    assert_shown(bad_task[0], @types.MsgRole::Alert, "任务不存在：task-x"),
  )
  let bad_collab = engine.execute(@engine.submit("/collab task-x"))
  assert_true(
    assert_shown(
      bad_collab[0],
      @types.MsgRole::Alert,
      "任务不存在：task-x",
    ),
  )
  let bad_group = engine.execute(@engine.submit("/group g-x"))
  assert_true(
    assert_shown(
      bad_group[0],
      @types.MsgRole::Alert,
      "协同组不存在或已解散：g-x",
    ),
  )
  let bad_abort = engine.execute(@engine.submit("/abort task-x"))
  assert_true(
    assert_shown(
      bad_abort[0],
      @types.MsgRole::Alert,
      "任务不存在：task-x",
    ),
  )
  let bad_retry = engine.execute(@engine.submit("/retry task-x"))
  assert_true(
    assert_shown(
      bad_retry[0],
      @types.MsgRole::Alert,
      "任务不存在：task-x",
    ),
  )
}
