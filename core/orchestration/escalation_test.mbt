///|
/// T018 黑盒测试：逐级上报链路（FR-015/FR-016）。
/// SC-005：冲突/超时场景 100% 触发逐级上报（成员→Leader→主编排→人工），/approve 后恢复。
/// 覆盖：四级链路逐步推进、触发条件全覆盖、高风险直达人工、
/// ESCALATE/HUMAN_REQUEST/HUMAN_APPROVE 消息、WAIT_HUMAN（人工等待）判定。
test "chain_starts_at_member_and_awaits_no_human" {
  let chain = @orchestration.EscalationChain::new(@types.TaskId("task-1"))
  assert_true(chain.current_level() is @orchestration.EscalationLevel::Member)
  assert_false(chain.awaiting_human())
  assert_eq(chain.records().length(), 0)
}

///|
test "chain_progresses_member_to_human_step_by_step" {
  // US4-AC1：超最大轮次 → 依次 Leader → 主编排 → WAIT_HUMAN（人工）
  let chain = @orchestration.EscalationChain::new(@types.TaskId("task-9"))
  let r1 = chain.escalate(
    @orchestration.EscalationTrigger::MaxRoundsExceeded,
    "研讨 10 轮未共识",
  )
  assert_true(
    chain.current_level() is @orchestration.EscalationLevel::GroupLeader,
  )
  assert_true(r1.from is @orchestration.EscalationLevel::Member)
  assert_true(r1.to is @orchestration.EscalationLevel::GroupLeader)
  let _ = chain.escalate(
    @orchestration.EscalationTrigger::KeyParamsNotConverged,
    "接口参数版本冲突",
  )
  assert_true(
    chain.current_level() is @orchestration.EscalationLevel::TopOrchestrator,
  )
  let _ = chain.escalate(
    @orchestration.EscalationTrigger::TimeoutRetryFailed,
    "重试 3 次仍超时",
  )
  // 到达人工层级 → WAIT_HUMAN
  assert_true(chain.awaiting_human())
  assert_eq(chain.records().length(), 3)
  let last = chain.records()[2]
  assert_true(last.from is @orchestration.EscalationLevel::TopOrchestrator)
  assert_true(last.to is @orchestration.EscalationLevel::Human)
}

///|
test "high_risk_requires_direct_human_without_chain" {
  // US4-AC3：高风险操作强制进入人工审批点，未审批不执行
  let chain = @orchestration.EscalationChain::new(@types.TaskId("task-2"))
  assert_true(
    @orchestration.EscalationTrigger::HighRiskNeedsApproval.requires_direct_human(),
  )
  let record = chain.escalate(
    @orchestration.EscalationTrigger::HighRiskNeedsApproval,
    "删除生产数据库（L4）",
  )
  assert_true(record.from is @orchestration.EscalationLevel::Member)
  assert_true(record.to is @orchestration.EscalationLevel::Human)
  assert_true(chain.awaiting_human())
  assert_eq(chain.records().length(), 1)
}

///|
test "only_high_risk_requires_direct_human" {
  let triggers = [
    @orchestration.EscalationTrigger::MaxRoundsExceeded,
    @orchestration.EscalationTrigger::KeyParamsNotConverged,
    @orchestration.EscalationTrigger::TimeoutRetryFailed,
    @orchestration.EscalationTrigger::NoPlanAvailable,
  ]
  for trigger in triggers {
    assert_false(trigger.requires_direct_human())
  }
}

///|
test "escalation_at_human_level_appends_request_record" {
  // 已在人工层级时的再次升级：层级保持人工，历史追加
  let chain = @orchestration.EscalationChain::new(@types.TaskId("task-3"))
  let _ = chain.escalate(
    @orchestration.EscalationTrigger::HighRiskNeedsApproval,
    "首次高风险",
  )
  let again = chain.escalate(
    @orchestration.EscalationTrigger::NoPlanAvailable,
    "追加请求",
  )
  assert_true(again.from is @orchestration.EscalationLevel::Human)
  assert_true(again.to is @orchestration.EscalationLevel::Human)
  assert_true(chain.awaiting_human())
  assert_eq(chain.records().length(), 2)
}

///|
test "trigger_labels_cover_all_five_conditions" {
  // FR-016：升级触发全覆盖（五类）
  assert_eq(
    @orchestration.EscalationTrigger::MaxRoundsExceeded.label(),
    "研讨超过最大轮次",
  )
  assert_eq(
    @orchestration.EscalationTrigger::KeyParamsNotConverged.label(),
    "关键参数无法收敛",
  )
  assert_eq(
    @orchestration.EscalationTrigger::TimeoutRetryFailed.label(),
    "任务超时重试失败",
  )
  assert_eq(
    @orchestration.EscalationTrigger::HighRiskNeedsApproval.label(),
    "高风险操作需审批",
  )
  assert_eq(
    @orchestration.EscalationTrigger::NoPlanAvailable.label(),
    "编排器无法确定方案",
  )
}

///|
test "escalate_message_contains_flow_and_detail" {
  let chain = @orchestration.EscalationChain::new(@types.TaskId("task-4"))
  let record = chain.escalate(
    @orchestration.EscalationTrigger::MaxRoundsExceeded,
    "研讨 10 轮未共识",
  )
  let text = @orchestration.escalate_message(record)
  assert_true(text.contains("ESCALATE："))
  assert_true(text.contains("研讨超过最大轮次"))
  assert_true(text.contains("研讨 10 轮未共识"))
  assert_true(text.contains("成员/研讨组"))
  assert_true(text.contains("小组 Leader"))
}

///|
test "human_request_and_approve_messages_carry_task_id" {
  let request = @orchestration.human_request_message(
    @types.TaskId("task-5"),
    @orchestration.EscalationTrigger::KeyParamsNotConverged,
    "精度参数 0.01 vs 0.001",
  )
  assert_true(request.contains("HUMAN_REQUEST：任务 task-5"))
  assert_true(request.contains("关键参数无法收敛"))
  assert_true(request.contains("等待人工处理"))
  let approve = @orchestration.human_approve_message(
    @types.TaskId("task-5"),
    "采纳 0.001，继续执行",
  )
  assert_true(approve.contains("HUMAN_APPROVE：任务 task-5"))
  assert_true(approve.contains("采纳 0.001，继续执行"))
}

///|
test "no_plan_available_progresses_one_level_like_others" {
  // 编排器无法确定方案：从成员层级逐级上报（非直达人工）
  let chain = @orchestration.EscalationChain::new(@types.TaskId("task-6"))
  let _ = chain.escalate(
    @orchestration.EscalationTrigger::NoPlanAvailable,
    "无匹配拓扑",
  )
  assert_true(
    chain.current_level() is @orchestration.EscalationLevel::GroupLeader,
  )
  assert_false(chain.awaiting_human())
}

///|
test "level_labels_and_next_terminal" {
  assert_eq(@orchestration.EscalationLevel::Member.label(), "成员/研讨组")
  assert_eq(
    @orchestration.EscalationLevel::GroupLeader.label(),
    "小组 Leader",
  )
  assert_eq(
    @orchestration.EscalationLevel::TopOrchestrator.label(),
    "顶层主编排",
  )
  assert_eq(@orchestration.EscalationLevel::Human.label(), "人工")
  assert_true(@orchestration.EscalationLevel::Human.next() is None)
  assert_true(
    @orchestration.EscalationLevel::TopOrchestrator.next()
    is Some(@orchestration.EscalationLevel::Human),
  )
}
