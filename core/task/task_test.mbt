///|
// T009 黑盒测试：十三态迁移矩阵全覆盖（13×13 合法/非法）、主线生命周期、
// 冲突升级分支、任务树（父/子 + 编号自增）、引用挂接、TaskNotFound。
// FR-012 任务字段与父子树；FR-013 十三态合法迁移。

///|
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
/// 期望合法迁移集（与 FR-013 迁移表一致）。
fn expect_legal(from : @types.TaskStatus) -> Array[@types.TaskStatus] {
  match from {
    INIT => [@types.TaskStatus::PLANNING, @types.TaskStatus::ABORTED]
    PLANNING => [@types.TaskStatus::CREATE_GROUP, @types.TaskStatus::ABORTED]
    CREATE_GROUP => [@types.TaskStatus::WORKING, @types.TaskStatus::ABORTED]
    WORKING =>
      [
        @types.TaskStatus::CONVERGED,
        @types.TaskStatus::CONFLICT_ESCALATE,
        @types.TaskStatus::ABORTED,
      ]
    CONVERGED => [@types.TaskStatus::AGGREGATE, @types.TaskStatus::ABORTED]
    AGGREGATE =>
      [
        @types.TaskStatus::COMPLETED,
        @types.TaskStatus::CONFLICT_ESCALATE,
        @types.TaskStatus::ABORTED,
      ]
    CONFLICT_ESCALATE =>
      [
        @types.TaskStatus::ESCALATE_TO_TOP,
        @types.TaskStatus::WORKING,
        @types.TaskStatus::ABORTED,
      ]
    ESCALATE_TO_TOP =>
      [@types.TaskStatus::WAIT_HUMAN, @types.TaskStatus::ABORTED]
    WAIT_HUMAN =>
      [@types.TaskStatus::HUMAN_RESOLVED, @types.TaskStatus::ABORTED]
    HUMAN_RESOLVED =>
      [
        @types.TaskStatus::WORKING,
        @types.TaskStatus::AGGREGATE,
        @types.TaskStatus::COMPLETED,
        @types.TaskStatus::ABORTED,
      ]
    COMPLETED => [@types.TaskStatus::AUDIT_PERSIST]
    ABORTED => []
    AUDIT_PERSIST => []
  }
}

///|
/// 13 态 × 13 态全矩阵：can_transition 与期望表逐项一致。
test "transition_matrix_all_13_states" {
  for from in all_statuses() {
    let expected = expect_legal(from)
    for to in all_statuses() {
      assert_eq(@task.can_transition(from, to), expected.contains(to))
    }
  }
}

///|
/// 主线生命周期：INIT → … → COMPLETED → AUDIT_PERSIST（终态）。
test "happy_path_lifecycle" {
  let store = @task.TaskStore::new()
  let root = store.create_root("写一篇技术报告")
  assert_eq(root.task_id, @types.TaskId("task-1"))
  assert_true(root.status is @types.TaskStatus::INIT)
  let path = [
    @types.TaskStatus::PLANNING,
    @types.TaskStatus::CREATE_GROUP,
    @types.TaskStatus::WORKING,
    @types.TaskStatus::CONVERGED,
    @types.TaskStatus::AGGREGATE,
    @types.TaskStatus::COMPLETED,
    @types.TaskStatus::AUDIT_PERSIST,
  ]
  let mut current = root.status
  for to in path {
    let node = store.transition(root.task_id, to) catch {
      _ => abort("legal step failed")
    }
    assert_eq(node.status, to)
    current = to
  }
  assert_true(current is @types.TaskStatus::AUDIT_PERSIST)
  // 终态无出边
  assert_eq(
    @task.legal_transitions(@types.TaskStatus::AUDIT_PERSIST).length(),
    0,
  )
}

///|
/// 冲突升级分支：WORKING → CONFLICT_ESCALATE → ESCALATE_TO_TOP
/// → WAIT_HUMAN → HUMAN_RESOLVED（回 WORKING）；另一路 WAIT_HUMAN → ABORTED。
test "conflict_escalation_branch" {
  let store = @task.TaskStore::new()
  let a = store.create_root("交叉校验两个结果")
  // 走到 WORKING
  let _ = store.transition(a.task_id, @types.TaskStatus::PLANNING) catch {
    _ => abort("step 1 failed")
  }
  let _ = store.transition(a.task_id, @types.TaskStatus::CREATE_GROUP) catch {
    _ => abort("step 2 failed")
  }
  let _ = store.transition(a.task_id, @types.TaskStatus::WORKING) catch {
    _ => abort("step 3 failed")
  }
  // 分支一：人工解决后回 WORKING
  let _ = store.transition(a.task_id, @types.TaskStatus::CONFLICT_ESCALATE) catch {
    _ => abort("escalate failed")
  }
  let _ = store.transition(a.task_id, @types.TaskStatus::ESCALATE_TO_TOP) catch {
    _ => abort("escalate to top failed")
  }
  let _ = store.transition(a.task_id, @types.TaskStatus::WAIT_HUMAN) catch {
    _ => abort("wait human failed")
  }
  let resolved = store.transition(a.task_id, @types.TaskStatus::HUMAN_RESOLVED) catch {
    _ => abort("human resolved failed")
  }
  assert_true(resolved.status is @types.TaskStatus::HUMAN_RESOLVED)
  let back = store.transition(a.task_id, @types.TaskStatus::WORKING) catch {
    _ => abort("back to working failed")
  }
  assert_true(back.status is @types.TaskStatus::WORKING)
  // 分支二：等待人工时放弃
  let b = store.create_root("放弃的任务")
  let _ = store.transition(b.task_id, @types.TaskStatus::PLANNING) catch {
    _ => abort("b step 1 failed")
  }
  let _ = store.transition(b.task_id, @types.TaskStatus::CREATE_GROUP) catch {
    _ => abort("b step 2 failed")
  }
  let _ = store.transition(b.task_id, @types.TaskStatus::WORKING) catch {
    _ => abort("b step 3 failed")
  }
  let _ = store.transition(b.task_id, @types.TaskStatus::CONFLICT_ESCALATE) catch {
    _ => abort("b escalate failed")
  }
  let _ = store.transition(b.task_id, @types.TaskStatus::ESCALATE_TO_TOP) catch {
    _ => abort("b escalate to top failed")
  }
  let _ = store.transition(b.task_id, @types.TaskStatus::WAIT_HUMAN) catch {
    _ => abort("b wait human failed")
  }
  let aborted = store.transition(b.task_id, @types.TaskStatus::ABORTED) catch {
    _ => abort("b abort failed")
  }
  assert_true(aborted.status is @types.TaskStatus::ABORTED)
  // ABORTED 终态：任何后续迁移非法
  let r = Ok(store.transition(b.task_id, @types.TaskStatus::INIT)) catch {
    e => Err(e)
  }
  assert_true(r is Err(@types.TaskError::IllegalTransition(_)))
}

///|
/// 非法迁移拒绝：跳态、回退、越权完成等。
test "illegal_transitions_rejected" {
  let store = @task.TaskStore::new()
  let root = store.create_root("跳态测试")
  let illegal_from_init = [
    @types.TaskStatus::WORKING,
    @types.TaskStatus::COMPLETED,
    @types.TaskStatus::WAIT_HUMAN,
    @types.TaskStatus::AUDIT_PERSIST,
  ]
  for to in illegal_from_init {
    let r = Ok(store.transition(root.task_id, to)) catch { e => Err(e) }
    assert_true(r is Err(@types.TaskError::IllegalTransition(_)))
  }
  let fresh = store.find(root.task_id) catch { _ => abort("find failed") }
  assert_true(fresh.status is @types.TaskStatus::INIT)
}

///|
/// 任务树：根/子任务、编号自增、children_of、all。
test "task_tree_parent_child" {
  let store = @task.TaskStore::new()
  let root = store.create_root("根任务")
  let c1 = store.create_child(root.task_id, "子任务一") catch {
    _ => abort("child 1 failed")
  }
  let c2 = store.create_child(root.task_id, "子任务二") catch {
    _ => abort("child 2 failed")
  }
  assert_eq(c1.parent_id, Some(root.task_id))
  assert_eq(c2.parent_id, Some(root.task_id))
  assert_eq(root.parent_id, None)
  // 编号自增且唯一
  assert_eq(c1.task_id, @types.TaskId("task-2"))
  assert_eq(c2.task_id, @types.TaskId("task-3"))
  // 子任务查询
  let kids = store.children_of(root.task_id)
  assert_eq(kids.length(), 2)
  assert_eq(store.len(), 3)
  assert_eq(store.all().length(), 3)
  // 根任务无子任务
  assert_eq(store.children_of(c1.task_id).length(), 0)
}

///|
/// 未找到任务：find / transition / create_child / attach 均 TaskNotFound。
test "task_not_found" {
  let store = @task.TaskStore::new()
  let ghost = @types.TaskId("task-999")
  assert_false(store.contains(ghost))
  let r1 = Ok(store.find(ghost)) catch { e => Err(e) }
  assert_true(r1 is Err(@types.TaskError::TaskNotFound(_)))
  let r2 = Ok(store.transition(ghost, @types.TaskStatus::PLANNING)) catch {
    e => Err(e)
  }
  assert_true(r2 is Err(@types.TaskError::TaskNotFound(_)))
  let r3 = Ok(store.create_child(ghost, "孤儿任务")) catch { e => Err(e) }
  assert_true(r3 is Err(@types.TaskError::TaskNotFound(_)))
  // 挂接不存在的父任务失败后存储不变
  assert_eq(store.len(), 0)
}

///|
/// 协同计划 / 组 / 决策 / 产出物引用挂接。
test "refs_and_plan_attach" {
  let store = @task.TaskStore::new()
  let root = store.create_root("带计划的task")
  let plan : @types.CollabPlan = {
    task_id: root.task_id,
    collab_type: @types.CollabType::FreeDiscuss,
    participants: [@types.AgentId("a-1"), @types.AgentId("a-2")],
    leader: Some(@types.AgentId("a-1")),
    speaking_policy: @types.SpeakingPolicy::Auto,
    max_rounds: 10,
    timeout_ms: 60_000L,
    disagreement_threshold: 3,
    sub_plans: [],
  }
  let with_plan = store.attach_plan(root.task_id, plan) catch {
    _ => abort("attach plan failed")
  }
  assert_true(with_plan.plan is Some(_))
  let with_group = store.attach_group(root.task_id, @types.GroupId("g-1")) catch {
    _ => abort("attach group failed")
  }
  assert_eq(with_group.group_id, Some(@types.GroupId("g-1")))
  store.add_decision_ref(root.task_id, "decision-1") catch {
    _ => abort("add decision failed")
  }
  store.add_decision_ref(root.task_id, "decision-2") catch {
    _ => abort("add decision 2 failed")
  }
  store.add_deliverable_ref(root.task_id, "deliverable-1") catch {
    _ => abort("add deliverable failed")
  }
  let final_node = store.find(root.task_id) catch {
    _ => abort("find final failed")
  }
  assert_eq(final_node.decision_refs.length(), 2)
  assert_eq(final_node.deliverable_refs, ["deliverable-1"])
  assert_eq(final_node.request, "带计划的task")
}

///|
/// 持久化恢复（T021/SC-007）：节点原样回填 + 编号计数器按最大 task-<n> 回推
///（恢复后新建任务编号接续，不与旧任务冲突）。
test "restore_rebuilds_nodes_and_counter" {
  let store = @task.TaskStore::new()
  let first = store.create_root("第一个需求")
  let _ = store.create_root("第二个需求")
  assert_eq(store.len(), 2)
  // 重建到新库（模拟重启后恢复）
  let rebuilt = @task.TaskStore::new()
  rebuilt.restore(store.all())
  assert_eq(rebuilt.len(), 2)
  let back = rebuilt.find(first.task_id) catch {
    _ => abort("find after restore failed")
  }
  assert_eq(back.request, "第一个需求")
  assert_eq(back.status, first.status)
  // 计数器回推：恢复后新建任务编号接续（task-3 而非 task-1 重复）
  let next = rebuilt.create_root("恢复后的新需求")
  assert_eq(next.task_id.text(), "task-3")
  // 恢复库上状态迁移照常
  let moved = rebuilt.transition(next.task_id, @types.TaskStatus::ABORTED) catch {
    _ => abort("transition after restore failed")
  }
  assert_true(moved.status is @types.TaskStatus::ABORTED)
}
