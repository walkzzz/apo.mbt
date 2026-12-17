///|
// T016 引擎骨架黑盒测试：16 斜杠命令解析全覆盖（FR-002 / SC-002）、自然语言分流、
// SC-004 注册/卸载前后 /list 即时变化；
// 未知命令错误、基本命令分发（help/exit/list/info/register/unload/status）
// 与自然语言任务文本的编排边界判定链路。

///|
/// 断言事件为指定角色的消息且文本包含关键词。
fn assert_shown(
  event : @types.EngineEvent,
  role : @types.MsgRole,
  keyword : String,
) -> Bool {
  match event {
    @types.EngineEvent::MessageShown(r, text) =>
      r == role && text.contains(keyword)
    _ => false
  }
}

///|
test "submit_parses_all_sixteen_commands" {
  // 无参命令
  assert_eq(
    @engine.submit("/help"),
    @engine.CommandParse::Command(@engine.EngineCommand::Help),
  )
  assert_eq(
    @engine.submit("/exit"),
    @engine.CommandParse::Command(@engine.EngineCommand::Exit),
  )
  assert_eq(
    @engine.submit("/list"),
    @engine.CommandParse::Command(@engine.EngineCommand::List),
  )
  assert_eq(
    @engine.submit("/status"),
    @engine.CommandParse::Command(@engine.EngineCommand::Status),
  )
  // 带必选参数命令
  assert_eq(
    @engine.submit("/info a-1"),
    @engine.CommandParse::Command(
      @engine.EngineCommand::Info(@types.AgentId("a-1")),
    ),
  )
  assert_eq(
    @engine.submit("/register a-1 文档Agent doc,write"),
    @engine.CommandParse::Command(
      @engine.EngineCommand::Register("a-1 文档Agent doc,write"),
    ),
  )
  assert_eq(
    @engine.submit("/unload a-1"),
    @engine.CommandParse::Command(
      @engine.EngineCommand::Unload(@types.AgentId("a-1")),
    ),
  )
  assert_eq(
    @engine.submit("/abort t-1"),
    @engine.CommandParse::Command(
      @engine.EngineCommand::Abort(@types.TaskId("t-1")),
    ),
  )
  assert_eq(
    @engine.submit("/retry t-1"),
    @engine.CommandParse::Command(
      @engine.EngineCommand::Retry(@types.TaskId("t-1")),
    ),
  )
  assert_eq(
    @engine.submit("/approve t-1"),
    @engine.CommandParse::Command(
      @engine.EngineCommand::Approve(@types.TaskId("t-1")),
    ),
  )
  assert_eq(
    @engine.submit("/escalate t-1"),
    @engine.CommandParse::Command(
      @engine.EngineCommand::Escalate(@types.TaskId("t-1")),
    ),
  )
  // 可选参数命令（缺省/带参两形态）
  assert_eq(
    @engine.submit("/task"),
    @engine.CommandParse::Command(@engine.EngineCommand::Task(None)),
  )
  assert_eq(
    @engine.submit("/task t-1"),
    @engine.CommandParse::Command(
      @engine.EngineCommand::Task(Some(@types.TaskId("t-1"))),
    ),
  )
  assert_eq(
    @engine.submit("/collab"),
    @engine.CommandParse::Command(@engine.EngineCommand::Collab(None)),
  )
  assert_eq(
    @engine.submit("/collab t-1"),
    @engine.CommandParse::Command(
      @engine.EngineCommand::Collab(Some(@types.TaskId("t-1"))),
    ),
  )
  assert_eq(
    @engine.submit("/group"),
    @engine.CommandParse::Command(@engine.EngineCommand::Group(None)),
  )
  assert_eq(
    @engine.submit("/group g-1"),
    @engine.CommandParse::Command(
      @engine.EngineCommand::Group(Some(@types.GroupId("g-1"))),
    ),
  )
  assert_eq(
    @engine.submit("/humanjoin"),
    @engine.CommandParse::Command(@engine.EngineCommand::HumanJoin(None)),
  )
  assert_eq(
    @engine.submit("/humanjoin g-1"),
    @engine.CommandParse::Command(
      @engine.EngineCommand::HumanJoin(Some(@types.GroupId("g-1"))),
    ),
  )
  assert_eq(
    @engine.submit("/audit"),
    @engine.CommandParse::Command(@engine.EngineCommand::Audit(None)),
  )
  assert_eq(
    @engine.submit("/audit 20"),
    @engine.CommandParse::Command(@engine.EngineCommand::Audit(Some(20))),
  )
}

///|
test "submit_dispatches_natural_language_and_empty" {
  assert_eq(
    @engine.submit("帮我写一份技术文档"),
    @engine.CommandParse::TaskText("帮我写一份技术文档"),
  )
  // 首尾空白被裁剪
  assert_eq(
    @engine.submit("  帮我写一份技术文档  "),
    @engine.CommandParse::TaskText("帮我写一份技术文档"),
  )
  assert_eq(@engine.submit(""), @engine.CommandParse::Empty)
  assert_eq(@engine.submit("   "), @engine.CommandParse::Empty)
}

///|
test "submit_rejects_unknown_command" {
  assert_eq(@engine.submit("/foo"), @engine.CommandParse::Unknown("/foo"))
  // 参数缺失视为用法错误
  assert_eq(
    @engine.submit("/info"),
    @engine.CommandParse::Unknown("用法：/info <agent-id>"),
  )
  assert_eq(
    @engine.submit("/abort"),
    @engine.CommandParse::Unknown("用法：/abort <task-id>"),
  )
  // 非整数 limit
  let parsed = @engine.submit("/audit abc")
  assert_true(parsed is @engine.CommandParse::Unknown(_))
}

///|
test "execute_unknown_command_yields_alert_event" {
  let engine = @engine.Engine::new(1_700_000_000_000L)
  let events = engine.execute(@engine.submit("/foo"))
  assert_eq(events.length(), 1)
  assert_true(
    assert_shown(
      events[0],
      @types.MsgRole::Alert,
      "未知命令或用法错误",
    ),
  )
  // 空输入无事件
  assert_eq(engine.execute(@engine.submit("")), [])
  assert_eq(engine.execute(@engine.submit("   ")), [])
}

///|
test "execute_help_lists_all_sixteen_commands" {
  let engine = @engine.Engine::new(0L)
  let events = engine.execute(@engine.submit("/help"))
  assert_eq(events.length(), 1)
  assert_true(assert_shown(events[0], @types.MsgRole::System, "/help"))
  match events[0] {
    @types.EngineEvent::MessageShown(_, text) => {
      // 16 个命令名全部出现在命令表中
      let commands = [
        "/help", "/exit", "/list", "/info", "/register", "/unload", "/status", "/task",
        "/collab", "/group", "/abort", "/retry", "/approve", "/escalate", "/humanjoin",
        "/audit",
      ]
      for cmd in commands {
        assert_true(text.contains(cmd))
      }
    }
    _ => fail("期望 MessageShown")
  }
}

///|
test "execute_exit_archives_session_view" {
  let engine = @engine.Engine::new(0L)
  let events = engine.execute(@engine.submit("/exit"))
  assert_eq(events.length(), 1)
  assert_true(
    assert_shown(
      events[0],
      @types.MsgRole::System,
      "已退出当前会话视图",
    ),
  )
}

///|
test "execute_list_empty_registry_prompts_register" {
  let engine = @engine.Engine::new(0L)
  let events = engine.execute(@engine.submit("/list"))
  assert_eq(events.length(), 1)
  assert_true(
    assert_shown(events[0], @types.MsgRole::System, "注册表为空"),
  )
}

///|
test "execute_register_list_info_unload_roundtrip" {
  let engine = @engine.Engine::new(1_700_000_000_000L)
  // 注册：凭证签发 → 入表 → 生命周期入册
  let registered = engine.execute(
    @engine.submit("/register a-1 文档Agent doc,write"),
  )
  assert_eq(registered.length(), 2)
  assert_eq(registered[0], @types.EngineEvent::RegistryChanged)
  assert_true(
    assert_shown(registered[1], @types.MsgRole::System, "Agent 已接入：a-1"),
  )
  // 重复注册被拒（DuplicateRegistration → 告警）
  let dup = engine.execute(@engine.submit("/register a-1 重复Agent doc"))
  assert_eq(dup.length(), 1)
  assert_true(assert_shown(dup[0], @types.MsgRole::Alert, "注册失败：a-1"))
  // 列表展示
  let listed = engine.execute(@engine.submit("/list"))
  assert_eq(listed.length(), 1)
  assert_true(
    assert_shown(listed[0], @types.MsgRole::System, "a-1（文档Agent）"),
  )
  // 详情
  let info = engine.execute(@engine.submit("/info a-1"))
  assert_eq(info.length(), 1)
  assert_true(
    assert_shown(info[0], @types.MsgRole::System, "a-1：文档Agent"),
  )
  // 详情不存在 → 告警
  let missing = engine.execute(@engine.submit("/info a-x"))
  assert_eq(missing.length(), 1)
  assert_true(
    assert_shown(missing[0], @types.MsgRole::Alert, "Agent 未注册：a-x"),
  )
  // 状态计数
  let status = engine.execute(@engine.submit("/status"))
  assert_eq(status.length(), 1)
  assert_true(assert_shown(status[0], @types.MsgRole::System, "Agent 1 个"))
  // 卸载 → 注册表变化 + 空表提示回归
  let unloaded = engine.execute(@engine.submit("/unload a-1"))
  assert_eq(unloaded.length(), 2)
  assert_eq(unloaded[0], @types.EngineEvent::RegistryChanged)
  assert_true(
    assert_shown(unloaded[1], @types.MsgRole::System, "Agent 已卸载：a-1"),
  )
  let empty = engine.execute(@engine.submit("/list"))
  assert_true(assert_shown(empty[0], @types.MsgRole::System, "注册表为空"))
  // 卸载不存在的 Agent → 告警
  let ghost = engine.execute(@engine.submit("/unload a-1"))
  assert_eq(ghost.length(), 1)
  assert_true(
    assert_shown(ghost[0], @types.MsgRole::Alert, "卸载失败：a-1"),
  )
}

///|
test "execute_task_text_empty_registry_shows_boundary_prompt" {
  let engine = @engine.Engine::new(0L)
  let events = engine.execute(@engine.submit("写一份技术文档"))
  // D6：边界拒绝 = 消息 + 终态迁移 + 审计信号，根任务不得滞留 INIT
  assert_eq(events.length(), 3)
  // T012 边界提示：注册表为空 → 引导注册
  assert_true(
    assert_shown(events[0], @types.MsgRole::Orchestrator, "注册表为空"),
  )
  assert_eq(
    events[1],
    @types.EngineEvent::TaskStatusChanged(
      @types.TaskId("task-1"),
      @types.TaskStatus::ABORTED,
    ),
  )
  assert_eq(events[2], @types.EngineEvent::AuditAppended)
}

///|
test "execute_task_text_capability_gap_and_ready" {
  let engine = @engine.Engine::new(1_700_000_000_000L)
  // 能力缺口：注册的 Agent 不具备所需能力
  let _ = engine.execute(@engine.submit("/register a-1 建模Agent modeling"))
  let gap = engine.execute(@engine.submit("写技术文档"))
  // D6：能力缺口拒绝后根任务收终态（ABORTED），不在任务树里留 INIT 孤儿
  assert_eq(gap.length(), 3)
  assert_true(
    assert_shown(
      gap[0],
      @types.MsgRole::Orchestrator,
      "以下能力暂无在线 Agent",
    ),
  )
  assert_eq(
    gap[1],
    @types.EngineEvent::TaskStatusChanged(
      @types.TaskId("task-1"),
      @types.TaskStatus::ABORTED,
    ),
  )
  let after_gap = engine.execute(@engine.submit("/task task-1"))
  assert_true(assert_shown(after_gap[0], @types.MsgRole::System, "已中止"))
  // 能力就绪：注册具备所需能力的 Agent 后任务受理并驱动执行链（T017）
  let _ = engine.execute(
    @engine.submit("/register a-2 文档Agent 写技术文档"),
  )
  let ready = engine.execute(@engine.submit("写技术文档"))
  assert_true(ready.length() > 1)
  assert_true(
    assert_shown(
      ready[0],
      @types.MsgRole::Orchestrator,
      "任务已受理：写技术文档",
    ),
  )
  // 执行链推进到任务完成（流水线：虚拟执行 → 聚合交付）
  let mut finished = false
  for event in ready {
    if assert_shown(event, @types.MsgRole::Orchestrator, "任务完成") {
      finished = true
    }
  }
  assert_true(finished)
  // 状态计数：缺口根任务 + 受理根任务 + 执行子任务 = 3
  let status = engine.execute(@engine.submit("/status"))
  assert_true(assert_shown(status[0], @types.MsgRole::System, "任务 3 个"))
}

///|
/// T070：能力缺口要分清「没这个能力」与「有这个能力但都不在线」。
///
/// 来源是一次真实踩坑：持久层恢复回来的 Agent 心跳已过期被判离线，页面报
/// 「请注册对应能力的 Agent」，而 `/list` 里那个 Agent 就在、能力也对——
/// 用户照着提示去注册，拿到的是 `DuplicateRegistration`。
/// 两件事的修法相反（一个去注册、一个看状态接回来），判据必须能分开。
test "capability_gap_says_registered_but_offline" {
  let engine = @engine.Engine::new(1_700_000_000_000L)
  let _ = engine.execute(
    @engine.submit("/register a-1 评审员A 评审方案"),
  )
  // 注册表内容不动，只让心跳超出阈值（60s）——这就是页面重启后恢复出来的状态
  let swept = engine.sweep_heartbeats_at(1_700_000_000_000L + 120_000L)
  assert_true(swept.length() > 0)
  let events = engine.execute(@engine.submit("评审方案"))
  let texts : Array[String] = []
  for event in events {
    if event is @types.EngineEvent::MessageShown(_, t) {
      texts.push(t)
    }
  }
  let joined = texts.join("\n")
  // 说清「已注册、只是不在线」，并点名是谁
  assert_true(joined.contains("注册但都不在线"))
  assert_true(joined.contains("a-1"))
  // 不能再说「请注册」——那会把人送进重复注册
  assert_true(!joined.contains("请注册对应能力的 Agent"))
  // 也不能把「能力在」说成「能力缺失」
  assert_true(!joined.contains("暂无在线 Agent"))
}

///|
test "execute_audit_reports_signed_chain" {
  // T020 /audit：注册 + 任务受理执行留痕 → 链校验通过 + 分页输出带签名记录
  let engine = @engine.Engine::new(1_700_000_000_000L)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档Agent 写技术文档"),
  )
  let _ = engine.execute(@engine.submit("写技术文档"))
  let events = engine.execute(@engine.submit("/audit"))
  assert_eq(events.length(), 1)
  assert_true(
    assert_shown(events[0], @types.MsgRole::System, "审计链校验：通过"),
  )
  assert_true(assert_shown(events[0], @types.MsgRole::System, "GENESIS"))
  assert_true(assert_shown(events[0], @types.MsgRole::System, "REGISTER"))
  assert_true(assert_shown(events[0], @types.MsgRole::System, "TASK_ACCEPT"))
  assert_true(assert_shown(events[0], @types.MsgRole::System, "TASK_STATUS"))
  assert_true(
    assert_shown(events[0], @types.MsgRole::System, "签名 HMAC-SHA256"),
  )
  // 分页：/audit 2 只显示最近 2 条
  let paged = engine.execute(@engine.submit("/audit 2"))
  assert_eq(paged.length(), 1)
  assert_true(
    assert_shown(paged[0], @types.MsgRole::System, "显示最近 2 条"),
  )
}
