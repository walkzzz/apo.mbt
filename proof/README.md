# APO 形式化证明（Lean 4）

这个目录里是 APO 两条核心性质的形式化证明：**任务十三态状态机**与**审计哈希链**。

先说要紧的一句：**这里证明的是模型，不是 MoonBit 二进制的行为。**
模型是代码的抄本，抄本与原文是否一致由人维护（见下面的对照表，那是显式公理 A3）。
把这句话写在最前面，是因为一张 `lake build` 全绿的截图最容易被读成
「整个系统已被形式化验证」——那不是事实。

## 怎么跑

```bash
cd proof
lake build          # 首次会编 Init/Std，之后约 1–2 秒
```

或者从仓库根跑门禁（G18，会顺带做代码与模型的对表）：

```bash
bash scripts/check_proof.sh             # 对表 + lake build
bash scripts/check_proof.sh --selftest  # 门禁自身的四条自检
bash scripts/check_proof.sh --parity-only
```

依赖：只有 Lean 4 core（`leanprover/lean4:v4.36.0`，见 `lean-toolchain`），**不依赖 mathlib**。
不引 mathlib 是刻意的：这个工程要的是「随时能编、编得快、别人 clone 下来就能验」，
而不是一条引理能从 mathlib 里白拿。

## 证明了什么

### 一、任务状态机（`Apo/Status.lean` + `Apo/StatusTheorems.lean`）

`next` 是 `core/task/task.mbt` 里 `legal_transitions` 的逐条抄本（十三态，出边数一一对应）。

| 定理 | 说的是什么 | 为什么值得证 |
| --- | --- | --- |
| `sink_has_no_exit` | **sink**（表意义上的终点）没有任何出边 | 「结束就是结束了」，不会从 ABORTED 里爬出来 |
| `sink_cannot_transition` | sink 对任何目标都非法 | 与上一条互为表里：迁移函数自己就拒绝 |
| `terminal_iff` | 终态集合恰好是 {COMPLETED, ABORTED, AUDIT_PERSIST} | 三态，逐字对齐实现的 `is_terminal` |
| `completed_is_terminal_but_has_exit` | COMPLETED 是终态，却还有一条出边 | **D106 的机器表述**：矛盾写进定理，谁修好一半它就编译失败 |
| `non_terminal_has_exit` | 非终态必有至少一条出边 | **无死锁**：不存在「卡住但没结束」的状态 |
| `wait_human_leaves_only_by_human` | 离开 WAIT_HUMAN 只有 HUMAN_RESOLVED 或 ABORTED | `/approve`、`/escalate`、`/abort` 之外没有第三条路 |
| `completed_only_goes_to_persist` | COMPLETED 的唯一出边是 AUDIT_PERSIST | 「完成」不能跳过落审计 |
| `every_status_reachable` | 十三态都从 INIT 可达 | 表里没有一条永远走不到的边（**注意：这是表上可达，不是运行时会走**，见 D106） |
| `no_edge_into_init` | 没有任何边指回 INIT | 状态不会「重新开始」 |
| `completed_cannot_abort` | COMPLETED 不能中止 | 代码注释说「任意活跃态可 → ABORTED」，而 COMPLETED 不是 sink 却也不能中止——**注释比表宽**（D103），这条把表的话钉住 |

`every_status_reachable` 是真做过功的一条：它逼着把十二个中间态的构造路径逐个写出来
（`reachable_planning` … `reachable_aborted`），而不是拍一句「显然都可达」。

**但它说过了头，一轮之后被自己的模型撞上**（D106）：`AUDIT_PERSIST` 在表上可达，
在生产代码里却**从来没人写进去**——全仓 `advance_push(` 的实参没有一处指向它。
「存在路径」和「引擎会走」是两件事，这一轮把前者固化成定理，把后者的缺口固化成门禁读数（见下）。

两条模型合起来共 33 条定理（`grep -h '^theorem' Apo/*.lean | wc -l`），全部零 `sorry`。
`sorry` 一条都没有：真要留洞，宁可让 `lake build` 红。

写证明时第一件撞上的事，是**代码注释说得比表宽**：`core/task/task.mbt:12` 写着
「任意活跃态可 → ABORTED」，而 COMPLETED 既不是终态（它还有 AUDIT_PERSIST 一步）、
也没有 ABORTED 出边。表是对的，注释是含糊的。`completed_cannot_abort` 就是这一刻的产物——
形式化最先把散话变成可反驳的句子。

### 二、审计链（`Apo/Digest.lean` + `Apo/Audit.lean`）

`ChainOk expectPrev c` 是 `AuditChain::verify` 的模型：每环的 `prev_hash` 必须等于上一环的 hash、
每环的 hash 必须是它体的摘要、尾链递归成立。

| 定理 | 说的是什么 |
| --- | --- |
| `wellformed_head_prev` | 良构链里每条记录的 prev 指针对得上 |
| `wellformed_head_hash` | 良构链里每条记录的 hash 就是它体的摘要 |
| `tamper_body_detected` | **改内容不重算 hash，必被发现** |
| `rehash_breaks_next` | **改了内容还重算了本环 hash，链在下一环断掉** |
| `chain_link_is_forced` | 下一环的 prev 必然等于本环 hash（关系被强制，不能只改一头） |
| `empty_wellformed` | 空链恒良构（创世没有可篡改的环） |

前两条是「拆开看」的分解引理，中间三条是真正想要的结论：**篡改要么当场露馅，
要么必须把改动一路重写到链尾**——而重写到链尾意味着每一环的 hash 都变了，
链条整体的指纹随之改变，这正是「不可否认」的机器表述。

## 公理（不是证明的东西）

集中在 `Apo/Axioms.lean` 一页，共三条：

| 编号 | 内容 | 位置 | 为什么只能假设 |
| --- | --- | --- | --- |
| A1 | `digest : Body → Nat` | `Apo/Digest.lean:21` | 真实实现是 SHA-256，这里只取「内容 → 定长摘要」这一层抽象 |
| A2 | `digest_injective`：摘要单射（碰撞自由） | `Apo/Digest.lean:25` | SHA-256 碰撞自由至今无人证明。**整条链的安全性等价于这条假设** |
| A3 | 模型与实现一致 | 本文档的对照表 | MoonBit 与 Lean 之间没有语义桥；任何「自动对齐」最后都是把 MoonBit 翻成 Lean 再声称等价，那层翻译本身又要证明 |

A2 的边界值得说清：若 SHA-256 被攻破，`tamper_body_detected` 依然是定理，
但它保证的就不再是「篡改会被发现」，而是「能找到碰撞的人可以让篡改不被发现」。
证明不会因为世界变了而失效，是**解读**要跟着变。

## 模型与实现对照表（A3 的实体）

改任何一边，都要在同一个提交里改另一边。G18 自动比对三样东西：出边集合、终态集合、死状态。

| Lean | MoonBit | 说明 |
| --- | --- | --- |
| `Apo/Status.lean` `inductive Status`（13 个构造子） | `core/types` 的 `TaskStatus`（13 态） | 名字逐字相同 |
| `Apo/Status.lean` `def next` | `core/task/task.mbt:13` `legal_transitions` | 出边表逐条对应，顺序也一致 |
| `Apo/Status.lean` `canTransition` | `core/task/task.mbt:56` `can_transition` | 都是「在表里就算合法」 |
| `Apo/Status.lean` `isTerminal` | `core/engine/commands_query.mbt:68` `is_terminal` | 都是**三态** {COMPLETED, ABORTED, AUDIT_PERSIST}（T078 修正：上一轮抄成两态，D107） |
| `Apo/Status.lean` `isSink` | 无对应 | 表意义上的无出边 = {ABORTED, AUDIT_PERSIST}；实现里没有这个谓词，它是模型的区分（D108） |
| `Apo/Status.lean` `isWaitingHuman` | `core/engine/engine.mbt` `waiting_human_ids`（T076） | 「谁在等」的唯一真值口径 |
| `Apo/Digest.lean` `structure Body` | `core/audit/audit.mbt:44` `record_body` | Lean 只留 prev 指针与内容摘要，其余字段并进 eventType/subject |
| `Apo/Digest.lean` `digest` | `core/audit/audit.mbt:72` `sha256(content)` 与 `:76` `sha256(body)` | 两处都用同一个摘要函数，模型里不加区分 |
| `Apo/Audit.lean` `ChainOk` | `core/audit/audit.mbt` `verify` | 模型只查「指针 + 摘要」，**不查签名**（见下） |

## D106：一个没接线的状态

这条不是定理，是模型撞出来的事实，必须写在这里，否则「十三态全可达」会被读成「十三态都会出现」。

```
core/engine/commands_query.mbt:68   is_terminal = {COMPLETED, ABORTED, AUDIT_PERSIST}   ← 说 COMPLETED 不能再变
core/task/task.mbt:51               legal_transitions: COMPLETED => [AUDIT_PERSIST]      ← 说 COMPLETED 还能走一步
全仓 advance_push( 的实参            没有任何一处是 AUDIT_PERSIST                          ← 这一步从来没走过
```

三者合起来：**`AUDIT_PERSIST` 是设计里存在、实现里没接线的状态**；`COMPLETED` 则是「代码意义上已结束、
表意义上还有一步」。两个谓词共用一个名字「终态」，是这条歧义的来源。

本轮的处理是**不动行为、把矛盾固定下来**：

- 模型对齐实现（`isTerminal` 三态），另立 `isSink` 表「无出边」——两个概念分开（D108）。
- `completed_is_terminal_but_has_exit` 把矛盾写成一条可证的定理：**谁哪天修好一半，它就编译失败**。
- G18 加死状态扫描，把「AUDIT_PERSIST 从未被写入」变成每次跑门禁都能看到的读数，而不是口头知识。

不改行为的理由很硬：把 COMPLETED 移出 `is_terminal`，`core/engine/persist.mbt:273` 的
`!is_terminal(node)` 会在刷新恢复时把已完成任务标成 `ABORTED`——那是灾难；删掉
`COMPLETED → AUDIT_PERSIST` 则要改 FR-013 的十三态。该接还是该删，是规范问题，不是证明问题。

## 没证明的部分（别读成「已全部验证」）

1. **签名**。`AuditRecord.signature` 与套件校验完全没进模型。模型只覆盖哈希链的完整性，
   不覆盖「这条记录确实由持有私钥的人写的」。签名要证，得先把密码学假设（EUF-CMA）
   也形式化，那是另一个量级的工作。
2. **重放与非单调时钟**。`verify` 之外还有时间窗检查、序号检查，这些没进模型。
3. **并发**。模型是纯函数、单线程。真实引擎里 `advance_push` 与事件流、UI 同步之间
   有先后关系（D102 记的就是这类时序风险），Lean 这边一个字都没说。
4. **范围外的一切**。协同组、LLM 降级、准入链、持久化恢复，全部不在本工程里。
5. **`Reachable` 是「存在一条路径」**，不是「运行时一定会走到」。它证的是「表里没有
   死条目」，不是「调度器会公平地走每条边」——**D106 就是这条边界的实证**：
   `AUDIT_PERSIST` 在表上可达，在代码里从未被写入。

最后一条尤其重要：形式化能证明「规则自洽」，证明不了「规则被正确执行」。
后者仍然由那套用例与全量门禁管——那才是这个仓库里真正在盯运行时的东西。

## 负向取证（证明不是空转）

四条，每条改一处、要求**红在目标定理自己的行号上**（不是「文件改坏了所以编译失败」）：

```bash
pwsh -NoProfile -File _build/proof_negative.ps1
```

| 编号 | 改什么 | 应该红在哪 |
| --- | --- | --- |
| N1 | `next COMPLETED => [AUDIT_PERSIST, ABORTED]` | `StatusTheorems.lean` 的 `completed_only_goes_to_persist` |
| N2 | 把公理 `digest_injective` 改名（假设没了） | `Audit.lean` 的 `tamper_body_detected` |
| N3 | `ChainOk` 里「hash = digest body」换成恒真 | `Audit.lean` 的 `wellformed_head_hash` |
| N4 | 把 COMPLETED 移出终态（模拟「修好 D106 的一半」） | `StatusTheorems.lean` 的 `completed_is_terminal_but_has_exit` |

N2 是这一组里最有意义的一条：它证明 `tamper_body_detected` 真的**依赖**那条公理，
而不是碰巧能编过。一个不依赖任何假设就能证的篡改定理，只可能是在说废话。

N4 证明的是另一件事：那条「提醒」真的会爆。有人只修了一半（改 `isTerminal` 而不动状态表），
`lake build` 会红在他脸上，而不是安静地放过。
