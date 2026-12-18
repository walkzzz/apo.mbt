/-
审计链模型（T077）。

对齐真值：`core/audit/audit.mbt`
  - `record_body`（:44-60）：规范化体 = event_type | timestamp | subject | hex(content_digest) | hex(prev_hash)
  - `make_record`（:64-87）：content_digest = sha256(content)；record_hash = sha256(body)
  - `append`（:92-）：新记录 prev_hash = 尾记录 hash；空链用创世哨兵
  - `verify`：逐环重算 + 检查 prev 指针

模型只保留「链」这件事：body 里只有 prev 指针与我们关心的内容摘要，其余字段
并进 eventType / subject。这不是偷懒——篡改定理只依赖一条因果：
**body 变了 → 摘要变了 → hash 对不上**。

`digest` 与它的单射性都在 `Apo.Digest`（公理），解释在 `Apo.Axioms`。
-/

import Apo.Digest

namespace Apo
namespace Audit

/-- 一条链记录：体 + 该体的摘要（对齐 `record_hash`）。 -/
structure Record where
  body : Body
  hash : Nat
  deriving DecidableEq, Repr

/-- 链检查：`expectPrev` 是「这一环的 prev_hash 应该是多少」。
    空链恒成立；非空链要求：prev 指对、hash 是体的摘要、尾链递归成立。
    这就是 `AuditChain::verify` 的模型（少了签名校验，见 README「未证明的部分」）。 -/
def ChainOk (expectPrev : Nat) : List Record → Prop
  | [] => True
  | r :: rs => r.body.prevHash = expectPrev ∧ r.hash = digest r.body ∧ ChainOk r.hash rs

/-- 良构 = 从创世哨兵开始的链检查。 -/
def WellFormed (genesis : Nat) (c : List Record) : Prop := ChainOk genesis c

/-- 每环指对：良构链里，每条记录的 prev_hash 等于上一条的 hash。 -/
theorem wellformed_head_prev (g : Nat) (r : Record) (rs : List Record)
    (h : ChainOk g (r :: rs)) : r.body.prevHash = g := h.1

/-- 每环自洽：良构链里，每条记录的 hash 就是它体的摘要。 -/
theorem wellformed_head_hash (g : Nat) (r : Record) (rs : List Record)
    (h : ChainOk g (r :: rs)) : r.hash = digest r.body := h.2.1

/--
**定理一（改内容必被发现）**：把某一环的 body 换掉、hash 与 prev 都不动，
链就不再良构。这是「篡改内容」的最朴素形式。
-/
theorem tamper_body_detected {g : Nat} {r : Record} {rs : List Record}
    (hok : ChainOk g (r :: rs)) {r' : Record}
    (hdigest : r'.hash = r.hash)
    (hdiff : r'.body ≠ r.body) :
    ¬ ChainOk g (r' :: rs) := by
  intro hbad
  have h1 : r'.hash = digest r'.body := hbad.2.1
  have h2 : r.hash = digest r.body := hok.2.1
  have hsame : digest r'.body = digest r.body := by
    rw [← h1, hdigest, h2]
  exact hdiff (digest_injective hsame)

/--
**定理二（改了还重算，下一环接不上）**：攻击者把 body 改了、把这一环的 hash
也重算了，但下一环的 prev_hash 还指着旧 hash —— 链在下一环断掉。
-/
theorem rehash_breaks_next {g : Nat} {r₂ : Record} {rs : List Record}
    {r₁' : Record}
    (hne : r₁'.hash ≠ r₂.body.prevHash) :
    ¬ ChainOk g (r₁' :: r₂ :: rs) := by
  intro hbad
  have hnext : r₂.body.prevHash = r₁'.hash := hbad.2.2.1
  exact hne hnext.symm

/-- **定理三（连线被强制）**：良构链里，下一环的 prev_hash 必然等于本环 hash。
    篡改想不被发现，只能把这条关系一路重写到链尾。 -/
theorem chain_link_is_forced {g : Nat} {r₁ r₂ : Record} {rs : List Record}
    (hbad : ChainOk g (r₁ :: r₂ :: rs)) : r₂.body.prevHash = r₁.hash :=
  hbad.2.2.1

/-- 空链恒良构（创世：没有任何一环可以篡改）。 -/
theorem empty_wellformed (g : Nat) : ChainOk g [] := trivial

end Audit
end Apo
