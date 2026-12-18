/-
显式公理清单（T077）。

这个文件存在的唯一目的：把「我们没法证明、但整个论证依赖」的东西集中在一页。
不在这里备案的东西，不许在别处被默默用掉。

一条原则：**公理越少越好，但一条都不写就是假装。**
-/

import Apo.Digest
import Apo.Status

namespace Apo

/-!
## A1 / A2：摘要函数与碰撞自由

`digest : Body → Nat` 是 SHA-256 的抽象；`digest_injective` 说它不漏。
两条都在 `Apo.Digest` 里声明，因为公理必须在使用它的定理之前出现。

它们是**假设**，不是结论。若 SHA-256 被攻破（找出一对碰撞），
`Audit.tamper_body_detected` 依然是定理——但它保证的就不再是
「篡改会被发现」，而是「能找到碰撞的人可以让篡改不被发现」。
证明的边界就在这条线上。
-/

/-- 公理清单里可引用的别名：A1 存在性。 -/
theorem axiom_a1_exists : ∃ _ : Body → Nat, True := ⟨digest, trivial⟩

/-- 公理清单里可引用的别名：A2 单射性。 -/
theorem axiom_a2_injective : Function.Injective digest := digest_injective

/-!
## A3：模型与实现一致（不是 Lean 的公理，是人的责任）

`proof/README.md` 里有一张逐条对照表：Lean 的哪一行，对应 MoonBit 的哪一行、哪个行号。
它没有做成机器检查，原因是 MoonBit 与 Lean 之间没有语义桥；任何号称自动对齐的做法，
最后都是把一段 MoonBit 翻成 Lean 再声称二者等价——那层翻译本身又需要证明，
等于把问题往后推一格，还多了一个会悄悄失效的中间层。

诚实结论：**本工程证明的是模型的性质，不是 MoonBit 二进制的行为。**
模型与实现一致，靠每次改状态表或链结构时同时改这里，由 commit 与人共同负责。
-/

/-- A3 的可检查残片：状态表抄本的条目数（13 态各一条出边表）。
    这条数字若与 MoonBit 的 13 态对不上，说明有人只改了一边。 -/
theorem model_status_count :
    ([Status.INIT, Status.PLANNING, Status.CREATE_GROUP, Status.WORKING,
      Status.CONVERGED, Status.AGGREGATE, Status.COMPLETED,
      Status.CONFLICT_ESCALATE, Status.ESCALATE_TO_TOP, Status.WAIT_HUMAN,
      Status.HUMAN_RESOLVED, Status.ABORTED, Status.AUDIT_PERSIST] : List Status).length = 13 :=
  rfl

end Apo
