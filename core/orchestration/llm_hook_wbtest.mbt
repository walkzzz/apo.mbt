///|
// T023 桥接层白盒测试：TaskBreakdown/StepSpec 私有字段的精确断言
// （黑盒不可见）——能力标签 → 具名步骤序列、空能力 → 单步兜底、
// 描述回填与规则适配器桥接一致性。

///|
test "capabilities_map_to_named_steps" {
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
  let breakdown = llm_task_breakdown(adapter, "把这批东西过一遍").unwrap()
  assert_eq(breakdown.description, "整理并交叉评审季度报告")
  assert_true(breakdown.hint is TopologyHint::CrossCheck)
  assert_eq(breakdown.steps.length(), 2)
  assert_eq(breakdown.steps[0].name, "执行：报告")
  assert_eq(breakdown.steps[0].capability.text(), "报告")
  assert_eq(breakdown.steps[1].name, "执行：评审")
  assert_eq(breakdown.steps[1].capability.text(), "评审")
}

///|
test "empty_capabilities_fall_back_to_single_step" {
  let mock = @llm.MockAdapter::new(
    "解析",
    Ok(@llm.TaskParse::make("研讨方案", @llm.TopologyHint::CrossCheck, [])),
    Ok(true),
  )
  let adapter : &@llm.LlmAdapter = mock
  let breakdown = llm_task_breakdown(adapter, "研讨方案").unwrap()
  assert_eq(breakdown.steps.length(), 1)
  assert_eq(breakdown.steps[0].name, "执行任务")
  assert_eq(breakdown.steps[0].capability.text(), "研讨方案")
}

///|
test "rule_adapter_breakdown_matches_keyword_rules" {
  let adapter : &@llm.LlmAdapter = @llm.RuleAdapter::new()
  let breakdown = llm_task_breakdown(adapter, "评审这份技术文档").unwrap()
  assert_true(breakdown.hint is TopologyHint::CrossCheck)
  assert_eq(breakdown.steps.length(), 1)
  assert_eq(breakdown.steps[0].capability.text(), "评审这份技术文档")
}
