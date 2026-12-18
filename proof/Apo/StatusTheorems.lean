/-
从状态表算出来的定理（T077）。

这些定理不需要任何假设：表是有限的，结论是对表的穷举。
它们的价值在于「把 README 里的话变成一行 `lake build` 会检查的东西」。
-/

import Apo.Status

namespace Apo

open Status

/-- 终态确实没有出边（逐条 rfl，不是「我们觉得」）。 -/
theorem aborted_has_no_exit : next ABORTED = [] := rfl

theorem audit_persist_has_no_exit : next AUDIT_PERSIST = [] := rfl

/-- 任何终态都无出边：`isTerminal s → next s = []`。 -/
theorem terminal_has_no_exit : ∀ s, isTerminal s = true → next s = [] := by
  intro s h
  cases s <;> simp [isTerminal] at h ⊢ <;> rfl

/-- 终态不可再迁移：对任意目标都非法。 -/
theorem terminal_cannot_transition :
    ∀ s t, isTerminal s = true → canTransition s t = false := by
  intro s t h
  cases s <;> simp [isTerminal] at h ⊢ <;> simp [canTransition, next]

/-- 非终态必有出边：没有「卡住但没结束」的状态（无死锁）。 -/
theorem non_terminal_has_exit : ∀ s, isTerminal s = false → (next s).length > 0 := by
  intro s h
  cases s <;> simp [isTerminal, next] at h ⊢

/-- 离开「等待人工」只有两条路：人工解决，或中止。
    这是 `/approve`、`/escalate`、`/abort` 之外没有第三条路的模型表述。 -/
theorem wait_human_leaves_only_by_human :
    ∀ t, canTransition WAIT_HUMAN t = true → t = HUMAN_RESOLVED ∨ t = ABORTED := by
  intro t h
  simp [canTransition, next] at h
  exact h

/-- 完成之后唯一的一步是落审计（COMPLETED 只有一条出边）。 -/
theorem completed_only_goes_to_persist :
    ∀ t, canTransition COMPLETED t = true → t = AUDIT_PERSIST := by
  intro t h
  simp [canTransition, next] at h
  exact h

/-- 已经完成的任务不能中止（D103）。
    `core/task/task.mbt:12` 的注释写「任意活跃态可 → ABORTED」，而 COMPLETED
    既不是终态（它还有 AUDIT_PERSIST 一步）也没有 ABORTED 出边——注释比表宽。
    这条定理把表的话钉住，注释要改也只能改成「除 COMPLETED 外」。 -/
theorem completed_cannot_abort : canTransition COMPLETED ABORTED = false := rfl

/-- 终态集合恰好是 {ABORTED, AUDIT_PERSIST}。 -/
theorem terminal_iff :
    ∀ s, isTerminal s = true ↔ s = ABORTED ∨ s = AUDIT_PERSIST := by
  intro s
  cases s <;> simp [isTerminal]

/-- 可达：从 INIT 出发沿合法边走到。 -/
inductive Reachable : Status → Prop
  | init : Reachable INIT
  | step : ∀ {a b}, Reachable a → b ∈ next a → Reachable b

theorem reachable_planning : Reachable PLANNING :=
  Reachable.step Reachable.init (by simp [next])

theorem reachable_create_group : Reachable CREATE_GROUP :=
  Reachable.step reachable_planning (by simp [next])

theorem reachable_working : Reachable WORKING :=
  Reachable.step reachable_create_group (by simp [next])

theorem reachable_converged : Reachable CONVERGED :=
  Reachable.step reachable_working (by simp [next])

theorem reachable_aggregate : Reachable AGGREGATE :=
  Reachable.step reachable_converged (by simp [next])

theorem reachable_completed : Reachable COMPLETED :=
  Reachable.step reachable_aggregate (by simp [next])

theorem reachable_audit_persist : Reachable AUDIT_PERSIST :=
  Reachable.step reachable_completed (by simp [next])

theorem reachable_conflict : Reachable CONFLICT_ESCALATE :=
  Reachable.step reachable_working (by simp [next])

theorem reachable_escalate_top : Reachable ESCALATE_TO_TOP :=
  Reachable.step reachable_conflict (by simp [next])

theorem reachable_wait_human : Reachable WAIT_HUMAN :=
  Reachable.step reachable_escalate_top (by simp [next])

theorem reachable_human_resolved : Reachable HUMAN_RESOLVED :=
  Reachable.step reachable_wait_human (by simp [next])

theorem reachable_aborted : Reachable ABORTED :=
  Reachable.step Reachable.init (by simp [next])

/-- 十三态全部可达：没有一条写在表里却永远走不到的边。 -/
theorem every_status_reachable : ∀ s, Reachable s := by
  intro s
  cases s
  · exact Reachable.init
  · exact reachable_planning
  · exact reachable_create_group
  · exact reachable_working
  · exact reachable_converged
  · exact reachable_aggregate
  · exact reachable_completed
  · exact reachable_conflict
  · exact reachable_escalate_top
  · exact reachable_wait_human
  · exact reachable_human_resolved
  · exact reachable_aborted
  · exact reachable_audit_persist

/-- 从 INIT 出发，任何状态都不会回到 INIT（INIT 无入边）。 -/
theorem no_edge_into_init : ∀ s, INIT ∉ next s := by
  intro s
  cases s <;> simp [next]

end Apo
