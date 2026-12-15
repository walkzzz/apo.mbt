///|
// T019 人工操作闭环黑盒测试（FR-017）：/approve 批准复执（含签名落痕）、
// 无需审批/任务不存在拒绝、/escalate 强制升级分支、/humanjoin 会话插话
// （指定组/缺省组/组不存在/无进行中组）、高风险未审批挂起（Edge）、
// 研讨组全员离线走升级而非挂死（Edge）。

///|
/// 事件流中是否包含审计追加事件（人工操作验签落痕）。
fn has_audit_event(events : Array[@types.EngineEvent]) -> Bool {
  for event in events {
    if event is @types.EngineEvent::AuditAppended {
      return true
    }
  }
  false
}

///|
/// 事件流中是否出现指定角色（未出现执行回显即未执行）。
fn has_role(events : Array[@types.EngineEvent], role : @types.MsgRole) -> Bool {
  for event in events {
    if event is @types.EngineEvent::MessageShown(shown_role, _) &&
      shown_role == role {
      return true
    }
  }
  false
}

///|
/// 人工操作签名块存在且非空（算法名 + 签名字节）。
fn signed_block_present(message : @messaging.Message) -> Bool {
  match message.signature {
    Some(block) => block.algorithm.length() > 0 && block.signature.length() > 0
    None => false
  }
}

///|
test "approve_resumes_failed_pipeline_to_completion" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 文档AgentB 写技术文档"),
  )
  // a-1 故障 → 流水线失败上报 → 等待人工
  engine.set_runner(@types.AgentId("a-1"), failing_runner("30s"))
  let _ = engine.execute(@engine.submit("写技术文档"))
  // 修复 a-1 → /approve 批准复执 → 新子任务重跑成功
  engine.set_runner(@types.AgentId("a-1"), fixed_runner("初稿完成"))
  let events = engine.execute(@engine.submit("/approve task-1"))
  // 签名落痕：审计事件 + 带签名 HUMAN_APPROVE 报文
  assert_true(has_audit_event(events))
  let ops = engine.human_operations()
  assert_eq(ops.length(), 1)
  assert_true(ops[0].msg_type is @types.MsgType::HUMAN_APPROVE)
  assert_true(signed_block_present(ops[0]))
  assert_true(ops[0].sender_id.text() == "human")
  // 人工批准紫色消息 + 复执链路
  assert_true(
    has_shown(events, @types.MsgRole::Human, "HUMAN_APPROVE：任务 task-1"),
  )
  assert_true(
    has_shown(events, @types.MsgRole::BusinessAgent, "【a-1】初稿完成"),
  )
  assert_true(has_shown(events, @types.MsgRole::BusinessAgent, "【a-2】"))
  assert_true(
    has_shown(events, @types.MsgRole::Orchestrator, "任务完成：task-1"),
  )
  // 任务树：根已完成
  let tree = engine.execute(@engine.submit("/task"))
  assert_true(
    has_shown(
      tree,
      @types.MsgRole::System,
      "「写技术文档」（task-1）[已完成]",
    ),
  )
}

///|
test "approve_rejected_for_missing_or_non_waiting_task" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  let _ = engine.execute(@engine.submit("写技术文档"))
  // 已完成任务不可审批
  let done = engine.execute(@engine.submit("/approve task-1"))
  assert_true(
    has_shown(done, @types.MsgRole::Alert, "任务无需审批：task-1"),
  )
  // 不存在任务告警
  let missing = engine.execute(@engine.submit("/approve task-x"))
  assert_true(
    has_shown(missing, @types.MsgRole::Alert, "任务不存在：task-x"),
  )
  assert_eq(engine.human_operations().length(), 0)
}

///|
test "high_risk_task_holds_then_approve_executes" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 运维Agent 高风险删除生产库"),
  )
  // FR-013/Edge：高风险任务受理即挂起，未审批不执行
  let events = engine.execute(@engine.submit("高风险删除生产库"))
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Orchestrator,
      "任务已受理：高风险删除生产库",
    ),
  )
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Alert,
      "HUMAN_REQUEST：任务 task-1 高风险操作需审批",
    ),
  )
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Alert,
      "高风险操作未获人工批准不执行",
    ),
  )
  assert_false(has_role(events, @types.MsgRole::BusinessAgent))
  assert_false(has_shown(events, @types.MsgRole::Orchestrator, "任务完成"))
  let tree = engine.execute(@engine.submit("/task"))
  assert_true(has_shown(tree, @types.MsgRole::System, "[等待人工]"))
  // /approve 后放行执行 → 完成
  let approved = engine.execute(@engine.submit("/approve task-1"))
  assert_true(has_audit_event(approved))
  assert_true(
    has_shown(approved, @types.MsgRole::Human, "HUMAN_APPROVE：任务 task-1"),
  )
  assert_true(
    has_shown(approved, @types.MsgRole::Orchestrator, "任务完成：task-1"),
  )
  let done_tree = engine.execute(@engine.submit("/task"))
  assert_true(
    has_shown(
      done_tree,
      @types.MsgRole::System,
      "「高风险删除生产库」（task-1）[已完成]",
    ),
  )
}

///|
test "escalate_command_branches" {
  let engine = @engine.Engine::new(0L)
  // 不存在任务
  let missing = engine.execute(@engine.submit("/escalate task-9"))
  assert_true(
    has_shown(missing, @types.MsgRole::Alert, "任务不存在：task-9"),
  )
  // 已完成任务拒绝强制升级
  let _ = engine.execute(
    @engine.submit("/register a-1 文档AgentA 写技术文档"),
  )
  let _ = engine.execute(@engine.submit("写技术文档"))
  let done = engine.execute(@engine.submit("/escalate task-1"))
  assert_true(
    has_shown(
      done,
      @types.MsgRole::Alert,
      "任务已结束：task-1（已完成），无法强制升级",
    ),
  )
  // 等待人工任务提示无需升级（独立引擎：评审失败上报后 /escalate）
  let waiting_engine = @engine.Engine::new(0L)
  let _ = waiting_engine.execute(
    @engine.submit("/register a-1 评审员A 评审方案"),
  )
  let _ = waiting_engine.execute(
    @engine.submit("/register a-2 评审员B 评审方案"),
  )
  waiting_engine.set_runner(@types.AgentId("a-1"), failing_runner("10s"))
  let _ = waiting_engine.execute(@engine.submit("评审方案"))
  let waiting = waiting_engine.execute(@engine.submit("/escalate task-1"))
  assert_true(
    has_shown(
      waiting,
      @types.MsgRole::System,
      "已在等待人工：无需强制升级",
    ),
  )
  // 状态保持等待人工（提示不改变状态）
  let tree = waiting_engine.execute(@engine.submit("/task"))
  assert_true(has_shown(tree, @types.MsgRole::System, "[等待人工]"))
}

///|
test "humanjoin_interjects_with_signed_message" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 评审员A 评审方案"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 评审员B 评审方案"),
  )
  // a-1 故障 → 研讨失败 → 组 g-1 留档 + 等待人工
  engine.set_runner(@types.AgentId("a-1"), failing_runner("10s"))
  let _ = engine.execute(@engine.submit("评审方案"))
  // 缺省组：取最早建立的 g-1 → 紫色人工插话 + 签名留痕
  let events = engine.execute(@engine.submit("/humanjoin"))
  assert_true(has_audit_event(events))
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Human,
      "【人工】已加入协同组 g-1，插话：请聚焦关键分歧，尽快对齐收敛",
    ),
  )
  // 指定组插话
  let again = engine.execute(@engine.submit("/humanjoin g-1"))
  assert_true(has_audit_event(again))
  let ops = engine.human_operations()
  assert_eq(ops.length(), 2)
  assert_true(ops[0].msg_type is @types.MsgType::GROUP_CHAT)
  assert_true(ops[0].group_id.text() == "g-1")
  assert_true(ops[0].task_id.text() == "task-1")
  assert_true(signed_block_present(ops[0]))
  assert_true(ops[0].payload.contains("请聚焦关键分歧"))
  // 组不存在
  let bad = engine.execute(@engine.submit("/humanjoin g-9"))
  assert_true(
    has_shown(
      bad,
      @types.MsgRole::Alert,
      "协同组不存在或已解散：g-9",
    ),
  )
  // 空引擎无进行中协同组
  let empty = @engine.Engine::new(0L)
  let none = empty.execute(@engine.submit("/humanjoin"))
  assert_true(
    has_shown(none, @types.MsgRole::Alert, "当前无进行中的协同组"),
  )
}

///|
test "all_offline_discussion_escalates_instead_of_hanging" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(
    @engine.submit("/register a-1 评审员A 评审方案"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 评审员B 评审方案"),
  )
  // 研讨失败 → 等待人工（组 g-1 留档）
  engine.set_runner(@types.AgentId("a-1"), failing_runner("10s"))
  let _ = engine.execute(@engine.submit("评审方案"))
  // Edge：执行中卸载全部 Agent → /approve 复执 → 全员离线 → 按失败上报，不挂死
  let _ = engine.execute(@engine.submit("/unload a-1"))
  let _ = engine.execute(@engine.submit("/unload a-2"))
  let events = engine.execute(@engine.submit("/approve task-1"))
  assert_true(has_audit_event(events))
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Alert,
      "研讨组全员离线（a-1,a-2）",
    ),
  )
  assert_true(has_shown(events, @types.MsgRole::Alert, "不挂死等待"))
  assert_true(has_shown(events, @types.MsgRole::Alert, "协同失败"))
  // 任务回到等待人工（人工闭环持续，不静默完成也不死锁）
  let tree = engine.execute(@engine.submit("/task"))
  assert_true(has_shown(tree, @types.MsgRole::System, "[等待人工]"))
  assert_false(has_shown(tree, @types.MsgRole::System, "[已完成]"))
}

///|
/// T043 高风险先于能力匹配：缺口不再直接中止，而是挂起等人工——
/// 批准后重新判定：能力仍缺则如实中止，不伪造执行。
test "high_risk_gap_holds_then_approve_rejudges" {
  let engine = @engine.Engine::new(0L)
  // 只注册不相关能力的 Agent → 高风险任务存在能力缺口
  let _ = engine.execute(@engine.submit("/register a-1 建模Agent modeling"))
  let events = engine.execute(@engine.submit("高风险删除生产库"))
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Orchestrator,
      "高风险：先挂起等人工审批",
    ),
  )
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Alert,
      "HUMAN_REQUEST：任务 task-1 高风险操作需审批",
    ),
  )
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Alert,
      "高风险操作未获人工批准不执行",
    ),
  )
  assert_true(
    has_shown(events, @types.MsgRole::Alert, "以下能力暂无在线 Agent"),
  )
  // 未审批不执行：没有业务 Agent 回显、没有完成消息
  assert_false(has_role(events, @types.MsgRole::BusinessAgent))
  assert_false(has_shown(events, @types.MsgRole::Orchestrator, "任务完成"))
  let tree = engine.execute(@engine.submit("/task"))
  assert_true(has_shown(tree, @types.MsgRole::System, "[等待人工]"))
  // 批准但能力仍缺 → 中止，原因写明
  let approved = engine.execute(@engine.submit("/approve task-1"))
  assert_true(
    has_shown(
      approved,
      @types.MsgRole::Alert,
      "已批准，但能力缺口仍未解除",
    ),
  )
  let after = engine.execute(@engine.submit("/task task-1"))
  assert_true(has_shown(after, @types.MsgRole::System, "已中止"))
}

///|
/// T043 批准前补齐能力：批准即重判 → 方案就绪并跑完（审批点的意义）。
test "high_risk_gap_approve_after_ready_executes" {
  let engine = @engine.Engine::new(0L)
  let _ = engine.execute(@engine.submit("/register a-1 建模Agent modeling"))
  let _ = engine.execute(@engine.submit("高风险删除生产库"))
  // 期间补注册具备所需能力的 Agent
  let _ = engine.execute(
    @engine.submit("/register a-2 运维Agent 高风险删除生产库"),
  )
  let approved = engine.execute(@engine.submit("/approve task-1"))
  assert_true(
    has_shown(
      approved,
      @types.MsgRole::Orchestrator,
      "批准后重判：能力缺口已补齐",
    ),
  )
  assert_true(
    has_shown(approved, @types.MsgRole::Orchestrator, "任务完成：task-1"),
  )
}

///|
/// T043 空注册表同样先问人：全员未注册也不能把高风险任务悄悄中止。
test "high_risk_empty_registry_holds_for_human" {
  let engine = @engine.Engine::new(0L)
  let events = engine.execute(@engine.submit("高风险删除生产库"))
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Alert,
      "HUMAN_REQUEST：任务 task-1 高风险操作需审批",
    ),
  )
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Alert,
      "高风险操作未获人工批准不执行",
    ),
  )
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Alert,
      "注册表为空：请先注册 Agent",
    ),
  )
  let tree = engine.execute(@engine.submit("/task"))
  assert_true(has_shown(tree, @types.MsgRole::System, "[等待人工]"))
}
