///|
// T011 黑盒测试（FR-007 / FR-011）：四类拓扑选择规则、计划生成（参与者检索/Leader 选择/
// 嵌套子计划深度）、能力缺口不伪造计划、按拓扑结果聚合。

///|
/// 注册一个在线测试 Agent。
fn reg_agent(
  registry : @registry.Registry,
  id_text : String,
  caps : Array[@types.Capability],
) -> Unit {
  let summary : @types.AgentSummary = {
    agent_id: @types.AgentId(id_text),
    name: "Agent " + id_text,
    agent_type: "business",
    online: @types.OnlineStatus::Online,
    last_heartbeat_ms: 1_000L,
    capabilities: caps,
    identity_code: "G185-AG-" + id_text,
    credential_id: @types.CredentialId("CRED-" + id_text),
    endpoint: "apo://agent/" + id_text,
  }
  let _ = registry.register(summary, b"pk", 1_000L) catch {
    _ => abort("register failed")
  }
}

///|
/// 拓扑选择规则：强顺序→流水线、并行汇总→主从、交叉校验→研讨、混合→嵌套。
test "topology_selection_rules" {
  assert_true(
    @orchestration.select_topology(@orchestration.TopologyHint::Sequential)
    is @types.CollabType::Pipeline,
  )
  assert_true(
    @orchestration.select_topology(
      @orchestration.TopologyHint::ParallelAggregate,
    )
    is @types.CollabType::LeaderSlave,
  )
  assert_true(
    @orchestration.select_topology(@orchestration.TopologyHint::CrossCheck)
    is @types.CollabType::FreeDiscuss,
  )
  assert_true(
    @orchestration.select_topology(@orchestration.TopologyHint::Mixed)
    is @types.CollabType::NestedGroup,
  )
}

///|
/// 流水线计划：顺序步骤 → 参与者按步骤顺序检索合并。
test "pipeline_plan_generation" {
  let registry = @registry.Registry::new()
  reg_agent(registry, "doc-1", [@types.Capability("doc")])
  reg_agent(registry, "write-1", [@types.Capability("write")])
  reg_agent(registry, "other-1", [@types.Capability("unrelated")])
  let breakdown = @orchestration.TaskBreakdown::make(
    "先调研再成文",
    @orchestration.TopologyHint::Sequential,
    [
      @orchestration.StepSpec::make("调研", @types.Capability("doc")),
      @orchestration.StepSpec::make("成文", @types.Capability("write")),
    ],
  )
  let outcome = @orchestration.orchestrate_plan(
    registry,
    @types.TaskId("task-p"),
    breakdown,
  )
  assert_true(outcome.plan is Some(_))
  assert_true(outcome.topology is @types.CollabType::Pipeline)
  // 步骤顺序检索：无关能力 Agent 不进入
  assert_eq(outcome.participants, [
    @types.AgentId("doc-1"),
    @types.AgentId("write-1"),
  ])
  assert_eq(outcome.missing_capabilities.length(), 0)
  let plan = match outcome.plan {
    Some(p) => p
    None => abort("plan expected")
  }
  assert_true(plan.leader is None)
  assert_eq(plan.max_rounds, @orchestration.DEFAULT_MAX_ROUNDS)
  assert_eq(plan.timeout_ms, @orchestration.DEFAULT_TIMEOUT_MS)
  assert_eq(
    plan.disagreement_threshold,
    @orchestration.DEFAULT_DISAGREEMENT_THRESHOLD,
  )
}

///|
/// 主从计划：Leader 为首位参与者；单 Agent 多能力可覆盖多步。
test "leader_slave_plan_with_leader" {
  let registry = @registry.Registry::new()
  reg_agent(registry, "lead-1", [@types.Capability("translate")])
  reg_agent(registry, "worker-1", [
    @types.Capability("translate"),
    @types.Capability("summary"),
  ])
  let breakdown = @orchestration.TaskBreakdown::make(
    "并行汇总多源翻译",
    @orchestration.TopologyHint::ParallelAggregate,
    [
      @orchestration.StepSpec::make("翻译", @types.Capability("translate")),
      @orchestration.StepSpec::make("摘要", @types.Capability("summary")),
    ],
  )
  let outcome = @orchestration.orchestrate_plan(
    registry,
    @types.TaskId("task-ls"),
    breakdown,
  )
  assert_true(outcome.topology is @types.CollabType::LeaderSlave)
  assert_true(outcome.plan is Some(_))
  // 多能力 Agent 跨步骤去重
  assert_eq(outcome.participants, [
    @types.AgentId("lead-1"),
    @types.AgentId("worker-1"),
  ])
  let plan = match outcome.plan {
    Some(p) => p
    None => abort("plan expected")
  }
  assert_eq(plan.leader, Some(@types.AgentId("lead-1")))
}

///|
/// 嵌套计划：混合拓扑 → 流水线 + 研讨子计划，深度 ≤ 3（FR-009）。
test "nested_plan_for_mixed" {
  let registry = @registry.Registry::new()
  reg_agent(registry, "doc-1", [@types.Capability("doc")])
  reg_agent(registry, "check-1", [@types.Capability("verify")])
  let breakdown = @orchestration.TaskBreakdown::make(
    "撰写并交叉校验",
    @orchestration.TopologyHint::Mixed,
    [
      @orchestration.StepSpec::make("撰写", @types.Capability("doc")),
      @orchestration.StepSpec::make("校验", @types.Capability("verify")),
    ],
  )
  let outcome = @orchestration.orchestrate_plan(
    registry,
    @types.TaskId("task-n"),
    breakdown,
  )
  assert_true(outcome.topology is @types.CollabType::NestedGroup)
  let plan = match outcome.plan {
    Some(p) => p
    None => abort("plan expected")
  }
  assert_eq(plan.sub_plans.length(), 2)
  assert_true(plan.sub_plans[0].collab_type is @types.CollabType::Pipeline)
  assert_true(plan.sub_plans[1].collab_type is @types.CollabType::FreeDiscuss)
  // 嵌套深度 ≤ 3（FR-009）
  let depth = plan.depth()
  assert_true(depth >= 2 && depth <= 3)
}

///|
/// 能力缺口：无在线 Agent 匹配 → 不生成计划（提示注册，不伪造结果）。
test "missing_capability_prompt" {
  let registry = @registry.Registry::new()
  reg_agent(registry, "doc-1", [@types.Capability("doc")])
  let breakdown = @orchestration.TaskBreakdown::make(
    "需要绘图能力",
    @orchestration.TopologyHint::Sequential,
    [@orchestration.StepSpec::make("绘图", @types.Capability("draw"))],
  )
  let outcome = @orchestration.orchestrate_plan(
    registry,
    @types.TaskId("task-m"),
    breakdown,
  )
  assert_true(outcome.plan is None)
  assert_eq(outcome.missing_capabilities, [@types.Capability("draw")])
}

///|
/// 结果聚合：流水线取末段；主从/研讨/嵌套拼接全部产出。
test "aggregation_by_topology" {
  let pieces = ["第一段", "第二段", "第三段"]
  assert_eq(
    @orchestration.aggregate_results(@types.CollabType::Pipeline, pieces),
    "第三段",
  )
  assert_eq(
    @orchestration.aggregate_results(@types.CollabType::LeaderSlave, pieces),
    "[仲裁] 第一段\n第二段\n第三段",
  )
  assert_eq(
    @orchestration.aggregate_results(@types.CollabType::FreeDiscuss, pieces),
    "[共识] 第一段\n第二段\n第三段",
  )
  assert_eq(
    @orchestration.aggregate_results(@types.CollabType::NestedGroup, pieces),
    "[嵌套汇总] 第一段\n第二段\n第三段",
  )
  // 空产出不伪造
  assert_eq(
    @orchestration.aggregate_results(@types.CollabType::Pipeline, []),
    "",
  )
}
