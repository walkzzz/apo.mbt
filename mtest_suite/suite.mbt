///|
/// T095：APO 的 mtest 验收套件（与 `moon test` 并存，不替代它）。
///
/// 目的不是「把已有用例搬一遍」，而是给 mtest 框架一条**真事实**的落地路径：
/// 每个用例都断言被测代码里能查到的东西（状态机出边表、审计链哈希相接、
/// 任务编号与非法迁移），失败时能直接指出是哪一条事实变了。
///
/// 发现协议：mtest 找的是「导出 `pub fn mtest_register(registry, fixtures)` 的包」，
/// 所以函数名与签名不能改；`cmd/mtest_runner` 是装配入口。
///
/// 写法约定：用例体一律是**具名函数**（`fn case_xxx() -> Unit raise`），注册时按名字传。
/// 不用匿名闭包——mtest 的 `add_case` 要 `() -> Unit raise`，而闭包在这个版本里
/// 推断不出错误类型（实测 `fn { }` 直接解析失败），具名函数最省事也最好读。

///|
pub fn mtest_register(
  registry : @mtest.TestRegistry,
  _fixtures : @mtest.FixtureRegistry,
) -> Unit {
  register_state_machine(registry)
  register_audit_chain(registry)
  register_task_store(registry)
}

///|
/// 断言为真；`assert_true` 不在 core/test 里，这里只要「红因能读」。
fn check(condition : Bool, msg : String) -> Unit raise {
  @test.assert_eq(condition, true, msg~)
}

///|
/// 十三态的清单（与 `core/types.TaskStatus` 的构造子一一对应）。
/// 抄一份在这里是有意的：**用例自己要知道「有哪些状态」**，而不是问被测代码
/// 「你觉得有哪些状态」——后者会让「少了一个状态」这种事自动通过。
fn all_statuses() -> Array[@types.TaskStatus] {
  [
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
}

///|
/// 状态名（红因里要能读出「哪一态」，不能只打一个构造子的 debug）。
fn status_name(status : @types.TaskStatus) -> String {
  match status {
    @types.TaskStatus::INIT => "INIT"
    @types.TaskStatus::PLANNING => "PLANNING"
    @types.TaskStatus::CREATE_GROUP => "CREATE_GROUP"
    @types.TaskStatus::WORKING => "WORKING"
    @types.TaskStatus::CONVERGED => "CONVERGED"
    @types.TaskStatus::AGGREGATE => "AGGREGATE"
    @types.TaskStatus::COMPLETED => "COMPLETED"
    @types.TaskStatus::CONFLICT_ESCALATE => "CONFLICT_ESCALATE"
    @types.TaskStatus::ESCALATE_TO_TOP => "ESCALATE_TO_TOP"
    @types.TaskStatus::WAIT_HUMAN => "WAIT_HUMAN"
    @types.TaskStatus::HUMAN_RESOLVED => "HUMAN_RESOLVED"
    @types.TaskStatus::ABORTED => "ABORTED"
    @types.TaskStatus::AUDIT_PERSIST => "AUDIT_PERSIST"
  }
}

///|
fn status_of(name : String) -> @types.TaskStatus raise {
  for status in all_statuses() {
    if status_name(status) == name {
      return status
    }
  }
  @test.fail("未知状态名：" + name)
}

///|
/// 迁移用例的真值表：`(用例名, 起点, 终点, 是否合法)`。
fn transition_rows() -> Array[(String, String, String, Bool)] {
  [
    ("WORKING->CONVERGED", "WORKING", "CONVERGED", true),
    ("WORKING->COMPLETED", "WORKING", "COMPLETED", false),
    ("AGGREGATE->COMPLETED", "AGGREGATE", "COMPLETED", true),
    ("COMPLETED->AUDIT_PERSIST", "COMPLETED", "AUDIT_PERSIST", true),
    ("COMPLETED->ABORTED", "COMPLETED", "ABORTED", false),
    ("ABORTED->INIT", "ABORTED", "INIT", false),
    ("HUMAN_RESOLVED->COMPLETED", "HUMAN_RESOLVED", "COMPLETED", true),
  ]
}

///|
fn transition_expect(lable : String) -> (String, String, Bool) raise {
  for row in transition_rows() {
    if row.0 == lable {
      return (row.1, row.2, row.3)
    }
  }
  @test.fail("未知迁移用例：" + lable)
}

///|
fn case_status_table_edges() -> Unit raise {
  let statuses = all_statuses()
  check(statuses.length() == 13, "TaskStatus 应为十三态")
  let mut with_edges = 0
  for status in statuses {
    if @task.legal_transitions(status).length() > 0 {
      with_edges = with_edges + 1
    }
  }
  // 终态 ABORTED / AUDIT_PERSIST 没有出边，其余 11 态各至少一条
  check(
    with_edges == 11,
    "有出边的状态数应为 11，实际 " + with_edges.to_string(),
  )
  check(
    @task.legal_transitions(@types.TaskStatus::ABORTED).is_empty(),
    "ABORTED 是终态，不该有出边",
  )
  check(
    @task.legal_transitions(@types.TaskStatus::AUDIT_PERSIST).is_empty(),
    "AUDIT_PERSIST 是终态，不该有出边",
  )
  // 每条出边都必须落在清单内的状态上
  for status in statuses {
    for target in @task.legal_transitions(status) {
      check(
        statuses.contains(target),
        status_name(status) + " 的出边指向了清单外的状态",
      )
    }
  }
}

///|
/// 参数化用例体：期望写在真值表里，读数由 `can_transition` 回答。
fn case_transition(lable : String) -> Unit raise {
  let (from_name, to_name, expect) = transition_expect(lable)
  let from = status_of(from_name)
  let to = status_of(to_name)
  let actual = @task.can_transition(from, to)
  if expect {
    check(
      actual,
      status_name(from) +
      " -> " +
      status_name(to) +
      " 应合法，却被判非法",
    )
  } else {
    check(
      !actual,
      status_name(from) +
      " -> " +
      status_name(to) +
      " 应非法，却被判合法",
    )
  }
}

///|
fn register_state_machine(registry : @mtest.TestRegistry) -> Unit {
  registry.add_case(
    @mtest.CaseMeta::new("十三态都有出边表，两个终态没有出边").with_suite(
      "state-machine",
    ),
    case_status_table_edges,
  )
  registry.add_parametrized(
    "迁移合法性",
    transition_rows().map(fn(row) { row.0 }),
    case_transition,
  )
}

///|
fn case_audit_chain_links() -> Unit raise {
  let key = @crypto.sha256(b"apo:test:archive-key")
  let chain = @audit.AuditChain::new(@crypto.archive_suite(key), key)
  check(chain.len() == 1, "新链应只有创世记录")
  let genesis = chain.all()[0]
  check(genesis.event_type == "GENESIS", "首条应是 GENESIS")
  check(genesis.is_genesis(), "首条的 is_genesis() 应为真")
  let r1 = chain.append("REGISTER", 1000L, "a-1", "接入 Agent a-1")
  let r2 = chain.append(
    "TASK_STATUS", 1001L, "task-1", "状态流转 → 规划中",
  )
  check(chain.len() == 3, "追加两条后应为三条")
  check(r1.prev_hash == genesis.record_hash, "第 1 条应接在创世之后")
  check(r2.prev_hash == r1.record_hash, "第 2 条应接在第 1 条之后")
  check(chain.verify() is @audit.ChainCheck::ChainOk, "链应校验通过")
}

///|
fn case_audit_tamper_located() -> Unit raise {
  let key = @crypto.sha256(b"apo:test:archive-key")
  let chain = @audit.AuditChain::new(@crypto.archive_suite(key), key)
  let _ = chain.append("REGISTER", 1000L, "a-1", "接入 Agent a-1")
  let _ = chain.append(
    "TASK_STATUS", 1001L, "task-1", "状态流转 → 规划中",
  )
  let records = chain.all()
  records[1] = { ..records[1], content_digest: @crypto.sha256(b"tampered"), }
  chain.restore(records)
  match chain.verify() {
    @audit.ChainCheck::ChainBroken(idx, reason) => {
      check(
        idx == 1,
        "断裂点应定位到被篡改的那一条，实际 " + idx.to_string(),
      )
      check(
        reason.contains("记录哈希不匹配"),
        "红因应说明是内容被改，而不是别的原因：" + reason,
      )
    }
    @audit.ChainCheck::ChainOk =>
      @test.fail("内容被篡改后仍判通过——完整性校验失效了")
  }
}

///|
fn register_audit_chain(registry : @mtest.TestRegistry) -> Unit {
  registry.add_case(
    @mtest.CaseMeta::new("创世 + 追加逐条接前哈希，校验通过").with_suite(
      "audit",
    ),
    case_audit_chain_links,
  )
  registry.add_case(
    @mtest.CaseMeta::new("篡改内容被定位到具体那一条").with_suite(
      "audit",
    ),
    case_audit_tamper_located,
  )
}

///|
fn case_task_tree_numbering() -> Unit raise {
  let store = @task.TaskStore::new()
  let root = store.create_root("写一份周报")
  check(root.task_id.text() == "task-1", "首条应是 task-1")
  check(root.parent_id is None, "根任务不该有父任务")
  check(root.status == @types.TaskStatus::INIT, "根任务从 INIT 起始")
  let child = store.create_child(root.task_id, "收集数据")
  check(child.task_id.text() == "task-2", "子任务应是 task-2")
  match child.parent_id {
    Some(pid) => check(pid == root.task_id, "子任务应挂在根任务下")
    None => @test.fail("子任务没有父引用")
  }
  check(store.len() == 2, "存储里应有两个任务")
  check(
    store.children_of(root.task_id).length() == 1,
    "根任务应有一个孩子",
  )
}

///|
fn case_task_illegal_transition() -> Unit raise {
  let store = @task.TaskStore::new()
  let root = store.create_root("写一份周报")
  // INIT 直接跳到 COMPLETED 不合表
  let rejected = try {
    let _ = store.transition(root.task_id, @types.TaskStatus::COMPLETED)
    false
  } catch {
    @types.TaskError::IllegalTransition(_) => true
    _ => false
  }
  check(rejected, "INIT -> COMPLETED 应被拒绝，却成功了")
  check(
    store.find(root.task_id).status == @types.TaskStatus::INIT,
    "被拒绝的迁移不该改动状态",
  )
  // 合表的一步能走通，且状态真的变了
  let moved = store.transition(root.task_id, @types.TaskStatus::PLANNING)
  check(moved.status == @types.TaskStatus::PLANNING, "返回值应是 PLANNING")
  check(
    store.find(root.task_id).status == @types.TaskStatus::PLANNING,
    "落库后的状态应是 PLANNING",
  )
}

///|
fn register_task_store(registry : @mtest.TestRegistry) -> Unit {
  registry.add_case(
    @mtest.CaseMeta::new("根/子任务编号自增且父引用正确").with_suite(
      "task",
    ),
    case_task_tree_numbering,
  )
  registry.add_case(
    @mtest.CaseMeta::new("非法迁移被拒，合法迁移真的落库").with_suite(
      "task",
    ),
    case_task_illegal_transition,
  )
}
