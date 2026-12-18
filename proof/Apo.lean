/-
APO 形式化证明入口（T077）。

读法：先看 `Apo.Axioms` 里那几条「不是证明的东西」，再看定理。
顺序：定义域与公理（Digest）→ 状态表（Status）→ 从表算出来的定理（StatusTheorems）
→ 审计链（Audit）→ 公理清单（Axioms）。
-/
import Apo.Digest
import Apo.Status
import Apo.StatusTheorems
import Apo.Audit
import Apo.Axioms
