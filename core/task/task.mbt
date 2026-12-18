///|
// T009 任务模型：任务树（父/子任务）、任务编号、原始需求、协同计划引用、
// 产出物引用（FR-012）；十三态状态机合法迁移表与校验（FR-013）。

///|
/// 十三态合法迁移表（FR-013）。
/// 主线：INIT → PLANNING → CREATE_GROUP → WORKING → CONVERGED → AGGREGATE
///       → COMPLETED → AUDIT_PERSIST（终态）。
/// 冲突分支：WORKING/AGGREGATE → CONFLICT_ESCALATE
///           （本地解决 → 回 WORKING；不可解 → ESCALATE_TO_TOP → WAIT_HUMAN
///             → HUMAN_RESOLVED（回 WORKING/AGGREGATE/COMPLETED）或 ABORTED）。
/// 任意活跃态可 → ABORTED（终态）；ABORTED / AUDIT_PERSIST 无出边。
/// 例外：COMPLETED 不是终态却也不能中止——它只有 AUDIT_PERSIST 一条出边
/// （T077 形式化时发现原注释「任意活跃态」比表宽，见 proof/Apo/StatusTheorems.lean
/// 的 completed_cannot_abort）。
pub fn legal_transitions(from : @types.TaskStatus) -> Array[@types.TaskStatus] {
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
/// 迁移合法性判定（纯函数，状态机校验核心）。
pub fn can_transition(from : @types.TaskStatus, to : @types.TaskStatus) -> Bool {
  legal_transitions(from).contains(to)
}

///|
/// 任务存储：任务树 + 状态机执行（编号自增，存储内唯一）。
pub struct TaskStore {
  tasks : Map[String, @types.TaskNode]
  mut counter : Int32
}

///|
/// 空任务存储。
pub fn TaskStore::new() -> TaskStore {
  { tasks: Map([], capacity=16), counter: 0, }
}

///|
/// 创建根任务（INIT 起始），编号自动分配（`task-<n>`）。
pub fn TaskStore::create_root(
  self : TaskStore,
  request : String,
) -> @types.TaskNode {
  let task_id = self.next_id()
  let node : @types.TaskNode = {
    task_id,
    parent_id: None,
    request,
    status: @types.TaskStatus::INIT,
    plan: None,
    group_id: None,
    decision_refs: [],
    deliverable_refs: [],
  }
  self.tasks.set(task_id.text(), node)
  node
}

///|
/// 创建子任务（挂接父任务，构成任务树）；父任务不存在抛 `TaskNotFound`。
pub fn TaskStore::create_child(
  self : TaskStore,
  parent_id : @types.TaskId,
  request : String,
) -> @types.TaskNode raise @types.TaskError {
  let _ = self.find(parent_id) // 父任务必须存在
  let task_id = self.next_id()
  let node : @types.TaskNode = {
    task_id,
    parent_id: Some(parent_id),
    request,
    status: @types.TaskStatus::INIT,
    plan: None,
    group_id: None,
    decision_refs: [],
    deliverable_refs: [],
  }
  self.tasks.set(task_id.text(), node)
  node
}

///|
/// 查找任务；不存在抛 `TaskNotFound`。
pub fn TaskStore::find(
  self : TaskStore,
  task_id : @types.TaskId,
) -> @types.TaskNode raise @types.TaskError {
  match self.tasks.get(task_id.text()) {
    Some(node) => node
    None =>
      raise @types.TaskError::TaskNotFound("task not found: " + task_id.text())
  }
}

///|
/// 是否存在（非失败语义查询）。
pub fn TaskStore::contains(self : TaskStore, task_id : @types.TaskId) -> Bool {
  self.tasks.contains(task_id.text())
}

///|
/// 直接子任务列表（/task 树渲染）。
pub fn TaskStore::children_of(
  self : TaskStore,
  parent_id : @types.TaskId,
) -> Array[@types.TaskNode] {
  let out : Array[@types.TaskNode] = []
  for _, node in self.tasks {
    match node.parent_id {
      Some(pid) => if pid == parent_id { out.push(node) }
      None => ()
    }
  }
  out
}

///|
/// 全部任务（根任务在前，编号序）。
pub fn TaskStore::all(self : TaskStore) -> Array[@types.TaskNode] {
  let out : Array[@types.TaskNode] = []
  for _, node in self.tasks {
    out.push(node)
  }
  out
}

///|
/// 任务数。
pub fn TaskStore::len(self : TaskStore) -> Int32 {
  self.tasks.length()
}

///|
/// 状态迁移：合法迁移表校验（FR-013），非法迁移抛 `IllegalTransition`。
pub fn TaskStore::transition(
  self : TaskStore,
  task_id : @types.TaskId,
  to : @types.TaskStatus,
) -> @types.TaskNode raise @types.TaskError {
  let node = self.find(task_id)
  if !can_transition(node.status, to) {
    raise @types.TaskError::IllegalTransition(
      "illegal transition " +
      status_name(node.status) +
      " -> " +
      status_name(to) +
      " for task " +
      task_id.text(),
    )
  }
  let moved : @types.TaskNode = { ..node, status: to, }
  self.tasks.set(task_id.text(), moved)
  moved
}

///|
/// 挂接协同计划（PLANNING 产物）。
pub fn TaskStore::attach_plan(
  self : TaskStore,
  task_id : @types.TaskId,
  plan : @types.CollabPlan,
) -> @types.TaskNode raise @types.TaskError {
  let node = self.find(task_id)
  let updated : @types.TaskNode = { ..node, plan: Some(plan), }
  self.tasks.set(task_id.text(), updated)
  updated
}

///|
/// 挂接协同组（CREATE_GROUP 产物）。
pub fn TaskStore::attach_group(
  self : TaskStore,
  task_id : @types.TaskId,
  group_id : @types.GroupId,
) -> @types.TaskNode raise @types.TaskError {
  let node = self.find(task_id)
  let updated : @types.TaskNode = { ..node, group_id: Some(group_id), }
  self.tasks.set(task_id.text(), updated)
  updated
}

///|
/// 追加决策关联引用（研讨/人工决策留痕）。
pub fn TaskStore::add_decision_ref(
  self : TaskStore,
  task_id : @types.TaskId,
  decision_ref : String,
) -> Unit raise @types.TaskError {
  let node = self.find(task_id)
  let refs = node.decision_refs.copy()
  refs.push(decision_ref)
  let updated : @types.TaskNode = { ..node, decision_refs: refs, }
  self.tasks.set(task_id.text(), updated)
}

///|
/// 追加产出物引用（结果聚合产物）。
pub fn TaskStore::add_deliverable_ref(
  self : TaskStore,
  task_id : @types.TaskId,
  deliverable_ref : String,
) -> Unit raise @types.TaskError {
  let node = self.find(task_id)
  let refs = node.deliverable_refs.copy()
  refs.push(deliverable_ref)
  let updated : @types.TaskNode = { ..node, deliverable_refs: refs, }
  self.tasks.set(task_id.text(), updated)
}

///|
/// 持久化恢复（T021/SC-007）：按留痕任务节点整体重建任务库（清空后原样回填）。
/// 编号计数器按最大 `task-<n>` 回推，保证恢复后新建任务编号不与旧任务冲突。
pub fn TaskStore::restore(
  self : TaskStore,
  nodes : Array[@types.TaskNode],
) -> Unit {
  self.tasks.clear()
  let mut max_num = 0
  for node in nodes {
    self.tasks.set(node.task_id.text(), node)
    let id_text = node.task_id.text()
    if id_text.has_prefix("task-") {
      let parsed : Result[Int32, Error] = Ok(@string.parse_int(id_text[5:])) catch {
        e => Err(e)
      }
      match parsed {
        Ok(n) => if n > max_num { max_num = n }
        Err(_) => ()
      }
    }
  }
  self.counter = max_num
}

///|
/// 内部：自增编号。
fn TaskStore::next_id(self : TaskStore) -> @types.TaskId {
  self.counter = self.counter + 1
  @types.TaskId("task-" + self.counter.to_string())
}

///|
/// 内部：状态短名（错误信息用）。
fn status_name(status : @types.TaskStatus) -> String {
  @json.to_json(status).stringify()
}
