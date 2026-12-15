///|
// T010 黑盒测试：三范式正常/失败路径——
// 流水线（链式传递/节点失败终止上报）、主从（分发收集仲裁/部分与全员失败）、
// 研讨（Auto 收敛、RoundRobin 越序拒绝、分歧阈值 DEADLOCK 强制上报钩子、
// 轮次超限、超时、状态快照）。
// FR-010：最大轮次 / 超时 / 分歧阈值三参数越界即强制上报，防无限闲聊。

///|
test "pipeline_normal_path" {
  let s1 = @collab.CollabStep::make(@types.AgentId("p-1"), fn(input) {
    Ok(input + "=>A")
  })
  let s2 = @collab.CollabStep::make(@types.AgentId("p-2"), fn(input) {
    Ok(input + "=>B")
  })
  let s3 = @collab.CollabStep::make(@types.AgentId("p-3"), fn(input) {
    Ok(input + "=>C")
  })
  let result = @collab.run_pipeline([s1, s2, s3], "需求")
  assert_eq(result.final_output, "需求=>A=>B=>C")
  assert_true(result.failed_agent is None)
  assert_eq(result.traces.length(), 3)
  // 前序输出为后序输入（强顺序链式）
  assert_eq(result.traces[0].input, "需求")
  assert_eq(result.traces[0].output, "需求=>A")
  assert_eq(result.traces[1].input, "需求=>A")
  assert_eq(result.traces[2].input, "需求=>A=>B")
}

///|
test "pipeline_node_failure_aborts" {
  let ok_step = @collab.CollabStep::make(@types.AgentId("p-1"), fn(input) {
    Ok(input + "-ok")
  })
  let bad_step = @collab.CollabStep::make(@types.AgentId("p-2"), fn(_) {
    Err(@types.CollabError::Timeout("node down"))
  })
  let tail_step = @collab.CollabStep::make(@types.AgentId("p-3"), fn(input) {
    Ok(input + "-never")
  })
  let result = @collab.run_pipeline([ok_step, bad_step, tail_step], "输入")
  // 任一节点失败：终止上报失败节点，后续节点不再执行
  assert_eq(result.failed_agent, Some(@types.AgentId("p-2")))
  assert_eq(result.final_output, "")
  assert_eq(result.traces.length(), 1)
  assert_eq(result.traces[0].agent_id, @types.AgentId("p-1"))
}

///|
test "leader_slave_normal_path" {
  let w1 = @collab.CollabStep::make(@types.AgentId("w-1"), fn(input) {
    Ok("[" + input + " 由 w-1]")
  })
  let w2 = @collab.CollabStep::make(@types.AgentId("w-2"), fn(input) {
    Ok("[" + input + " 由 w-2]")
  })
  let result = @collab.run_leader_slave(
    @types.AgentId("leader"),
    [w1, w2],
    "调研任务",
  )
  assert_false(result.all_failed)
  assert_eq(result.outcomes.length(), 2)
  assert_false(result.outcomes[0].failed)
  // Leader 仲裁：拼接有效产出
  assert_eq(
    result.arbitration,
    "[调研任务 由 w-1]\n[调研任务 由 w-2]",
  )
}

///|
test "leader_slave_partial_and_total_failure" {
  // 部分失败：成功产出照常仲裁
  let good = @collab.CollabStep::make(@types.AgentId("w-1"), fn(input) {
    Ok(input + "-good")
  })
  let bad = @collab.CollabStep::make(@types.AgentId("w-2"), fn(_) {
    Err(@types.CollabError::Timeout("worker down"))
  })
  let partial = @collab.run_leader_slave(
    @types.AgentId("leader"),
    [good, bad],
    "任务",
  )
  assert_false(partial.all_failed)
  assert_true(partial.outcomes[1].failed)
  assert_eq(partial.arbitration, "任务-good")
  // 全员失败：强制上报，不伪造结果
  let bad2 = @collab.CollabStep::make(@types.AgentId("w-3"), fn(_) {
    Err(@types.CollabError::Timeout("worker down"))
  })
  let total = @collab.run_leader_slave(
    @types.AgentId("leader"),
    [bad, bad2],
    "任务",
  )
  assert_true(total.all_failed)
  assert_eq(total.arbitration, "ESCALATE")
  assert_true(total.outcomes[0].failed)
  assert_true(total.outcomes[1].failed)
}

///|
/// Auto 策略：全员同意 → AGREED；轮次随全员发言推进。
test "discussion_auto_agree_converges" {
  let session = @collab.GroupSession::new(
    @types.GroupId("g-auto"),
    [@types.AgentId("m-1"), @types.AgentId("m-2"), @types.AgentId("m-3")],
    @types.SpeakingPolicy::Auto,
    10,
    60_000L,
    3,
    1_000L,
  )
  let _ = session.speak(@types.AgentId("m-1"), "方案甲可行", true, 1_100L) catch {
    _ => abort("m-1 speak failed")
  }
  let _ = session.speak(@types.AgentId("m-2"), "同意方案甲", true, 1_200L) catch {
    _ => abort("m-2 speak failed")
  }
  // 未全员表态：仍 DISCUSSING
  let mid = session.judge()
  assert_true(mid is @types.ConvergeStatus::DISCUSSING)
  let _ = session.speak(@types.AgentId("m-3"), "附议", true, 1_300L) catch {
    _ => abort("m-3 speak failed")
  }
  // 全员同意 → AGREED
  let verdict = session.judge()
  assert_true(verdict is @types.ConvergeStatus::AGREED)
  assert_false(session.needs_escalate())
  // 全员各发言一次 → 进入第 2 轮
  assert_eq(session.round(), 2)
  // 分歧计数在轮次推进时归零
  assert_eq(session.disagreements(), 0)
  // 轨迹保留且轮次标记正确
  let history = session.history()
  assert_eq(history.length(), 3)
  assert_eq(history[0].text, "方案甲可行")
  assert_eq(history[0].round, 1)
}

///|
/// RoundRobin 策略：严格按序发言，越序/非成员拒绝。
test "discussion_round_robin_order_enforced" {
  let session = @collab.GroupSession::new(
    @types.GroupId("g-rr"),
    [@types.AgentId("m-1"), @types.AgentId("m-2")],
    @types.SpeakingPolicy::RoundRobin,
    5,
    60_000L,
    3,
    1_000L,
  )
  // 越序（应 m-1 先说）：m-2 抢话被拒
  let r1 = Ok(session.speak(@types.AgentId("m-2"), "我先说", true, 1_100L)) catch {
    e => Err(e)
  }
  assert_true(r1 is Err(@types.CollabError::Deadlock(_)))
  // 非成员拒绝
  let r2 = Ok(session.speak(@types.AgentId("intruder"), "插话", true, 1_150L)) catch {
    e => Err(e)
  }
  assert_true(r2 is Err(@types.CollabError::Deadlock(_)))
  // 按序发言成功
  let _ = session.speak(@types.AgentId("m-1"), "第一个", true, 1_200L) catch {
    _ => abort("m-1 speak failed")
  }
  let _ = session.speak(@types.AgentId("m-2"), "第二个", true, 1_300L) catch {
    _ => abort("m-2 speak failed")
  }
  // 两人一整轮 → 第 2 轮，回到 m-1
  assert_eq(session.round(), 2)
  let _ = session.speak(@types.AgentId("m-1"), "新轮首个", true, 1_400L) catch {
    _ => abort("m-1 round-2 speak failed")
  }
  assert_eq(session.history().length(), 3)
}

///|
/// 分歧阈值达限 → DEADLOCK 强制上报钩子触发。
test "discussion_disagreement_threshold_deadlock" {
  let session = @collab.GroupSession::new(
    @types.GroupId("g-dead"),
    [@types.AgentId("m-1"), @types.AgentId("m-2"), @types.AgentId("m-3")],
    @types.SpeakingPolicy::Auto,
    10,
    60_000L,
    2,
    1_000L,
  )
  let _ = session.speak(
    @types.AgentId("m-1"),
    "我坚持方案甲",
    false,
    1_100L,
  ) catch {
    _ => abort("m-1 speak failed")
  }
  assert_true(session.judge() is @types.ConvergeStatus::DISCUSSING)
  let _ = session.speak(
    @types.AgentId("m-2"),
    "我坚持方案乙",
    false,
    1_200L,
  ) catch {
    _ => abort("m-2 speak failed")
  }
  // 分歧计数 2 ≥ 阈值 2 → DEADLOCK（需强制上报）
  assert_eq(session.disagreements(), 2)
  let verdict = session.judge()
  assert_true(verdict is @types.ConvergeStatus::DEADLOCK)
  assert_true(session.needs_escalate())
}

///|
/// 轮次超限：最大轮次用尽后再推进轮次 → RoundLimitExceeded。
test "discussion_round_limit_exceeded" {
  let session = @collab.GroupSession::new(
    @types.GroupId("g-limit"),
    [@types.AgentId("m-1"), @types.AgentId("m-2"), @types.AgentId("m-3")],
    @types.SpeakingPolicy::Auto,
    1,
    60_000L,
    5,
    1_000L,
  )
  let _ = session.speak(@types.AgentId("m-1"), "一", true, 1_100L) catch {
    _ => abort("m-1 speak failed")
  }
  let _ = session.speak(@types.AgentId("m-2"), "二", true, 1_200L) catch {
    _ => abort("m-2 speak failed")
  }
  // 第 3 人发言完成第 1 轮（= 最大轮次），推进第 2 轮超限
  let r = Ok(session.speak(@types.AgentId("m-3"), "三", true, 1_300L)) catch {
    e => Err(e)
  }
  assert_true(r is Err(@types.CollabError::RoundLimitExceeded(_)))
  // 轮次标记超限 → 上报钩子兜底可用
  assert_true(session.needs_escalate())
  assert_eq(session.history().length(), 3)
}

///|
/// 超时：超出 timeout_ms 后发言 → Timeout。
test "discussion_timeout" {
  let session = @collab.GroupSession::new(
    @types.GroupId("g-timeout"),
    [@types.AgentId("m-1")],
    @types.SpeakingPolicy::Auto,
    10,
    5_000L,
    3,
    1_000L,
  )
  // 时钟未超：正常
  let _ = session.speak(@types.AgentId("m-1"), "准时发言", true, 5_000L) catch {
    _ => abort("on-time speak failed")
  }
  // now - start = 6_000 > 5_000：超时
  let r = Ok(
    session.speak(@types.AgentId("m-1"), "迟到的发言", true, 7_000L),
  ) catch {
    e => Err(e)
  }
  assert_true(r is Err(@types.CollabError::Timeout(_)))
}

///|
/// 状态快照（GroupState）：成员角色、收敛状态、轮次、分歧计数回填。
test "group_state_snapshot" {
  let session = @collab.GroupSession::new(
    @types.GroupId("g-state"),
    [@types.AgentId("m-1"), @types.AgentId("m-2")],
    @types.SpeakingPolicy::RoundRobin,
    5,
    60_000L,
    2,
    1_000L,
  )
  let _ = session.speak(@types.AgentId("m-1"), "发言", false, 1_100L) catch {
    _ => abort("speak failed")
  }
  let state = session.state()
  assert_eq(state.group_id, @types.GroupId("g-state"))
  assert_eq(state.member_roles.length(), 2)
  assert_eq(
    state.member_roles[0],
    (@types.AgentId("m-1"), @types.MsgRole::Discussion),
  )
  assert_true(state.speaking_policy is @types.SpeakingPolicy::RoundRobin)
  assert_true(state.converge is @types.ConvergeStatus::DISCUSSING)
  assert_eq(state.current_round, 1)
  assert_eq(state.disagreement_count, 1)
}
