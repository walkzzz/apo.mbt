/-
摘要函数与它的定义域（T077）。

为什么单独一个文件：`digest` 是**公理**，而公理必须在使用它的证明之前声明，
又必须能在一页里被看全。放在这里，`Apo.Axioms` 只负责解释它。
-/

namespace Apo

/-- 一条审计记录的规范化体（对齐 `core/audit/audit.mbt:44` 的 `record_body`）。
    只保留影响链的部分：prev 指针 + 内容摘要，其余字段并进 `subject`。 -/
structure Body where
  eventType : String
  timestamp : Int
  subject : String
  contentDigest : Nat
  prevHash : Nat
  deriving DecidableEq, Repr

/-- 公理 A1：摘要函数（真实实现是 SHA-256）。 -/
axiom digest : Body → Nat

/-- 公理 A2：摘要单射（碰撞自由）。
    这是唯一一条真正撑起「篡改必被发现」的假设，未被证明，只能被相信。 -/
axiom digest_injective : Function.Injective digest

end Apo
