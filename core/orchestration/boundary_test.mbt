///|
// T012 黑盒测试：编排边界与嵌套——
// 空注册表提示注册、能力缺口提示注册（不伪造结果）、
// 虚拟复合 Agent 封装（子协同组对外统一接口）、嵌套深度限制。

///|
/// 注册一个在线测试 Agent（能力标签可配）。
fn boundary_reg_agent(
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
/// 空注册表：直接提示注册，不进入调度。
test "registry_empty_prompts_registration" {
  let registry = @registry.Registry::new()
  let breakdown = @orchestration.TaskBreakdown::make(
    "任意任务",
    @orchestration.TopologyHint::Sequential,
    [@orchestration.StepSpec::make("调研", @types.Capability("doc"))],
  )
  let outcome = @orchestration.orchestrate_with_boundary(
    registry,
    @types.TaskId("task-empty"),
    breakdown,
  )
  assert_true(outcome is @orchestration.BoundaryOutcome::RegistryEmpty)
  let msg = @orchestration.boundary_message(outcome)
  assert_true(msg.contains("注册表为空"))
  assert_true(msg.contains("注册"))
}

///|
/// 能力缺口：有 Agent 但无人具备所需能力 → 提示注册对应能力，不伪造计划。
test "missing_capability_prompts_registration" {
  let registry = @registry.Registry::new()
  boundary_reg_agent(registry, "doc-1", [@types.Capability("doc")])
  let breakdown = @orchestration.TaskBreakdown::make(
    "需要绘图",
    @orchestration.TopologyHint::Sequential,
    [
      @orchestration.StepSpec::make("撰写", @types.Capability("doc")),
      @orchestration.StepSpec::make("绘图", @types.Capability("draw")),
    ],
  )
  let outcome = @orchestration.orchestrate_with_boundary(
    registry,
    @types.TaskId("task-miss"),
    breakdown,
  )
  match outcome {
    NeedRegistration(missing) => {
      assert_eq(missing, [@types.Capability("draw")])
      let msg = @orchestration.boundary_message(outcome)
      assert_true(msg.contains("draw"))
      assert_true(msg.contains("注册"))
    }
    _ => abort("expected NeedRegistration")
  }
}

///|
/// 有能力匹配：边界判定放行，计划就绪。
test "boundary_ready_when_capable" {
  let registry = @registry.Registry::new()
  boundary_reg_agent(registry, "doc-1", [@types.Capability("doc")])
  let breakdown = @orchestration.TaskBreakdown::make(
    "撰写报告",
    @orchestration.TopologyHint::Sequential,
    [@orchestration.StepSpec::make("撰写", @types.Capability("doc"))],
  )
  let outcome = @orchestration.orchestrate_with_boundary(
    registry,
    @types.TaskId("task-ok"),
    breakdown,
  )
  assert_true(outcome is @orchestration.BoundaryOutcome::Ready(_))
  assert_eq(@orchestration.boundary_message(outcome), "协同计划就绪")
}

///|
/// 虚拟复合 Agent：嵌套子组封装为单个对外单元（统一 ID、成员表、能力并集）。
test "virtual_composite_encapsulation" {
  let registry = @registry.Registry::new()
  boundary_reg_agent(registry, "doc-1", [
    @types.Capability("doc"),
    @types.Capability("write"),
  ])
  boundary_reg_agent(registry, "check-1", [@types.Capability("verify")])
  // 混合拓扑 → 嵌套计划
  let breakdown = @orchestration.TaskBreakdown::make(
    "撰写并校验",
    @orchestration.TopologyHint::Mixed,
    [
      @orchestration.StepSpec::make("撰写", @types.Capability("doc")),
      @orchestration.StepSpec::make("校验", @types.Capability("verify")),
    ],
  )
  let outcome = @orchestration.orchestrate_with_boundary(
    registry,
    @types.TaskId("task-vc"),
    breakdown,
  )
  let plan = match outcome {
    Ready(p) => p
    _ => abort("expected ready plan")
  }
  // 封装：子协同组 → 虚拟复合 Agent
  let composite = @orchestration.encapsulate(registry, plan, "报告撰写组")
  assert_eq(composite.agent_id, @types.AgentId("virtual-task-vc"))
  assert_eq(composite.display_name, "报告撰写组")
  assert_eq(composite.member_ids.length(), 2)
  // 能力并集（去重）
  assert_eq(composite.capabilities.length(), 3)
  assert_true(composite.capabilities.contains(@types.Capability("doc")))
  assert_true(composite.capabilities.contains(@types.Capability("write")))
  assert_true(composite.capabilities.contains(@types.Capability("verify")))
  // 内部计划保留
  assert_eq(composite.plan.task_id, plan.task_id)
}

///|
/// 嵌套深度限制：深度 ≤ 3 放行，超过拒绝（FR-009 防失控嵌套）。
test "nested_depth_limit_enforced" {
  let registry = @registry.Registry::new()
  boundary_reg_agent(registry, "doc-1", [@types.Capability("doc")])
  // 混合编排生成的计划深度 2：放行
  let breakdown = @orchestration.TaskBreakdown::make(
    "撰写并校验",
    @orchestration.TopologyHint::Mixed,
    [@orchestration.StepSpec::make("撰写", @types.Capability("doc"))],
  )
  let outcome = @orchestration.orchestrate_with_boundary(
    registry,
    @types.TaskId("task-depth-ok"),
    breakdown,
  )
  let shallow = match outcome {
    Ready(p) => p
    _ => abort("expected ready plan")
  }
  assert_true(@orchestration.check_nested_depth(shallow) is Ok(_))
  // 手工构造深度 4 的计划：拒绝
  let mk_plan = (parent_task : @types.TaskId, subs : Array[@types.CollabPlan]) => {
    let p : @types.CollabPlan = {
      task_id: parent_task,
      collab_type: @types.CollabType::NestedGroup,
      participants: [@types.AgentId("doc-1")],
      leader: None,
      speaking_policy: @types.SpeakingPolicy::Auto,
      max_rounds: 10,
      timeout_ms: 60_000L,
      disagreement_threshold: 3,
      sub_plans: subs,
    }
    p
  }
  let task_id = @types.TaskId("task-deep")
  let level4 = mk_plan(task_id, [])
  let level3 = mk_plan(task_id, [level4])
  let level2 = mk_plan(task_id, [level3])
  let level1 = mk_plan(task_id, [level2])
  assert_eq(level1.depth(), 4)
  let r = @orchestration.check_nested_depth(level1)
  assert_true(r is Err(@types.CollabError::Deadlock(_)))
  // 边界提示文案不泄露内部错误，保持注册引导语义
  let empty_breakdown = @orchestration.TaskBreakdown::make(
    "空分解",
    @orchestration.TopologyHint::Sequential,
    [],
  )
  let empty_outcome = @orchestration.orchestrate_with_boundary(
    registry,
    @types.TaskId("task-empty-steps"),
    empty_breakdown,
  )
  assert_true(
    @orchestration.boundary_message(empty_outcome).contains(
      "任务分解为空",
    ),
  )
}
