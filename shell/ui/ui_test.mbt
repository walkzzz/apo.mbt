///|
// T025 黑盒测试（US-9 / FR-001 / FR-003）：UI 是纯函数，直接测模型与更新。
// 断言口径：用户能看到的标签、颜色类、待人工提示、命令下发——不测 DOM 结构。

///|
/// 六类角色 → 六个互不相同的颜色类，且样式表里确有定义。
test "six_roles_map_to_distinct_css_classes" {
  let roles : Array[@types.MsgRole] = [
    @types.MsgRole::System,
    @types.MsgRole::Orchestrator,
    @types.MsgRole::BusinessAgent,
    @types.MsgRole::Discussion,
    @types.MsgRole::Alert,
    @types.MsgRole::Human,
  ]
  let css = @ui.app_css()
  let seen : Array[String] = []
  for role in roles {
    let cls = @ui.role_class(role)
    assert_false(seen.contains(cls))
    seen.push(cls)
    assert_true(css.contains("." + cls + "{"))
  }
  assert_eq(seen.length(), 6)
  // 中文标签齐全（面板与消息行都依赖它）
  assert_eq(@ui.role_label(@types.MsgRole::System), "系统")
  assert_eq(@ui.role_label(@types.MsgRole::Orchestrator), "主编排")
  assert_eq(@ui.role_label(@types.MsgRole::BusinessAgent), "业务")
  assert_eq(@ui.role_label(@types.MsgRole::Discussion), "研讨")
  assert_eq(@ui.role_label(@types.MsgRole::Alert), "告警")
  assert_eq(@ui.role_label(@types.MsgRole::Human), "人工")
}

///|
/// 十三态任务状态都有中文文案，且不存在两个状态共用一个文案（防映射漏项）。
test "task_status_text_covers_13_states_uniquely" {
  let states : Array[@types.TaskStatus] = [
    @types.TaskStatus::INIT,
    @types.TaskStatus::PLANNING,
    @types.TaskStatus::CREATE_GROUP,
    @types.TaskStatus::WORKING,
    @types.TaskStatus::CONVERGED,
    @types.TaskStatus::AGGREGATE,
    @types.TaskStatus::COMPLETED,
    @types.TaskStatus::CONFLICT_ESCALATE,
    @types.TaskStatus::ESCALATE_TO_TOP,
    @types.TaskStatus::WAIT_HUMAN,
    @types.TaskStatus::HUMAN_RESOLVED,
    @types.TaskStatus::ABORTED,
    @types.TaskStatus::AUDIT_PERSIST,
  ]
  let texts : Array[String] = []
  for state in states {
    let text = @ui.task_status_text(state)
    assert_false(text == "")
    assert_false(texts.contains(text))
    texts.push(text)
  }
  assert_eq(texts.length(), 13)
  assert_eq(@ui.task_status_text(@types.TaskStatus::WAIT_HUMAN), "等待人工")
}

///|
/// 提交任务：追加一条人工消息、清空输入、把原文作为唯一待执行命令。
test "submit_appends_human_line_and_emits_command" {
  let (model, _) = @ui.UiModel::new().apply(
    @ui.UiMsg::InputChanged("撰写技术方案"),
  )
  assert_eq(model.input, "撰写技术方案")
  let (after, commands) = model.apply(@ui.UiMsg::Submit)
  assert_eq(commands, ["撰写技术方案"])
  assert_eq(after.input, "")
  let last = after.lines[after.lines.length() - 1]
  assert_eq(last.role, @types.MsgRole::Human)
  assert_eq(last.text, "撰写技术方案")
  assert_true(after.notice.contains("已提交"))
}

///|
/// 斜杠命令与任务文本走同一条下发通道（UI 不判语法，与引擎口径不分叉）。
test "slash_command_passes_through_unchanged" {
  let (model, _) = @ui.UiModel::new().apply(
    @ui.UiMsg::InputChanged("  /list  "),
  )
  let (_, commands) = model.apply(@ui.UiMsg::Submit)
  assert_eq(commands, ["/list"])
}

///|
/// 空输入不产生命令，只给提示（避免把空任务送进引擎）。
test "empty_input_emits_no_command" {
  let (model, _) = @ui.UiModel::new().apply(@ui.UiMsg::InputChanged("   "))
  let (after, commands) = model.apply(@ui.UiMsg::Submit)
  assert_eq(commands.length(), 0)
  assert_true(after.notice.contains("输入为空"))
  assert_eq(after.lines.length(), 1)
}

///|
/// 引擎事件回灌：消息按序追加、任务状态按 id 覆盖、待人工原因上屏。
test "engine_events_update_stream_tasks_and_awaiting" {
  let events : Array[@types.EngineEvent] = [
    @types.EngineEvent::MessageShown(
      @types.MsgRole::Orchestrator,
      "任务已受理",
    ),
    @types.EngineEvent::TaskStatusChanged(
      @types.TaskId("task-1"),
      @types.TaskStatus::WORKING,
    ),
    @types.EngineEvent::TaskStatusChanged(
      @types.TaskId("task-1"),
      @types.TaskStatus::WAIT_HUMAN,
    ),
    @types.EngineEvent::TaskStatusChanged(
      @types.TaskId("task-2"),
      @types.TaskStatus::COMPLETED,
    ),
    @types.EngineEvent::AwaitHuman(
      @types.TaskId("task-1"),
      "任务 task-1 协同失败，请人工裁决",
    ),
    @types.EngineEvent::DegradeNotice("LLM 降级到规则模式"),
  ]
  let model = @ui.UiModel::new().apply(@ui.UiMsg::EngineEventReceived(events)).0
  // 消息流：欢迎语 + 主编排 + 降级告警
  assert_eq(model.lines.length(), 3)
  assert_eq(model.lines[1].role, @types.MsgRole::Orchestrator)
  assert_eq(model.lines[2].role, @types.MsgRole::Alert)
  // 任务：task-1 被覆盖为「等待人工」，task-2 独立一行，不重复
  assert_eq(model.tasks.length(), 2)
  assert_eq(model.tasks[0].id, "task-1")
  assert_eq(model.tasks[0].status, "等待人工")
  assert_eq(model.tasks[1].status, "已完成")
  // 待人工：原因必须是引擎给的原文，而不是 UI 自己编的
  assert_eq(
    model.awaiting,
    Some("任务 task-1 协同失败，请人工裁决"),
  )
}

///|
/// 无载荷事件（RegistryChanged / AuditAppended）不制造假消息：
/// 侧栏内容只能由 PanelsRefreshed 提供。
test "payload_free_events_do_not_fabricate_lines" {
  let events : Array[@types.EngineEvent] = [
    @types.EngineEvent::RegistryChanged,
    @types.EngineEvent::AuditAppended,
  ]
  let model = @ui.UiModel::new().apply(@ui.UiMsg::EngineEventReceived(events)).0
  assert_eq(model.lines.length(), 1)
  assert_eq(model.tasks.length(), 0)
  assert_eq(model.awaiting, None)
}

///|
/// 后台心跳信号不该改动模型，也不该产出命令：
/// 它只是「让装配层去扫注册表」的时钟信号，UI 不该顺手做点别的。
test "heartbeat_tick_is_a_pure_signal" {
  let model = @ui.UiModel::new().apply(@ui.UiMsg::InputChanged("写了一半")).0
  let (next, commands) = model.apply(@ui.UiMsg::HeartbeatTick)
  assert_eq(commands.length(), 0)
  assert_eq(next.input, "写了一半")
  assert_eq(next.lines.length(), model.lines.length())
  assert_eq(next.tasks.length(), 0)
}

///|
/// 侧栏快照整体替换（不做增量猜测）。
test "panels_refresh_replaces_snapshot" {
  let panels : @ui.UiPanels = {
    agents: ["· doc-agent 在线", "· model-agent 在线"],
    tasks: ["task-1 [已完成] 撰写技术方案"],
    groups: ["g-1 成员 doc-agent,model-agent"],
    audit: ["#1 REGISTER doc-agent"],
  }
  let model = @ui.UiModel::new().apply(@ui.UiMsg::PanelsRefreshed(panels)).0
  assert_eq(model.panels.agents.length(), 2)
  assert_eq(model.panels.tasks[0], "task-1 [已完成] 撰写技术方案")
  assert_eq(model.panels.audit.length(), 1)
}

///|
/// View 可构造（不崩、不依赖 DOM）：用空 emit 生成整棵树。
/// 这不能替代视觉验收，但能守住「模板里没有空引用/类型错配」这类回归。
test "view_builds_without_dom" {
  let model = @ui.UiModel::new().apply(@ui.UiMsg::InputChanged("写方案")).0
  let emit : @cmd.Emit[@ui.UiMsg] = @cmd.Emit(fn(_msg) { @cmd.none })
  ignore(@ui.view(model, emit))
  // 有待人工原因时也走一遍提示条分支
  let waiting = model.apply(
      @ui.UiMsg::EngineEventReceived([
        @types.EngineEvent::AwaitHuman(@types.TaskId("task-9"), "等待裁决"),
      ]),
    ).0
  ignore(@ui.view(waiting, emit))
}

///|
/// T076：横幅是引擎事实的投影，不是事件记忆。
test "awaiting_synced_overrides_event_memory" {
  let model = @ui.UiModel::new().apply(
      @ui.UiMsg::EngineEventReceived([
        @types.EngineEvent::AwaitHuman(
          @types.TaskId("task-1"),
          "任务 task-1 协同失败",
        ),
      ]),
    ).0
  assert_eq(model.awaiting, Some("任务 task-1 协同失败"))
  // 引擎里已经没人等了（例如刚 /approve 完）：横幅必须自己消失
  let cleared = model.apply(@ui.UiMsg::AwaitingSynced(None)).0
  assert_eq(cleared.awaiting, None)
  // 刷新页面后引擎里还有人在等：横幅必须回来
  let restored = @ui.UiModel::new().apply(
      @ui.UiMsg::AwaitingSynced(Some("任务 task-2 等待人工裁决")),
    ).0
  assert_eq(restored.awaiting, Some("任务 task-2 等待人工裁决"))
}

///|
/// T076：提交不清空横幅——它现在是引擎事实，不是「本次会话的残留」。
test "submit_keeps_awaiting_banner" {
  let model = @ui.UiModel::new().apply(
      @ui.UiMsg::AwaitingSynced(Some("任务 task-1 等待人工裁决")),
    ).0
  let typed = model.apply(@ui.UiMsg::InputChanged("高风险：再写一份")).0
  let (next, commands) = typed.apply(@ui.UiMsg::Submit)
  assert_eq(commands.length(), 1)
  assert_eq(next.awaiting, Some("任务 task-1 等待人工裁决"))
}
