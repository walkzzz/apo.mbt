///|
/// T095：mtest 的用例体在 `moon test` 这边也跑一遍。
///
/// 为什么需要这个文件：mtest 的用例由 `cmd/mtest_runner` 执行，而覆盖率
/// （G7）是在 `moon test` 下采集的。没有这个白盒用例，`suite.mbt` 的 152 行
/// 在覆盖率眼里全是**未执行代码**——新包一落地就把项目覆盖率从 93.3% 拉到
/// 87.5%（本轮实测）。这不是「数字难看」，而是**同一个用例体存在两条执行通道，
/// 其中一条通道的代码从来没被 `moon test` 摸过**，谁改坏了它，`moon test` 也发现不了。
///
/// 做法：注册一次（顺带覆盖 `register_*` 与 `add_parametrized` 的映射闭包），
/// 再把 12 个用例体逐个直接调用。断言失败会抛，`moon test` 里就是一个红。
test "mtest 套件的 12 个用例体在 moon test 下也自洽" {
  // 注册路径（`mtest_register` / `register_state_machine` 等）
  let registry = @mtest.TestRegistry::new()
  let fixtures = @mtest.FixtureRegistry::new()
  mtest_register(registry, fixtures)

  // 状态机：出边表 + 7 条参数化真值（逐行配对后的用例体）
  case_status_table_edges()
  for row in transition_rows() {
    case_transition(row.0)
  }

  // 审计链 + 任务存储
  case_audit_chain_links()
  case_audit_tamper_located()
  case_task_tree_numbering()
  case_task_illegal_transition()
}

///|
/// 真值表与状态名映射是「用例自己的知识」，也要能被读到——
/// 少了这一条，`status_of` / `transition_expect` 的「未知名字」分支永远不执行。
test "真值表与状态名映射自洽（含未知名字的拒绝分支）" {
  check(all_statuses().length() == 13, "TaskStatus 应为十三态")
  check(
    status_of("WORKING") == @types.TaskStatus::WORKING,
    "WORKING 应能反查",
  )
  let (from_name, to_name, expect) = transition_expect("WORKING->CONVERGED")
  check(
    from_name == "WORKING" && to_name == "CONVERGED",
    "真值表首行应是 WORKING->CONVERGED",
  )
  check(expect, "WORKING->CONVERGED 应判合法")
  // 「未知名字」必须被拒绝，而不是悄悄返回某一态
  let unknown_status = try {
    let _ = status_of("NOT_A_STATUS")
    false
  } catch {
    _ => true
  }
  check(unknown_status, "未知状态名应被拒绝")
  let unknown_row = try {
    let _ = transition_expect("NOT_A_ROW")
    false
  } catch {
    _ => true
  }
  check(unknown_row, "未知迁移用例名应被拒绝")
}
