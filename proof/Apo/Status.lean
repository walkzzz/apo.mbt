/-
任务状态机模型（T077）。

对齐真值：`core/task/task.mbt:13-52`（`legal_transitions`）。
这里是同一条表的 Lean 抄本——**抄本，不是证明**：两者一致靠人维护，
见 `proof/README.md` 的对照表。任何一边改了表，另一边必须在同一个提交里改。

十三态、终态两个（ABORTED / AUDIT_PERSIST）。
-/

namespace Apo

inductive Status where
  | INIT
  | PLANNING
  | CREATE_GROUP
  | WORKING
  | CONVERGED
  | AGGREGATE
  | COMPLETED
  | CONFLICT_ESCALATE
  | ESCALATE_TO_TOP
  | WAIT_HUMAN
  | HUMAN_RESOLVED
  | ABORTED
  | AUDIT_PERSIST
  deriving DecidableEq, Repr

open Status

/-- 合法迁移表：与 `legal_transitions` 逐条对应。 -/
def next : Status → List Status
  | INIT => [PLANNING, ABORTED]
  | PLANNING => [CREATE_GROUP, ABORTED]
  | CREATE_GROUP => [WORKING, ABORTED]
  | WORKING => [CONVERGED, CONFLICT_ESCALATE, ABORTED]
  | CONVERGED => [AGGREGATE, ABORTED]
  | AGGREGATE => [COMPLETED, CONFLICT_ESCALATE, ABORTED]
  | COMPLETED => [AUDIT_PERSIST]
  | CONFLICT_ESCALATE => [ESCALATE_TO_TOP, WORKING, ABORTED]
  | ESCALATE_TO_TOP => [WAIT_HUMAN, ABORTED]
  | WAIT_HUMAN => [HUMAN_RESOLVED, ABORTED]
  | HUMAN_RESOLVED => [WORKING, AGGREGATE, COMPLETED, ABORTED]
  | ABORTED => []
  | AUDIT_PERSIST => []

/-- 迁移合法性判定：与 `can_transition`（`core/task/task.mbt:56`）同义。
    （参数不叫 `from`：那是 Lean 关键字。） -/
def canTransition (src dst : Status) : Bool := (next src).contains dst

/-- 终态：无出边（与 `commands_query.mbt:68` 的 `is_terminal` 同集合）。 -/
def isTerminal : Status → Bool
  | ABORTED => true
  | AUDIT_PERSIST => true
  | _ => false

/-- 「等人」态：唯一一种不看不知道、看了必须动手的状态（T075/T076 的读数口径）。 -/
def isWaitingHuman : Status → Bool
  | WAIT_HUMAN => true
  | _ => false

end Apo
