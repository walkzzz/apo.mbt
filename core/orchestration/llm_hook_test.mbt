///|
// T023 桥接层黑盒测试（公共 API 视角）：拓扑提示同构映射 ×4、
// 任务解析 Ok/Err 桥接（Some/None）、收敛判断 Ok/Err 桥接。
// 私有字段精确断言见 llm_hook_wbtest.mbt（白盒）。

///|
test "map_topology_hint_isomorphic" {
  assert_true(
    @orchestration.map_topology_hint(@llm.TopologyHint::Sequential)
    is @orchestration.TopologyHint::Sequential,
  )
  assert_true(
    @orchestration.map_topology_hint(@llm.TopologyHint::ParallelAggregate)
    is @orchestration.TopologyHint::ParallelAggregate,
  )
  assert_true(
    @orchestration.map_topology_hint(@llm.TopologyHint::CrossCheck)
    is @orchestration.TopologyHint::CrossCheck,
  )
  assert_true(
    @orchestration.map_topology_hint(@llm.TopologyHint::Mixed)
    is @orchestration.TopologyHint::Mixed,
  )
}

///|
test "llm_task_breakdown_ok_yields_breakdown" {
  let mock = @llm.MockAdapter::new(
    "解析",
    Ok(
      @llm.TaskParse::make(
        "整理并交叉评审季度报告",
        @llm.TopologyHint::CrossCheck,
        ["报告", "评审"],
      ),
    ),
    Ok(true),
  )
  let adapter : &@llm.LlmAdapter = mock
  assert_true(
    @orchestration.llm_task_breakdown(adapter, "把这批东西过一遍")
    is Some(_),
  )
}

///|
test "llm_task_breakdown_unreachable_yields_none" {
  let mock = @llm.MockAdapter::new(
    "断网",
    Err(@llm.LlmError::Unreachable("端点断开")),
    Ok(true),
  )
  let adapter : &@llm.LlmAdapter = mock
  assert_true(
    @orchestration.llm_task_breakdown(adapter, "任意任务") is None,
  )
}

///|
test "llm_task_breakdown_bad_response_yields_none" {
  let mock = @llm.MockAdapter::new(
    "坏响应",
    Err(@llm.LlmError::BadResponse("非法结构化输出")),
    Ok(true),
  )
  let adapter : &@llm.LlmAdapter = mock
  assert_true(
    @orchestration.llm_task_breakdown(adapter, "任意任务") is None,
  )
}

///|
test "llm_task_breakdown_rule_adapter_never_fails" {
  let adapter : &@llm.LlmAdapter = @llm.RuleAdapter::new()
  assert_true(
    @orchestration.llm_task_breakdown(adapter, "评审这份文档") is Some(_),
  )
  assert_true(
    @orchestration.llm_task_breakdown(adapter, "随便什么任务") is Some(_),
  )
}

///|
test "llm_converged_ok_and_err" {
  let ok_mock = @llm.MockAdapter::new(
    "已收敛",
    Ok(@llm.TaskParse::make("任意", @llm.TopologyHint::CrossCheck, [])),
    Ok(true),
  )
  let a : &@llm.LlmAdapter = ok_mock
  assert_eq(
    @orchestration.llm_converged(a, ["发言一", "发言二"]),
    Some(true),
  )
  let no_mock = @llm.MockAdapter::new(
    "未收敛",
    Ok(@llm.TaskParse::make("任意", @llm.TopologyHint::CrossCheck, [])),
    Ok(false),
  )
  let b : &@llm.LlmAdapter = no_mock
  assert_eq(@orchestration.llm_converged(b, ["发言一"]), Some(false))
  let err_mock = @llm.MockAdapter::new(
    "断网",
    Ok(@llm.TaskParse::make("任意", @llm.TopologyHint::CrossCheck, [])),
    Err(@llm.LlmError::Unreachable("端点断开")),
  )
  let c : &@llm.LlmAdapter = err_mock
  assert_true(@orchestration.llm_converged(c, ["发言一"]) is None)
  // 规则适配器：<2 条发言 → Ok(false)（保守启发式）
  let rule : &@llm.LlmAdapter = @llm.RuleAdapter::new()
  assert_eq(@orchestration.llm_converged(rule, ["仅一轮"]), Some(false))
}
