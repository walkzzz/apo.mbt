# apo.mbt 测试系统评估报告

按《测试系统理论》四层模型（L1 规范 / L2 观测 / L3 决策 / L4 进化）对 `D:\forMoonbit\apo.mbt` 做实跑评估。

**结论：测试"数量与覆盖率"是达标的，但"可控性"没达标。** 200 个用例、行覆盖 93.4%、全量 8 秒跑完；但 CI 门禁从未执行且按当前代码必红，四处安全契约只在单测里被调用、生产路径没有它们，并且存在一个阻断级缺陷：**吊销的凭证可以被重新注册绕过**。成熟度判定为 **L2（度量型）**，未进入 L3（闭环型）。

---

## 一、测试口径与可信度

仓库在我接手前约 4 分钟正被另一个进程改写：`core/engine/persist.mbt` 在 18:37–18:39 之间连续变动，我的一次 `moon test` 因为 `zz_probe_wbtest.mbt` 在编译途中被删除而直接失败。移动靶打不准，所以 **18:41:08 冻结了一份源码快照**，下文所有数字只对这份快照成立。

口径对应理论第 10.1 节：

1. L1 规范层——以 `spec/apo-orchestrator/spec.md` 的 FR/SC/边界条件为判定基准，不只看"测试是否通过"。
2. L2 观测层——`moon test` 给通过率与用例数，`moon coverage analyze` + `moon coverage report -f summary` 给行覆盖与未覆盖行。
3. L3 决策层——照 `.github/workflows/stable_check.yml` 的口径实跑 `moon check --deny-warn`（四个目标）、`moon fmt`、`moon info`。
4. L4 进化层——把发现的缺陷转成回归用例，并检查"缺陷→用例→门禁"这条链是否闭合。

环境：moon 0.1.20261126，native 目标，Windows / PowerShell。

---

## 二、L1 规范层：规范写得比多数项目好，缺"准出线"

`spec.md` 里有 23 条 FR、8 条 SC、6 类边界条件，测试文件按 `T0xx` 编号一一对应需求——从需求到用例的追踪链是真实存在的，这一点值得保留。

缺的是**准出标准**：仓库里没有任何一条"什么算通过"的硬标准，没有覆盖率阈值、没有阻断缺陷的收敛定义、没有旧版本兼容的版本策略。后果在 D4 上体现得很直接——"旧版配置快照兼容"只有一条用例在守，一改就红，也没人能说清白盒契约到底该不该保持。

另一个规范缺口是**降级链的完成度定义**：SC-008 说"LLM 不可用不中断流程"，但没有定义"不中断"是"提示用户"还是"仍能交付"。当前实现选了前者（见 D6），这属于规范没写清的空白，而不是实现跑偏。

---

## 三、L2 观测层：覆盖率 93.4%，但盲区集中在最该看的地方

用例分布（补测前 → 补测后；另有根包 2 条无名测试，故合计 183 → 200）：

| 包 | 用例数 | 说明 |
| --- | --- | --- |
| engine | 43 → 54 | 命令分发、执行、配置、持久化 |
| orchestration | 30 → 31 | 编排边界、封装、计划构建 |
| registry | 28 | 注册表、凭证生命周期 |
| llm | 14 → 19 | 适配器、降级链、远程解码 |
| types | 18 | 状态机、计划深度 |
| crypto | 12 | 签名、KEM、策略 |
| collab | 10 | 研讨/主从/流水线 |
| messaging | 10 | 报文、验签、防重放 |
| task | 8 | 任务树 |
| audit | 6 | 审计链 |
| js | 2 | 浏览器侧外壳 |

行覆盖率：**1906/2086（91.4%）→ 1948/2086（93.4%）**，未覆盖行 138 → 100。源码 36 个文件 6544 行，测试 30 个文件 6089 行，测试/源码比 0.93，属于健康区间。

剩余盲区前五（按未覆盖行数）：

| 文件 | 覆盖 | 缺口性质 |
| --- | --- | --- |
| `core/engine/execution.mbt` | 230/271 | 主从/研讨的异常分支、嵌套执行 |
| `core/engine/commands_query.mbt` | 226/257 | 少见状态文案、计划详情渲染 |
| `core/engine/commands_human.mbt` | 135/152 | 人工操作验签失败路径 |
| `core/llm/remote.mbt` | 122/128 | 模型响应逐层畸形 |
| `core/engine/persist.mbt` | 103/108 | 快照编解码容错 |

这些缺口有一个共同点：**全是"坏情况"**。正常路径几乎全覆盖，异常路径稀薄——正是 A2（测试只能证明缺陷存在）最该警惕的形状。

反馈延迟 `t_fb`：本地全量 7–8 秒，内环速度没有问题。

---

## 四、L3 决策层：门禁写在配置里，但一次都没跑过

`.github/workflows/stable_check.yml` 定义了 `moon check --deny-warn`（four targets）+ `moon fmt` + `git diff --exit-code` + `moon test --target all`，还带一个覆盖率上报 job。按同一口径实跑：

| 检查项 | 命令 | 结果 | 判定 |
| --- | --- | --- | --- |
| 编译（四目标） | `moon check --target {native,js,wasm,wasm-gc}` | 0 error / 25 处 warning（unused_value 13、deprecated 5、unused_package 3、reserved_keyword 2、result_error_return 2） | 绿 |
| 编译（CI 严格模式） | 同上 + `--deny-warn` | **6 个 error**（3×unused_package、2×deprecated substring、1×result_error_return），四目标全部失败 | **红** |
| 格式 | `moon fmt` | **6 个文件被改写**（config.mbt、config_test.mbt、engine.mbt、execution.mbt、llm_hook.mbt、zz_debug_test.mbt） | **红** |
| 接口 | `moon info` | `.mbti` 零差异 | 绿 |
| 测试 | `moon test` | 197/200 | **红**（3 条，见 D4） |
| 覆盖率卡点 | — | 无阈值、无"变更覆盖率" | 缺失 |
| 版本基线 | `git log` | **0 个提交**，全部文件 untracked | 缺失 |

两个后果值得单独说。

第一，**CI 的第一步就是红的**，而且是"永远红"——`--deny-warn` 把 6 个 warning 变成 error，四个目标全部失败。仓库零提交，说明这套 workflow 从未真正跑过一次。门禁写得很漂亮，但它的实际作用是"证明我们有门禁"，不是"阻止坏代码进来"。

第二，**没有提交就没有变更集**，理论上最该看的"变更覆盖率"根本算不出来。这不是工具问题，是流程问题：测试系统的观测对象是"变更"，而仓库还没有变更历史。

---

## 五、缺陷与风险清单

### D1（阻断）吊销的凭证可以被重新注册绕过

复现：注册 `a-1` → 吊销其凭证 `CRED-73a6ef3f`（`revoke_and_sync` 同时移除表项）→ 再次 `/register a-1`。

实测输出：

```
after_revoke_registry            => removed
re_register_after_revoke         => Agent 已接入：a-1（文档Agent）身份码 G185-AG-2f8f 凭证 CRED-73a6ef3f
lifecycle_status_after_re_register => Revoked
registry_state                   => registered
```

也就是说：注册表认为这个 Agent 合法在线，而生命周期里它的凭证状态是 **Revoked**，两边互相矛盾。根因有三处叠加——凭证密钥由 agent id 确定性派生（重注册必然复用同一凭证号）、注册路径不调用 `CredentialLifecycle::verify_allowed`、`cmd_register` 里 `lifecycle.track(issued) catch { _ => () }` 把"IllegalTransition（重复入册）"静默吞掉了。

影响：SC-006"吊销凭证后该 Agent 的消息验签失败"在"重新注册"这个动作面前失效。吊销只清理了当下，没有封住回头路。

建议：注册前校验凭证主体状态（已吊销则拒绝并告警）；`track` 失败不允许吞；若业务上确实需要"重新签发"，应生成新凭证号并留痕，而不是复用旧号。

### D2（高）四处安全契约只在测试里被调用，生产路径没有它们

| 契约 | 位置 | 实际调用方 |
| --- | --- | --- |
| `validate_message` / `ReplayContext`（防重放） | `core/messaging/pipeline.mbt` | 仅测试 |
| `enforce_suite_policy` / `enforce_audit_suite`（L3/L4 禁止降级到 LEGACY） | `core/crypto/policy.mbt` | 仅测试 |
| `verify_allowed`（冻结/吊销即拒） | `core/registry/credential_lifecycle.mbt` | 仅测试 |
| `check_nested_depth`（嵌套 ≤ 3 层） | `core/orchestration/boundary.mbt` | 仅测试 |

`core/registry/handlers.mbt` 的注释白纸黑字写着"约定：传输层（总线/引擎）先经 `@messaging.validate_message` 做防重放"——而引擎从来没有调用过它。

这正是理论里"局部最优"的标准形态：每个函数单测都绿，覆盖率高，但它们不在任何一条真实执行路径上。防重放和策略约束是安全断言，不能停留在"函数能工作"这一层。

### D3（高）门禁从未执行，且按现状必然失败

见第四节。补充一个细节：`moon fmt` 那 6 个文件里有 `config_test.mbt`、`zz_debug_test.mbt`，说明格式漂移部分是调试残留带来的，不是一次性事故。

### D4（中）旧快照兼容回归 + 没有版本基线

快照里有 3 条红：`old_shape_snapshot_without_llm_key_tolerated`、`llm_convergence_false_keeps_baseline_deadlock`、`zz_probe_legacy_config`。前两条是"旧版配置快照缺 llm 键"的兼容用例，第三条是外部进程留下的调试探针。

这次回归是"另一个 agent 正在改 `persist.mbt`"的实时产物，本身不算设计缺陷；真正的缺陷是**这类兼容性只有一条用例在守**，而且仓库零提交、无回滚点——一旦这条用例被顺手改掉（或用 `moon test --update` 刷掉），兼容性就没人知道了。

### D5（低）命令参数校验形同虚设

`/audit` 的 limit 声明为"非负整数"，实测 `/audit 1.9` 显示 1 条，`/audit 1e20`、`/audit 99999999999` 也能执行（`to_int()` 溢出未崩溃，但语义已经是错的）。`parse_limit` 只判断 `n >= 0.0` 就截断取整。低危，但它说明"参数守卫"这一层只做了否定判断，没做类型判断。

### D6（低）降级链"不断"但"不交付"，以及一处工程卫生问题

无 LLM 时 `RuleAdapter` 返回的 `capabilities` 为空，编排层于是把**整句任务文本**当作能力标签去注册表匹配，结果几乎必然是"以下能力暂无在线 Agent"。实测：注册了 1 个 `doc` Agent 后提交"并行汇总：写文档与绘图"，直接提示注册，未进入编排。SC-008 的"不中断"满足了，"能交付"没有。

同一现象还带出一个副作用：边界拒绝后根任务已经建好了，状态停在 `INIT`，`/status` 里"任务 1 个"会一直涨，且没有清理路径——孤儿任务。

工程卫生：测试目录里残留 `zz_debug_test.mbt`、`zz_probe_wbtest.mbt` 两个探针文件，其中一个是红用例。噪声进了信号通道。

---

## 六、状态向量与健康度

按理论第 6 节的 `S(t) = (p, cΔ, d, e, τ, t_fb, f)` 取值（归一化到 0–1，权重取 2:1.5:1:1:0.5:1:0.5，刻度仅用于跨迭代比较）：

| 分量 | 含义 | 实测 | 归一化 |
| --- | --- | --- | --- |
| p | 通过率 | 197/200 = 98.5% | 0.985 |
| cΔ | 变更覆盖率 | 无提交基线，以全量行覆盖 93.4% 作代理 | 0.934 |
| d | 缺陷密度 | 阻断 1 + 高危 2，约 0.46 个/千行 | 0.23 |
| e | 逃逸率 | 无生产数据，保守取 0.2 | 0.20 |
| τ | 执行时长 | 8s | 0.08 |
| t_fb | 反馈延迟 | 本地 8s，但 CI 从未运行 | 0.30 |
| f | Flaky 率 | 未重跑，观测为 0 | 0.00 |

**H ≈ 0.35**（0–1 刻度，越高越健康）。拉低分数的不是覆盖率，是 `t_fb`（门禁不在环上）和 `d`（缺陷密度）。这也印证了一点：`p` 和 `cΔ` 都很好看，但 H 不高——单一指标好看并不等于系统可控，这正是理论里 Goodhart 警告的现实版本。

---

## 七、成熟度判定与跃迁路线

判定 **L2（度量型）**：L1 规范层有 FR/SC 与追踪链，L2 观测层有稳定的通过率与覆盖率，L3 决策层有配置但无执行，L4 进化层有零散的缺陷→用例动作但没有台账与阈值调参。

跃迁原则是"先补缺失的层，再提升层的强度"，所以顺序不能反：

1. **先把 L3 补上**：清掉 6 处 `--deny-warn` 错误（unused_package / substring / result_error_return），让 `moon check --deny-warn` 四目标转绿；再让 `moon fmt` 无漂移。目标是"CI 第一次真正跑起来并且是绿的"。
2. **建立基线**：首个提交 + 启用 `.githooks/pre-commit`（fmt/info/test）。有了提交才能算变更覆盖率，才能谈回滚。
3. **补 D1/D2**：四处契约接线（先接 `verify_allowed` 与 `validate_message`，这两个直接对安全），D1 的回归用例入集。这一步做完，L4 的"缺陷→用例→门禁"才第一次闭合。
4. **最后才提强度**：变更覆盖率 ≥80% + 全覆盖不下降 + 0 阻断级缺陷的门禁组合。在门禁跑不起来的时候定阈值，只会得到"被绕过的门禁"（L4 门禁适配）。

---

## 八、本次交付了什么

补测 17 个用例，全部在快照上通过，覆盖的是此前无人断言的坏情况：

- 16 个斜杠命令的参数守卫矩阵（engine.mbt 的 9 个用法错误分支此前只有 2 个有断言）
- 人工操作报文的篡改拒绝（FR-020，安全分支，白盒）
- 主从拓扑"部分失败仍仲裁 / 全员失败上报人工不伪造结果"（FR-008/FR-011）
- LLM 响应逐层畸形（choices/message/content 缺失与非类型）
- 虚拟复合 Agent 封装时跳过已卸载成员

效果：用例 183 → 200，行覆盖 91.4% → 93.4%，未覆盖行 138 → 100。

用例文件与安装说明在 `D:\forEverthing\apo-补测用例\`，D1 的回归用例（修复前预期为红）单独放在该目录的 `已知缺陷\` 下，不进入编译。

---

## 附：本报告未覆盖的部分

单测与覆盖率之外，还有三层没有测：`shell/js` 的浏览器端到端（只有 2 条 js 用例）、`cmd` 命令行入口的集成行为、以及并发/故障注入（多 Agent 同时写入、存储故障、时钟跳变）。这三层恰好是"逃逸率"的主要来源，也是从 L2 走向 L3 之后必须补的对象。