///|
// L1 规范补测（测试系统理论 10.1「核心包白盒覆盖关键逻辑与错误分支」）：
// FR-002 / SC-002：16 斜杠命令的参数守卫矩阵——补足 engine.mbt 中每条命令 argc 校验的
// Unknown 分支（原先仅 /info、/abort 有断言），使「命令用法错误」
// 在门禁中长期被锁定（FR-002 命令语义 / SC-002）。

///|
/// 取首条事件的展示文本（仅测试断言用）。
fn guard_text(events : Array[@types.EngineEvent]) -> String {
  match events[0] {
    @types.EngineEvent::MessageShown(_, text) => text
    _ => abort("首条事件不是 MessageShown")
  }
}

///|
test "usage_guard_audit" {
  // 参数多于 1 个
  assert_eq(
    @engine.submit("/audit 1 2"),
    @engine.CommandParse::Unknown("用法：/audit [limit]"),
  )
  // 负数 / 非数字 → 用法错误
  assert_eq(
    @engine.submit("/audit -5"),
    @engine.CommandParse::Unknown(
      "用法：/audit [limit]——limit 需为非负整数",
    ),
  )
  assert_eq(
    @engine.submit("/audit abc"),
    @engine.CommandParse::Unknown(
      "用法：/audit [limit]——limit 需为非负整数",
    ),
  )
  // 0 合法（空页）
  assert_eq(
    @engine.submit("/audit 0"),
    @engine.CommandParse::Command(@engine.EngineCommand::Audit(Some(0))),
  )
}

///|
/// D5 回归（评估报告 D5）：limit 只能是非负**整数**。
/// 旧实现「JSON 数字 + 截断取整」让 `/audit 1.9` 变成 1 条、`1e20` 溢出后照跑，
/// 参数守卫只做了否定判断、没做类型判断——现改为逐字符严格解析。
test "usage_guard_audit_rejects_non_integer_limit" {
  let usage = @engine.CommandParse::Unknown(
    "用法：/audit [limit]——limit 需为非负整数",
  )
  // 小数 / 指数 / 超 Int32 上限 / 空数字
  assert_eq(@engine.submit("/audit 1.9"), usage)
  assert_eq(@engine.submit("/audit 1e20"), usage)
  assert_eq(@engine.submit("/audit 2147483648"), usage)
  // 上限本身合法（Int32 最大值）
  assert_eq(
    @engine.submit("/audit 2147483647"),
    @engine.CommandParse::Command(
      @engine.EngineCommand::Audit(Some(2147483647)),
    ),
  )
}

///|
test "usage_guard_agent_commands" {
  // /info：缺参 / 多参
  assert_eq(
    @engine.submit("/info"),
    @engine.CommandParse::Unknown("用法：/info <agent-id>"),
  )
  assert_eq(
    @engine.submit("/info a b"),
    @engine.CommandParse::Unknown("用法：/info <agent-id>"),
  )
  // /register：参数不足 3 段
  assert_eq(
    @engine.submit("/register a-1 名称"),
    @engine.CommandParse::Unknown(
      "用法：/register <agent-id> <name> <cap1,cap2,...>",
    ),
  )
  // /unload：缺参 / 多参
  assert_eq(
    @engine.submit("/unload"),
    @engine.CommandParse::Unknown("用法：/unload <agent-id>"),
  )
  assert_eq(
    @engine.submit("/unload a b"),
    @engine.CommandParse::Unknown("用法：/unload <agent-id>"),
  )
}

///|
test "usage_guard_task_commands" {
  assert_eq(
    @engine.submit("/task a b"),
    @engine.CommandParse::Unknown("用法：/task [task-id]"),
  )
  assert_eq(
    @engine.submit("/collab a b"),
    @engine.CommandParse::Unknown("用法：/collab [task-id]"),
  )
  assert_eq(
    @engine.submit("/group a b"),
    @engine.CommandParse::Unknown("用法：/group [group-id]"),
  )
}

///|
test "usage_guard_human_commands" {
  assert_eq(
    @engine.submit("/abort"),
    @engine.CommandParse::Unknown("用法：/abort <task-id>"),
  )
  assert_eq(
    @engine.submit("/retry"),
    @engine.CommandParse::Unknown("用法：/retry <task-id>"),
  )
  assert_eq(
    @engine.submit("/approve"),
    @engine.CommandParse::Unknown("用法：/approve <task-id>"),
  )
  assert_eq(
    @engine.submit("/escalate"),
    @engine.CommandParse::Unknown("用法：/escalate <task-id>"),
  )
  assert_eq(
    @engine.submit("/humanjoin a b"),
    @engine.CommandParse::Unknown("用法：/humanjoin [group-id]"),
  )
}

///|
test "usage_guard_surfaces_as_alert_event" {
  let engine = @engine.Engine::new(0L)
  let events = engine.execute(@engine.submit("/retry"))
  assert_eq(events.length(), 1)
  let text = guard_text(events)
  assert_true(text.contains("未知命令或用法错误"))
}

///|
test "audit_zero_limit_returns_empty_page_without_panic" {
  let engine = @engine.Engine::new(1_700_000_000_000L)
  let _ = engine.execute(@engine.submit("/help"))
  let events = engine.execute(@engine.submit("/audit 0"))
  assert_eq(events.length(), 1)
  assert_true(guard_text(events).contains("审计链校验：通过"))
}
