# 质量状态日志（测试系统 L4 反馈层）

> 每轮迭代记录状态向量 `S(t)` 与缺陷闭环。规范见根目录 `TESTING.md`。

## 状态向量定义

```
S(t) = ( 测试总数, 通过率 p, 变更覆盖率 cΔ, 缺陷密度 d, 逃逸率 e, MTTR τ, 警告数 w )
```

## 轮次记录

### 2026-12-07 — T023 收口 / 测试系统落地

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 184（js）/ 182（native） | `moon test --target all` |
| 通过率 p | 100% | 修复前 178/184 = 96.7% |
| 变更覆盖率 cΔ | 91.3%（1893/2074） | 2026-12-07 首轮采集；本轮已数字化为门禁基线，见下轮 |
| 缺陷密度 d | 6 例（均为测试侧） | 0 例实现缺陷 |
| 逃逸率 e | 0（本轮） | 缺陷在提交前门禁发现 |
| MTTR τ | < 1 迭代 | 同轮定位并修复 |
| 警告数 w | 0 | `--deny-warn` 清理 18 处后归零 |

**根因分布**（闭环增值定律的沉淀）：

| 分类 | 数量 | 对策（已落入规范/门禁） |
| --- | --- | --- |
| 断言错配（角色） | 4 | TESTING.md §1：新增测试须对齐实现事件角色 |
| 编码误用（Int64→JSON string） | 1 | TESTING.md §6：手工构造快照须遵循类型编码约定 |
| 语义错配（收敛阈值） | 1 | TESTING.md §6：断言真实稳定信号，禁止臆测路径 |
| 规范漂移（dev-workflow） | 1 | TESTING.md §7：单一真值源 + 迁移提示 |
| 警告累积 | 18 | quality_gate.sh G2：`--deny-warn` 强制拦截 |

**闭环确认**：6/6 缺陷均附回归用例进入回归集；T023 状态由未完成改为完成。

### 2026-12-07（第二轮）— 覆盖率基线数字化 / 白盒不变量 / 门禁健壮化

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 188（js）/ 186（native/wasm/wasm-gc） | 本轮新增 4 例 |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | **91.5%（1898/2074）** | 基线 91.3%（1893/2074）→ 提升 5 行 |
| 缺陷密度 d | 0 例新缺陷 | 4 例新增用例均一次通过（白盒 1 次断言修正属用例自身） |
| 逃逸率 e | 0（本轮） | 无上线后缺陷回写 |
| MTTR τ | < 1 迭代 | 环境性门禁问题当轮排除 |
| 警告数 w | 0（四目标） | 新增清理 js 目标 10 处空占位包导入 |

**覆盖率热点（按数据修正待办）**：`commands_audit` 80%、`remote` 80.5%、`execution` 82.3%、`kem` 84.2% 为真实低覆盖区；旧待办指向的 `audit` 已达 98%，故本轮白盒改投 `kem`/`policy` 边界与 `audit` 创世哨兵不变量。

**本轮闭环沉淀**：

| 动作 | 落入位置 |
| --- | --- |
| 覆盖率告警线 90%、`COV_ENFORCE=1` 可选阻断 | `quality_gate.sh` G7 + TESTING.md §3/§4 |
| 4 例不变量/边界测试（风险标签、KEM m/ct 长度、审计链创世哨兵） | `policy_test` / `crypto_test` / `audit_wbtest` |
| Windows `.ast` 文件锁仅对 `Permission denied` 重试，不掩盖真实错误 | `quality_gate.sh` `run_retry` |
| js 空占位包 `shell/ui`、`cmd/main` 清理未使用导入 | 各自 `moon.pkg` |

**门禁证据**：`bash scripts/quality_gate.sh` → G1–G7 全绿，exit 0（日志 `_build/gate_full.log`）。

### 2026-12-07（第三轮）— 低覆盖热点错误路径补强

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 194（js）/ 192（native/wasm/wasm-gc） | 本轮新增 6 例 |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | **92.6%（1920/2074）** | 较第二轮 +22 行；`remote` +15、`commands_audit` +5、`execution` +2 |
| 缺陷密度 d | 2 例（均为用例自身假设错误） | `description` 必填字段遗漏、`TopologyHint` 未实现 Eq —— 均当轮修正 |
| 逃逸率 e | 0 | 无上线后缺陷回写 |
| MTTR τ | < 1 迭代 | 编译期/断言期即发现 |
| 警告数 w | 0（四目标） | 无新增 |

**按数据选择投入**：从覆盖率 caret 报告逐行判断未覆盖分支的业务语义——

| 文件 | 修复前 | 修复后 | 补测内容 |
| --- | --- | --- | --- |
| `commands_audit` | 80%（20/25） | **100%** | `engine_wbtest` 构造签名抹除：ChainBroken 头部断裂点 + 无签名分页文案 |
| `remote` | 80.5%（103/128） | 92.2%（118/128） | `remote_wbtest` 4 例：chat 响应 6 类格式错误诊断、任务解析 hint 错误、capabilities 混合数组过滤、收敛判定字段错误 |
| `execution` | 82.3%（223/271） | 83.0%（225/271） | `collab_error_text` 三变体文案全覆盖（超轮次/僵局/超时） |

**主动停止点（覆盖必要不充分定律）**：`execution` 剩余未覆盖多为源码注释明确标注「理论上不可达」的防御兜底（如 `rule_breakdown` 的 `None` 分支）与 `Err(_) => ()` 静默容错。继续补这类分支只是抬数字、不增信号，故不追——把边际投入留给真实逃逸缺陷。

**门禁证据**：`bash scripts/quality_gate.sh` 全绿（G1–G7），js 194/194、其余目标 192/192。

### 2026-12-07（第四轮）— CI 同源 / 逃逸率外环自动化

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 194（js）/ 192（其余） | 本轮无功能改动，用例数不变 |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 92.6%（1920/2074） | 无生产代码改动，基线不变 |
| 缺陷密度 d | 1 例（认知偏差） | 误判 CI 覆盖率顺序为缺陷——对照实验证伪 |
| 逃逸率 e | 0 | 无上线后缺陷回写 |
| MTTR τ | < 1 迭代 | 同一轮内用对照实验自我纠正 |
| 警告数 w | 0（四目标） | 无新增 |

**证据驱动的自我纠正**：初判 `stable_check.yml` 存在「analyze 先于 report 导致无数据」缺陷。对照实验——`collect→report` 与 `collect→analyze→report` 均得 `Total: 1920/2074`——**证伪**该假设：首次失败源于 trace 被前序门禁消耗，非顺序因果。据此把 CI 注释改为客观描述，不写入错误的因果断言（纪律：基于证据、不臆测）。

**本轮闭环沉淀**：

| 动作 | 落入位置 | 理论层 |
| --- | --- | --- |
| CI 补 `moon info` 接口门禁（+ git diff） | `.github/workflows/stable_check.yml` check job | L3 决策 |
| CI 覆盖率阈值检查（告警线 90%，`COV_ENFORCE` 阻断） | coverage job threshold 步骤 | L3 决策 |
| CI 覆盖率摘要紧邻采集、顺序说明改为证据描述 | coverage job 注释 | L1 规范 |
| 逃逸率自动判读脚本（三态：静默/告警/阻断，实测通过） | `scripts/escape_watch.sh` | L4 反馈 |
| CI 新增 `escape-watch` job（非阻断外环观测） | `stable_check.yml` | L4 反馈 |
| 本地/CI 门禁同源对照表 | `TESTING.md` §5 | L1 规范 |

**门禁证据**：阈值片段本地实测（92.6% 通过、89.5% 检出、开启阻断 exit 1）；逃逸脚本三态实测（e=0 静默、3 条告警、阻断 exit 1）；CI YAML 结构审阅无误。

### 2026-12-07（第五轮）— 补测用例落地 / D1 阻断缺陷修复 / D2 契约接线

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 210（js）/ 208（其余三目标） | 原 194 + 补测 14 + D1 + D2 回归 |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | **93.9%（1956/2084）** | 较上轮 92.6% 提升；代码行数因修复增至 2084 |
| 缺陷密度 d | 1 例阻断（D1）+ 2 例契约缺口（D2） | D1 已修，D2 修 1/4，余 3 处列待办 |
| 逃逸率 e | 0（本轮） | D1 在提交前由评估报告 + 探针发现，未上线 |
| MTTR τ | < 1 迭代 | 探针取证 → 定位 → 修复 → 回归，单轮完成 |
| 警告数 w | 0（四目标） | D1 用例曾误放黑盒文件触发 3 处 `test_unqualified_package`，改白盒后归零 |

**输入来源**：`apo-测试系统评估报告.md`（18:41 冻结快照）+ `apo-补测用例/`（5 个用例 + 2 个缺陷凭证）。评估报告基于旧快照，其部分结论已过时（凭证复用、CI 未跑、6 处 warning）——逐条按当前仓库代码取证，不照搬。

**补测用例落地**（README 预期 200/197 基于旧快照；当前 API 更新，5 个文件全部一次跑通）：

| 文件 | 用例数 | 覆盖目标 |
| --- | --- | --- |
| `cmd_guard_test.mbt` | 6 | 16 命令参数守卫矩阵 + audit limit 边界 |
| `human_op_wbtest.mbt` | 3 | FR-020 篡改/未签名人工报文拒绝且不入审计链 |
| `leader_slave_failure_test.mbt` | 2 | FR-008/011 部分失败继续仲裁、全员失败不伪造结果 |
| `remote_wbtest.mbt` | +2（合并去重） | 正常响应断言 + 端到端非 JSON content 降级（原有诊断用例保留） |
| `encapsulate_wbtest.mbt` | 1 | FR-009 封装时跳过已卸载成员 |

**D1 修复（阻断级，SC-006 绕过）**：探针实测 `after_revoke_registry=removed` → `re_register_after_revoke=接入成功` → `lifecycle_status=Revoked` → `registry_state=registered`，状态矛盾复现。根因三处中「凭证复用」在当前仓库已不成立（`issue_credential` 按 agent_id+now_ms 派生），但「注册不校验生命周期」仍在。修复：新增 `CredentialLifecycle::identity_revoked(identity_code)` 按身份码查历史吊销记录，`cmd_register` 前置校验拒绝重注册。回归 `d1_lifecycle_wbtest.mbt` 转绿。

**D2 契约接线（4 处中修 1 处）**：`check_nested_depth` 此前只在单测被调用——已接入 `Engine::execute_plan` 唯一执行入口，超深计划（depth > MAX_PLAN_DEPTH）直接拒绝。回归 `wb_execute_plan_enforces_nested_depth_in_production_path` 经生产路径验证。剩余 3 处（validate_message / enforce_suite_policy+audit_suite / verify_allowed）接线范围涉及消息管道改造，风险高，列为外环待办，不盲目接线引入回归。

**门禁健壮化**：
- G7 采集前清理 `_build/moonbit_coverage_*.txt`——改代码行后旧 trace 的 counter 长度与新产物不符会导致 `counter length mismatch` 假失败（本轮清 75 个陈旧 trace 后恢复）。
- `escape_watch.sh` 缺陷自查：本轮日志单元格写「1 例阻断（D1）+ 2 例契约缺口（D2）」时，原 `gsub(/[^0-9]/,"")` 把 D1/D2 编号也拼入，得出 `blocked_count=1131` 假值。改为「只取首个数字串」后回到 10，三态告警复核仍有效。这是外环监控自身的缺陷——由监控输出异常反查发现，同样走「取证→修复→复核」闭环。

**门禁证据**：`bash scripts/quality_gate.sh` G1–G7 全绿（exit 0），js 210 / 其余 208，覆盖率 93.9%。

### 2026-12-14（第六轮）— 准入链接线收口 / D7 生命周期落盘 / D5 参数守卫

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 221（js）/ 219（其余三目标） | 原 210/208 + 准入链 7 例 + 映射/旧快照/嵌套 3 例 + D5 1 例 |
| 通过率 p | 100% | 四目标全绿（`moon test --target all`） |
| 覆盖率 cΔ | **93.7%（2052/2191）** | 源码 +107 行（准入链/生命周期快照），覆盖 2052 行；告警线 90% |
| 缺陷密度 d | 1 例存量（D7 凭证不落盘）+ 1 例低危（D5 参数守卫） | 均为接线过程取证发现 |
| 逃逸率 e | 0（本轮） | 两例都在提交前被新一轮用例/回归逼出 |
| MTTR τ | < 1 迭代 | 接线 → 回归变红 → 取证 → 修复 → 回归转绿，同轮完成 |
| 警告数 w | 0（四目标） | `moon check --target {native,js,wasm,wasm-gc} --deny-warn` 全 0 |

**本轮主题**：第五轮把 D2 修到 1/4，剩三处因为「涉及消息管道改造」被挂起。这一轮的回答是——**不是改造管道，而是补上本来就缺的那一段管道**：引擎没有任何报文准入点，所以三处契约无处可挂。新增 `core/engine/admission.mbt` 作为唯一准入链，把「套件策略 → 凭据状态 → 验签/防重放」三段串起来，挂在人工指令入口与执行调度入口上。

| 契约 | 原状 | 现状（生产路径） | 拒绝形态 |
| --- | --- | --- | --- |
| `validate_message` | 仅单测 | 人工通道每条指令过验签 + 会话随机数 + seq 水位 + 时间戳窗口 | 重放/跨会话/过期 → 告警 + 审计 `ADMISSION_REJECT` |
| `enforce_suite_policy` | 仅单测 | 人工通道改 HYBRID_1（L3 合规），准入首段判定套件下限 | L3 + LEGACY → 直接拒绝，不再进入验签 |
| `verify_allowed` | 仅单测 | `execute_plan` 调度准入，递归覆盖嵌套子计划 | 冻结/吊销 → 拒绝调度 → 逐级上报 WAIT_HUMAN |

**D7（接线逼出来的存量缺陷）**：`verify_allowed` 一上线，`interrupted_task_marked_retryable_after_restore` 立刻变红——恢复后的引擎里注册表有 Agent、生命周期却没有档案，因为**凭证生命周期从来不落盘**。也就是说，在此之前「刷新页面」等于把所有冻结/吊销状态清零，SC-006 只在进程内成立。修复：`CredentialLifecycle::snapshot/restore/status_of` + 注册表快照新增 `credentials`（Optional，旧快照照常恢复，按「未登记」容忍，不把历史 Agent 全判死）。

**D5（参数守卫语义）**：`/audit 1.9` 截断成 1、`/audit 1e20` 溢出后照跑。`parse_limit` 由「JSON 数字 + 取整」改为逐字符严格整数解析，含 Int32 上限；`/audit 2147483647` 仍合法。

**本轮闭环沉淀**：

| 动作 | 落入位置 | 理论层 |
| --- | --- | --- |
| 消息准入链（三段式、拒绝原因可上屏可留痕） | `core/engine/admission.mbt` | L3 决策 |
| 人工通道套件升级 + 风险分级映射 | `commands_human.mbt` / `admission.mbt` | L3 决策 |
| 调度准入（含嵌套递归） | `execution.mbt` → `schedulable_issue` | L3 决策 |
| 凭证生命周期落盘与兼容读盘 | `credential_lifecycle.mbt` / `persist.mbt` | L2 观测 + L3 决策 |
| 严格整数参数守卫 | `engine.mbt` → `parse_limit` | L1 规范 |
| 10 例回归用例（含旧快照兼容与嵌套用例） | `admission_wbtest.mbt` / `cmd_guard_test.mbt` | L1 + L4 |

**门禁证据**：`moon check --target {native,js,wasm,wasm-gc} --deny-warn` 四目标 exit 0；`moon test --target all` 219/219（其余三目标）、221/221（js）；`moon fmt --check` 与 `moon info` 通过；覆盖率摘要 `Total: 2052/2191`（93.7%，≥ 90% 告警线）；`admission.mbt` 66/75、`credential_lifecycle.mbt` 81/88，余下为防御兜底与未知套件分支。

**诚实边界**：`enforce_audit_suite` 仍未接线——归档套件在 `Engine::new` 里静态创建，套件标识没有任何输入口，现在接线只会得到恒真的装饰性判断；等审计套件导入/协商路径出现再接。D6（无 LLM 时降级链「不断但不交付」、边界拒绝后根任务滞留）仍待规范先行。

### 2026-12-14（第七轮）— 把理论执行到全项目：三点对齐门禁 + 审计套件接线收口

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 222（js）/ 220（其余三目标） | 新增 1 例（审计套件拒绝恢复） |
| 通过率 p | 100% | 四目标全绿 |
| 覆盖率 cΔ | **93.6%（2060/2201）** | 源码 +10 行（审计套件校验） |
| 需求对齐 | **34/38 闭环，4 例白名单** | 无 missing / orphaned / untested |
| 缺陷密度 d | 1 例标注缺陷（FR/SC 锚点错位） | `MsgType` 标注 FR-018（报文）实为 FR-019（消息类型） |
| 逃逸率 e | 0 | 外环脚本判读 e=0 |

**本轮判断**：第六轮把「契约有没有接到生产路径」补上了，但还缺一个维度——**用例很绿，不代表它验的就是规范要求的那件事**。覆盖率只回答「代码被执行了吗」，回答不了「这条 FR/SC 有没有人守着」。于是本轮把 `spec.md` 的 38 条 FR/SC 当作锚点，做了一次全项目体检，并把体检变成可复跑的门禁。

**体检结果（首跑，未修锚点前）**：closed 16 / untested 8 / orphaned 3 / missing 9。逐条取证后发现，missing 里没有一条是「需求没做」，全部是**锚点缺失**：实现和用例都在，只是没有编号可追溯。唯一真实的实现缺口是 US-9（前端 / Pages / proton），共 4 条，进白名单并写明原因。

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 新增 `scripts/trace_matrix.sh` | 按 spec 编号核对「代码锚点 × 用例锚点」，输出矩阵与缺口；`--enforce` 阻断 | `_build/trace-matrix.txt` |
| 门禁接入 | `quality_gate.sh` G8 + CI `traceability` job | 本地 exit 0；G8 在 G7 覆盖率之后 |
| 白名单显式化 | FR-001 / FR-003 / FR-027 / SC-009（均属 US-9），脚本内写原因 | 不静默通过 |
| 锚点回补 | 12 处代码锚点 + 12 处用例锚点，逐条先核对「实现存在、用例存在」再落 | 34 条 closed |
| 标注错位修复 | `MsgType` 由「十种（FR-018）」改正为 FR-019；报文结构仍锚 FR-018 | 追溯性缺陷，非代码缺陷 |
| `enforce_audit_suite` 接线 | 判定点落在「从存储恢复审计链」：快照套件声明必须是 ARCHIVE，否则拒绝恢复并告警；旧快照无该字段按 ARCHIVE 兼容 | `wb_audit_snapshot_with_non_archive_suite_rejected` |

**最后一个 D2 契约为什么这样接**：审计套件在引擎里是静态创建的，没有输入口，硬接只会得到恒真判断。但**存储是可改写的**——恢复审计链时读到的套件声明属于外部输入，这就是真实判定点：篡改者若把声明换成 LEGACY，签名链就失去归档语义，此时必须拒绝恢复，而不是照着恢复。

**残留风险（说清楚）**：三点对齐只能证明「锚点存在」，证明不了「锚点写得对」。把编号粘到不相干文件上同样能骗过脚本——机器能守的是「有没有人认领这条需求」，认领得对不对仍需代码评审。这一条写进 TESTING.md §4，作为门禁的解释边界，而不是掩盖。

**门禁证据**：`bash scripts/quality_gate.sh` G1–G8 全绿 exit 0（含 release 双目标与新增对齐门禁）；四目标 `moon check --deny-warn` exit 0；`moon test --target all` 220/220（js 222/222）；`moon fmt --check`、`moon info` 通过；覆盖率 `Total: 2060/2201`（93.6%）；`trace_matrix.sh --enforce` exit 0（closed=34 pending=4）；`escape_watch.sh` e=0。

### 2026-12-14（第八轮）— US-8 示例 Agent 落地：把「异常上报」变成可复跑的演示

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 227（js）/ 225（其余三目标） | 新增 5 例黑盒（`agents/demo/demo_test.mbt`） |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | **93.6%（2090/2233）** | 新增源码 32 行，全部被黑盒用例覆盖 |
| 需求对齐 | **34/38 闭环，4 例白名单** | 新增锚点：FR-008 / FR-010 / SC-004 / SC-005 |
| 缺陷密度 d | 1 例观测层缺陷（D8） | 研讨超轮次时把 `CollabError.RoundLimitExceeded` 枚举名直接上屏 |
| 逃逸率 e | 0 | `escape_watch.sh` blocked_count 11 → 12 |

**本轮判断**：三点对齐门禁证明了「每条需求都有人认领」，但仍有一个空洞——**规范里写着的「异常必须逐级上报」，此前只有函数级用例，没有一条从用户视角走完全程的证据**。于是按 `tasks.md` 推进 T024，用两个示例 Agent 把 US-8 的整条链路串起来：注册 → 能力检索 → 子任务 → 结构化交付 → 回传 → 研讨 → 异常上报。示例 Agent 只模拟「执行体」，其余全是生产路径，所以它既是演示载体，也是端到端回归载体。

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 新增 `agents/demo/demo.mbt` | `DemoAgent`（文档 Agent / 建模 Agent）+ `DemoBehavior`（正常/超时/冲突）+ `install_demo_team`（走真实 `/register` 并挂 runner） | 注册事件含「Agent 已接入」与身份码 |
| 交付物形态 | 固定字段：【交付物】/ 责任 Agent / 任务输入 / 结构要点（编号）/ 质量自检 | 可被下游解析，不是散文 |
| 黑盒三模式 | 正常 → 流水线两段交付 + 研讨收敛；超时 → 节点失败即终止上报；冲突 → 持续异议 → 不收敛上报 | 5 例全绿，四目标一致 |
| 语义边界写明 | 规则模式下能力标签按任务全文匹配，故 `DEMO_PIPELINE_TASK` / `DEMO_DISCUSSION_TASK` 与能力声明一致；接 LLM 后按语义匹配 | 代码注释 + 本条日志 |
| **D8 修复** | 研讨发言在「进入下一轮超上限」时由会话层抛错，原实现取 `Error.to_string()` 直接上屏，用户看到 `walkzzz/apo/core/types.CollabError.RoundLimitExceeded`；改为按变体翻译成与循环兜底一致的「达到轮次上限 N 未收敛」 | 原有用例 `llm_convergence_false_keeps_baseline_deadlock` 的断言从「包含 RoundLimitExceeded」改为「包含达到轮次上限且不包含 CollabError」 |

**D8 为什么算缺陷而不是文案洁癖**：这条理论上属于 L2 观测层的失效——**系统确实上报了，但上报内容对人不构成信息**。更麻烦的是它会被用例固化：第七轮之前的用例正断言「告警里包含 `RoundLimitExceeded`」，等于把「机器可读、人不可读」写成了验收标准。修的时候没有只改字符串，而是把 `session.speak` 的失败收敛成带类型的 `Result[Unit, CollabError]`，按变体决定文案——这样以后再新增错误变体，编译器会提醒补文案，而不是默默漏出枚举名。

**故意没做的事**：US-9 仍未启动（T025 前端 / T026 装配 / T027 部署 / T028 proton），4 条白名单照旧；D6（无 LLM 时降级链边界拒绝后根任务滞留 INIT）仍等 SC-008 补规范，不先动实现。

**门禁证据**：`bash scripts/quality_gate.sh` G1–G8 全绿 exit 0；四目标 `moon check --deny-warn` exit 0；`moon test --target all` 225/225（js 227/227）、release 同绿；`moon fmt --check`、`moon info` 通过；覆盖率 `Total: 2090/2233`（93.6%）；`trace_matrix.sh --enforce` exit 0（closed=34 pending=4，缺口 0）；`escape_watch.sh` escape_count=0 / blocked_count=12 / e=0.000。

### 2026-12-14（第九轮）— 本机 Ollama 接入：HTTP 200 不等于可用（D9）

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 229（js）/ 227（其余三目标） | 新增 2 例（思考开关 + 空 content 归因） |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | **93.6%（2102/2245）** | 新增源码 7 行（请求体字段 + 空内容分支） |
| 需求对齐 | 34/38 闭环，4 例白名单 | 无新增缺口 |
| 缺陷密度 d | 1 例兼容性缺陷（D9） | 本地 thinking 模型 content 恒空，被判「非合法 JSON」 |
| 逃逸率 e | 0 | `escape_watch.sh` e=0.000 |

**本轮判断**：环境本身也是输入。本机有 `qwen3:8b` / `deepseek-r1:8b` 等模型后，第一反应是「端点通了就能用」——实测把这个假设打掉了：`POST /v1/chat/completions` 返回 **200**，`usage.completion_tokens` 正常增长，但 `message.content` 是空字符串，全部输出落在 `message.reasoning`。APO 的适配器只读 `content`，于是空串被判「content 非合法 JSON」，用户看到的是格式错误，真实原因是「模型在思考、没开始回答」。

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 本机取证 | 同一提示 `max_tokens=64/256` 两次实测：17.3s / 18.2s，`content=""`、`finish_reason=length`、`reasoning` 有长文 | 直接读响应 `message` 字段 |
| 对照实验 | 加 `think:false` 7.9s 返回「你好」；加 `reasoning_effort:"none"` 3.9s 返回「你好」 | 选后者（OpenAI 兼容层字段） |
| 适配器修复 | `chat_json` 新增 `reasoning_effort` 参数：本地 Ollama 传 `Some("none")`，远程 OpenAI 传 `None`（非推理模型会拒绝该参数） | `remote.mbt` |
| 空内容归因 | `content` 为空时按是否带 `reasoning` 分两种文案：带 → 「需关闭思考（reasoning_effort=none）」，不带 → 「检查 token 预算或提示词」 | `empty_content_from_thinking_model_reports_actionable_cause` |
| 环境探测脚本 | `scripts/ollama_probe.sh`：端点 → 模型 → **按适配器真实请求体**取非空 content，三步任一失败即非零退出 | 本机实跑 PASS，返回 `{\"ok\": true}` |
| 协议体实测 | 带 `response_format:json_object` + `reasoning_effort:none` 的任务解析提示词，5.1s 返回合法 JSON（`hint: sequential`） | 与 `chat_json` 请求体逐字段一致 |

**D9 为什么值得记**：这是「只看状态码」的典型误判——HTTP 层全绿，语义层全空。它同时说明**探测脚本必须复用生产请求体**：如果脚本只发一个最简 `{"model","messages"}`，就会得到 200 并宣布可用，而真实适配器仍然拿到空串。`ollama_probe.sh` 因此刻意复制 `chat_json` 的字段集，并显式断言「content 首字符不是结束引号」。

**诚实边界**：`ollama_probe.sh` 依赖本机服务与已拉取模型，**不进 CI、不进质量门禁**，只作为接入前的手工体检；`deepseek-r1:8b` 按同类 thinking 模型推断形态相同，但本轮未实测，不写成结论。前端 T025（rabbita）仍未开始，第九轮没有推进它——先把「本地模型能用」这个前置条件做扎实，T026 装配时才有可信的 `enable_llm` 路径。

**门禁证据**：`bash scripts/quality_gate.sh` G1–G8 全绿 exit 0；四目标 `moon check --deny-warn` exit 0；`moon test --target all` 227/227（js 229/229）、release 同绿；`moon fmt --check`、`moon info` 通过；覆盖率 `Total: 2102/2245`（93.6%）；`trace_matrix.sh --enforce` exit 0（closed=34 pending=4）；`escape_watch.sh` escape_count=0 / blocked_count=13 / e=0.000。

### 2026-12-14（第十轮）— US-9 前端落地：FR-001 / FR-003 从白名单转闭环

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 238（js）/ 227（其余三目标） | 新增 9 例 UI 纯函数测试（js 目标专用包） |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | **93.6%（2102/2245）** | UI 为 js-only 包，未计入 native 覆盖率分母（诚实边界） |
| 需求对齐 | **36/38 闭环，2 例白名单** | FR-001、FR-003 出白名单转 closed；剩 FR-027、SC-009（部署/分发） |
| 缺陷密度 d | 0 例新增缺陷 | 本轮为功能落地 |
| 逃逸率 e | 0 | `escape_watch.sh` e=0.000 |

**本轮判断**：前端是「呈现层」，最容易写成「看着像就行」。本轮把它当成**可测的纯函数系统**来做：`shell/ui` 不持有引擎，`apply(model, msg)` 只返回「新模型 + 待执行命令文本」，引擎事件由装配层回灌。于是 UI 的六类着色、十三态文案、待人工提示、命令下发都能在 `moon test` 里断言，不需要浏览器、不需要 DOM 快照。

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| `shell/ui/ui.mbt` | `UiModel` / `UiMsg` / `apply`：四类消息（输入、提交、引擎事件、侧栏快照）纯函数推进 | 9 例测试 |
| 六类角色着色 | 角色 → `apo-role-*` 类，样式表逐类定义（系统青/主编排蓝/业务绿/研讨黄/告警红/人工紫），测试断言六类互不相同且 CSS 确有定义 | `six_roles_map_to_distinct_css_classes` |
| 十三态文案 | UI 自己维护映射（不复用引擎私有函数，避免呈现口径绑死实现），测试断言 13 条中文文案唯一 | `task_status_text_covers_13_states_uniquely` |
| 待人工红色提示 | `AwaitHuman` 事件 → 顶部红条 + 输入区上方提示，文案取引擎原文；提交后清空以待新裁决 | `engine_events_update_stream_tasks_and_awaiting` |
| 侧栏四面板 | Agent 列表 / 任务树与状态 / 协同组 / 审计日志，内容由装配层灌入查询文本，UI 不解析人读文案 | `panels_refresh_replaces_snapshot` |
| 无载荷事件不造假 | `RegistryChanged` / `AuditAppended` 只作信号，不生成假消息（测试断言不新增行） | `payload_free_events_do_not_fabricate_lines` |
| 三点对齐 | FR-001、FR-003 从白名单移除，锚点（代码 3/6 处、用例各 2 处）自动转 closed | `trace-matrix.txt`：closed=36 / pending=2 / 缺口 0 |

**为什么 UI 不自己判断「斜杠命令 vs 任务文本」**：FR-001 的判定权在引擎的 `submit`。UI 若也判一次，就出现两套语法口径——引擎改了前缀规则，UI 还在按旧规则分流。所以 `apply` 把用户输入**原样**作为待执行命令，装配层统一交给 `@engine.submit`，UI 只负责显示「已提交」。

**诚实边界**：① UI 包 `supported_targets = "js"`，不进入 native/wasm 覆盖率分母，93.6% 这个数字**不代表 UI 被覆盖**——UI 的覆盖率证据是那 9 例行为断言，不是行覆盖率；② 本轮的 View 只做「能构造、不崩」的冒烟断言，**没有视觉验收**：配色、布局、滚动行为需要 T026 装配后在浏览器里人工确认；③ 装配入口（T026）、Pages 部署（T027）、proton 封装（T028）仍未开始，FR-027 / SC-009 继续挂白名单。

**门禁证据**：`bash scripts/quality_gate.sh` G1–G8 全绿 exit 0；四目标 `moon check --deny-warn` exit 0；`moon test --target all` 227/227（js 238/238）、release 同绿；`moon fmt --check`、`moon info` 通过；覆盖率 `Total: 2102/2245`（93.6%）；`trace_matrix.sh --enforce` exit 0（closed=36 pending=2）；`escape_watch.sh` escape_count=0 / blocked_count=14 / e=0.000。

### 2026-12-14（第十一轮）— US-9 装配入口打通：两个「假绿」被浏览器推翻

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 242（js）/ 231（其余三目标） | 新增 4 例（词表注入 2 + 词表兜底 2），改 2 例（边界收终态） |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | **93.7%（2159/2305）** | 新增源码 60 行（装配层 js-only + 引擎词表/兜底） |
| 需求对齐 | 36/38 闭环，2 例白名单 | T026 转 `[x]`；FR-027、SC-009 仍白名单 |
| 缺陷密度 d | 2 例新缺陷（D10、D11） | 均在浏览器真实运行中暴露，门禁未拦住 |
| 逃逸率 e | 0 | 属开发期发现，未上线，故不进逃逸通道 |

**本轮判断**：T026 装配层第一次把引擎放进真实浏览器跑，`moon check` 全绿、页面首屏漂亮，但**任务一提交就露出两处假绿**——这正是「单元测试绿 ≠ 系统可用」的教科书样本。两处都不在类型系统能管的地方：一处是 FFI 返回值越界，一处是语义契约错配。

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 装配层落地 | `shell/app`（引擎槽位 + 命令执行 + 侧栏快照 + `SyncTransport` + rabbita `update`/`mount`）、`cmd/main`、`assets/index.html`、`scripts/build_web.sh` | `moon build --target js --release` → `dist/main.js` 1.44 MB，`python -m http.server 8787` 首屏通过 |
| 首屏真实渲染 | 标题「APO 编排台」、系统就绪/恢复/LLM/接入两 Agent 共 5 条消息、输入框 + 提交、右侧四面板（Agent 列表 / 任务树 / 协同组 / 审计链 4 条校验通过） | 内置浏览器 AX + 截图 |
| **D11** 同步桥接元组失效 | `http_post_json_sync` 返回 `(Bool, String)`，JS 宿主里解构出 `undefined` → `!ok` 恒真 → **每次 LLM 调用都被判"不可用"，静默降级到规则**；而网络面板显示 `POST 200`（此前还记录过 `OPTIONS 200`），极易误判为"链路正常" | 控制台实证：`LLM 同步请求失败…｜响应=undefined` |
| D11 修法 | extern 改单字符串协议：`"1\n"+响应体` / `"0\n"+原因`，失败原因原样进 `LlmError::Unreachable` 文案；顺带把 HTTP 状态码带进错误串 | `shell/js/js.mbt`、`shell/app/transport.mbt`；修完提示从「已自动降级」变为「LLM 解析：本地 Ollama（qwen3:8b）」 |
| **D10** LLM 语义路由缺失 | 修完 D11 后 LLM 真生效，却解析出**自造能力标签**（方案设计 / 技术分析 / 文档编写），注册表里是「撰写技术方案 / 撰写评审文档」→ 边界判「以下能力暂无在线 Agent」，任务直接拒收 —— 比降级更糟：模型能用，任务跑不起来 | 浏览器消息流实证 |
| D10 修法（一）词表注入 | `LlmAdapter` 新增 `parse_task_with_vocab`；OpenAI/Ollama 把注册表能力词表写进提示词（"必须逐项从中选择，不得新造"），`LlmChain` 逐级透传，Mock/Rule 忽略词表 | `wb_parse_task_with_vocab_injects_registry_vocabulary`（抓包断言提示词含词表）、`wb_parse_task_with_vocab_empty_vocabulary_keeps_plain_prompt` |
| D10 修法（二）规则兜底 | 模型仍给出词表外标签时，用规则分解重试一次，命中即继续执行并如实写「（LLM 能力标签未命中已注册能力，已回退规则解析）」 | `llm_vocab_miss_falls_back_to_rule_breakdown`、`llm_vocab_hit_runs_without_fallback_note` |
| **D6 收口** 拒绝留孤儿 | 边界拒绝（空注册表 / 能力缺口）时根任务已建却停 INIT，任务树里越堆越多"无状态任务"。先补规范（spec.md Edge 两条），再显式收终态 `ABORTED` + `TASK_REJECT` 审计 + `TaskStatusChanged`/`AuditAppended` 事件 | `/task task-21` 实测返回「[已中止]」；`execute_task_text_empty_registry_shows_boundary_prompt`、`execute_task_text_capability_gap_and_ready` 改断言 |
| 端到端三链路 | ① 顺序拓扑：受理 → 两 Agent 虚拟执行 → 聚合交付；② 交叉校验：拓扑 `|`、协同组 g-1 建组 → 2 轮 → 已收敛（异议 0）→ `[共识]` 聚合；③ 语义路由：任务「对两个模块的技术方案做交叉评审，指出分歧并汇总」由 qwen3:8b 自行判为 CrossCheck | 浏览器消息流 + 侧栏协同组面板 |

**为什么 D11 必须记一笔**：它是典型的**跨界返回值假设**——MoonBit 侧写 `(Bool, String)`，JS 侧返回 `[bool, string]`，看起来天经地义，实际桥接层解构失败却不报错，只是把 `undefined` 当 `false` 用。悲观默认值把"失败"伪装成"正常降级"，于是系统**功能全在、能力全丢**，日志里还写着"降级适配器"这种听起来很合理的话。教训：跨语言边界要断言"成功路径真的拿到数据"，而不是只看有没有崩。

**D10 的架构含义**：LLM 一旦接入，能力标签就变成两套词汇表之间的翻译问题——模型说的是"方案设计"，注册表说的是"撰写技术方案"。不把注册表词表喂给模型，语义路由就退化成"模型自说自话 + 边界全员拒收"。而词表注入之外还必须留规则兜底，因为提示词约束永远只是概率性的，**不能把可用性押在模型听话上**。

**诚实边界**：① `SyncTransport` 用同步 `XMLHttpRequest`，请求期间阻塞主线程（qwen3:8b 实测 4–5s/次），V1 单用户本地演示可接受，改异步需引擎侧支持异步适配器，已登记待办；② `dist/` 为构建产物，是否入库需 `.gitignore` 决议；③ 视觉验收仅覆盖首屏与消息流配色（截图 + AX），滚动、窄屏、长文本折行未系统验证；④ T027（Pages 部署）、T028（proton 封装）未开始，FR-027 / SC-009 继续挂白名单；⑤ 浏览器验收期间本机 Ollama 曾停止服务，表现为 `ERR_CONNECTION_REFUSED` → 正确降级；恢复服务后同一请求即走 LLM，说明降级链与恢复路径都真实可用。

**门禁证据**：`bash scripts/quality_gate.sh` G1–G8 全绿 exit 0；四目标 `moon check --deny-warn` 0 error / 0 warning；`moon test --target all` 231/231（js 242/242）、release 同绿；`moon fmt --check`、`moon info` 通过；覆盖率 `Total: 2159/2305`（93.7%）；`trace_matrix.sh --enforce` exit 0（closed=36 pending=2，缺口 0）；`escape_watch.sh` escape_count=0 / blocked_count=14 / e=0.000。
### 2026-12-14（第十二轮）— 分发链：Pages 发布打通，桌面端只给「可验证的那一半」

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 242（js）/ 231（其余三目标） | 无新增用例（分发链属脚本/配置，不属被测代码） |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.7%（2159/2305） | 无变化：本轮未改 MoonBit 源码 |
| 需求对齐 | 36/38 闭环，2 例白名单 | T027 转 `[x]`；FR-027 / SC-009 仍白名单（桌面产物未生成） |
| 缺陷密度 d | 0 例新增缺陷 | 反向验证发现 1 处「断言太弱」隐患，已在设计阶段避免 |
| 逃逸率 e | 0 | `escape_watch.sh` e=0.000 |

**本轮判断**：分发链最容易做成「配置文件写了就算完成」。本轮给自己定了条硬线：**没跑过的路径不许写成已支持**。于是 T027 真正跑通（构建脚本、产物体检、artifact 直传、deploy），T028 只落装配脚本与文档，并在脚本里让「缺工具链」以 exit 3 明确失败——不产假桌面包，也不把 T028 勾上。

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| Pages 工作流 | `pages-deploy.yml` 从占位改为实名链路：checkout → setup-moonbit → `bash scripts/build_web.sh` → 产物体检 → `upload-pages-artifact` → `deploy-pages`；`permissions`（pages/id-token）与 `concurrency: pages` 齐备 | YAML 解析通过（jobs=build/deploy，步骤顺序符合预期） |
| 单一构建源 | CI 不写第二套构建命令，直接调本地同一个 `build_web.sh`；`.nojekyll` 也由该脚本产出 | 本地 `bash scripts/build_web.sh` 产出 1,440,287 bytes |
| 产物断言收口 | 新增 `scripts/check_pages_bundle.sh`：index.html 必须引用 `./main.js`；main.js 必须含 IndexedDB / 同步 XHR / 样式注入三类胶水；体积下限 200KB | 正向：`✓ Pages 产物完整`；反向：临时目录塞 20 字节 stub → `✗ main.js 缺少 IndexedDB 胶水`，exit 1 |
| 反向验证的意义 | 「空壳产物」是分发链最典型的假绿：页面能开、引擎跑不起来，线上才发现。断言必须在 CI 之前就把这种产物拦下 | 见上反向实测 |
| proton 装配脚本 | `scripts/proton/package.sh`：先跑 Pages 产物体检，再装配 `build/proton/{assets,proton.json}`；`--build` 才尝试调 `proton package` | 实跑：装配 3 个文件成功（main.js 1,440,287 bytes）；`--build` → `✗ 未找到 proton 工具链…` exit 3 |
| 产物目录治理 | `.gitignore` 增补 `dist/`、`build/`；构建产物不入库，仓库只留源码与脚本 | `.gitignore` 末两行 |
| 白名单理由更新 | FR-027 / SC-009 的白名单说明改为「Pages 已就绪、桌面产物未验证」，白名单不再是「尚未开始」的笼统话 | `trace_matrix.sh --enforce` exit 0，closed=36 pending=2 |

**为什么 T028 不勾选**：装配脚本能跑，但它只证明「输入能装好」，不证明「桌面窗口能起来、IndexedDB 能持久化、LLM 能访问」。`--build` 分支在本机无工具链，任何「已支持桌面端」的表述都是无证据断言。`scripts/proton/README.md` 因此把状态写成三档：✅ 装配可用 / ❌ 产物未生成 / ⚠️ `proton.json` 字段未与真实 schema 对齐。**下一步只需在一台装了 proton 的机器上跑一次 `--build` 并人工点一遍，就能把 T028 收口。**

**Pages 的诚实边界**：GitHub Pages 是 https 源，浏览器会拦截它向 `http://localhost:11434` 的请求（mixed content）。所以**线上页面默认走规则解析，LLM 不可用提示会正常出现**——这不是缺陷，是协议层约束；要接本机模型，用本地 `http://localhost:8787` 起服务。这条已写进工作流注释与 README，避免上线后被当成 bug 报。

**门禁证据**：`bash scripts/quality_gate.sh` G1–G8 全绿 exit 0；四目标 `moon check --deny-warn` 0 error / 0 warning；`moon test --target all` 231/231（js 242/242）、release 同绿；`moon fmt --check`、`moon info` 通过；覆盖率 `Total: 2159/2305`（93.7%）；`trace_matrix.sh --enforce` exit 0（closed=36 pending=2）；`escape_watch.sh` escape_count=0 / blocked_count=14 / e=0.000。
### 2026-12-14（第十三轮）— Edge 清单自己也需要门禁：T030 反成「矩阵而非用例」，T029 收口

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 242（js）/ 231（其余三目标） | 无新增用例：取证结论是 10 条 Edge 已被既有用例覆盖，再写同义用例只抬高维护成本 |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.7%（2159/2305） | 无变化：本轮未改 MoonBit 源码，只加脚本与文档 |
| Edge 覆盖 | 10/10 条有用例对应 | 由新门禁 G9 机器校验（行数一致 + 用例名真实存在） |
| 需求对齐 | 36/38 闭环，2 例白名单 | 不变（FR-027 / SC-009 待桌面产物） |
| 缺陷密度 d | 0 例新增缺陷 | 反向验证抓到 1 处脚本自身误报（`--include` 漏掉 `*_wbtest.mbt`），已修 |
| 逃逸率 e | 0 | 无新增逃逸 |

**本轮判断**：T030 的任务名是「Edge Cases 逐项加固复核」，最容易的交付方式是新建 `core/engine/edge_test.mbt` 再抄 10 个同义用例——**那是把用例数量当质量**。取证先做：逐条比对既有用例，10 条全部已有对应断言（重复注册在 `registry_test` / `credential_test`，全员离线与执行中卸载在 `commands_human_test`，审计分页在 `audit_test` + `cmd_guard_test`，LLM 非法输出在 `llm_test` / `remote_wbtest`，页面关闭恢复在 `persist_test`，重放在 `admission_wbtest`，边界收终态与词表回退在 `engine_test` / `config_test`）。真正缺的不是用例，**是「清单与用例之间的绑定」——没人保证下一条新 Edge 会有人守**。于是本轮把规范清单变成可执行门禁。

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| Edge 清单取证 | spec.md 10 条 Edge 逐条定位到既有用例，10/10 命中；其中「全员离线」与「执行中卸载」由同一集成用例覆盖（同一场景的两面） | `TESTING.md §4.2` 矩阵 10 行 |
| 矩阵落文档 | 新增 §4.2「Edge Cases 覆盖矩阵」：`EDGE-MATRIX` 标记区内一张表，列 Edge 场景 / 用例 / 层级 | 标记区可被脚本稳定解析 |
| 防腐化脚本 | `scripts/check_edge_matrix.sh` 三重校验：spec 条目数 == 矩阵行数；矩阵反引号内的用例名须是「小写标识符」形态；每个名字须真实存在于 `*test.mbt`（`_test` 与 `_wbtest` 都算） | 正向 `✓ Edge Cases 矩阵与 spec 对齐、且每个用例真实存在`；spec 10 条 / 矩阵 10 行 / 引用 9 个用例（第 5、6 行共用） |
| 反向实测 A | 把某行用例名改成 `..._renamed` → `✗ 矩阵引用的用例在仓库里不存在` exit 1 | 证明「改名即红」，表格不会烂成注释 |
| 反向实测 B | spec.md 临时插一条无人守的 Edge → `✗ Edge 条数与矩阵行数不一致：spec=11 矩阵=10` exit 1 | 证明「新增 Edge 必须同时补矩阵」 |
| 脚本自身缺陷 | 首版只 glob `*_test.mbt`，把 `admission_wbtest.mbt` 里的重放用例误判为不存在；改为 `*test.mbt`；另把 `TASK_REJECT` 这类常量反引号误报用「小写开头」过滤 | 修后 10/10 全部命中，0 误报 |
| 门禁接线 | `quality_gate.sh` 新增 G9（紧跟 G8），CI `traceability` job 增加 `edge-case matrix (enforce)` 步骤 | `gate exit=0`，G9 行输出 ✓；CI 与本地同源 |
| T029 fmt 收口 | `moon fmt` 幂等（0 改动）、`moon info` no work to do | 两次 exit 0 |
| T029 接口基线 | 本仓 61 个包（不含 `.repos` 依赖），57 份 `pkg.generated.mbti` **内容哈希前后完全一致（0 diff）** | `_build/mbti-before.txt` 与 `_build/mbti-after.txt` 逐行比对无差异 |
| T029 跨后端 | `moon info --target all` exit 0：无后端矛盾，只把 4 个 js-only 包的接口增量列出来 | 缺 `.mbti` 的恰是 `cmd/main`、`shell/app`、`shell/js`、`shell/ui`，四者均 `supported_targets = "js"`；工具链规则是「canonical 后端 = 模块 preferred-backend(native)」，js-only 包本就不产出 canonical `.mbti` |

**诚实边界**（这一轮尤其要写清楚）：

1. **矩阵不证明断言强度**。它只回答「这条 Edge 有用例、且用例名还在」。用例是否真断言了关键行为，仍靠 code review 与覆盖率，矩阵替代不了。反过来，它能挡住另一类更常见的腐化：规范悄悄多了一条、或用例被重构改名后没人回头改文档。
2. **共用用例是债不是错**。第 5、6 行指向同一用例（`all_offline_discussion_escalates_instead_of_hanging`），因为「全员离线」与「执行中卸载全员」在生产路径上是同一入口的两面。将来该用例若被拆分，矩阵要跟着改一行——这是预期成本。
3. **57/61 不是遗漏**。js-only 的 4 个包没有 canonical `.mbti`，是 `moon info` 的既定语义（`--target` 只做差异对照、不改变写入后端），不是门禁缺口；G6 在 CI 里比对 `git diff` 仍能保证已有 57 份接口文件不被悄悄改动。
4. **T030 未新建 `core/engine/edge_test.mbt`**。tasks.md 原写该路径，实际交付改为「矩阵 + 校验脚本」，已在任务行注明变更理由——比留一个只有同义用例的文件更有价值。

**门禁证据**：`bash scripts/quality_gate.sh` G1–G9 全绿 exit 0；`moon check --target native --deny-warn` 0 error / 0 warning，四目标 check 通过；`moon test --target all` 231/231（js 242/242）、`--release` 同绿；`moon fmt --check`、`moon info` 通过（`.mbti` 0 diff）；覆盖率 `Total: 2159/2305`（93.7%，≥ 90% 告警线）；`trace_matrix.sh --enforce` exit 0（closed=36 untested=0 orphaned=0 missing=0 pending=2）；G9 `check_edge_matrix.sh --enforce` exit 0（spec 10 条 = 矩阵 10 行，引用用例全部存在）。
### 2026-12-14（第十四轮）— 工具链不是「找到就行」：装完必须跑出一条真产物

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 242（js）/ 231（其余三目标） | 无变化：本轮不改被测代码 |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.7%（2159/2305） | 无变化 |
| 需求对齐 | 36/38 闭环，2 例白名单 | 白名单理由改写：从「缺工具链」→「缺 native 入口」 |
| 缺陷密度 d | 0 例新增缺陷 | 但发现 1 处「文档与事实不符」：包里写的是 `proton package --project`，真实 CLI 是 `proton_cli package` |
| 逃逸率 e | 0 | 无新增逃逸 |

**本轮判断**：上一轮 `--build` 以 exit 3 失败，理由是「没工具链」。这次把工具链装上了——但装上工具链不等于 T028 完成，也不等于可以改白名单。判据只有一条：**能不能跑出一条真产物**。

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 定位工具链 | 注册表里没有 `protoneer`；真实入口是 `moonbit-community/proton`（运行时绑定 0.11.5）+ `moonbit-community/proton_cli`（开发 CLI） | `moon search proton` / `moon view moonbit-community/proton_cli` |
| 安装 | `moon install moonbit-community/proton_cli@0.11.5` 成功，落在 `~/.moon/bin/proton_cli.exe` | `proton_cli 0.11.5` |
| 首次 doctor 是红的 | 运行时已就位，但 `cef_process.exe` 缺失 → 1 error | `<user>\.proton\subprocesses\win32-x64\0.11.5\…` 不存在 |
| 补齐运行时 | `proton_cli setup`：编译并安装 CEF 子进程 | 再次 `doctor` → `0 errors, 0 warnings, 3 passed`（exit 0） |
| 冒烟：真产物 | 临时目录 `proton_cli new hello-proton --template minimal` → `build -- --release` → `_build/native/release/build/app/app.exe`；`package --dry-run` 给出计划（formats: app, zip） | 三步全 exit 0，全程在本机真实执行 |
| 工程结构取证 | 最小工程只有 4 个文件：`moon.mod`（依赖 `moonbit-community/proton@0.11.5` + `moonbitlang/async`）、`proton.project.json`（identifier / backend.package / package）、`app/moon.pkg`（`supported_targets = "native"`、executable）、`app/main.mbt`（`@proton.html(...)` + `load_config()`） | 这正是本仓库缺的东西 |
| 脚本纠错 | `scripts/proton/package.sh` 原来探测 `proton` / `protoneer` 并调用 `proton package --project`——两个名字都不存在，等于「写了但跑不到」；改为优先 `proton_cli`、先跑 `doctor`、`--build` 缺工程时 exit 4 | 两条分支实测：暂存 exit 0（doctor 全绿随行打印）；`--build` exit 4 |
| 删掉假配置 | 原 `build/proton/proton.json` 是我们自造的字段（entry / window），与真实 `proton.project.json` schema 无关，容易让人误以为「配置已就绪」 | 已移除，README 写清三样缺失 |

**诚实边界**：工具链好用了，但**本仓库还不是 Proton 工程**——没有 native 入口包，所以没有窗口、没有 IndexedDB 落盘、没有 LLM 出网可验证。T028 保持未勾选，FR-027 / SC-009 仍在白名单，只是理由换成了准确的那一条。下一步不是「再装点什么」，而是写 `desktop/app`（native 入口加载 `build/proton/assets`）+ 根 `proton.project.json`，然后跑一次 `proton_cli build` 与人工点验。

**门禁证据**：`moon test --target all` 231/231（js 242/242）；覆盖率 `Total: 2159/2305`（93.7%）；`trace_matrix.sh --enforce` exit 0（closed=36 pending=2，白名单理由已更新）；`proton_cli doctor` exit 0。

### 2026-12-14（第十五轮）— 桌面端不是「能出 exe」，是「窗口里能跑完一次编排」

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 242（js）/ 231（其余三目标） | 无变化：本轮只加启动探测与守卫，未新增被测纯函数 |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.5%（2159/2310） | −0.2pp：`shell/js` 的 extern 胶水与 `bootstrap` 探测行不可被单元测试覆盖 |
| 需求对齐 | 36/38 闭环，2 例白名单 | FR-027 / SC-009 仍 pending，但理由从「缺工程」改为「GUI 只能由脚本级验收，未进 G1–G9 自动化」 |
| 缺陷密度 d | 3 例新缺陷（D12/D13/D14） | 全部在「真窗口里点一次」时才暴露，静态检查与 231 条测试全绿时完全不可见 |
| 逃逸率 e | 0 | 都在交付前被人工+脚本验收抓住 |

**本轮判断**：T028 的判据不是「`proton_cli build` 退出码 0」，而是**在打包出来的窗口里提交一条任务、走完编排、关掉进程再打开能看到上次的账**。按这条判据，本轮抓到 3 个缺陷。

| 缺陷 | 现象（真窗口实测） | 根因 | 处置 |
| --- | --- | --- | --- |
| D12 | 打包应用提交任务后界面永久卡死，CDP 也读不到 DOM；`/api/ps` 空、CPU 空转 | Chromium 的 Local Network Access 检查拦住「`https://proton.localhost` → `http://localhost:11434`」。带 UI 的浏览器会弹授权框，CEF 里无人确认 → 请求永久悬停；引擎侧是同步 XHR → 渲染进程整块卡住 | 启动脚本 `scripts/proton/run_desktop.ps1` 带 `--disable-features=LocalNetworkAccessChecks`；实测同一条 fetch 由「悬停」变 `200 / 312ms`，任务跑出 task-3 并显示「LLM 解析：本地 Ollama（qwen3:8b）」 |
| D13 | 关掉开关是「卡死」，但双击启动的人不该被罚 | 同上 | `shell/js` 加 `probe_network`（启动 3s 超时探测）+ `http_post_json_sync` 前置守卫：探测判不可达就直接返回失败，降级规则模式。实测无开关启动提交任务**不再卡死**，秒回「以下能力暂无在线 Agent」 |
| D14 | 页面刷新能恢复，进程重启后恢复成「注册表 0 项｜审计链 1 条」 | Proton 只在应用拥有单实例路由时才把浏览器数据目录指到 `<UserData>/browser`（`resolve_browser_data_dir` 的 `instance_identifier is Some` 守卫）；否则给原生临时 profile | `desktop/app/main.mbt` 加 `app.single_instance(enabled=true)`；重启后实测恢复「注册表 2 项｜任务 2 条｜审计链 13 条」（SC-007 在桌面端成立） |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 建 Proton 工程 | `desktop/app/main.mbt`（`@proton.asset("dist/index.html")`）+ `desktop/app/moon.pkg`（native/executable）+ 根 `proton.project.json`（identifier `walkzzz.apo`） | `moon check --target native --deny-warn` exit 0；`proton_cli doctor` 4 passed |
| 出真产物 | `bash scripts/proton/package.sh --release` | `desktop-dist/apo/apo.exe`（2.7MB，自带 `libcef.dll`）+ `desktop-dist/apo.zip`（196MB） |
| 入口路径踩坑 | 曾把入口写成 `desktop/assets/index.html`，打包后资源里只有 `Resources/dist/`，打包应用取不到入口 | 改为 `dist/index.html`（dev 与打包两处同一相对路径），删除 `desktop/assets`、`build/proton` |
| 自动化验收 | 新增 `scripts/proton/desktop_smoke.ps1`：CDP 连页面 → 读首屏/持久层 → 原生 setter 赋值 + `Event('input')` → 点提交 → 另开连接轮询至任务落账；退出码 0 完成 / 3 能力缺口 / 4 超时 | 打包应用三条路径实测：完成（exit 0）、能力缺口（exit 3）、无开关不卡死（exit 3） |
| 启动脚本 | `scripts/proton/run_desktop.ps1 [-DebugPort]`：默认带 LNA 开关启动，`-NoLocalLlm` 可关闭 | 实跑输出 `启动：… apo.exe --disable-features=LocalNetworkAccessChecks --remote-debugging-port=9232` |
| 打包产物不入库 | `.gitignore` 增 `desktop-dist/`（200MB 级，可重新生成） | — |

**诚实边界**：

1. 桌面端 LLM 依赖 `--disable-features=LocalNetworkAccessChecks`，这是 Chromium 侧行为，仓库内无法用配置取代；不带的场景已保证「不卡死、降级可用」，但语义路由会退化。真正的解法是把 `@llm.HttpTransport` 换成原生 HTTP（异步适配器），属于下一轮议题，已写进 TESTING §8。
2. `desktop_smoke.ps1` 走 `--remote-debugging-port` 调试端口，属验收手段而非生产启动方式；是否把它写进对外 README 由用户拍板（本轮只写进 `scripts/proton/README.md`）。
3. 关闭/重启用的是 `Stop-Process`（非优雅退出），本轮 SC-007 证据正是在这种最不利条件下取得的；优雅退出未单独验证。
4. FR-027 / SC-009 仍未进 G1–G9：GUI 无法在 CI 里无人值守跑，`trace_matrix.sh` 保持 2 例白名单，但理由已改为准确的那条。

**门禁证据**：`moon test --target all` 231/231（js 242/242）、release 同绿；覆盖率 `Total: 2159/2310`（93.5%，≥90% 告警线）；`moon fmt --check` 幂等；`moon info` 后 `.mbti` 无功能性变化；`trace_matrix.sh --enforce` exit 0（closed=36 untested=0 orphaned=0 missing=0 pending=2）；`check_edge_matrix.sh --enforce` exit 0；`bash scripts/quality_gate.sh` 全绿 exit 0。
### 2026-12-14（第十六轮）— US-9 收尾：判据不是「点过一遍」，是「脚本每次都能重跑出同一组断言」

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 242（js）/ 231（其余三目标） | 无变化：本轮只读契约与真实页面，未新增被测纯函数 |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.5%（2159/2310） | 持平 |
| 需求对齐 | 36/38 闭环，2 例白名单 | FR-027 / SC-009 仍 pending，理由不变 |
| 缺陷密度 d | 产品缺陷 0；验收脚本缺陷 2（D15/D16） | 两个都出在「驱动真实页面」这一层，产品侧没有新问题 |
| 逃逸率 e | 0 | 本轮新断言全部先取原文、再写断言，未出现「先写断言再让实现去凑」 |

**本轮判断**：T034 的判据不是「人点过一遍都正常」，而是**同一个脚本每次能重跑出同一组断言**。所以本轮把每条断言都建立在实测输出原文上，任务 id 从告警里动态抓（`HUMAN_REQUEST：任务 (task-\d+)`），不硬编码 `task-1`。

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D15 | `-All` 探针全部超时，读到的 DOM 是「我们正在同步你的浏览数据」 | `Invoke-RestMethod` 把 `/json/list` 的 JSON 数组当作**单个**管道对象返回，`$list \| Where-Object {…}` 的过滤条件恒真，于是连到了 `edge://sync-confirmation-dialog/` 这个 target | 先落到变量再 `Where-Object`，并在脚本里写明原因（这是 PowerShell 里会反复踩的坑） |
| D16 | 断言「已提交」，实际页面读到旧模型：输入框空着、点提交无效 | 框架的 `input` 处理是异步的，同一次 `Runtime.evaluate` 里「赋值 + dispatchEvent + click」读的是旧状态 | 拆两步：set+dispatch → 停 250ms → 单独 click（fire-and-forget，避免同步 XHR 卡渲染进程）；同一修法同步进 `scripts/proton/desktop_smoke.ps1` |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| T031 README | 8 节：环境要求 / 三分钟跑起来 / 16 命令表 / 三条演示路径 / G1–G9 / 部署 / 目录 / 已知边界 | 命令表逐条对照 `core/engine/engine.mbt` 的 `help_event()` 原文；写明 `moon run cmd/main --target js` **不可用**（`ReferenceError: document is not defined`，`cmd/main` 是浏览器入口），本地开发走 `build_web.sh` + 静态服务器 |
| T032 四目标构建 | `check --deny-warn` 与 `build` 各四条 exit 0 | `_build\t032-check-<target>.log`、`_build\t032-build-<target>.log` |
| T032 测试矩阵 | `test --target all`：wasm/wasm-gc/native 各 231/231、js 242/242；`--release` 同绿；`--enable-coverage` 231/231 | `moon coverage report -f summary` → `Total: 2159/2310` |
| T033 部署 | `dist/index.html` 439 B + `dist/main.js` 1,440,940 B + `.nojekyll`；`check_pages_bundle.sh` exit 0 | 静态服务器 8790 下 `/` 与 `/main.js` 均 200 且字节数一致；title `APO 编排台`、`#app`、`<script type=module src=./main.js>` |
| T034 UI 逐故事 | 新增 `scripts\ui_story_check.ps1`（CDP，四模式 `-Do/-All/-Tamper/-ClearIdb`）；`-All` **16/16 通过** | 编排闭环 `任务已受理→任务完成→聚合交付`；示例 Agent `doc-agent`+`model-agent`；`LLM 解析：本地 Ollama（qwen3:8b）`；注册/卸载/系统状态；`任务不存在：task-999`；高风险 `HUMAN_REQUEST`→`[等待人工]`→`/approve` 放行完成；`/audit 3` 校验通过 + reload 后 `已从持久层恢复`；命令表 16 条 + 六类角色着色齐 |
| T034 篡改拒绝 | `-Tamper`：改 IDB 审计快照 `subject_id` 后重载 → `审计链校验失败——断裂点 #93（记录哈希不匹配（内容被篡改））：持久层数据可能被篡改，已放弃恢复`，exit 0 | `-ClearIdb` 回到 `校验：通过` 干净态，供下一轮复跑 |
| 判据纠偏 | 高风险挂起的触发条件是**任务文本含「高风险」**，不是能力标签 | 只写「删除生产库」会正常执行完成（曾被当作缺陷）；`高风险删除生产库` 才进 `HUMAN_REQUEST`。这一条已按单测 `high_risk_task_holds_then_approve_executes` 对齐 |

**诚实边界**：

1. US-2「心跳离线」只验到 `/status` 在线态，离线场景（Agent 超时被摘除）没有在 GUI 造出来——它需要 `DemoBehavior::Timeout` 的 Agent 与等待窗口，属编排层行为，现有单测已覆盖。
2. US-3「重试」只验了越界守卫（`任务不存在：task-999`），中断态 `/retry` 成功路径未在 GUI 验；原因同上，需要先造出可重试中断态。
3. 研讨冲突 → 上报/升级这条路在 GUI 未验：需把 `install_demo_team` 的行为枚举改成 `DemoBehavior::Conflict` 再重编，属改代码而非点验，本轮未纳入（单测覆盖）。
4. GitHub Pages 线上发布仍未验证：仓库 0 提交，CI 未触发；T033 只到「本地静态服务可访问」。

**门禁证据**：`bash scripts/quality_gate.sh` 全绿 exit 0 —— G1 fmt 幂等、G2 native check `--deny-warn` 归零、G3 四目标 check、G4 `test --target all` 231/231（js 242/242）、G5 release 同绿、G6 `moon info`、G7 覆盖率 93.5% ≥ 90%、G8 `trace_matrix.sh --enforce` exit 0（closed=36 untested=0 orphaned=0 missing=0 pending=2）、G9 `check_edge_matrix.sh --enforce` exit 0。

### 2026-12-14（第十七轮）— 边界不是「写进诚实边界」就完事：得让它能被一个脚本重跑

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 242（js）/ 231（其余三目标） | 无变化：演示开关是装配层分流，不改被测纯函数 |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.5%（2159/2310） | 持平 |
| 需求对齐 | 36/38 闭环，2 例白名单 | 不变；但 SC-007 的「中断态可恢复」这轮拿到了 GUI 证据（恢复提示明确写「其中 1 条标记为可重试中断态」） |
| 缺陷密度 d | 产品缺陷 0；断言缺陷 2（D17 等待太短、D18 假红） | 都在验收脚本里，产品行为没有变化 |
| 逃逸率 e | 0 | — |

**本轮判断**：上一轮把三条路径写进「诚实边界」，理由都是「要改 `install_demo_team` 的行为枚举再重编，属改代码而非点验」。这个理由本身没错，但它把**可验证性**留在了代码里。这一轮把它挪到装配层：`?demo=timeout` / `?demo=conflict` 打开就是那条路径，关掉就回到正常——于是三条边界变成可重跑断言。

| 决策 | 做法 | 为什么不放进命令表 |
| --- | --- | --- |
| 演示开关走 URL 参数 | `shell/js.demo_mode()` 读 `?demo=`，`app.bootstrap` 解析后先 `/unload` 旧团队、再按新模式 `install_demo_team` | 加进 16 条斜杠命令等于承认「用户可以命令一个 Agent 假装超时」，那是把验收手段写进产品语义；URL 参数天然是「我这次打开页面就想看这条路径」 |
| 切模式必须先卸载 | 注册表里存的是凭证 + 能力，**不存 runner 行为**；不卸载就会沿用恢复出来的旧 runner | 实测反证：不卸载时页面提示「已切到超时」，任务却正常完成 |
| 开关必须自报家门 | 首屏多一条 `演示模式：示例 Agent 已切到「超时/冲突」——这是行为注入，只用于验收上报链路，不是业务能力` | 避免截图/演示时被误读成产品能力 |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 新增 `-Edge` 模式 | `ui_story_check.ps1 -Edge` 自动开/复用三张页面（`?demo=timeout`、`?demo=conflict`、正常页），串联 10 条断言，一次 **10/10 通过** | 见下各行 |
| 超时上报 | `Agent 执行失败：doc-agent——超时：示例 Agent 模拟超时：文档Agent` → `协同失败：……已逐级上报，等待人工介入（/approve <task-id> 批准，/retry <task-id> 重试）` → 任务树 `[等待人工]` | Edge-2 / Edge-3 |
| 中断态重试 | `/retry task-N` → `任务重试：task-N——以原请求重新提交（新任务）`；在超时模式下重试会再次失败（符合预期），换正常页面重试已中止任务则真的跑完并出 `【交付物】` | Edge-4 / Edge-9 / Edge-10 |
| 研讨不收敛 → 升级 | 冲突模式 + `整理并交叉评审季度报告` → 10 轮 `[研讨]…不同意该方案：…` → `协同组 g-1 达到轮次上限 10 未收敛——已逐级上报` | Edge-6 |
| 全员离线保护 | 等待人工态下把两个 Agent 都 `/unload` 再 `/approve` → `研讨组全员离线（doc-agent,model-agent）：按失败上报处理，不挂死等待` | Edge-7 |
| 离线边界 | 注册表为空时提交任务 → `注册表为空：请先注册 Agent（提供能力标签），再提交任务` | Edge-8 |
| 恢复态可见 | 重开页面提示 `已从持久层恢复：注册表 0 项｜任务 10 条（其中 1 条标记为可重试中断态）｜审计链 92 条…` | 段落 C 前置 |

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D18 | 回归跑 `-All` 时 US-7 首屏断言变红：期望「LLM：已接入本地 Ollama」，实际「LLM：已按既有配置接入（远程/本地降级链）」 | 断言把「首次装配」的文案当成了唯一文案；profile 里已有配置时走的是另一条分支（本来就是对的） | `Assert-Story` 支持 `re:` 前缀正则断言，这条改为 `re:LLM：(已接入本地 Ollama|已按既有配置接入)`——**假红和假绿一样要修** |
| D17 | 探索模式 `-Do` 提交后经常读到「只有我发的那句、没有回复」 | 固定 `Start-Sleep 3` 对同步 XHR 的本地模型调用（4–5s/次）太短，命令还没回来就读了 DOM | 加 `-DoWait`（默认 3，边界场景传 12），并把「等多久」显式交给调用方，而不是藏在函数里 |

**诚实边界**：

1. 演示开关是**验收设施**，不进 G1–G9：它需要「静态服务器 + 调试端口浏览器」两件外部前提，CI 里仍跑不了；FR-027 / SC-009 的白名单理由因此不撤回。
2. 超时是**注入的行为**，不是真的等 30 秒超时；真超时依赖执行器的计时窗口，本轮未改计时器。
3. 「心跳离线」在本仓库没有独立的心跳计时器，能验到的是它的语义等价物：`/unload` 后能力缺口拒绝 + 研讨组全员离线时「按失败上报、不挂死」。真正的周期心跳属下一轮议题。
4. `-Edge` 依赖历史任务的存在（段落 C 要在恢复的任务树里找已中止任务）；空库首跑会在 Edge-9/Edge-10 报缺口而非假绿。

**门禁证据**：`bash scripts/quality_gate.sh` 全绿 exit 0 —— G1 fmt 幂等、G2 native check `--deny-warn` 归零、G3 四目标 check、G4 `test --target all` 231/231（js 242/242）、G5 release 同绿、G6 `moon info`（`shell/js` 新增 `demo_mode` 已生成接口）、G7 覆盖率 93.5%、G8 `trace_matrix.sh --enforce` 与 G9 `check_edge_matrix.sh --enforce` 均 exit 0。


### 2026-12-14（第十八轮）— 心跳：从「语义等价物」做成判定，顺带被自己的验收脚本骗了两次

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 246（js）/ 235（其余三目标） | +4：`core/engine/heartbeat_test.mbt` |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.1%（较上轮 -0.4pt） | 分母随新增代码变大，绝对值仍在告警线之上 |
| 需求对齐 | 36/38 闭环，2 例白名单 | 不变；SC-007 的「离线可判定」这轮从语义等价物升为真判定 |
| 缺陷密度 d | 产品缺陷 0；断言缺陷 2（D19 复活入口错、D20 复用页面假绿） | 都出在验收侧 |
| 逃逸率 e | 0 | — |

**本轮判断**：上一轮把「心跳只有语义等价物」写进诚实边界，这轮把它补成判定。但补的时候发现一件事：**心跳能不能判出来，取决于时钟走不走**。引擎时钟是构造时注入的固定值，浏览器页面开一小时也不动表——不校准则「超时」永远不成立，即时的 `sweep` 也只是空转。

| 决策 | 做法 | 理由 / 反证 |
| --- | --- | --- |
| 双入口扫描 | `sweep_heartbeats()` 用引擎时钟、`sweep_heartbeats_at(now_ms)` 用宿主墙钟 | 单测要可控时间，页面要真实时间；两件事不共用一条路径 |
| 每次交互前校准 | `shell/app.run_command` 先 `engine().set_clock(@js.now_ms())` 再 sweep；`bootstrap` 启动也校准一次 | 实测不校准：`/status` 时钟恒为 1797258072078，注册后静置再查仍是「在线」 |
| 绑 runner 的 Agent 豁免 | `sweep` 跳过 `self.runners.contains(id)` 的 Agent | 进程内示例团队「活着」等价于页面活着，它没有独立进程给自己发 HEARTBEAT；不豁免则页面静置一分钟演示团队集体「离线」，演示直接不可用。这条**是本轮的设计取舍，不是缺陷** |
| 阈值走 URL | `?hb=<秒>`，`set_heartbeat_timeout_ms`，≤0 语义化为「立即判离线」（内部传 -1 给 registry，不改 registry 的 `>` 判据） | 与 `?demo=` 同一条纪律：验收设施别混进产品命令表 |
| 恢复要标回在线 | `bring_agent_online(id)` + `@demo.reattach_demo_team` | 恢复出来的 runner 只挂回执行器、不注册，条目会带着旧心跳留在注册表里——不回填就会「runner 在、条目却判离线」，既是误判也会退化成虚拟执行 |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 心跳判定单测 | 4 例：超时标离线 / 自定义阈值生效 / 离线后 `/status` 与能力检索跳过 / 重复注册不复活 | `heartbeat_test.mbt`，四目标全绿 |
| `/status` 读数 | `系统状态：Agent 2 个（在线 2｜离线 0，心跳阈值 60s）｜任务 0 个｜时钟 1797259820207` | `-All` US-2「心跳/系统状态」 |
| 阈值压到 4s 实测 | 注册无 runner 的 `a-hb*` 静置 9s 后 `/status` → `[告警]Agent 心跳超时：a-hb*（超过 4 秒未心跳，已标记离线——能力检索与派单会跳过它）`，计数变 `在线 2｜离线 3` | `-Edge` Edge-12 |
| 边界套件扩到 12 条 | `ui_story_check.ps1 -Edge` **12/12**（新增 Edge-11 读数含阈值、Edge-12 心跳超时判离线） | 一次跑通 exit 0 |
| 故事套件回归 | `-All` **16/16**，清场起步（注册表 0 项）后断言不再受历史数据干扰 | exit 0 |

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D19 | 想在单测里给「离线条目」造一次心跳复活，结果 `/register` 同 id 直接失败 `RegistryError.DuplicateRegistration` | 复活入口在 registry 层（`heartbeat`），引擎层没有也不该有；把「重注册」当成「心跳」是概念混用 | 断言改为「重复注册不复活离线、状态仍离线」，复活本身由 registry 既有用例覆盖 |
| D20 | `-Edge` 的 C 段连红两轮：断言说没看到 `任务重试：task-1`，手工提交也一样静默 | 两层假象叠加：① `[已中止]` 是终态、`/retry` 对它**一句都不回**，用它做场景本身就错；② 复用的旧页面里已有历史消息，`Wait-Text` 一上来就命中旧文本，拿到的「超时任务 id」其实是上一轮的 task-1 | ① 场景换成 A 段抓到的「等待人工」任务，先等回声行再等 `【交付物】`（页面里本来就有历史交付物，直接等会假绿）；② 每段开头关掉同源旧页、新开一张（`Clean-New-Page`），`-Edge` 起步先清库（`注册表 0 项`），把「历史残留」从断言前提里摘掉 |

**诚实边界**：

1. 扫描挂在**交互节奏**上：每次命令前校准时钟 + sweep，页面不交互就不会自己报警。真正的后台守护定时器（`setInterval` + 独立告警）仍未做。
2. 绑 runner 的 Agent 受豁免，所以演示页面上「示例团队」永远不会被判超时；这条豁免是为演示可用性做的取舍，真实远端 Agent 走 `register`（无 runner）才受判定。
3. `?hb=` 与 `?demo=` 一样是验收设施，不进 G1–G9、不进命令表。
4. `-Edge` 现在自带清库前置，会抹掉本地持久层（任务/审计/注册表）；想保留历史数据的验收请先跑 `-All` 再跑 `-Edge`。

**门禁证据**：`bash scripts/quality_gate.sh` 全绿 —— G1 fmt 幂等、G2 native `--deny-warn` 归零、G3 四目标 check、G4 `test --target all` 235/235（js 246/246）、G5 release 同绿、G6 `moon info`（`heartbeat_timeout_ms` 相关接口已生成）、G7 覆盖率 93.1%（≥90%）、G8 `trace_matrix.sh --enforce`（closed=36 untested=0 orphaned=0）、G9 `check_edge_matrix.sh --enforce` 均 exit 0。




### 2026-12-14（第十九轮）— 定时器接上去，心跳才从「碰巧被扫到」变成「自己会报」

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 247（js）/ 235（其余三目标） | +1：`heartbeat_tick_is_a_pure_signal` |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.1% | 持平 |
| 需求对齐 | 36/38 闭环，2 例白名单 | 不变；SC-007「离线可判定」补齐最后一段：不交互也能判 |
| 缺陷密度 d | 产品缺陷 0；断言缺陷 1（D21 清场被自己阻塞） | 验收侧 |
| 逃逸率 e | 0 | — |

**本轮判断**：上一轮把心跳做成判定，但扫描挂在交互节奏上——「页面放着不动也会报警」这句话当时写进了诚实边界。这轮把它接成定时器：rabbita 的订阅（`@sub.every`）+ 一条纯信号消息 `UiMsg::HeartbeatTick`，装配层收到后校准时钟、扫注册表，只有真产出「新判离线」才回投事件。

| 决策 | 做法 | 理由 |
| --- | --- | --- |
| 时钟信号走消息，不走引擎引用 | `shell/ui` 只加一个变体，`apply` 里返回 `(self, [])`；扫描在 `shell/app.update` 里做 | 守住上一轮定的边界「UI 不持有引擎」，UI 依旧可纯函数测试 |
| 节拍 1s | `HEARTBEAT_TICK_MS = 1000` | 注册表只有个位数十几个 Agent，一次扫描是几十次整数比较；1s 让 `?hb=4` 的验收在 5 秒内出结果 |
| 空扫描不重渲染 | `events.is_empty()` 直接返回 `@cmd.none` | 每秒都重渲染一次会让页面「看起来在闪」，也没意义 |
| 先验定时器本身 | `-Eval` 两段式：`window.__i` 计数，4 秒后读回 4 | 后台标签的定时器会被节流到分钟级——不先排除这个，告警不出来时根本分不清是节流还是没接线 |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 后台心跳接线 | 一秒一跳；静置 5 秒后页面自己出现告警 | Edge-12 |
| 静置也报警 | 注册无 runner 的 `a-hb*` 后**不再提交任何命令**，仅读 DOM → `[告警]Agent 心跳超时：a-hb*（超过 4 秒未心跳，已标记离线——能力检索与派单会跳过它）` | `-Edge` Edge-12 通过 |
| 读数一致 | 随后 `/status` → `在线 2｜离线 n，心跳阈值 4s` | Edge-13 |
| 套件扩到 13 条 | `-Edge` **13/13**；`-All` **16/16** 回归 | 两次 exit 0 |

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D21 | `-All` 的清场步骤报「清库后仍有残留」，紧跟 `TypeError: Illegal invocation` 全跑不动 | ① `?hb=` 那张页面还开着同一个库的连接，`deleteDatabase` 被 blocked，数据其实没删；② 重载后旧的执行上下文失效，仍拿着旧 target 求值 | 清场前先关掉同源页面再删库；重载后用「重新取页面 + 重试读数」的循环等 `注册表 0 项`，把竞态挡在一个地方 |

**诚实边界**：

1. 定时器活在页面里：页面关掉、或标签被浏览器冻结，节拍就停——它不是服务端守护进程。
2. 离线上报只有「上屏告警 + 审计 `AGENT_OFFLINE`」，没有外部通知通道（邮件 / IM / webhook）。
3. 示例团队仍按设计豁免判定（绑了 runner 的 Agent 视为随页面存活）。
4. `-Watch` / `-Eval` 是给验收用的只读工具，不进 G1–G9。

**门禁证据**：`bash scripts/quality_gate.sh` 全绿 —— G1 fmt、G2 native `--deny-warn`、G3 四目标 check、G4 `test --target all` 235/235（js 247/247）、G5 release 同绿、G6 `moon info`（`subscriptions` / `heartbeat_tick` / `HEARTBEAT_TICK_MS` 已生成接口）、G7 覆盖率 93.1%、G8 / G9 矩阵 enforce 均 exit 0。
### 2026-12-15（第二十轮）— 把最贵的那次往返挪出主线程，顺带发现「来源名」是会被丢的

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 254（js）/ 242（其余三目标） | +7：`core/llm/prefetch_test.mbt` 5 例、`core/engine/prefetch_test.mbt` 2 例 |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.0% | -0.1（新分支多于新用例；仍高于 90% 告警线） |
| 需求对齐 | 36/38 闭环，2 例白名单 | 不变 |
| 缺陷密度 d | 产品缺陷 1（来源名被丢）；断言缺陷 1（Edge-8 等错句式） | 见下表 |
| 逃逸率 e | 0 | — |

**本轮判断**：前几轮的诚实边界一直写着同一句话——「真正的结构性问题仍是同步 XHR：桌面端 LNA 开关、长请求挂界面、GUI 断言进不了 CI，三件事同一个根因」。这轮不吹「根治」，只做其中**能提前做的唯一一次调用**：任务解析。它发生在引擎拿到任务之后、派单之前，是整条链上最贵的一次网络往返；把它预取走，界面在解析期间就能继续吃命令。收敛判断仍在引擎内部同步调用（一次任务里可能出现多次，拆它要动编排循环），边界如实保留。

| 决策 | 做法 | 理由 |
| --- | --- | --- |
| 只预取「进引擎之前」的那一次 | `shell/app` 在提交任务文本时先发 `fetch`，成功才把解析结果放进引擎槽位 | 收敛判断在编排循环里，同一任务可能调多次；拆它要改编排状态机，不是本轮范围 |
| 槽位带文本指纹 | `prefetched_for` 必须与收到的任务文本**完全相等**才消费 | 连提两个任务时，先回来的解析属于第一个任务——不做指纹就会张冠李戴 |
| 解码与传输分开放 | 请求成形 `*_parse_request` + 响应解码 `decode_parse_body` 都在 `core/llm`，`fetch` 只在 `shell/js` | 解码逻辑可 native 单测（5 例），不依赖浏览器 |
| 失败不占位 | 网络失败 / 解码失败一律不放槽位，回投 `TaskReady` 让引擎走原降级链 | 「假装解析过」会让降级链永远不触发，也会让审计链记错来源 |
| 来源名一路带下去 | `prefetch_parse(parsed, text, source)`，受理提示写「（LLM 解析：本地 Ollama（qwen3:8b））」 | 预取没走适配器，`chain.last_source()` 是空的——不补这一手，文案就退化成「（LLM 解析：）」 |
| 先证「界面不阻塞」再谈性能 | 新增 `-Overlap`：提交任务→只等输入框清空→立刻交 `/status`，比两行在页面上的先后 | 「异步了」这种话不能靠代码结构自证，只能靠页面上的次序 |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 预取命中时不再调适配器 | `prefetched_parse_skips_adapter_call`：`parse_calls()==0` 且任务跑到完成、槽位清空 | `moon test --target native` 242/242 |
| 不预取时原路径不变 | `without_prefetch_engine_still_calls_adapter`：`parse_calls()==1` | 同上（防止「加个槽位把原路径绕掉」） |
| 真页面跑通 | `任务已受理：…（LLM 解析：本地 Ollama（qwen3:8b））` → 两 Agent 交付 → `任务完成` | 无头 Edge + 8790 + 本机 Ollama |
| 解析在途界面仍应答 | `[人工]/status` → `[主编排]系统状态：…` 出现在该任务的 `任务已受理` **之前** | `ui_story_check.ps1 -Overlap` exit 0 |
| 回归 | `-Edge` 13/13、`-All` 16/16 | 两次 exit 0 |

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D22 | 预取路径下受理提示变成「（LLM 解析：）」，来源名是空的 | 预取没走 `LlmAdapter`，`chain.last_source()` 自然为空；原文案只认链上的来源 | 引擎加 `prefetched_source`，`prefetch_parse` 收来源名（本地/远程分支各自成形），无来源时退化为「（LLM 解析）」；`-Overlap`/`-Do` 复验文案带 `qwen3:8b` |
| D23 | `-Edge` Edge-8 报「离线边界拒绝 ✘ 注册表为空：请先注册 Agent」 | 断言只等「注册表为空」四个字，而 `/list` 的空表提示里也有这四个字；预取让真正的边界提示晚一次往返才上屏，于是命中旧行（假失败） | 等待改等完整句式 `注册表为空：请先注册 Agent`；`-Edge` 复跑 13/13 |
| D24 | 首次 GUI 验证任务退化成规则解析（能力标签=任务全文） | 页面在 Ollama 未起时加载，`probe_network` 3 秒超时置 `__apoNetProbe===2`，此后 fetch 与同步 XHR 一起短路 | 起 `ollama serve` 并**重开页面**；这条写进 README 使用前提与下面诚实边界 |

**诚实边界**：

1. 只把**一次**往返（任务解析）挪出主线程；收敛判断、`?demo=` 路径里的重复研讨仍在引擎内部同步调用，长任务仍会卡界面。
2. `probe_network` 只在页面 bootstrap 跑一次：Ollama 未起时加载页面，会把 fetch 与同步 XHR 一起短路，直到重载——这不是 bug 是取舍（宁可不发请求，也不要在桌面上反复撞 LNA），但必须写在使用说明里。
3. 桌面端 loopback 仍靠 `--disable-features=LocalNetworkAccessChecks`；根治要把 `@llm.HttpTransport` 换成原生 HTTP。
4. 预取结果不落盘：页面刷新后槽位为空，恢复的任务走原同步路径。

**门禁证据**：`bash scripts/quality_gate.sh` 全绿 —— G1 fmt、G2 native `--deny-warn`、G3 四目标 check、G4 `test --target all` 242/242（js 254/254）、G5 release 同绿、G6 `moon info`（`ChatRequest` / `prefetch_parse` / `prefetched_source` 已生成接口）、G7 覆盖率 93.0%、G8 / G9 矩阵 enforce 均 exit 0。

### 2026-12-15（第二十一轮）— 「先开页面、后起服务」不该是死路；顺带发现过松的等待条件

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 254（js）/ 242（其余三目标） | 不变（本轮改动全在 JS 宿主侧，native 单测覆盖不到） |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.0% | 持平 |
| 需求对齐 | 36/38 闭环，2 例白名单 | 不变 |
| 缺陷密度 d | 产品缺陷 1（探针一次性判定）、断言缺陷 1（D25 过松等待） | 见下表 |
| 逃逸率 e | 0 | — |

**本轮判断**：上一轮把「服务没起就加载页面会让 `fetch` 与同步 XHR 一起短路」写进了使用前提，等于承认了一个**顺序错误就把整个 LLM 能力废掉、只能靠重载页面救**的状态。使用顺序错误不该由用户背——尤其是桌面端「先开壳、后起 Ollama」本来就是常态。这轮把探针做成会自愈的，并给预取加看门狗，让「任务不会被静默丢掉」变成结构保证。

| 决策 | 做法 | 理由 |
| --- | --- | --- |
| 探针带退避自愈 | `probe_network_watch`：3s 起、翻倍、封顶 12s，命中即停 | 本地端点重试成本可忽略，但也不必每 3 秒撞一次已确定不通的目标 |
| 补探不重置标记 | `probe_network_kick` 只后台探一次，成功翻 1，失败留 2 | 把标记重置为 0 会让并发的**同步** XHR 通过守卫，在 CEF 里撞 LNA 悬停等于界面卡死 |
| 异步路径不认陈旧标记 | `fetch_post_json_async` 去掉 `=== 2` 短路，改 `AbortController` + 超时 | 保险丝是给同步 XHR 的；异步有超时兜底，吃旧标记只会造出「服务起来了页面还说不可达」 |
| 预取必须有出口 | 双定时器看门狗（`timeout_ms` 中止 + `+2s` 兜底回调），`settled` 只允许结算一次 | 「回调没回来」不能等于「任务消失」——兜底回调一定回投 `TaskReady`，让引擎按降级链走 |
| 失败顺手补探 | 预取 `on_err` 里 `probe_network_kick` | 用户刚点提交，正是「服务刚起/刚断」的高概率时刻 |
| 计数进 `sessionStorage` | `prefetch_stat` 记 `req/ok/err/ready` | `-All` 中途会重载页面，`globalThis` 上的计数会被抹掉，读数必须能跨重载 |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 停机加载 → 退化 | 页面在 Ollama 停机时加载：探针 `2/1`，提交任务得 `以下能力暂无在线 Agent：<任务全文>`（规则兜底） | `-Eval` 读 `__apoNetProbe/__apoNetRetries` |
| 服务恢复 → 不重载即恢复 | 起 `ollama serve` 后**同一页面**再提交：`任务已受理：…（LLM 解析：本地 Ollama（qwen3:8b））`，此时探针仍是 `2` | `-Do` 输出 |
| 自愈后停表 | 成功后再读：`1/stopped` | `-Eval` |
| 故事回归稳定 | `-All` 连跑 **3/3 全 16/16**（修 D25 前 5 次里 4 次 14/16） | 三次 exit 0 |
| 边界与交错 | `-Edge` 13/13、`-Overlap` exit 0 | 两次 exit 0 |

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D25 | `-All` 的 US-1/US-7 间歇双红，`-All` 只在 60s 内结束，读数 `req=1/ok=0/err=0/ready=0` 看起来像请求挂死 | US-1 的等待条件是 `'任务完成\|能力暂无在线\|中止'`，而 `/help` 的命令表里就有「/abort <task-id> 中止任务」；T038 让任务不再在 250ms 内跑完，于是这个过松的模式每次都先命中帮助文本——**断言在任务还没回来时就早退了** | 等待条件改成任务专属句式 `'任务已受理：撰写技术方案\|能力暂无在线\|任务已中止'`；US-1 失败时打印角色行 + 预取计数，把「挂死」与「早退」区分开 |

**诚实边界**：

1. 探针自愈只在页面活着时有效：页面关掉、标签被冻结，退避循环就停。
2. 同步 XHR 那条路仍只认 `__apoNetProbe`：服务刚断时它可能先按「可达」去撞一次再失败；它没改成异步，就是因为同步契约还在引擎里。
3. 收敛判断依旧同步调用；`?demo=` 路径里的重复研讨同样。
4. 本轮没有新增单测：改动全在 JS 宿主侧（探针/超时/看门狗），native 测试环境里没有 `fetch`。证据只能来自真页面读数，这一点不粉饰。

**门禁证据**：`bash scripts/quality_gate.sh` 全绿 —— G1 fmt、G2 native `--deny-warn`、G3 四目标 check、G4 `test --target all` 242/242（js 254/254）、G5 release 同绿、G6 `moon info`（`probe_network_watch` / `probe_network_kick` / `prefetch_stat` 已生成接口）、G7 覆盖率 93.0%、G8 / G9 矩阵 enforce 均 exit 0。

### 2026-12-15（第二十二轮）— 基线不是「备份一次」，是让「改了什么」从此可被机器回答

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 254（js）/ 242（其余三目标） | 不变（本轮只动版本库与流程） |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.0% | 持平 |
| 需求对齐 | 36/38 闭环，2 例白名单 | 不变 |
| 缺陷密度 d | 产品缺陷 0；流程缺陷 2（钩子形同虚设、文档张冠李戴） | 见下表 |
| 逃逸率 e | 0 | — |

**本轮判断**：仓库此前 **0 提交、全部 untracked**。这意味着二十一轮的「本轮改了什么、为什么改」全靠质量日志叙述，`git diff` 回答不了任何问题；也意味着任何一次误操作都没有回退点。这轮建基线，并把「提交前必须过什么」接进钩子——但只接**快且必须过**的两道，不把分钟级的四目标测试塞进 pre-commit（那样人会直接 `--no-verify`，钩子就废了）。

| 决策 | 做法 | 理由 |
| --- | --- | --- |
| 入库判据是「能否重建」 | 忽略 `_build/` `dist/` `desktop-dist/` `.mooncakes/` `.repos/` `.deveco/` `.workbuddy/` `moonbit-docs.zip` | 能由脚本重建的不进库：`.deveco/` 53MB（node_modules）、`.repos/` 12.5MB（依赖缓存）都是环境而非项目 |
| 钩子强制 LF | 新增 `.gitattributes`：`.githooks/**`、`*.sh` 用 `eol=lf` | Windows 上 `core.autocrlf=true` 会把 shebang 变成 `#!/bin/sh\r`，钩子**根本不执行**——这不是「检查没通过」，是「检查没发生」，最难发现 |
| pre-commit 只跑两道 | `moon fmt --check` + `moon check --target native --deny-warn` | 十几秒能接受；分钟级的检查会被常态化绕过，而一旦「反正要 --no-verify」，钩子就等于没有 |
| 重写 dev-workflow.md | 旧版是 `image.mbt` 的流程（`check_*.mjs`、11 环发版），照做会引用不存在的命令 | 文档张冠李戴比没有文档更坏：它会让下一个人按错的顺序验证，然后怀疑产品 |
| 反向验证钩子 | 故意加未格式化文件，确认 `git commit` 被拦 | 「配了 hooksPath」不等于「钩子会跑」；只有一次被拦下的提交才能证明它真的在链路上 |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 首个基线提交 | `3429ad9`，162 个文件，最大 0.27MB；提交过程中钩子自动跑过并通过 | `git log --oneline`；提交输出 `pre-commit: OK` |
| 钩子正向 | 干净工作区提交：`fmt --check` → `check --deny-warn` → `OK` | 同上 |
| 钩子反向 | 加 `core/types/hook_probe.mbt`（未格式化）→ `git commit` 被拦、未产生新提交 | `pre-commit 拦截：存在未格式化文件`，exit 1 |
| 清理 | 删探针文件、`git reset`，`git status` 0 变更、`moon fmt --check` exit 0 | 两条命令读数 |

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D26 | `.githooks/pre-commit` 内容只有一行 `moon check`，等于既不拦格式化也不拦告警（`moon check` 默认不 deny-warn） | 钩子来自模板，从未按本项目门禁改写；而 `core.hooksPath` 当时也没配，所以双重失效 | 重写为 `fmt --check` + `check --deny-warn`，配 `core.hooksPath`，并用「故意弄脏 → 被拦」反向验证 |
| D27 | `dev-workflow.md` 通篇是 `image.mbt` 的流程与脚本名 | 文档从别的项目复制，只在顶上加了迁移提示；提示是诚实，但正文仍会误导 | 按 APO 实际流程重写：迭代顺序、九道门禁、提交纪律、外部服务验收前提、Windows 坑、四种假绿 |

**诚实边界**：

1. 钩子只保证「格式化 + native 零告警」；四目标测试、覆盖率、release、G8/G9 矩阵都不在其中——这些靠 `quality_gate.sh` 与 CI。
2. `--no-verify` 永远能绕过。钩子拦的是疏忽，不是故意。
3. 基线随后已推送到 `github.com/walkzzz/apo.mbt`（`origin/main` == `c7991a7`，首次推送的是空仓）；但远端 CI / Pages 是否按预期跑绿没有验证，本轮的绿灯全部来自本地 `quality_gate.sh`。
4. 覆盖率与用例数本轮未变，因为改的是版本库与流程，不是产品代码。

**门禁证据**：`bash scripts/quality_gate.sh` 全绿 —— G1 fmt、G2 native `--deny-warn`、G3 四目标 check、G4 `test --target all` 242/242（js 254/254）、G5 release 同绿、G6 `moon info`、G7 覆盖率 93.0%、G8 / G9 矩阵 enforce 均 exit 0；另有 pre-commit 正反两向实测。

### 2026-12-15（第二十三轮）— 「等人先起服务」这一步，本身就是一条没被门禁看见的依赖

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 254（js）/ 242（其余三目标） | 不变（本轮只动验收脚本与门禁） |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.0% | 持平 |
| 需求对齐 | 36/38 闭环，2 例白名单 | 白名单理由重写（见下） |
| 缺陷密度 d | 产品缺陷 0；验收脚本缺陷 3；观测缺陷 1 | 见下表 |
| 逃逸率 e | 0 | 无上线后暴露 |

**本轮判断**：从第十六轮起，每轮的「诚实边界」都写着同一句话——GUI 断言不能无人值守跑，所以 FR-027 / SC-009 挂白名单。这句话被写了七轮，说明它不是一句说明，而是一个**结构性缺口**：验收脚本把「准备好环境」的责任推给了操作者，于是环境准备这一步既不在脚本里、也不在门禁里，只能靠人记得。这一轮把这一步收回脚本（`-Bootstrap` / `-Teardown`），并让它以 G10 的身份进入门禁表。

| 决策 | 做法 | 理由 |
| --- | --- | --- |
| 只起缺的那个 | `Test-Port` 探 8790 / 9240，缺哪个起哪个，已有就打印「复用」 | 冷启动与「改一行重跑」是两种节奏；每次都强制重启反而让人不愿意跑 |
| pid 落盘而非 `try/finally` | 每起一个进程立刻写 `_build\ui-gate.pids.json`，`-Teardown` 按文件收 | 脚本有十几个 exit 分支（探索 / 篡改 / 边界 / 故事各自早退），包 `finally` 要动所有分支；落盘 + 显式收更难漏。代价是「忘了收会留进程」，所以文件里写明是谁起的 |
| 环境缺席判「跳过」而非「失败」 | 探 `localhost:11434/api/tags`，离线时把 US-1 / US-4 / US-7 共 5 条记 `Skipped` | 环境没到位既不是产品缺陷（不该判红），也不能算证据（不该记绿）。三档汇总（通过 / 跳过 / 失败）让读者一眼看出这次到底跑了几条 |
| G10 默认不阻断 | `UI_GATE=1` 才跑，`UI_GATE_ENFORCE=1` 才阻断，`--ui-only` 单跑 | L4 的规矩是「先告警再阻断」。它要本机浏览器 + python + 本地模型，CI 上没有这些；直接阻断会让门禁在 CI 上恒红，红久了就没人看 |
| 白名单不急着摘 | FR-027 / SC-009 仍在白名单，但理由改写成「G10 已可无人值守跑，差的是它还没进默认阻断路径」，并写明摘白条件 | 「能跑一次」和「每次都会被跑」是两件事。用一次绿灯去摘白，就是拿一次偶然当常态 |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 冷启动无人值守 | 杀掉 8790 / 9240 → `bash scripts/quality_gate.sh --ui-only` | `[自启] 静态服务 8790` → `[自启] 无头浏览器` → `[自启] 页面已就绪` → **通过 16 / 16** → `[收场] 已停 http` / `[收场] 已停 browser`；门禁打印 `✓ 通过 16 / 16`，端口复归干净 |
| 模型离线（反向） | 停 ollama → 同一命令 | 脚本 `通过 11 / 16（跳过 5，失败 0）` exit 0；门禁打印 `! UI 断言跑绿但证据不完整：通过 11 / 16（跳过 5，失败 0）` |
| 模型恢复 | 重启 `ollama serve` | 同一脚本回到 `通过 16 / 16` |
| G10 关闭态 | `bash scripts/quality_gate.sh`（默认） | 十道门禁全绿，G10 如实打印「未启用（UI_GATE=1 启用…）」而不是假装通过 |
| 三点对齐 | `trace_matrix.sh --enforce` | `closed=36 untested=0 orphaned=0 missing=0 pending=2`，exit 0 |

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D28 | 冷启动必抛「调试端口 9240 没开，且本机找不到 msedge」，但 Edge 明明装着 | `Find-Edge` 写成 `"$env:ProgramFiles(x86)\Microsoft\Edge\..."`：PowerShell 把 `$env:ProgramFiles` 之后那截 `(x86)` 当字面量，拼出 `C:\Program Files(x86)\...`（**少一个反斜杠**），`Test-Path` 恒假 | 改用 `${env:ProgramFiles(x86)}`，并补 `LOCALAPPDATA` 与 `Get-Command msedge` 兜底 |
| D29 | `-Bootstrap` 里调 `Get-Page` 报「无法将…识别为 cmdlet」 | PowerShell 顺序执行：模式分派写在文件前半，`Get-Page` 定义在后半 | 把 `-Teardown` / `-Bootstrap` / 模型探测整段挪到**全部函数定义之后**，并加注释说明为什么不能往前放 |
| D30 | 新开页面后第一条断言就红：`TypeError: Illegal invocation` | 新 target 先是 about:blank 过渡态，`document.querySelector('input')` 为 `null`；WebIDL 对 `setter.call(null, …)` 抛的是「Illegal invocation」，看着像脚本写坏而不是「页面还没挂上」 | 键入表达式先判空返回 `no-input`；`-Bootstrap` 结束前轮询等页面挂载出输入框才放行 |
| D31 | 门禁重定向到日志后中文全是乱码，红了也读不出证词 | PowerShell 默认按本地代码页写重定向流 | 脚本开头统一 `[Console]::OutputEncoding` / `$OutputEncoding` 为 UTF-8 |

**边界观察（不是缺陷，但必须记下来）**：本地模型离线时，高风险任务走不到人工挂起点——规则解析把能力标签退化成任务全文，任务在能力匹配处就被 `以下能力暂无在线 Agent：高风险删除生产库` 中止（任务树里三条同类任务全 `[已中止]`）。也就是说「未审批不执行」这条约束在无模型时是被满足的（中止同样没执行），但**人工审批这条链路本身没被走到**。故 US-4 的三条断言在无模型时如实记「跳过」。要不要把高风险判定提到能力匹配之前，是产品语义问题，不是本轮门禁问题，留待决策。

**诚实边界**：

1. G10 默认不阻断，也未接入 CI——它要本机浏览器 + python + 本地模型，CI 上没有这些。所以「GUI 断言进了门禁表」不等于「每次 CI 都会跑它」。
2. 16/16 只在本地模型热着时成立；模型离线时是 11/16 + 5 跳过。任何引用「16/16」的场合都必须带上这个前提。
3. `-Bootstrap` 只认 Edge（不认 Chrome / Chromium），端口写死 8790 / 9240，`dist/` 必须先由 `build_web.sh` 生成。
4. 忘了 `-Teardown` 会留下自启进程；下次 `-Bootstrap` 会把它们当「已在线」复用——这是刻意的（避免每次强制重启），但也是新的假绿入口，只能靠 pid 文件与输出提示约束。
5. 本轮用例数与覆盖率均未变，因为改的是验收脚本与门禁，不是产品代码。

**门禁证据**：`bash scripts/quality_gate.sh` 十道全绿——G1 fmt、G2 native `--deny-warn`、G3 四目标 check、G4 `test --target all` 242/242（js 254/254）、G5 release、G6 `moon info`、G7 覆盖率 93.0%、G8 三点对齐、G9 Edge 矩阵、G10（默认关闭，如实标注未启用）；另有 `--ui-only` 两次实测（16/16 与 11/16+5 跳过）。

### 2026-12-15（第二十四轮）— 条件是数字，就不该靠人记

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 254（js）/ 242（其余三目标） | 不变（本轮只动门禁与台账） |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.0% | 持平 |
| 需求对齐 | 36/38 闭环，2 例白名单 | 白名单仍在，但摘白条件变成可读数字 |
| 缺陷密度 d | 产品缺陷 0；门禁缺陷 2（默认关闭 / 计数可被凑满） | 见下表 |
| 逃逸率 e | 0 | — |

**本轮判断**：上一轮给 G10 加了 `UI_GATE=1` 才跑，同时把摘白条件写成「连续多轮 16/16」。这两句话放在一起是自相矛盾的：**默认不跑的东西，永远证明不了自己每次都会被跑**。所以这轮先把「什么时候跑」定下来——环境齐就跑（`auto`），只承认门禁发起的执行记录；再把「连续几轮」从口头承诺变成台账里可数的行。

| 决策 | 做法 | 理由 |
| --- | --- | --- |
| G10 默认 `auto` | 四条环境判据（`dist/` 在、有 `pwsh`、8790 在线或有 python、9240 在线或有 Edge）齐就跑；缺哪条打印哪条 | 「默认关闭」是上一轮为了不拖慢门禁的选择，但它让摘白条件永远凑不满。代价是本机全量门禁 3–4 分钟变约 8 分钟，认了 |
| 保留显式关闭 | `UI_GATE=0` 可跳过；`UI_GATE=1` 强制尝试 | 总要给人一个「我现在只想跑快的那部分」的出口；但那轮不计入 streak |
| `via` 区分执行来源 | 门禁注入 `APO_UI_VIA=gate`，人手单跑记 `manual` | 手动跑一百次也不等于「门禁每次都会跑」；证据要看出处，不看次数 |
| streak 按提交去重 | 台账记 `commit`，同一个提交重跑不加工 | 否则同一天连跑三次就能凑满「连续 3 轮」——那是凑数，不是常态 |
| 台账落 `_build/` | JSON Lines，一行一次，字段固定 | `_build/` 不进库（本来就可重建）；要长期趋势时再接出去，没必要现在建库 |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 全量门禁 | 不设任何 UI 环境变量 → G10 自动执行 | `✓ 通过 16 / 16`；台账 `via=gate` + `commit=72c5cec`；`连续 1 轮门禁全绿` |
| 同提交重跑 | 同一提交再跑 `--ui-only`（同样经门禁，`via=gate`） | 16/16，但 streak 仍 **1**——按提交去重生效 |
| 手直跑 | 直接 `pwsh -File ui_story_check.ps1 -Bootstrap -All` | 台账 `via=manual`；streak 仍 1——不计数也不打断（初版写成 `break` 会切断链条，已修） |
| 台账可读 | `_build/ui-gate-ledger.jsonl` | 三行 JSON，含 `llm:true`、`total/pass/skip/fail` |
| 全量门禁整体 | `bash scripts/quality_gate.sh` | G1–G10 十道全绿，覆盖率 93.0% |

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D32 | 摘白条件写着「连续多轮 16/16」，但 G10 默认不跑，这条条件永远无法被观测 | 把「跑一次的开关」与「每次都会跑的常态」混为一谈 | G10 默认 `auto`（能做就跑），只承认 `via=gate` 的记录 |
| D33 | 若 streak 只按次数计，同一天连跑三次即可凑满 3 | 计数维度选错：次数 ≠ 提交 | 台账记 `commit`，同一提交重跑不加工 |

**诚实边界**：

1. streak 是**提交维度**的计数，不是时间维度：它只说明「门禁跑过的这些提交上 G10 都全绿」，不说明「每天都跑」。
2. `UI_GATE=0` 能省下本机每轮的约 4 分钟，但那一轮不计入 streak——被关掉的东西不能算证据。
3. `auto` 只看「能不能跑」，不看「跑得稳不稳」；稳不稳由 streak 在多轮里自己体现，不由判据承诺。
4. 台账在 `_build/`，不随仓库走；换一台机器 streak 从 0 重新计——这是刻意的，环境证据不能跨机器继承。
5. 本轮仍未摘白：streak 现在是 1，条件是 3。

**门禁证据**：`bash scripts/quality_gate.sh` 十道全绿——G1 fmt、G2 native `--deny-warn`、G3 四目标 check、G4 `test --target all` 242/242（js 254/254）、G5 release、G6 `moon info`、G7 覆盖率 93.0%、G8 三点对齐、G9 Edge 矩阵、G10 自动执行 16/16。

### 2026-12-15（第二十五轮）— 缺口不是「可以不问人」的理由

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 257（js）/ 245（其余三目标） | +3（三条高风险前置用例） |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.1% | 从 93.0% 微升（新分支被打到） |
| 需求对齐 | 36/38 闭环，2 例白名单 | 不变 |
| 缺陷密度 d | 产品缺陷 2（判定顺序 / 批准假设必有计划） | 见下表 |
| 逃逸率 e | 0 | 上一轮已把它记成边界观察，本轮才收 |

**本轮判断**：上一轮把「无模型时高风险任务走不到挂起点」写进了诚实边界。写下来的东西不该一直待在那栏——它暴露的是**判定顺序错位**：`is_high_risk` 写在 `Ready(plan)` 分支里，于是「有没有 Agent 认领这份能力」决定了「要不要问人」。而 FR-013 的原意是高风险无论如何都要过审批点；能力缺口是**审批时要一并告知的事实**，不是跳过审批的许可。

| 决策 | 做法 | 理由 |
| --- | --- | --- |
| 高风险先于缺口处置 | 边界拒绝分支里先判 `is_high_risk`，命中则走 `hold_high_risk_no_plan` | 顺序决定语义：先匹配能力再问人，等于让能力表替人做安全决定 |
| 无计划也能挂起 | 不 `attach_plan`，沿 `INIT → PLANNING → … → WAIT_HUMAN` 走完上报链 | 状态机本来就允许；「没有计划」不等于「不能等人」 |
| 批准即重判 | `plan is None` 时用规则分解重新 `orchestrate_with_boundary` | 否则 `/approve` 只能给一句模糊的 `NoPlanAvailable`，人批了却不知道批出了什么 |
| 仍缺就中止并写清原因 | `HUMAN_RESOLVED → ABORTED`，消息含缺口原文 | 批准不等于能执行；不假装跑过，也不把任务永远吊着 |
| US-4 去掉模型门控 | 删 `if ($script:LlmUp)`，收尾接受两种诚实结局 | 断言依赖什么，就得能被什么证伪；依赖模型是上一版的历史包袱 |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 引擎包单测 | `moon test --target native -p walkzzz/apo/core/engine` | 80/80（含新增 3 例，无模型、无网络） |
| 缺口挂起 | 注册无关能力 Agent → 提交「高风险删除生产库」 | `任务已受理：…（高风险：先挂起等人工审批）` / `HUMAN_REQUEST` / `[等待人工]`，无业务 Agent 回显 |
| 批准仍缺 | 同任务 `/approve task-1` | `已批准，但能力缺口仍未解除：以下能力暂无在线 Agent：…`，`/task` 显示 `已中止` |
| 批准前补齐 | 先注册认领该能力的 Agent 再 `/approve` | `批准后重判：能力缺口已补齐` → `任务完成：task-1` |
| 全量门禁 | `bash scripts/quality_gate.sh` | G1–G10 十道全绿；245/245（native/wasm/wasm-gc）、257/257（js）；覆盖率 93.1%；G10 16/16（US-4 为「通过」） |

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D34 | 无模型时高风险任务在能力匹配处 `ABORTED`，挂起链路走不到，US-4 三条断言长年「跳过」 | 判定顺序错位：`is_high_risk` 只在 `Ready(plan)` 分支里生效 | 边界拒绝分支先判高风险，无计划挂起（`hold_high_risk_no_plan`） |
| D35 | `/approve` 对无计划任务只能回「编排器无法确定方案（NoPlanAvailable）」，人批了也不知道批出了什么 | `resume_after_human` 默认「受理必挂方案」 | 批准即重判：补齐则执行，仍缺则中止并写明缺口原文 |

**诚实边界**：

1. 高风险仍是规则式判据（文本含「高风险」二字）：换个说法的危险意图抓不到，语义判定要等 LLM 细化。
2. 批准只对「已经补齐能力」的任务有效，不会替人排队等 Agent 上线——仍缺就中止，重新提交靠人。
3. 「批准即重判」用的是规则分解，不是挂起时那份 LLM 解析：模型给的方案在挂起期间不被记住。
4. 本轮**没有**停掉本机 Ollama 重跑 G10 来实证「US-4 与模型无关」；依据是三条无模型引擎用例 + 脚本里已删除的 LLM 门控。这条边界不掩饰，下一轮若要做就做全。
### 2026-12-15（第二十六轮）— 指标口径要经得住自己的取证

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 257（js）/ 245（其余三目标） | 不变（本轮改门禁口径与取证） |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.1% | 持平 |
| 需求对齐 | 36/38 闭环，2 例白名单 | 白名单理由按实测改写，仍不摘 |
| 缺陷密度 d | 门禁缺陷 1（streak 被环境降级打断） | D36 |
| 逃逸率 e | 0 | — |

**本轮判断**：上一轮留了一条边界——「没实证 US-4 与模型无关」。这轮把它验掉：停掉 Ollama 跑 GUI 门禁，得 **14 / 16（跳过 2、失败 0）**，US-4 三条断言在离线状态下全部通过。也就是说，模型在不在，只影响 US-1 与 US-7 这两条语义解析断言。取证的同时，这次离线记录**把 streak 从 2 打回 1**——旧口径逐行扫尾、遇到「非全绿」即断，于是「模型没开」这个环境状态被当成了质量事件。指标口径经不住自己的取证，就得改口径，而不是把取证删掉。

| 决策 | 做法 | 理由 |
| --- | --- | --- |
| 离线跑一次而不是只声明 | `Stop-Process ollama` → `--ui-only` → 恢复 `ollama serve` | 上一轮的边界写在纸上；写在纸上的边界不会自己消失，只有跑一次才会 |
| streak 改成「按提交取最优」 | 同一提交只要有一次 `via=gate` 且零失败零跳过，该提交算绿 | 环境降级不该决定摘白条件；同提交的离线记录不加分、也不株连绿记录 |
| 离线记录仍不算绿 | `skip>0` 的行依旧不计入任何提交的绿 | 「跳过≠通过」这条不能因为口径调整而松掉 |
| 摘白复核后**不摘** | 用临时副本把白名单去掉跑 `--enforce`，得 `untested=2`、`exit 1` | 条件达成 ≠ 可以摘：摘了会把 pending 变成 untested，那是把问题从「排期」变成「没人守」 |
| 白名单理由按实测改写 | 写明「G10 那半条件已达成」+「真正缺口是本矩阵只认 `*_test.mbt`」 | 白名单最怕写成永远为真的套话；换成可核对的事实，下一轮才知道该动哪儿 |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 离线 GUI 取证 | 停 Ollama 后 `--ui-only` | 通过 **14 / 16**、跳过 2、失败 0；台账 `{"via":"gate","commit":"6b2bfaa","skip":2,"llm":false}` |
| 恢复环境 | `ollama serve`（带 `OLLAMA_ORIGINS`） | `/api/tags` 200、9 个模型在线 |
| streak 复算 | 在线 `--ui-only` | `连续 3 轮门禁全绿（已达到摘白条件）`；台账第 7 条 |
| 摘白反证 | `_build\trace_matrix_nowhite.sh --enforce` | FR-027 `code=5 test=0`、SC-009 `code=3 test=0` → `untested=2`、`exit 1` |
| 全量门禁 | `bash scripts/quality_gate.sh` | G1–G10 十道全绿；245/245、257/257；覆盖率 93.1%；G10 16/16 |

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D36 | 一次「模型离线」的诚实记录把 streak 从 2 打回 1，摘白条件随机器网络状况波动 | 计数口径逐行扫尾、遇非绿即断，没区分「质量事件」与「环境降级」 | 按提交取最优记录计 streak；离线记录不加分也不断链 |

**诚实边界**：

1. 离线证据证明的是「US-4 与模型无关」，不是「G10 与模型无关」：US-1 / US-7 仍然只有模型在线时才算数。
2. 「按提交取最优」有一个已知副作用：同提交里的离线记录不再有惩罚意义——它能证明「环境不好」，但不再影响读数。
3. 摘白仍未完成，而且**不是**因为条件没达成；卡点是对齐矩阵不认脚本形态的验收（FR-027 / SC-009 用例锚点为 0）。
4. 这条口径改动只作用于本地台账统计，远端 `origin/main` 的仓库本身不会因此多出任何验证能力。
### 2026-12-15（第二十七轮）— 「有验证器」不等于「验证器在场」

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 257（js）/ 245（其余三目标） | 不变（本轮加的是门禁与矩阵能力） |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.1% | 持平 |
| 需求对齐 | **38/38 闭环；白名单清空** | FR-027 / SC-009 走 `closed(verifier)` |
| 缺陷密度 d | 门禁缺陷 1（G11 块被插了两次） | D37 |
| 逃逸率 e | 0 | — |

**本轮判断**：上一轮把「摘白条件达成但白名单不能摘」的理由落在纸上——矩阵只认 `*_test.mbt`，而分发类需求的验收天然是脚本。这轮不是把白名单删掉了事，而是给矩阵加**第五态 `closed(verifier)`**，并且先回答那个更关键的问题：**它会不会变成「写个脚本就算闭环」的捷径**。答案是：验证器必须同时满足四条——脚本存在且非空、脚本内出现编号锚点、脚本被 `quality_gate.sh` **真正调用**、脚本在 `TESTING.md` 里登记为证据形态。四条缺一即退回 `untested`。

| 决策 | 做法 | 理由 |
| --- | --- | --- |
| 白名单清空、换成验证器 | `SPEC_PENDING` 空置但机制保留；新增 `VERIFIERS` | 白名单是「以后再做」，验证器是「已经有人守着」——两者不能用同一栏装着 |
| 验证器必须进门禁 | 条件③要求脚本出现在 `quality_gate.sh` | 放在货架上的脚本和没写是一样的；「有人守着」要能指出是谁在哪一步守 |
| 验证器必须进测试规范 | 条件④要求 `TESTING.md` 里出现脚本名 | 证据形态也要可被读者顺着规范找到，否则它就是一份孤立的脚本 |
| 判据分两档 | 必检（仓库内可判定）＋ 条件检（本机产物，在则校验、不在则如实跳过） | 把「验过了」和「验不了」分开，比笼统的「通过」诚实 |
| 负向取证明写进流程 | 用假验证器（含锚点但没进门禁 / 没锚点）实测，必须 `exit 1` | 只证明「加了就绿」不够，得证明「乱了就红」 |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 新脚本单跑 | `bash scripts/check_distribution.sh` | 六项必检全过；条件检「已校验」（`apo.exe` 2688512 bytes）；`✓ 分发形态校验通过` |
| 矩阵复算 | `trace_matrix.sh --enforce` | `closed=38（含验证器形态 2）untested=0 orphaned=0 missing=0 pending=0`、缺口无 |
| 负向取证 | 临时副本指向假验证器 | `untested=2`、`FR-027(verifier-invalid) SC-009(verifier-invalid)`、`exit 1`；恢复真实表后立刻回到 `closed=38` |
| 全量门禁 | `bash scripts/quality_gate.sh` | G1–G11 十一道全绿；G11 打印分发形态判定；G10 16/16 |

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D37 | G11 的 step 在门禁输出里出现两次——一次在 G1 之前，一次在 G10 之前 | 用 `String.Replace` 插块时，锚点注释在文件里出现两次（函数定义处与流水线处），两处都被替换 | 删掉函数前那份重复块；改 `UI_GATE=1 启用` 这条过期注释；`bash -n` 复验后重跑全量门禁 |

**诚实边界**：

1. G11 的「通过」＝「可判定项全成立」：桌面 exe 不在本机时那条如实跳过，换台机器读数会变。
2. `desktop_smoke.ps1` 仍要人先起打包应用（CDP 端口）；G11 只验它在位、走 CDP，没验它跑起来。
3. 验证器证明的是「交付契约没断」，不是「Pages 真能在公网打开」——后者只有部署后由人看。
4. `closed(verifier)` 是矩阵的放宽；四条边界写清了，但那四条本身是代码判据，判据是否正确靠评审，不靠自动验证。
5. 本轮只在本机；远端 `stable_check.yml` 仍只跑 G1–G7，CI 上没有任何一道能跑 G10/G11。
### 2026-12-15（第二十八轮）— 只在一台机器上成立的全绿，不是全绿

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 257（js）/ 245（其余三目标） | 不变（本轮动的是门禁与 CI，不动产品代码） |
| 通过率 p | 100% | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.1% | 持平 |
| 需求对齐 | 38/38 闭环 | 与上一轮同 |
| 缺陷密度 d | 门禁缺陷 3（D38 悬空注释 / D39 跳过无上限 / D40 缺席不可机读） | 全部本轮内生，且都由本轮新增的取证抓出 |
| 逃逸率 e | 0 | — |
| 证据生产地 | 本地十一道 ＋ CI 两道（`ui_gate.yml`） | 远端执行结果尚未读取（见诚实边界 1） |

**本轮判断**：上一轮的 38/38 只有一台机器能证明——远程 `stable_check.yml` 跑的是 G1–G7，G10/G11 从没离开过本地。这不是「CI 少配一步」的小事，而是**证据的生产地太窄**：任何人 clone 下来都复现不出「交付形态成立」这句话，于是它更像一份本地记忆。所以这轮先把两道搬上去，再处理搬家时暴露的那类问题——环境缺席被当成了安静。

| 决策 | 做法 | 理由 |
| --- | --- | --- |
| G11 放 ubuntu | 纯 bash 判据 + 先 `build_web.sh` 补 `dist/` | 没有 GUI 依赖，放便宜的那台；不构建就红在准备不足，不在交付形态 |
| G10 放 windows-latest | 自带 Edge，同一份 `ui_story_check.ps1`、同一条 CDP 路径 | 换 playwright 等于在 CI 上验另一套实现——绿了也说明不了本地那条路是通的 |
| 「缺席」必须写出来 | `DIST_ARTIFACT_EXPECT=absent` → `EVIDENCE: cond=expected-absent`，CI grep 只收 `verified`/`expected-absent` | 静默跳过与验过在输出上长得一样，机器读不出差别就等于没验 |
| 跳过要有预算 | `-MaxSkip 2`（门禁与 CI 同参），超支 `exit 4` | 跳过本身是诚实的；没有上限的宽容才是漏洞（与 D36 互为两面） |
| 让「缺席」可被测 | 支持 `DIST_EXE_PATH` 覆盖路径 | 不改路径，「没产物也通过」这件事永远只能靠读代码相信 |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| G11 五态 | `verified` / `expected-absent` / `skipped` / `present`+缺席 → `exit 1` / 非法值 → `exit 1` | `scripts/check_distribution.sh` 单跑五轮，逐条打印 `EVIDENCE:` 行 |
| 跳过超支 | `通过 14 / 16（跳过 2，失败 0）` + `✗ 跳过 2 条 > 预算 1 条` + `exit=4` | `_build/ui-skipbudget-1.log` / `.exit` |
| 跳过在预算内 | `跳过预算 2 条，实际 2 条——未超支` + `exit=0` | `_build/ui-skipbudget-2.log` / `.exit` |
| 全量门禁 | `bash scripts/quality_gate.sh` → G1–G11 十一道全绿 | `_build/gate-t046.log` / `.exit` |

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D38 | `quality_gate.sh` 在 G11 之后孤零零留着 `# G10 单独成函数…`——它属于 G10 的函数块，删重复块时被留在原地 | 编辑残渣（D37 修复的删除边界错位） | 删悬空注释；顺带清掉 `tasks.md` 里两处误入的孤立 `'` |
| D39 | 离线时「跳过 2 条」与「跳过 5 条」的门禁结果完全一样，只有一行会被日志淹没的 warn | 观测口径缺陷（把「诚实跳过」当终点，没给跳过定上限） | `-MaxSkip`（默认 `-1`；门禁/CI 传 `2`）+ `Assert-SkipBudget`，超支 `exit 4` |
| D40 | G11 的「条件检缺席」与「已校验」在输出上只差一个 `-`/`✓`，CI 无法据此判定缺席是否被预期 | 证据可判定性不足（人读得懂、机器读不出） | `DIST_ARTIFACT_EXPECT` 三态 + 固定机读行 `EVIDENCE: cond=…`，CI 步骤断言 |

**诚实边界**：

1. `ui_gate.yml` 只是入库了，**没有远端的执行日志**（`gh` token 401、匿名 API 403）。「远端绿」是待验证，不是已证；本轮能证明的只有「同一条命令在本机能跑通」。
2. G10 首次在 windows-latest 上跑，Edge 版本与首屏 20 秒挂载窗口都可能让它与本地不同；真红了要读远端日志分辨「脚本假设」与「环境差异」，不能先改断言。
3. `DIST_ARTIFACT_EXPECT=absent` 让桌面链在 CI 只验「可重建的配料齐」；真打过包这件事仍只有本地那条 exe 能证明。
4. `-MaxSkip 2` 的「2」是照着 US-7 两条定的常量：将来再加一条依赖模型的断言，这个数必须跟着改，否则预算会悄悄变成「允许漏验」。
5. 跳过预算只约束数量，不约束原因——`Skip-Story` 的 `Reason` 仍然是人写的字，写错不会红。
### 2026-12-15（第二十九轮）— 「没人看得出远端是红的」

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 257（js）/ 245（其余三目标） | 不变 |
| 通过率 p | 100%（本机） | 四目标 + release 全绿 |
| 覆盖率 cΔ | 93.1% | 持平 |
| 需求对齐 | 38/38 闭环（本机） | 与上轮同 |
| 缺陷密度 d | 观测缺陷 1（D41） | 远端从未绿，且无人核对 |
| 逃逸率 e | 0（按内环口径） | 但见下方判断：这个 0 本身可疑 |
| 远端 CI | **3/3 workflow 全红，从 run 1 起** | pages-deploy 9/9、stable_check 8/8（第 9 次推送时 queued）、ui_gate 2/2；本轮推送后 #9 依旧 failure（10s / 30s） |

**本轮判断**：上一轮把 G10/G11 搬进 CI，等于向「远端也会跑」迈了一步。这一轮去问「远端到底跑成什么样」，回答是：**三个 workflow 从第一次推送起就全是 failure，一次成功都没有**。而项目在此之前跑了二十四轮本机全绿，报告里的「38 条全闭环」因此一直缺一个前提——它从来没被第二台机器复核过。D41 不是某个功能坏了，而是**观测缺失**：没人看得出远端是红的。

| 决策 | 做法 | 理由 |
| --- | --- | --- |
| 不先修凭据 | 找不需要 token 的公开通道（Actions 页面内嵌 JSON + `<check-step>` 步骤节点） | 目标是「能核」，不是「能登录」；凭据只是手段之一 |
| 结论落到步骤级 | `--steps` 抓 run → job → step 三级结论 | 只说「某个 workflow 红」帮助有限；能说到「红在哪一步」才有下一步 |
| 退出码分三档 | `0` 绿 / `1` 非绿 / `2` 读不到 | 「读不到」混进 1 会让人以为发现了红；混进 0 就是假绿——这正是本项目反复栽的坑 |
| 不把脚本塞进门禁 | `ci_status.sh` 只在需要时单跑 | 本地门禁若依赖外网，断网就等于门禁失灵；观测与阻断要分开 |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 远端结论 | 三个 workflow 最近一次均 failure；`stable_check` 8 次运行 8 次红 | `_build/ci-status.log` |
| 步骤定位 | pages-deploy → step 4 `Build web bundle`；stable_check → `moon test (four targets)` ×3 + `moon test --enable-coverage`；ui_gate → 两 job 均 step 4 `build web bundle` | `_build/ci-status-steps.log` |
| 边界确认 | 日志正文 `/commit/<sha>/checks/<job>/logs/<n>` 对未登录 404 | 直接请求返回 404；需 `gh auth login`（已请求接管，用户跳过） |
| 全量门禁 | 本机 G1–G11 全绿（脚本新增不影响门禁） | `_build/gate-t047.log` / `.exit` |
| 推送后复核 | 新提交 `78289ac` 的三次运行：pages-deploy `failure` 10s、ui_gate `failure` 30s、stable_check `queued` | `bash scripts/ci_status.sh --limit 1`；连只改文档的提交也红，进一步指向构建/工具链而非某段代码 |

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D41 | 三个 workflow 从 run 1 起全红，项目二十四轮不知情；报告里「全闭环」被读成「远端也过了」 | 观测缺失：本地门禁全绿 → 默认远端也一样；`gh` 失效后没有任何替代核对手段 | 新增 `scripts/ci_status.sh`（零凭据、到步骤级、三档退出码）；把本条写成质量日志的事实；开 T048 修根因 |
| D42 | 刚推送的运行还在 `queued`，`state` 无 `conclusion` 键，脚本直接下标 → `KeyError` + traceback，退出码 1 | 契约假设过强：把「运行已结束」当必然（与 D40 同类：机器读不出的形态被当成正常形态） | 改 `state.get(...)`；进行中显示 `…` 且仍计入「非 success」——进行中不等于绿 |

**诚实边界**：

1. 只到**步骤级**：失败原因文本仍未读到（需要登录）。「为什么红」目前只有嫌疑，没有结论——最多能说「CI 的 `moon` 比本地新约三周，且 `check` 过而 `test`/`build` 挂」。
2. `ci_status.sh` 依赖 GitHub 页面结构（`react-app.embeddedData`、`<check-step>`）；上游改版会读不到，所以它把「读不到」做成退出码 2 而不是降级。
3. 只适用公共仓库；私有仓库上必然退出码 2。
4. 本轮的 245/245 与 93.1% 全部来自本机——它们没有因为远端红而变成假话，但也**不能**再被引用为「CI 通过」。

### 2026-12-15（第三十轮）— 「红在依赖图太长，不在代码不对」

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 257（js）/ 245（其余三目标） | 不变 |
| 通过率 p | 100%（本机 + 干净 Ubuntu 检出） | 干净检出上 8 段全过，1m01s |
| 覆盖率 cΔ | 93.1% | 持平（本轮未动产品代码） |
| 需求对齐 | 38/38 闭环（本机） | 与上轮同 |
| 缺陷密度 d | 观测缺陷 2（D43 / D44） | 均为**环境前提缺失**，非产品逻辑错 |
| 逃逸率 e | 0（按内环口径） | — |
| 远端 CI | 修法已落地，**等下一次 run 复核** | 本轮不改「远端红」这个事实，只改它的成因 |

**本轮判断**：上一轮把「远端是红的」变成事实，这一轮要回答「为什么红」。日志正文仍然读不到（`gh` 401 / 匿名 403 / 日志页 404，用户已选择不接管登录），于是换了一条更硬的路：**在本机把 runner 重造一遍**。本机有 WSL Ubuntu 24.04，按 CI 的同一条 install 脚本装到 `moon 0.1.20261207`（比本地新，正好也是 `latest` 的样子），再干净 clone 一份工作副本（无 `.mooncakes`、无 CEF）。凡是在这个环境里能重复出来的红，都不需要 CI 日志。

结果推翻了两条最像的假设：**不是工具链版本差**（新版上 `check`/`test` 与本地结果逐条一致），**也不是断言在 runner 上失败**（大部分目标根本没跑到）。真正的两条是环境前提：① 干净检出没有 registry 缓存，`moon build` **0.006 秒**就失败于依赖解析；② `moon test --target all` 会编译 `desktop/app`，而它的 native 后端要 CEF 头文件——这一步在 runner 上必然失败，与代码无关。

| 决策 | 做法 | 理由 |
| --- | --- | --- |
| 不追日志，先重造环境 | 用 WSL 装同版本工具链 + 干净 clone 复现 | 日志只是证据的一种；能本地重放的红，比日志正文更可复核 |
| 不用 `--target all` 换「少测一点」 | 按包限定 native，用例数保持 245 | 「CI 只跑 js」会让覆盖缩水；按包限定不缩用例（`desktop/app` 是 0 条用例） |
| 包白名单由声明推导 | 读 `moon.pkg` 的 `supported_targets`，不手写清单 | `-p` 带上 js-only 包是**整条命令失败**而非跳过，手写清单必然随加包而红 |
| 包规则只写一处 | `ci_test_targets.sh --print-native-pkgs` 供 workflow 复用 | 两处各写一份，迟早分叉成「脚本排除了、workflow 忘了」 |
| 断言「真的跑了」 | 解析 `Total tests:` 并断言 >0 与 ≥ 下限 | 实测：包名写错时 moon 只打 Warning、报 `Total tests: 0`、**退出码 0**——这就是假绿的原形 |
| build 前置写明是 registry | 缺 `.mooncakes` 时先 `moon update`，失败直说「到 registry 不通」 | 让「构建挂了」与「runner 拉不到依赖」长得不一样，否则归因又回到猜 |

| 动作 | 结果 | 证据 |
| --- | --- | --- |
| 复现根因 A | 干净检出 `moon build` 0.004–0.006 s 失败：`Failed to resolve the module dependency graph`，四条依赖均 not found | `_build/probe-nodeps.err` |
| 分辨 check 与 build | `moon check` 冷缓存下同样 0.004 s 失败；只有 `moon update` 会下载 | 冷 registry 缓存实验（本轮） |
| 复现根因 B | `moon test --target native` → `cef_browser_capi.h: No such file or directory`；`-p core/engine` → 80/80 | WSL 实测（本轮） |
| 逐目标基线 | 干净检出：check all ✓239 / js ✓257 / wasm ✓245 / wasm-gc ✓245 / native ✗ | WSL 实测（本轮） |
| 修法验证 | `ci_test_targets.sh` 干净检出跑完 8 段全过，用例数与本地一致，1m01s | `_build/ci-repro-t048.log` |
| 打包验证 | `build_web.sh` → `dist/main.js` 1549567 bytes，`check_pages_bundle.sh` 通过 | WSL 实测（本轮） |
| 假绿防御验证 | 包名错时 `Total tests: 0` 被判失败（否则会静默通过） | 修脚本过程中实测踩到并加断言 |
| 本机门禁 | G1–G11 全绿（脚本改动不影响门禁判定） | `_build/gate-t048-fast.log` / `_build/gate-t048-ui.log` |

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| D43 | 干净检出上 `moon build` 0.006 秒失败，三个 workflow 的 build 步骤从 run 1 起全红 | `build_web.sh` 假设 `.mooncakes/` 已预热——本机一直有，runner 永远没有；而 `moon check`/`test` 吃本地缓存，`build` 不吃 | `build_web.sh` 补 `moon update` 前置（缺依赖时），失败直指 registry 可达性 |
| D44 | `moon test --target all` 在三个平台全红，报 `cef_browser_capi.h` 缺失 | 依赖图里挂着 `desktop/app`（唯一 import proton 的包），其 native 后端要 CEF；`--target all` 会连带编译它 | 新增 `ci_test_targets.sh`：native 按 `supported_targets` 推导包列表，排除 desktop 与 js-only 包，用例数不缩水 |

**诚实边界**：

1. `desktop/app` 的 native 编译在 runner 上**仍不被覆盖**（需要 CEF 头文件）。它只由本地 G4（有 CEF）与 G11 的桌面产物覆盖。顺带查清：该包目前 **0 条用例**，所以「少测」只发生在「能不能编」，不在「测了多少」。
2. `moon update` 需要访问 `https://mooncakes.io`。本轮验证时该站出现过 133 s 超时（`unable to access .../git/index/`），因此「冷 registry + 真联网」这一段只在本轮早前成功过一次（13.5 s）；断网期间用「拷入本机 `.mooncakes`」模拟已解析状态。**不把网络可达当成已验证**。
3. 本轮**没有**看到远端变绿。修复能否让 run 变绿，要等推送后的新 run；`ci_status.sh --require-green` 的结果另行回写。
4. 三条 workflow 的失败面里，`stable_check` 的 `format diff` / `moon info` 步骤此前是 success，本轮未动它们，也没有在干净检出上重跑（它们依赖 `moon fmt` 与本地工具链版本一致，属已知风险）。

**补充取证（同轮续，推送三次之后）**：上面四条边界里有两条在本轮结束前被推翻了，结果记在这里，因为它们改变了结论的形状。

先打通了一条**零凭据的取证通道**：job 页面里「日志正文」对未登录是 404，但 `<job-annotations>` 区块**公开可读**。于是给 `ci_test_targets.sh` 加了 `::error::`/`::notice::`（转义 `%`→`%25`、换行→`%0A`）与 `$GITHUB_STEP_SUMMARY` 双写，另写 `_build/probe_ann.py` 把任意 workflow 最新 run 的每个 job 的 annotation 拉下来。**这样不必登录也知道哪一步为什么红**——比猜 runner 环境可靠。

拿到三条之前只能猜的事实：

| 新增根因 | 原文（annotation） | 为什么之前查不出来 |
| --- | --- | --- |
| **C. 只要目标含 native，proton 的 prebuild 就会跑** | `Package gtk+-3.0 was not found in the pkg-config search path`、`Package 'x11' not found`、`Failed to run prebuild script for module moonbit-community/proton` | 本机 WSL 恰好装了 gtk+-3.0 与 x11 的 pkg-config（`pkg-config --cflags gtk+-3.0 x11` 有输出），所以 native 在 WSL 上 245/245 全过。**按包排除 `desktop/app` 不够**——prebuild 属于模块层，不看 `-p` |
| **D. BSD 的 find 不认 `-not`** | macOS job 的 annotation 是空的（= 包列表为空 → 脚本按设计 `exit 1`） | 我在 Windows/WSL 上都验证不出，因为那里是 GNU find。最终改用 `git ls-files '*/moon.pkg'`，跨平台一致且天然不含 `.mooncakes/.repos/_build` |
| **E. 覆盖率是两个口径** | `moon coverage analyze` → `Process completed with exit code 255`；`覆盖率 86.9% 低于告警线 90%` | js 目标把 4 个 js-only 包纳入统计，分母 2766（native 是 2657），那部分大量是浏览器胶水。**90% 是 native 口径的线，搬到 js 上必然误报**；而 `analyze` 只认 native trace（js 下报 `error: no coverage runtime data`），`--target js` 不是合法参数 |

远端随之变了三次（每次都有 `ci_status.sh` 日志）：

| run | 提交 | 结果 |
| --- | --- | --- |
| #11 | `894dd6b` | `ui_gate` **success（1m 52s）——项目史上第一个绿的 workflow**；`pages-deploy` 越过 build，红在 `Deploy`；`stable_check` 红在 2 个 check job + coverage |
| #12 | `e4d1c4b` | 拿到 annotation：CI 的 moon 也是 `0.1.20261207`（版本差假设正式排除）、ubuntu 缺 gtk/x11、macOS 无 annotation、windows 绿、coverage exit 255 |
| #13 | `643230d` | `ui_gate` 再绿；**三个平台的 `moon test (CI-safe targets)` 全部通过**；只剩 coverage（analyze 255 + 86.9%<90%）与 pages-deploy 的 `Deploy` |
| #14 | `ade29c9` | `ui_gate` 第三次绿；coverage 的 analyze 步骤已删、告警线改 85（js 口径）；`stable_check` 在本轮收尾时仍排队，`pages-deploy` 仍红在 `Deploy` |

**所以「远端红」的最终成因是四条，不是两条**：依赖图没预热（A，已修，`pages-deploy` 从此越过 build）、依赖图里挂着桌面壳（B，已按包排除）、**native 目标的 prebuild 要 GUI 开发库（C，本轮新发现，因此 CI 不跑 native 并把理由写进脚本输出）**、**覆盖率口径混用（E，已分开声明）**。剩下唯一红的是 `pages-deploy` 的 `Deploy` 步骤：`actions/deploy-pages@v4` 要求仓库 Settings → Pages 的 Source 设为「GitHub Actions」，这是**用户侧的仓库设置**，用当前凭据改不了，也不该由脚本去改。

第四条边界也就此改写：不是「没看到远端变绿」，而是**「`ui_gate` 连续三次 success；`stable_check` 的三个平台测试步骤全绿；只剩一个需要点一下设置的 Deploy」**。

**再补一段（#15–#17）**：上面那句「三平台全绿」只在 #13 成立。#15 起，**macOS job 又红了**，而且红得古怪——annotation 里只有一句 `Process completed with exit code 1`，脚本自己的 `::error::` 一句都没出来。

| run | 提交 | 结果 | 新增信息 |
| --- | --- | --- | --- |
| #15 | `7f91446` | `ui_gate` #8 绿；`stable_check` 只有 macOS 的 `moon test` 红（Linux / Windows 只有 notice） | 红的位置从「coverage」转到「macOS 单点」 |
| #16 | `3e02c0a` | 同上 | 修了 `annotate_error` 里的 BSD sed 兼容问题，**但 annotation 仍只有通用退出码** |
| #17 | `d5f1126` | `ui_gate` #10 绿（连续第 5 次）；`stable_check` 收尾时仍 queued | step 改为 `bash -x` + trace 尾部转 `::error::` |

**D49（上报通道自己会吞错误）**：`annotate_error` 原用 `tr '\n' '\001'` + `sed 's/\001/%0A/g'` 把多行压成一行。**BSD sed 不认八进制转义**，于是 macOS 上任何一次真实失败，都会在「报这个错误」的动作里再失败一次——远端只剩通用退出码，真正的原因被上报通道自己吃掉。Linux / Windows 是 GNU sed，认识 `\001`，所以三个平台里只有 macOS 中招。处置：转义改成 `tr` + `awk`（`ORS` 拼 `%0A`），并加 `ERR` trap 兜底，逃出 `fail()` 的失败也打 `rc` / 行号 / 命令行。

**但 D49 修完 macOS 还是只报通用退出码**，说明它的失败不经过任何带注解的路径。于是把 step 本身改成留证：

```bash
set +e
bash -x scripts/ci_test_targets.sh > ci-test.log 2>&1
rc=$?
[ "$rc" -ne 0 ] && { tail -10 ci-test.log | while IFS= read -r l; do printf '::error::%s\n' "$l"; done; exit "$rc"; }
```

**这不是修好，是把未知变成可观测**：日志正文对未登录 404、annotation 可读，所以让 trace 自己成为公开证据。下一轮 run 的 annotation 会带上「死在哪条命令」，而不是再猜一次 macOS 缺什么。

**诚实边界（本轮最终版）**：① macOS 的 `moon test (CI-safe targets)` **仍未修好，原因也还没拿到**——只知道它不经过带注解的失败路径；② `#17` 在本次收尾时仍在排队（macOS arm64 runner 的容量问题，官方页面明写会排队），所以「trace 能不能定位」本轮**没有验证**；③ `pages-deploy` 的 `Deploy` 依旧红，属仓库 Settings → Pages 的 Source 设置，用户侧一次点击，脚本改不了。

### 2026-12-15（第三十一轮）— 「测试全过了，脚本还是退出 1」

| 分量 | 值 | 说明 |
| --- | --- | --- |
| 测试总数 | 257（js）/ 245（其余三目标） | 不变 |
| 通过率 p | 100%（本机） | 12 段全过，rc=0 |
| 覆盖率 cΔ | 93.1% | 持平（未动产品代码） |
| 需求对齐 | 38/38 闭环（本机） | 未动 |
| 缺陷密度 d | 观测缺陷 1（D51） | 属**脚本自身**的退出语义 |
| 逃逸率 e | 0（按内环口径） | — |
| 远端 CI | `ui_gate` 连续 6 次 success（#20）；`stable_check` 受平台侧故障与 macOS 容量影响 | 见下 |

**本轮问题**：T050 要回答「macOS 的 `moon test` 为什么 exit 1」。

#19 的 trace 终于把范围逼到很小：**第一次 js 测试 257/257 全过**（trace 里能看到 `[ 257 -lt 250 ]`、`[ 0 -gt 0 ]` 全为假），然后脚本**静默退出**，既没走 `fail()`，也没触发 `ERR` trap。

中途有一个诱人的误判：trace 里出现一行 `+ Total tests: 257, passed: 257, failed: 0.`，看着像「字符串被当命令执行」。本机用 `bash -x` 复跑同一条命令，确认这行是 `out=$(...)` **赋值内容的末行**（bash 打印多行赋值时，续行没有 `+` 前缀，只是被 annotation 单行化后看不出来了）。**先验证再下结论，省掉一整轮错误修复。**

**D51**：脚本用 `set -euo pipefail`，而它自己每一步都在显式判定（检查返回码、解析用例数、断言下限）。`set -e` 等于在那之外再插一刀，**这一刀的落点随 bash 版本变**——macOS 的系统 bash 是 3.2.57，Linux/Windows 是 5.x。于是同一份脚本在 5.x 上跑完 12 段、在 3.2 上第一次测试后静默退出，且退出不经过任何我们写过的失败路径。**这类缺陷最难查，因为它不报错、只是不再往下走。**

| 决策 | 做法 | 理由 |
| --- | --- | --- |
| 不信「字符串被当命令」的直觉 | 本机 `bash -x` 复跑，对照 trace 形态 | 一行形状可疑的 trace 不足以立案；验证成本 30 秒，误判成本一整轮 |
| 不给 `set -e` 打补丁 | 直接去掉 `-e`，改成显式判定 | 补丁（`|| true`、`set +e` 包裹）只会让落点更随机；脚本本来就该自己判定 |
| 保留 `-u` 与 `pipefail` | `set -uo pipefail` | `-u` 防拼错变量、`pipefail` 防管道末尾掩盖失败，这两条没有「隐式退出」的副作用 |
| 解析结果必须是纯数字 | `case "$total" in '' \| *[!0-9]*)` 一律判失败 | 否则 `[ "$total" -le 0 ]` 会因非数字报错、被当成假，等于静默放过——同一个坑的变种 |
| 显式 `exit 0` | 主流程末尾写死 | 不用 `-e` 之后，退出码不该是「最后一条命令碰巧成功」 |

**负向取证**（这是本轮的关键，因为「修好了」必须能用「坏掉时是什么样」来证明）：

| 场景 | 期望 | 实测 |
| --- | --- | --- |
| 把 `run_tests 250 --target js` 的下限改成 9999 | 断言失败、`::error::` 单行、`rc=1`、summary 落盘 | `::error::失败：moon test --target js（只跑 257 条，低于下限 9999）：…%0A` ✓，`rc=1` ✓，summary 有环境块与失败块 ✓ |
| 正常全量 | 12 段全过、`rc=0` | 257/257 + 245/245 ×4 + 245/245 ×2，`rc=0` ✓ |

**远端（#18–#20）另有一层问题，与代码无关**：

| run | 现象（原文） | 判断 |
| --- | --- | --- |
| #18 | 6 个 job 里 5 个报 `Internal server error. Correlation ID: 46ca28a0-…`（**同一 run 共用一个 ID**），另一个是 `The job was not acquired by Runner of type hosted` | 平台侧：机器没给到 |
| #19 | macOS **真跑起来了**，留下 bash -x trace（第一次真样本）；Linux/Windows 只有 notice | 唯一可诊断的样本，D51 就出自这里 |
| #20 | 与 #18 同形，新 ID `8762e899-…`；`ui_gate` 同期 **success** | 平台侧故障窗口，不是门禁判定 |

**因此有了一条新的判定纪律**：`Internal server error` / `job was not acquired` **不是「门禁红了」**，而是「平台没给机器」。把它读成红，会让人去改本来没坏的代码；把它读成绿，会让门禁失去意义。正确做法是**单独归一类并说清楚**（已写进 `TESTING.md` §6.10 与 README §8）。

**诚实边界**：① macOS 在 #19 的退出原因已定位（`set -e` 的隐式退出）并已按 D51 修掉，但**新提交的 run（#20）没跑起来**，所以「修完是否变绿」本轮仍**未验证**；② `Internal server error` 与 macOS 容量问题属 GitHub 侧，本机无法复现、更无法修；③ `pages-deploy` 的 `Deploy` 仍要仓库 Settings → Pages 的 Source 设为「GitHub Actions」。

**同轮续（T051 第三项）**：既然平台侧的红会持续出现，光在文档里说「要分开读」不够——**判定工具自己得会分**。于是给 `ci_status.sh` 加了第四种退出码：

| 退出码 | 含义 | 判定依据 |
| --- | --- | --- |
| 0 | 全部 success | — |
| 1 | **门禁失败** | 至少一个 job 有 step 级失败（`data-conclusion` 非 success/skipped） |
| 2 | 证据不足 | 页面读不到，或「不是 success 且归因也读不到」 |
| 3 | **红在平台侧** | 没有任何 step 级失败，且至少一个 job 的公开 annotation 命中 `Internal server error` / `was not acquired by Runner` / `capacity constraints` |

**#21 是这套判定的第一个真实样本**，一次把三类分开：

```
⚠ stable_check #21：平台侧，不是门禁判定
    job 152652665342：internal-server-error、runner-not-acquired、capacity
    （另有 5 个 job 同为 internal-server-error）
✗ pages-deploy #21：门禁判定失败
    job 152653214987 · step Deploy: 2（failure）
判定：1 个 workflow 最近一次是门禁失败（退出码 1）
```

同一份证据，**过去只能说「2 个红」，现在能说清 1 个是平台的、1 个是我们的**。「我们那个」就是 `Deploy` 缺仓库设置，与代码无关——这句话现在有工具背书，不再靠人记。

顺带修掉两个同源的毛病：① `except` 原本只列了 `URLError`/`HTTPError`，实测被 RST 时抛的是 `ConnectionResetError`，于是打出 traceback，把「读不到 → 退出码 2」的设计丢了——现在兜住所有异常；② 「归因读不到」原本被算成门禁红，等于**把不可读判成红**，现在单列 `unknown` 走退出码 2。

**D51 的验证仍欠着**：#18、#20、#21 连续三次，`stable_check` 的 6 个 job 全部 `internal-server-error`，macOS 一次也没拿到机器。所以「去掉 `set -e` 之后 macOS 是否变绿」这句话，仍**没有证据**。

**第三十二轮续（#23–#25）：机器终于给了，但换了一个死法。**

`#23` 是第一次「真跑起来且 step 级失败」的样本：`stable_check #23 · job 153065969252 · step moon test (CI-safe targets): 9`，日志 174 行。**关键细节**：annotation 里有我们自己那行「退出码 1；日志 174 行；bash 3.2.57」，但脚本 `fail()` 打的「失败：moon test …」一句都没有。

| 缺陷 | 现象 | 根因 | 处置 |
| --- | --- | --- | --- |
| **D52** | 脚本调了 `fail()`，远端只看到 workflow 自己那行 rc 诊断，失败正文完全消失 | `annotate_error` 用 `${msg:0:3000}` 截断。moon 的输出是中文＋多字节符号，bash 3.2 的 `${var:0:N}` **按字节切**，切在多字节字符中间就产生非法 UTF-8，**GitHub 静默丢弃整条 annotation**。bash 5 上这段输出短于 3000 字节，所以 Linux/Windows 从没暴露 | 去掉 bash 层截断（长度交给 GitHub）；取样改成「失败的用例行（前 6）+ 末 8 行」，否则只剩尾巴时会被正常输出淹掉 |
| **D53** | #24 的 trace 停在 `+ failed=0`——257 条刚全过、下一条 `if` 的 trace 都还没出现，进程就没了 | 不是判定逻辑退出（那会走 `fail()` 打注解），也不是超时（job 1m42s）。更像**进程被杀**（macOS runner 内存/回收） | 每段测试完成打一条 `::notice::ok <参数>（N 条）`，让「最后完成的是哪一段」变成公开可读的事实 |

**D52 与 D49 是同一类问题的两个变体**：一次是「上报通道自己出错」，一次是「上报通道把消息弄成非法编码」。两次都表现为「脚本明明报了错，远端什么都没看见」——**取证链路本身必须被取证**，否则它的失败会伪装成「没有问题」。

**这一轮的净值**：`#23` 的 174 行日志证明 D51 的修复起效了（脚本不再在 `set -e` 处静默退出，而是走到了 `run_tests` 内部并解析出 257 条），但同时暴露 D53——**它在「第一次测试完成后」被外部终止**。两者要分开记：D51 是「我们自己的退出语义」，D53 是「进程在人家的机器上消失」。

**诚实边界**：① `#25`（带 `::notice::` 的那次）在收尾时读不到——本机到 github.com 的连接持续被 RST/超时，`ci_status.sh` 与 `probe_ann.py` 都只能报「证据不足」，所以「最后完成的是哪一段」**还没有答案**；② D53 是否为内存导致，本轮**没有任何直接证据**，只有「trace 突然停止且无退出码语义」这一条间接线索；③ 因此 macOS 仍未验证为绿。

---

### 2026-12-16（第三十三轮）— 把「某处死了」改成「这一段死了」

**为什么这一轮不继续等网络**：D53 要的答案是「最后完成的是哪一段」，而这个答案不必先从 GitHub 读出来——它可以由**结构**直接给出。macOS 目前把 js 与 wasm/wasm-gc 塞在同一个 step 里，一整段跑完才判死活；只要进程在中间消失，任何失败都只能落到「某处」。把它拆成两个 step，「哪一段消失」就是 GitHub 的 step 状态，不需要日志正文（而未登录读日志正文本来就是 404）。

**做了什么**

| 改动 | 内容 | 为什么 |
| --- | --- | --- |
| `scripts/ci_step_wrapper.sh`（新增） | 把「`bash -x` 落盘 + 失败时翻译成证据 + 成功时打 `::notice::step 结束 …`」抽成一层 | 原来这套逻辑内联在 workflow 的一个 step 里；要拆三段，就得复制三份，三份必然分叉。规则只写一次 |
| `ci_test_targets.sh` | 新增 `--targets <list>`（js / wasm / wasm-gc / native，逗号分隔）与 `--no-check`；参数解析从单参数 `$1` 改成 while 循环；未知目标在解析阶段就 `exit 2` | 让「只跑 js」「只跑 wasm/wasm-gc」成为一等能力，而不是在 workflow 里复制命令 |
| `stable_check.yml` | Darwin 两个 step（`moon test (js)` / `moon test (wasm / wasm-gc)`，均 `--no-check`），ubuntu/windows 保持一次跑完 | 另两平台从未出现消失现象，拆了只是多两个 step |
| wrapper 失败分支 | 新增「trace 末尾最后 3 条 `+` 行」 | 这是 #24 里唯一没被拿来用的证据：trace 停在 `+ failed=0` 说明下一条语句还没开始，把最后几条 `+` 行打出来就能从「某处」缩到「这一条之后」 |

**负向取证（本机，`GITHUB_ACTIONS=true`）**：造一个假脚本「打两行 → `sleep 1` → `kill -TERM $$`」，复现 D53 的形态（进程被外部收走、脚本自己的判定根本没跑）。结果 annotation 依次为：

```
::notice::step 结束 --targets js：rc=143 耗时=1s 日志=8 行
::error::ci_test_targets.sh（--targets js）退出码 143；耗时 1s；日志 8 行；bash 5.2.37(1)-release
::error::trace 末尾 + sleep 1
::error::trace 末尾 + kill -TERM 843
```

**这条负向取证又暴露一个可读性缺陷（D54）**：第一次跑时，`trace 末尾` 里的中文是 `+ echo $'\230\230...'`——bash 在 `LANG` 未设时会把 `echo 中文` 打成八进制转义。本机实测：`LANG` 空 → 转义；`LANG=C.UTF-8` → 正常显示。它**不让判定出错**（八进制仍是合法 ASCII，不会被 GitHub 丢弃），但在 D53 这种「只剩 trace 可看」的场景里，等于把唯一证据变成天书。处置：wrapper 里仅在 `LANG` 与 `LC_ALL` 都未设时兜底 `LANG=C.UTF-8`，不覆盖 runner 的既有设置。

**我自己引入又自己修掉的一个回归**：把 check 段从固定四目标改成遍历 `$TARGETS` 之后，`--targets js` 下只剩 js 的 check，**native 的静态检查被静默丢掉**——而 native 的 check 恰恰是「这台机器不跑 native 测试」时唯一还留在 CI 里的 native 信号。本机日志里 `✓ check 通过（js wasm wasm-gc，--deny-warn）` 是这轮唯一一次抓到它。处置：check 段固定四目标，不随 `--targets` 收缩，并把这段理由写在脚本里。

**本机回归**：`bash -n` 两个脚本均 0；`--targets js --no-check` → 257/257 + 257/257；`--targets wasm,wasm-gc --no-check` → 245/245 ×4；`--targets js` → 四目标 check 通过 + 257/257 ×2；auto 全量 → 6 段测试全绿、`rc=0`。

**诚实边界**：① 这一轮**没有让 macOS 变绿，也不声称变绿**；它改的是「下次死的时候能不能说清死在哪」，验证要等下一次能读到 step 状态的 run；② `#25` 仍读不到（网络持续超时），所以 D53 的**根因**（内存？runner 回收？）依旧未知，只知道「现象发生在 js 段之后」这一定位现在会被 step 状态直接回答；③ 拆 step 让「消失」更容易定位，但也意味着 macOS 的绿灯从此由两个 step 共同构成——如果只有一个绿一个消失，判定是红，这条不能含糊。

**这一轮把「网络不通」这件事也说清了**：`git push`（SSH 22 端口）在这一轮是成功的（`3af71fc → 7ccf091`），而紧接着读 Actions 页面（HTTPS）仍然 `WinError 10060` 超时。所以此前那串「读不到」不是「整条网络断了」，而是**HTTPS 到 github.com 不稳、SSH 通道可用**。这条区别很有用：以后「推上去了但读不回来」不必再怀疑 runner 或凭据，它就是通道差异；`ci_status.sh` 报退出码 2 也不再意味着「我们没有网络」。

---

### 2026-12-16（第三十四轮）— D55：不是被杀，是被 bash 3.2 读串了变量名

**先认错**：macOS 从 #19 起的「静默消失」被归因过三次，前两次都错了。

| 归因 | 当时的证据 | 为什么错 |
| --- | --- | --- |
| D51：`set -e` 的隐式退出 | #19 的 trace 停在赋值内容末行，像隐式退出 | 去掉 `-e` 之后现象**照旧**（#23/#24/#28）。一条修复如果没有让现象改变，它就不是根因 |
| D53：进程被外部杀掉 | trace 突然停止、无退出码语义、job 仅 1m42s | 是我「看起来像」的推测，没有任何内存/信号证据。#29 拿到的 rc=1 与「无信号」直接否掉它 |
| **D55：bash 3.2 把多字节字符的首字节并进变量名** | #29 的原文 | 与全部现象吻合，且可静态复现 |

**决定性的一行**：`#29` 的 macOS job 里，我们的注解终于带上日志末尾 12 行，其中有

```
scripts/ci_test_targets.sh: line 308: TARGETS: unbound variable
```

而 line 308 是 `step "测试（$TARGETS；不需要 CEF / gtk）"`。也就是说：**bash 3.2 在 `$var` 紧跟多字节字符时，会把多字节字符的首字节并进变量名**（`$TARGETS` 被当成 `TARGETS<字节>`），`set -u` 下报 unbound variable 并**立刻退出**，退出码 1，不经过任何显式判定，ERR trap 也不触发。

这一条把整串现象一次解释完：

| run | 现象 | 断点 |
| --- | --- | --- |
| #19 | js 257/257 全过后消失 | `echo "  ✓ $total/$total（moon test $*）"` —— `$total（` |
| #24 | trace 停在 `+ failed=0` | 同上，那句 echo 的下一条 |
| #28 | check 四目标全过后 2s 退出 | 下一次展开就在 308 行的 `$TARGETS；` |
| #29 | check 略过、1s 内退出 | 同一行，且这次带出了原文 |

**为什么只有 macOS**：Linux/Windows 是 bash 5.x，本机 Git Bash 是 5.2.37，都不受影响；CI 的 macOS 是 **bash 3.2.57**（Apple 出于 GPLv3 一直没升级）。所以「本机全绿、CI 红一个平台」这件事，本身就是一个信号：**差异不在代码语义，在解释器版本**。

**修复（28 处，全部 `$var` / `$1` / `$*` 紧跟非 ASCII 字符处改为 `${var}`）**：

| 文件 | 处数 | 说明 |
| --- | --- | --- |
| `ci_test_targets.sh` | 15 | 含 `$total（`、`$*（`、`$TARGETS；` 等 |
| `quality_gate.sh` | 5 | `$have_http，`、`$ui_line（` |
| `trace_matrix.sh` | 3 | `$vpath：`、`$CLOSED（` |
| `ollama_probe.sh` | 3 | `$BASE（`、`$MODEL（` |
| `check_distribution.sh` | 4 | `$EXPECT（`、`$EXE，` |
| `ci_status.sh` | 1 | `$ORIGIN）` |
| `proton/package.sh` | 1 | `$arg（` —— **递归扫描才发现**，只扫 `scripts/*.sh` 会漏 |

**新增门禁 G12（`scripts/check_multibyte_var.sh`）**：静态扫描 `scripts/**.sh`，报「多字节字符紧邻变量展开」。理由很直接——这个缺陷在 bash 5 上永远绿，本地跑一万遍也发现不了，**只能靠静态检查代劳**。它本身也在这一轮踩了一次坑：#30 里它在 macOS 上 `exit 1` 却零输出（正是它要防的「静默退出」发生在了自己身上），处置是把 python 的 stdout+stderr 一起捕获打印、异常走 traceback，并把该 step 限定在 Linux（检查与平台无关，测试内容是同一份）。

**同轮的其他改动（都是为了让「消失」可读）**：

| 改动 | 作用 |
| --- | --- |
| `runner.os` 条件 `'Darwin'` → `'macOS'` | 这是 GitHub 给的值，写 `Darwin` 会让 `== 'Darwin'` 永假、`!= 'Darwin'` 永真——#28 就是因此仍在 macOS 跑全量段，拆分等于没做 |
| 失败证据压成**一条** error 注解 | GitHub 单 job 的 error 注解上限是 10 条；#28 的 10 条里 7 条被零碎 trace 行占掉，真正要看的「rc=1 但无 fail 注解」被挤到后面 |
| wrapper 用 `tee` + `PIPESTATUS[0]` | 原来纯重定向把子脚本输出全吞进文件，GitHub 日志里只剩结束后几行 |
| 每个 `step` 实时写 step summary + `::notice::` | step summary 是逐行追加的，进程后来死了，之前写的行仍在——这是「静默消失」时唯一还能读的进度 |
| `EXIT` trap 兜底 | 覆盖一切**未经 `fail()`** 的退出（unbound variable、语法错、别处的 exit），带 rc 与最后一条命令。它盖不住 SIGKILL，那半边仍交给 wrapper |

**修复之后 macOS 真的绿了（这是本轮唯一一条不需要推断的结论）**：

`#31`（`e42a199`）与 `#32`（`d191dbb`）连续两次整体 `SUCCESS`。`#32` 的 macOS job `153157498809` 上，两条 notice 是原文：

```
moon test (js)              step 结束 --targets js --no-check：rc=0 耗时=16s 日志=358 行
moon test (wasm / wasm-gc)  step 结束 --targets wasm,wasm-gc --no-check：rc=0 耗时=18s 日志=600 行
```

同一 job 的 `ok --target` 行给出用例数：js `257` ×2（debug + release）、wasm `245` ×2、wasm-gc `245` ×2；环境行是 `Darwin 25.6.0 arm64；bash 3.2.57(1)-release`。

对照 `#29` 的同一台机器：check 略过之后 **1 秒内退出、rc=1、`line 308: TARGETS: unbound variable`**。同一份测试、同一台 runner 型号、同一个 bash 3.2.57，改的只是 28 处 `${var}`——**这就是根因的判决性证据**。

**诚实边界**：① macOS 变绿的范围是「CI 可判定集」：四目标 check + js / wasm / wasm-gc 的 debug 与 release；**native 测试仍不在 CI 里**（CEF / gtk 依赖，本机 G4 负责），这条老边界没有变；② `pages-deploy` 的 `Deploy` 仍红，需要仓库 Settings → Pages 把 Source 设为「GitHub Actions」，属用户侧一次点击，本轮无法代做；③ ~~G12 在 macOS 上那次 `exit 1` 的具体原因仍未查明~~ → **已查明，见下方 D56**（macOS runner 的 `python` 是 Python 2.7，stdout 为 ASCII，打印中文抛 `codecs.charmap_encode`）；④ D51（`set -e`）与 D53（进程被杀）的结论撤回：前者改动无害可留，后者只是推测。

---

### 2026-12-16（第三十五~三十六轮）— D56：门禁自己在 macOS 静默退出

**第三十五轮**先做了一件不必写代码的事：把 D51 的旧结论从**事实文档**里撤掉。`quality-log` 不改历史（它记的是当时的判断），但 `TESTING.md` 与报告必须改——`TESTING.md` §6.11 的 D51 行改为「~~set -e~~ 已撤回，真因是 D55」并保留原验证记录，`#23` 那句「D51 修复起效」改为「只说明退出点换了位置」。这是同一轮里第二次犯同一类错：**把「现象变了」当成「根因找到了」**。

然后去掉 G12 step 的 `if: runner.os == 'Linux'`，让三平台都跑。

**`#34` 因此红了（D56）**。macOS job 的 error 注解原文里有：

```
multibyte-var guard (bash 3.2 hazard)  return codecs.charmap_encode(input,self.errors,encoding_table)[0]
```

`codecs.charmap_encode` 是 **Python 2** 的 ascii 编码器。也就是说：**GitHub 的 macOS runner 上 `python` 是 Python 2.7**，stdout 编码是 ASCII，脚本里任何一个中文 `print`（`✓ …` / `✗ …`）都会抛 `UnicodeEncodeError` 并以 1 退出。

| 层 | 事实 |
| --- | --- |
| 直接原因 | Python 2.7 + ASCII stdout，打印中文抛 `UnicodeEncodeError` → exit 1 |
| 为什么本机与 Linux 绿 | 那两处的 `python` 是 Python 3，stdout 是 UTF-8 |
| 为什么变得刺眼 | 一道**防「静默退出」**的门禁，自己静默退出了 1。#30 那次「exit 1 却零输出」也是它，当时日志没带出来才成了「未解」 |

**修复**：`check_multibyte_var.sh` 只接受 `python3`；读到 `python` 时用 `python -c 'import sys; sys.stdout.write(str(sys.version_info[0]))'` 验版本是 3 才用（注意这里不能 `print`，那行本身就会崩）；两者都没有则打印三条理由 + `::notice::G12 跳过` 并 `exit 0`——**明确跳过，不是静默失败**。workflow 该 step 恢复 `runner.os == 'Linux'`，注释里写明三条理由：脚本内容与平台无关、只需跑一遍、以及 #34 这个教训。

*为什么不是「三平台都跑更保险」*：这道检查的内容是一份静态文本，三个平台看的是同一份文件；把它铺到三平台得到的不是更多信息，而是更多失败面。**能跑的地方跑，跑不了的地方说清楚为什么**，比「哪里都跑」更接近有效。

**验绿（`#35`，`fbd83ec`）**：整体 `SUCCESS`，6 个 job 全绿。

| job | 结论 |
| --- | --- |
| Windows（`153189016187`） | `▶ 静态检查（四目标）` → js `257` / wasm `245` / wasm-gc `245`，debug 与 release 各一遍，全 `ok` |
| macOS（`153189016025`） | `moon test (js) step 结束 … rc=0 耗时=13s 日志=358 行`；`moon test (wasm / wasm-gc) … rc=0 耗时=14s 日志=600 行`；`Darwin 25.6.0 arm64；bash 3.2.57(1)-release` |
| Ubuntu（`153189015741`） | coverage `--target js`，`moon coverage analyze 只支持 native trace` 走 notice |

**这是连续第三次整体绿**（`#31`、`#32`、`#35`），中间只夹了一次由我自己加的检查引起的红。

**诚实边界**：① `python` 与 `python3` 在 macOS 上是**两件不同的事**，这条已写进脚本注释与 `TESTING.md`，避免下次有人「顺手改回 python」；② G12 现在只在 Linux 上守，**macOS 侧的多字节行为由真实运行验证**（`#35` 的 macOS 测试段 rc=0 就是证据），静态检查不再覆盖它；③ `pages-deploy` 的 `Deploy` 仍需仓库 Settings → Pages 把 Source 设为「GitHub Actions」，本轮无法代做；④ native 测试仍不在 CI（CEF / gtk 依赖），由本机 G4 与 G7 负责，口径与之前一致。

---

### 2026-12-16（第三十七轮）— T049：把「这台机器能跑」变成「哪台机器都能跑」

**问题一直很清楚，只是没被当成问题**：CI 的 native 目标跑不起来，因为 `moonbit-community/proton` 要 CEF 头文件、prebuild 要 gtk+-3.0 / x11。过去三轮的处理方式是**绕**——`-p` 按包限定、auto 模式不跑 native、把「未跑 native」打印成判定的一部分。这些都对，但都只是把问题标注清楚，没有消解它。

这一轮换了个角度：**不是让 native 穿过 proton，而是让 proton 不在这条路上**。

**取证（先证明假设，再动手）**：

| 实验 | 结果 |
| --- | --- |
| 往 `desktop/app/main.mbt` 注入语法错，跑主模块 `moon check --target native` | 报的是 `desktop/app/main.mbt:34` 的错 → 它在编译面里 |
| 新建 `desktop/moon.mod`（内容只有一个模块名与 proton 依赖）后重复上一步 | `Finished. moon: no work to do` → **模块边界生效，主模块完全不碰它** |

第二个实验只说了一句 `no work to do`，但它把整件事定下来了：MoonBit 的模块边界是硬的，子目录里有 `moon.mod` 就成了另一个模块，主模块的编译图不再包含它。

**做法**：桌面壳拆成 `walkzzz/apo-desktop`（`desktop/moon.mod`），主模块 `moon.mod` 去掉 proton。依赖只剩 `mooncry` / `moonrand` / `rabbita`。

**判据（比「我这台能跑」硬）**：在干净 clone 里 `rm -rf .mooncakes _build`，再跑 `moon check --target native --deny-warn`：

```
Finished. moon: ran 46 tasks
.mooncakes/moonbit-community/  →  rabbita
出包计数：grep -c proton .mooncakes  →  0
```

**一个 proton 包都没拉**。这比「在没有 gtk 的机器上跑通了」更强：不是这次碰巧不需要，而是**依赖图里根本没有它**，于是任何一台有 C 编译器的机器都能跑。

*（补充：本来想在 WSL 里做「拆分前红 / 拆分后绿」的对照，结果 WSL 恰好装过 gtk 与 x11 的 pkg-config，拆分前也是绿的——这个对照不成立。所以改用上面的依赖图判据。记下来是因为它验证了 README 里那句老话：**这台机器能跑，不等于 runner 能跑**。）*

**收益**：CI 的 Linux job 从「js / wasm / wasm-gc」变成「四目标全量，含 native 245 条」。

`#37`（`f00dc6b`）整体 `SUCCESS`，Linux job `153239491041` 的 notice 原文：

```
moon test (four targets, incl. native)
  ▶ 测试（js wasm wasm-gc native；不编桌面壳，不需要 CEF / gtk）
  ok --target js（257 条） / wasm（245 条） / wasm-gc（245 条） / native（245 条）
  ▶ 发布态测试（js wasm wasm-gc native）
  ok --target js --release（257 条） / native --release（245 条） …
```

**这是本仓库第一次在 CI 上跑 native 测试。**

**顺带修掉一个空洞**：G11 声称检「native 入口」，代码却检的是 `cmd/main/main.mbt`——那是 **Web** 入口（`supported_targets = "js"`）。这个错位一直存在，只是拆模块之后它变得更刺眼：桌面壳搬走了，G11 仍在看旧位置。现在改成检四件事：`desktop/moon.mod` 存在且模块名正确、它声明了 proton、**主模块 `moon.mod` 没有 proton**、`desktop/app/main.mbt` 有 `async fn main`；Web 入口另立一条。负向验过：往主模块加回 proton → `✗ 主模块 moon.mod 又出现了 proton 依赖——这会让 CI 的 native 目标重新要求 CEF / gtk`，rc=1。

**诚实边界**：① native 只进 Linux job（ubuntu-latest 自带 gcc，确定能编）；Windows 的 native 要 MSVC 环境、本仓库没验过，macOS 沿用 T052 的两段拆分保可读性——**不为「三平台对齐」把 native 塞进另外两个 job**；② 桌面壳自己的编译仍不在 CI（它要 CEF），`desktop/app` 目前 0 条用例，只由本机 G4 与 G11 的桌面产物覆盖，**「CI 四目标全绿」不等于「桌面壳验过了」**；③ `desktop/.mooncakes` 是新增的依赖缓存目录（已 gitignore），首次构建要在 `desktop/` 下 `moon update`；④ `pages-deploy · Deploy` 仍需用户侧一次点击，与上一轮相同。

---

### 2026-12-16（第三十八轮）— T054：桌面壳的四条决策，现在有人守了

**上一轮刚刚做了一件事，这一轮就看见了它的副作用**：把桌面壳拆成独立模块解决了 native 进 CI 的问题，同时也把它彻底挪出了 CI 的视野——`desktop/app` 要 CEF，进不了四目标，于是它在全仓库里**长期是「0 条用例 + 0 条门禁」**。

**这四条决策的共同点是「删掉不会报错」**：

| 决策 | 删掉/改错的后果 |
| --- | --- |
| `single_instance(enabled=true)` | Proton 只在应用自己拥有单实例路由时，才把浏览器数据目录指到 `<UserData>/browser`；删掉则多实例运行时拿到临时 profile，表现为「刷新能恢复、重开进程就清空」——**SC-007 残** |
| `@proton.asset(...)` 而非 `@proton.file(...)` | `file://` 源的 IndexedDB 受限，同样伤 SC-007 |
| 资源路径 `"dist/index.html"` | dev 下资源根是工程根、打包后在 `Resources/dist/`，两处必须同一相对路径；写错则打包后白屏 |
| `debug(enabled=false)` | 打包应用带着调试口上线 |

它们全部编译得过、包打得出来。**「能编译」在这里是最没用的信号。**

**做法**：新增 G13 `scripts/check_desktop_contract.sh`，把四条变成 grep 判据，另加入口形态（`async fn main`、`run_or_abort()`）与模块声明（`supported_targets`、`pkgtype`、`preferred_target`）的交叉确认。纯文本判定，不需要 CEF，三平台都能跑。接在 `quality_gate.sh` 的 G11 之后、G12 之前，并在 `stable_check.yml` 里作为独立 step。

**两种负向取证都做了**（这是这一轮真正花时间的地方）：

| 取证 | 结果 |
| --- | --- |
| `--selftest`：脚本自己造坏样本（去 single_instance、asset→file、debug 打开、dist 路径写错） | 四条决策逐条报红，`✓ 自测通过：坏样本被全部拦下`，样本随后删除 |
| 真实修改：真的从 `main.mbt` 删掉 `single_instance(enabled=true)`，跑完整门禁 | `✗ 桌面壳契约不成立`，GATE rc=1；恢复后 rc=0 |

第二种比第一种重要：`--selftest` 证明「检查写得够紧」，真实修改证明「这条门禁挂在正确的文件上」。**只做第一种，等于自己出题自己判卷。**

**一个过程中发现的自己的错误**：把 G13 段插入 `quality_gate.sh` 时，`gate_ui` 被复制成了两行——两次编辑各带了一次。`bash -n` 不会报（重复调用合法），完整门禁也不会红（第二次跑同样的东西），只有读代码能发现。修正后顺序是 G10 → G11 → G13 → G12…，为了让编号递增改成了 G11 → `gate_ui` → G12 → G13。**「能跑」与「对」是两件事，这一条又一次成立。**

**诚实边界**：① G13 证明的是**契约写在代码里**，不证明窗口开得起来、页面真的加载、IndexedDB 真的能恢复；后者归本机 G4、G10 与 `scripts/proton/desktop_smoke.ps1`。**一条 grep 换不来一次真实启动，这里不假装能换**；② `desktop/app` 仍然 0 条测试用例——这一轮补的是「契约门禁」，不是「用例」，两者的覆盖率记法完全不同，不要混为一谈；③ 若哪天这四条里有决策被合理地改掉（比如窗口尺寸、debug 用途变化），要先改脚本头的理由再改代码，否则红的是门禁而不是实现。

---

### 2026-12-16（第三十九轮）— T055：`queued` 不是红

**这一轮没有改一行业务代码，改的是「看远端状态」的那个工具。**

推完 T054（`356c850`）后按惯例跑 `ci_status.sh`，它给出：

```
stable_check.yml  #39  queued  Queued  356c850
✗ stable_check.yml #39（356c850）：门禁判定失败
判定：1 个 workflow 最近一次是门禁失败（退出码 1）
```

**`Queued` 不是 `failure`。** 那个 run 刚推上去，还没被 runner 接手，`conclusion` 键根本不存在。旧逻辑只有一条判断——`latest["concl"] != "success"`——于是「没有结论」被当成了「结论是红」。

**与前面几轮是同一族错误**：T031 把「读不到」判成红（改成退出码 2），这里把「还没跑」判成红。三次的形状完全一样：**把「没有信息」当成「信息」。**

**修法**：

| 状态 | 归到哪 | 退出码 |
| --- | --- | --- |
| `queued` / `in_progress` / `waiting` / `pending` / `requested` | 「尚未跑完」，单独一节打印，并进 `unknown` | 2（证据不足） |
| 其它非 success，有 step 级失败 | 门禁红 | 1 |
| 其它非 success，无 step 级失败但命中平台文案 | 平台侧 | 3 |

修完的原文：

```
▶ 尚未跑完（不是红：没有结论就不判）
  … stable_check.yml #39（356c850）：queued，等它跑完再看
? stable_check.yml 最近一次 #39（356c850）不是 success，且尚未跑完（queued），没有结论可判
判定：1 个 workflow 的证据不足，不能判红也不能判绿（退出码 2）
```

**过程中自己引入并修掉两个 bug**，都是「列表定义位置」这类低级错误：

| bug | 症状 |
| --- | --- |
| `unknown` / `pending` 在主循环之后才初始化 | 循环里 append 时 `NameError: name 'unknown' is not defined`——脚本自己崩了，退出码反而是 1 |
| 修完第一处后，赋值语句留在循环后，重复两遍 | 列表被重置，循环里收集的 `pending` 全丢，判定又回到「没有未跑完的」 |
| 第三处：`bash -n` 通过、逻辑却不成立 | 只有真跑一次才看得见。**语法检查证明不了行为** |

**证明修好的方式**：不是读代码，而是拿当时真实的 `queued` 状态复跑——它从「✗ 门禁判定失败 / rc=1」变成了「… 尚未跑完 / rc=2」。同一份远端状态，两种读法，差别就是这一轮的全部内容。

**诚实边界**：① 这次修的只是**读法**，`#39` 本身的结论我并不知道——它在写作时仍在排队（macOS arm64 容量，`Due to capacity constraints` 那句警告又出现了），「不知道」就要说不知道；② 退出码 2 现在有两个来源（读不到 / 未跑完），两者在输出里分节打印以示区别，但**调用方若只看退出码，无法区分**——这是刻意的：凡「没有结论」都不该被当成红或绿；③ `pages-deploy.yml` 的 `#39` 是 `success 34s`，`Deploy` 不再红——那是仓库 Settings → Pages 被改成「GitHub Actions」的结果，不是这一轮改的。

### 2026-12-16（第四十轮）— T056：只认「最新一次」，等于没有历史

**`#39` 后来有了结论，而它证明 T055 修对了方向、也暴露了下一个洞。**

排了 15 分 4 秒之后，平台把 `#39` 判成 `failure`，6 个 job **全部**带同一条注解：

```
Internal server error. Correlation ID: 01552663-a929-4577-be20-7b5f5cbed7b7
```

其中一个 macOS job 另带 `was not acquired by Runner of type hosted` 和 `Due to capacity constraints`。抽查 job `153266167533` 的全部 step：

```
step 1: Set up job                  -> success
step 2: Run actions/checkout@v4     -> success
step 3: escape rate watch           -> success
step 6: Post Run actions/checkout@v4 -> success
step 7: Complete job                -> success
```

**从 `Set up job` 到 `Complete job`，没有一条 `run:` 失败。** 这个红不在本仓库的任何一行上。这正是退出码 3 存在的理由。

**但当时判不出来**：`ci_status.sh` 只认「最新一次」。`#39` 红掉的同时 `#40`（`2368ada`）已经推上去并排队，latest 立刻变成了一个 `queued` 的 run。于是「`#39` 到底算红还是平台侧」这件事，**只能靠翻网页**——判定器自己看不见它。

这与前面几轮仍是一族：T031 读不到就判红、T055 没跑完就判红，这一轮是**看得见却不许看**。三次都是「没有信息被当成信息」，只是这次「没有信息」是我自己造成的：我把窗口开在「最新」，历史就永远在窗口外。

**修法**：

| 用法 | 行为 |
| --- | --- |
| `--run <N>` | 只判指定的那一个 run；窗口里没有它 → 记「读不到」并退出码 2，**不悄悄退回最新一次** |
| `--run` 未配 `--workflow` | 直接拦下，退出码 2 |
| 不给 `--run` | 行为与之前完全一致 |

第三条规则是这一轮真正学到的：**run 号是每个 workflow 各自的一条序列**。`stable_check` 的 `#39` 和 `ui_gate` 的 `#39` 是两个毫不相干的 run。第一次试 `--run 39 --limit 3` 时，`ui_gate` 最近 25 次里根本没有 39 号，它被记成「读不到」，整体退回退出码 2——**一个纯粹的用法错误，长得跟网络故障一模一样**。这类错误不该靠人眼看输出分辨，应该在入口断掉。

**同一份 `#39` 数据，三种读法**：

```
--run 39（不配 workflow）                     → rc=2「必须配 --workflow」
--run 39 --workflow stable_check.yml --steps  → rc=3「平台侧，不是门禁判定」
                                              job 153266167533：internal-server-error
                                              job 153266167799：internal-server-error
                                              job 153266167096：internal-server-error
                                              job 153266167495：internal-server-error、runner-not-acquired、capacity
                                              job 153266167721：internal-server-error
                                              job 153266167863：internal-server-error
```

而在 T055 修好之前，同一份数据得到的是「✗ 门禁判定失败 / rc=1」。

**这个开关造出来当天就用上了，而且给出了这一轮最有说服力的一组对照。** 本轮的 `be27f83` 推上去之后：

| run | 提交 | 内容 | 结论 | 时长 |
| --- | --- | --- | --- | --- |
| `#39` | `356c850` | T054 | `failure`，6 job 全 `internal-server-error`；`--run 39` 复盘判 **rc=3 平台侧** | 15m4s |
| `#40` | `2368ada` | T055 | `failure`，6 job 全 `internal-server-error`，一个另带 `runner-not-acquired` + `capacity`；`--run 40` 复盘判 **rc=3 平台侧** | 15m3s |
| `#41` | `be27f83` | T056（本轮） | **`success`，rc=0** | **2m8s** |
| `#42` | `d444991` | T056 文档回写 | **`success`，rc=0** | 6m11s |
| `#43` | `6e9e439` | 边界更正 | **`success`，rc=0** | 1m28s |

`#39` 是 15m4s，`#40` 是 15m3s——**两次「失败」的时长几乎相同，而真正跑起来的那几次是 2 分 8 秒、1 分 28 秒**。如果把这 15 分钟读成「测试很慢」，就会去优化根本不慢的东西；如果把它读成「代码坏了」，就会去改本来没坏的代码。这正是退出码 3 与 `--run` 合起来的价值：**同一个红，能当场给出「这不是你的错」的证据。**

三次连续绿（`#41`/`#42`/`#43`）也顺带说明了另一件事：`#39` 与 `#40` 的 15 分钟**不是经常性成本，是平台抖动**——同一份工作流，绿的时候 1–6 分钟。

**诚实边界**：① `--run` 只能在窗口内找（默认 25 次），更早的 run 仍需放大 `--limit`；② 它判的是**归因**，不改变「红在平台侧也不算绿」这条铁律——`#40` 按 3 处理，`#41` 的 `success 2m8s` 才是那个绿；③ `#39`/`#40` 为何都要 15 分钟才被平台判死，我没有答案——`Correlation ID` 是给 GitHub 支持用的，我读不到它背后的东西，能说的只有「step 级全绿 + 注解在 job 层」；④ 本机 G1–G13 全过（G10 当时为 14/16、跳过 2 项；真因见 T058——探测超时 3s 贴边，不是模型不在线）。

### 2026-12-16（第四十一轮）— T057：一条看起来成立的规律，被一条 5 分 44 秒的真红推翻

**上一轮结尾我写了「`#39`/`#40` 为何都要 15 分钟才判死，我没有答案」。这一轮先把能读的读了。**

job 页的 `started`/`completed` 是 JS 渲染的，静态 HTML 里只有一个 `createdAt`（`#40` 的 `153275203043` 是 `08:36:15Z`，run 本身 `08:36:06Z`，差 9 秒）；run 页根本没有 `embeddedData`。所以「那 15 分钟花在哪」在公开页面上**确实取证不了**——这条结论不变，变的是它现在有取证过程的记录，而不是一句托词。

**能读的是时长本身。** 把 run 时长与同一 workflow 成功 run 的中位数放在一起，两簇分离得异常干净：

| run | 时长 | 相对中位数（94s） | 归因 |
| --- | --- | --- | --- |
| `#34` | 1m1s | 0.6× | 门禁失败 rc=1（真红：D56） |
| `#30` | 1m3s | 0.7× | 门禁失败 rc=1 |
| `#29` | 1m6s | 0.7× | 门禁失败 rc=1（D55） |
| `#23` | **5m44s** | **3.7×** | **门禁失败 rc=1（真红）** |
| `#27` | 15m19s | 9.8× | 平台侧 rc=3 |
| `#39` | 15m4s | 9.6× | 平台侧 rc=3 |
| `#40` | 15m3s | 9.6× | 平台侧 rc=3 |

看到前四行与后三行，第一反应是「**15 分钟 = 平台侧，1 分钟 = 门禁**」，阈值取 5 分钟就分得开。差一点就这么写进文档了。

**`#23` 拦住了这件事。** 它 5m44s、3.7 倍，是**真正的门禁红**（`579ebce` 那次 `rc=1`）。只要它在，任何「按时间判红」的写法都是错的——真红可以慢到 3.7 倍，平台侧也可能并不慢。**两簇看起来分离，是这 25 个样本的巧合，不是机制。** 机制性的说法只有一条：真红在测试步骤就 `exit 1`，平台侧红是 runner 没给到手，两者耗时分布本就不同，但**分布不同不等于可以互相推断**。

**修法**：把倍数**当旁证打印，末尾写明「旁证，不作判据」**，判据仍然是 step 级失败与 job 层注解。

```
⚠ stable_check.yml #40（2368ada）：平台侧，不是门禁判定
    时长 903s，同一 workflow 成功 run 的中位数 94s（9.6×；旁证，不作判据）
    job 153275203774：internal-server-error
    …
```

代码里那行注释直接写了 `#23`：

```python
# 旁证，不是判据。实测两簇：真门禁红 1m1s / 5m44s（#34 / #23），
# 平台侧 15m3s–15m19s（#39 / #40 / #27）。#23 这条 5m44s 的真红，
# 就是「别按时间判红」的反例——判据始终是 step 级失败与 job 层注解。
```

**这一轮真正的内容不是加了一行输出，而是「查历史」这个动作救了一次误判。** 如果我只看 `#39`/`#40`/`#27` 三个样本，规律完美成立；拉到 25 个 run，反例就自己跳出来了。**小样本里成立的规律，通常只是小样本的性质。**

**诚实边界**：① 「那 15 分钟花在哪」仍然不知道，能说的只有「step 全绿 + 注解在 job 层 + 时长离群」，三者合起来指向平台，但**没有一条直接测到等待本身**；② 中位数只统计窗口内 `success` 的 run，窗口默认 25 次，跨 workflow 不通用（每个 workflow 自己算自己的）；③ `#23` 是哪一处真红，本轮只确认了 `rc=1`，没有回去重读它的 step 详情——那是 T052 已经查过的 D55 现场；④ 本机 G1–G13 全过（G10 当时为 14/16、跳过 2 项；真因见 T058——探测超时 3s 贴边，不是模型不在线）。

### 2026-12-16（第四十二轮）— T058：`ollama list` 列得出 9 个模型，门禁却说「本地模型未启动」

**这一轮不是从代码开始的，是从一条命令的输出开始的。** `ollama list` 能列出 9 个模型、`qwen3:8b` 也在——而 `ollama list` 只有在服务在线时才列得出来。可 G10 的日志已经连续十几轮写着：

```
[环境] 本地模型（localhost:11434）：未启动——依赖语义解析的断言将记为「跳过」
US-1   多步编排闭环   —   跳过：本地模型未启动，任务只能走规则解析
```

一句话里有两件事都可能是错的：**服务可能没起**，或者**我没问到**。先查服务：

```
api/tags OK，模型数=9
  qwen3:0.6b / qwen3:latest / moondream:latest / deepseek-r1:8b / llama3:latest
  nomic-embed-text:latest / minicpm-v:latest / qwen3:8b / llama3:8b
```

服务在线。那就只剩「我没问到」。再看探测怎么写的——一行：

```powershell
$script:LlmUp = (Invoke-WebRequest 'http://localhost:11434/api/tags' -TimeoutSec 3).StatusCode -eq 200
```

**3 秒。** 实测这台机器上这个端点：

| 次数 | 阈值 | 结果 | 用时 |
| --- | --- | --- | --- |
| 1 | 10s | 200 | 2061ms |
| 2 | 10s | 200 | 2052ms |
| 3 | 10s | 200 | 2041ms |
| 4 | 10s | 200 | 2041ms |
| — | **2s** | **超时** | 2028ms |
| — | **1s** | **超时** | 1005ms |

稳定在 2.04–2.06 秒，而阈值是 3 秒——**余量不到一秒**。G10 同时还要起 python 静态服务与无头 Edge，超支是常事。于是「探测超时」被写成「本地模型未启动」，一写就是十几轮，每一次都让人去启动一个本来就在跑的服务。

**这是同一族错误的第四次**：T031 把「读不到」判成红，T055 把「没跑完」判成红，T056 把「看不见」当成不存在，这一次是**把「没问到」说成「它没有」**。四次的形状一模一样——**没有信息被当成了信息**。

**修法**（`ui_story_check.ps1`）：

| 项 | 修前 | 修后 |
| --- | --- | --- |
| 超时 | 3s | 10s（实测 2s，留 5 倍余量） |
| 重试 | 无 | 3 次，间隔 500ms |
| 状态 | 布尔 `LlmUp` | 三态 `online` / `probe_failed` / `forced_offline` |
| 措辞 | 「未启动」 | 「探测失败（第 3 次失败：HttpRequestException（4110ms））——这是「没问到」，不是「没启动」」 |
| 跳过理由 | 写死「本地模型未启动」 | 按状态生成，`probe_failed` 时明写「不能判定为「未启动」」 |
| 可测性 | 只能停 Ollama 去赌 | 新增 `APO_LLM_PROBE_URL`（默认真地址），指到没人听的端口即可复现探测失败 |

**正向取证（同一台机器、同一套断言，只改阈值）**：

```
[环境] 本地模型（localhost:11434）：在线
[环境] 跳过预算：2 条（超支 exit 4）
US-7   LLM 接入提示         ✔
US-1   多步编排闭环           ✔
US-7   LLM 语义解析         ✔
通过 16 / 16
跳过预算 2 条，实际 0 条——未超支
```

**14/16 → 16/16，跳过 2 → 跳过 0。** 十几轮里被当成「环境常态」的那两项，其实一直是能跑的。

**负向取证（`APO_LLM_PROBE_URL=http://localhost:9/api/tags`）**：

```
[环境] 本地模型（localhost:11434）：探测失败（第 3 次失败：HttpRequestException（4110ms））——这是「没问到」，不是「没启动」；依赖语义解析的断言将记为「跳过」
US-1   多步编排闭环   —   跳过：本地模型探测失败（…），不能判定为「未启动」，任务只能走规则解析
通过 14 / 16（跳过 2，失败 0）
跳过预算 2 条，实际 2 条——未超支
```

探测失败**没有被吞成通过**（仍 14/16、仍跳过），也**没有被判成红**（`rc=0`，未超预算）——它落在该落的地方：如实说「没问到」。

**顺带修掉一处历史陈述**：前两轮的「诚实边界」里我写过「G10 为 14/16，跳过 2 项因本地模型不在线，属已知常态」。那句话把原因判错了，已就地更正为「真因见 T058——探测超时 3s 贴边，不是模型不在线」。**结论（14/16）没变，变的只是它为什么是 14/16。**

**诚实边界**：① `2041–2061ms` 是**这台机器**的读数，别处的 Ollama 可能更快或更慢，10 秒不是普适真理而是五倍余量；② 三次重试与 500ms 间隔也是经验值，`probe_failed` 的真因（连接被拒 vs 超时）只体现在异常类型上，没有细分；③ `APO_LLM_PROBE_URL` 只为取证存在，**它能让探测失败，也能让人把地址指到别处去凑一个 16/16**——这是一条刻意的后门，代价写在这里；④ 本机 G1–G13 全过，G10 为 **16/16**。

### 2026-12-16（第四十三轮）— T059：全仓库唯一能证明「窗口真能开」的脚本，从没被跑过

**先确认这一轮要补的不是旧账。** 上几轮一直挂着的 `FR-027` / `SC-009` 摘白，这轮先查了一遍现状：

```
FR-027   ✅ closed(v) 验证器 scripts/check_distribution.sh：…
SC-009   ✅ closed(v) 验证器 scripts/check_distribution.sh：…
汇总：closed=38（含验证器形态 2）untested=0 orphaned=0 missing=0 pending=0
```

白名单已经是空的。T045 的「显式验证器」形态确实把那条洞堵上了，这一轮不需要再动它。

**真正的洞在另一处。** G13 的脚本头自己写着「一条 grep 换不来一次真实启动，这里不假装能换」，把这件事交给了 `scripts/proton/desktop_smoke.ps1`；G11 的判据是「`desktop_smoke.ps1` 存在且含 `remote-debugging-port`」。把两句放在一起看，问题是显然的：

> 全仓库唯一能证明「桌面窗口真能开、首屏真能读、IndexedDB 真能恢复」的脚本，**没有任何门禁驱动它**。它要求人先手动启动打包应用，于是「它还能跑」只是记忆，不是证据。

而这恰好是 `desktop/app` 长期「0 条用例」的另一半含义：不是没人写，是**它的验收形态注定不是单元测试**（32 行全是 Proton API 调用，没有可单测的纯逻辑），于是证据只能来自「真的跑一次」——而「真的跑一次」从没被自动化。

**做法**：新增 G14 `scripts/check_desktop_runtime.sh`，四步闭环：

| 步骤 | 做什么 | 为什么这样做 |
| --- | --- | --- |
| 起 | 启动 `desktop-dist/apo/apo.exe`（带 `--remote-debugging-port=9223` + LNA 开关） | 不带 LNA 开关时 loopback 请求会悬停（D12/D13） |
| 等 | 轮询 CDP 端口，上限 40s | 实测 1 秒内就绪，40s 是留给冷启动的余量 |
| 探 | `desktop_smoke.ps1 -Probe`（只读） | 只读就不需要 Ollama，也不改持久层 |
| 收 | `trap` + `taskkill //T //F` 杀进程树 | 与 G10 同一规矩：不留自启进程给下一轮复用成假环境 |

一个细节值得写下来：端口已有人听时**复用它，不启动也不杀**。原因是 `single_instance(enabled=true)`——新起的第二个实例会把参数交给第一个然后自己退出，我拿到的 PID 会立刻消失，而 CDP 端口仍然属于别人。与其猜，不如认下来。

**取证**：

```
负向：bash scripts/check_desktop_runtime.sh --selftest
  ✓ 负向①：产物缺失被识别为 expected-absent
  ✓ 负向②：CDP 连不上时探针返回非零

常态：bash scripts/check_desktop_runtime.sh
  ✓ CDP 就绪（约 0s）
  ✓ 窗口能开、首屏能读：[2/4] 首屏：APO 编排台 | 任务 0 | 消息 3
  ✓ 持久层可恢复（SC-007 的桌面路径）
  EVIDENCE: cond=verified
```

持久层那行是完整的原文：`注册表 2 项｜任务 3 条｜审计链 21 条｜…`——这不是脚本自说自话，是页面从 IndexedDB 里真读出来的。跑完 `apo.exe` 进程数归零。

**G12 当场抓住了写这个脚本的人。** 第一次全量门禁直接红在 G12：

```
scripts\check_desktop_runtime.sh:47: '$SMOKE（'
scripts\check_desktop_runtime.sh:77: '$EXE）'
scripts\check_desktop_runtime.sh:137: '$rc（' / '$OUT）'
scripts\check_desktop_runtime.sh:150: '$miss（' / '$OUT）'
```

**6 处，全是我刚写的。** 改成 `${var}` 后归零。这件事比新增一条门禁更能说明 G12 的价值：它不认作者，也不因为「这段是今天写的」就放过——而它防的那个缺陷（macOS bash 3.2 把中文首字节并进变量名）在这台 Windows 上永远复现不了。

**诚实边界**：① 它证明「窗口能开 + 首屏能读 + 持久层能恢复」，**不证明**「提交任务能跑出编排」——后者要 Ollama 且要几分钟，仍属人工验收（`desktop_smoke.ps1 -Task ...`）；② 它验的是**已存在的产物**，不重新打包，因此发现不了「改了源码忘了重打包」，那由 `proton/package.sh` 负责；③ 没有产物时打印 `EVIDENCE: cond=expected-absent` 并**如实缺席**，不当通过——CI 上这个文件永远不存在，所以 G14 不进 CI；④ 本机 G1–G14 全过，G10 为 **16/16**（T058 之后第一次完整读数）。

### 2026-12-16（第四十四轮）— T060：「LLM：已接入」这句话，在本机从来没真过

**状态向量**：门禁 G1–G14 全绿（G14 首次为 `verified+deep`，G10 16/16、跳过 0）；测试 245/245（native）。

这一轮不是规划出来的。上一轮我在边界里写了一句「不重新打包，发现不了『改了源码忘了重打包』」，为了给这句边界找证据，我去跑 `desktop_smoke.ps1 -Task`。结果连错三次，每次错在不同层——而最后那层，是个产品缺陷。

| 编号 | 现象 | 根因 | 修法 |
|---|---|---|---|
| D57 | G14 报 `EVIDENCE: cond=verified`，而它验的 `apo.exe` 是 12/14 21:21 打的，`dist/main.js` 是 12/16 15:25 的 | T059 的边界②成真了：产物是快照，源码改了没重打包，门禁照样绿 | G14 比 mtime（`find dist shell desktop/app core -newer exe`），产物落后即判**红**并打印第一个更新的文件 |
| D58 | `desktop_smoke.ps1 -Task '撰写技术方案'` 明明跑出 `任务已受理` + `任务完成：task-5`，脚本却 `exit 3`「能力缺口拒绝」 | 终态判据用的是**整页 innerText**，上一轮留下的 `以下能力暂无在线 Agent` 还躺在消息流里，于是本轮的成功被旧账判成失败 | 改成「只看本轮新增消息」，并把缺口判据排在成功判据**之后** |
| D59 | 第一次修 D58 时用「整页最后一个非空行」当锚点做切片 → 240s 后报「本轮没有任何新增消息」 | 整页 innerText 顺序是 头部 → 消息流 → 输入区 → **侧栏**，锚点落在了侧栏里，本轮新消息全被切掉 | 锚点改在消息流容器内：按 `.apo-line` 条数基线切片（实测 9 条取 `slice(3)` 正好是本轮 6 条） |
| D60 | 桌面壳里**每一次** LLM 请求都失败，页面只显示「已自动降级：规则降级适配器」；而启动提示写的是「LLM：已接入本地 Ollama（qwen3:8b）」 | `enable_llm` 返回真只代表**配置可用**，一个包都没发出去过。真实原因：Ollama 的起源白名单不放行 `https://proton.localhost`，预检直接 403 | ① 启动文案改「已配置 / 可达性在首次请求时判定」；② 请求失败时把**原因与端点、页面起源**一起上屏（新 `UiMsg::LlmDowngrade`），此前回调参数叫 `_reason`，拿到就丢 |

**D60 的取证**（这是本轮唯一的真产品缺陷，证据要够硬）：

```
PowerShell 直连（无 Origin 头）：GET /v1/chat/completions → 405，2113ms     ← 服务是活的
页面内 fetch：                 TypeError: Failed to fetch                   ← 这条才失败
OPTIONS Origin=https://proton.localhost → 403，无任何 Access-Control-* 头
OPTIONS Origin=http://localhost:3000    → 204 + ACAO/ACAM/Max-Age 全套     ← 只差起源
页面内探针：                   __apoNetProbe=2, __apoNetWatch=true, retries=2
```

即：**探针没撒谎，它判「不可达」是对的；撒谎的是那句「已接入」。** 而 `probe_network` 的注释里原本写着「403/405 也算可达」——那是给**服务层** 403 写的，撞上**预检层** 403 时正好说反。

于是这十几轮里，桌面端的「LLM 语义路由」实际一次都没跑起来；用户看到的编排全部是规则模式，而提示语让人以为模型在参与。

**修后的取证**（都跑在新的产物上，先 `package.sh --release` 出了 12/16 19:26 的 exe）：

```
bash scripts/check_desktop_runtime.sh --selftest
  ✓ 负向①：产物缺失被识别为 expected-absent
  ✓ 负向②：CDP 连不上时探针返回非零
  ✓ 负向③：源码比产物新时被判为陈旧（_build/stale_probe/src_new.mbt）
  ✓ 负向③对照：产物更新时不误判

# 陈旧判定不是只靠自测：把 shell/ui/ui.mbt 的 mtime 调快 5 分钟，真实文件上验一次红
  ✗ 产物落后于源码：shell/ui/ui.mbt 比 desktop-dist/apo/apo.exe 新——这条验的是旧产物
  EVIDENCE: cond=stale-artifact   rc=1        （随后已恢复原 mtime）

bash scripts/check_desktop_runtime.sh --deep
  ✓ CDP 就绪（约 0s）
  ✓ 窗口能开、首屏能读：[2/4] 首屏：APO 编排台 | 任务 0 | 消息 3
  ✓ 持久层可恢复（SC-007 的桌面路径）
  ✓ 编排闭环：桌面端完成一次任务编排
  - LLM 未参与本轮（规则模式编排；降级原因见 _build/desktop_deep.log）
  EVIDENCE: cond=verified+deep   rc=0
```

上屏的那条新告警原文：`[告警]LLM 请求失败，本条任务按规则解析。端点：http://localhost:11434/v1/chat/completions（本地 Ollama（qwen3:8b））原因：TypeError: Failed to fetch 若这是本机 Ollama：「Failed to fetch」几乎都是它的起源白名单没放行本页——本页起源是 https://proton.localhost，把它加进 OLLAMA_ORIGINS 并重启 Ollama 即可。`

**这一轮还被自己的新门禁抓了两次**，两次都值得写下来：

① **D57 的检查抓到了我**。改完 mbt 后我先打包（19:29）、跑完 deep 验证，然后才 `moon fmt`（19:36）——`moon fmt` 重写了 `shell/app/app.mbt` 与 `shell/ui/ui.mbt`（哪怕只是空行），mtime 立即比产物新。下一次跑 G14 就红在 `cond=stale-artifact`。**fmt 改了内容就得重打包**，否则门禁验的是 fmt 之前那份代码；顺序是「改 → fmt → 打包 → 跑门禁」，不是「改 → 打包 → fmt」。

② **第一遍全量门禁的日志整份作废**。我在后台跑 `quality_gate.sh` 的同时编辑了它自己（改 G14 段 + 头部门禁清单）。bash 是边读边执行，文件偏移错位，实测输出 `scripts/quality_gate.sh: line 250: $'…': command not found`，而且这行错误浮在 G10 的 `✓ 通过 16 / 16` 之后——看着像 G10 的错，实际是脚本自己在跑的过程中被换了。那一轮只能丢弃重跑。**改 `.sh` / `.mbt` 要等门禁跑完**；改 md 无妨。

③ **D61：改了文案，没改断言**。第二遍门禁跑完，日志末尾是「全部质量门禁通过」，但 G10 那行是 `! UI 断言失败但不阻断：通过 15 / 16`——`US-7 LLM 接入提示 ✘ LLM：(已接入本地 Ollama|已按既有配置接入)`。我把产品文案改了，断言还在匹配旧措辞。

这条比前两条更值得记：**G10 默认不阻断（`UI_GATE_ENFORCE=0`，L4 的「先告警再阻断」），于是「15/16」和「全绿」能同时成立**，而我只看了日志最后几行。修法两头都要动：断言改成认三档措辞（写入了默认配置 / 已按既有配置就绪 / 未接入规则模式），并单跑 `--ui-only` 复核回 16/16。**读门禁日志必须读到 G10 那一行，不能只看「全部通过」**。

**诚实边界**：

① **LLM 仍然是不通的**。本轮做到的只是「不再撒谎 + 说清怎么办」。放行起源是 Ollama 侧的环境配置（`OLLAMA_ORIGINS`），应用侧改不了；把 `--disable-web-security` 之类的开关打开也能通，但那等于把浏览器安全关掉，不做。
② deep 会**真的往持久层落一条任务**，不可逆（除非清 profile）。所以它默认只是 G14 的一个开关，`DESKTOP_DEEP=0` 可退回只读探针——一秒前还是「只读」的门禁，不该悄悄变成写操作。
③ D58/D59 的判据现在只认 `.apo-line` 这个 class。类名一改，切片会静默退化成「本轮没有消息」，然后超时。这是新的耦合点，写在这里而不是藏起来。
④ 本轮没有新的单元测试：三处缺陷全在「脚本怎么看页面」和「装配层怎么说人话」，`main.mbt` 与 CDP 都不进 `moon test`。取证靠的是上面的四段实跑输出，不是断言。
⑤ 本机 G1–G14 全过，G10 为 **16/16**（修 D61 后单跑 `--ui-only` 复核）；远端 `ba78ebc` 三个 workflow 均 success（`pages-deploy` 29s / `stable_check` 5m48s / `ui_gate` 1m55s），`ci_status.sh` rc=0。

---

### 2026-12-16（第四十五轮）— T061：白名单确实是那堵墙，但墙后面还有一道门

**状态向量**：门禁 G1–G14 全绿（**G14 首次打出「LLM 真参与」**，G10 16/16）；测试 245/245（native/wasm/wasm-gc）、257/257（js）；覆盖率 93.1%。

上一轮的边界①写着：「放行起源是 Ollama 侧的环境配置，**应用侧改不了**」。那是**断言**，我没验过。这一轮先把它变成证据，再把它推翻。

**第一步：把「墙在哪、只有一处」做成硬证据**（新建 `scripts/proton/llm_origin_check.ps1`，三态 allowed/blocked/unreachable，退出码 0/3/4；`-Verify` 自起临时实例做对照，不动用户的 Ollama）：

```
① 主实例 11434 + Origin: https://proton.localhost  → OPTIONS 403，无任何 ACAO
② 临时实例 11435（OLLAMA_ORIGINS 放行）           → OPTIONS 204 + ACAO=https://proton.localhost
③ 页面内 fetch 11434 → TypeError: Failed to fetch；fetch 11435 → status=200（27ms）
④ 页面内真 POST 11435（qwen3:0.6b）→ status=200，22588ms，content="通路畅通."
```

对照成立：同一台机器、同一个起源、同一个请求，只差 `OLLAMA_ORIGINS`。接进 G14 深验段后，常态 rc=3、`-Verify` 零残留收场、`--deep` 通过。

**第二步：把它拆了——然后门禁开始撒谎。**

放行之后 `--deep` 跑出的是：

```
✓ LLM 通路：起源白名单已放行（桌面壳能用上模型）
✓ 编排闭环：桌面端完成一次任务编排
- LLM 未参与本轮（规则模式编排；降级原因见 _build/desktop_deep.log）
```

而同一份 `_build/desktop_deep.log` 里躺着：

```
[告警]LLM 请求失败，本条任务按规则解析。
[主编排]任务已受理：撰写技术方案（任务 task-23，拓扑 |>，参与 doc-agent,model-agent）（LLM 解析：本地 Ollama（qwen3:8b））
[主编排]任务完成：task-23 聚合交付（|>）：
```

**qwen3:8b 真的解析了这次任务**（拓扑 `|>`、参与方都来自模型），只是同一轮里另有一条请求失败降级。而门禁把这件事说成「LLM 未参与」。

| 编号 | 现象 | 根因 | 修法 |
|---|---|---|---|
| D62 | `desktop_smoke.ps1` 判出「本轮 LLM 未参与」，而日志里明写「LLM 解析：本地 Ollama（qwen3:8b）」 | 判据是「只要出现降级告警 → 就是没参与」，把**混合事实**（一条失败 + 一条成功）压成一句结论。与 D58/D59 同族：用一句笼统的话盖住同时成立的两种事 | 改三态，**先认成功证据**：抓到 `LLM 解析：` 就报「已参与」并打印解析来源；有失败只作附注（「同轮混合」）；两者都无才报「规则模式」 |
| D63 | 修完 D62，`check_desktop_runtime.sh` 与 `quality_gate.sh` 仍各自 grep 自己的关键词，三处判据各说各话 | 判据被复制了三份（ps1 / G14 sh / quality_gate sh），改一处不改其余，就会「smoke 说参与、门禁说未参与」 | 判据只留在 `desktop_smoke.ps1`；sh 与 quality_gate 只**搬运**它的结论词（`LLM 已参与` / `LLM 未参与`），不再自己判 |
| D64 | 用户级 `setx OLLAMA_ORIGINS` 成功后，从托盘重新拉起 Ollama，**依旧是 blocked** | `setx` 写的是注册表里的用户变量，对**已登录会话无效**——explorer 的环境是登录那一刻的快照，它拉起的 Ollama 读不到新值 | 这解释了「为什么文档里写的修法不管用」。新增 `-Fix`：停掉 ollama/app，**启动时用显式环境**把变量交给进程，再复检 |
| D65 | `-Fix` 结论都打完了，终端 3 分钟不返回，看着像修复卡死 | `Start-Process` 起的 serve 继承调用方的 stdout/stderr 句柄，而 serve 永不退出 → 调用方等不到 EOF。改用 `cmd /c start /b` **一样挂**（它仍挂同一个控制台） | 走 WMI `Win32_Process::Create` 创建进程，没有父控制台可继承，`-Fix` 从 >180s 降到 **14s** 返回 |

**修后的取证**（都跑在新产物上）：

```
bash scripts/check_desktop_runtime.sh --selftest
  ✓ 负向①：产物缺失被识别为 expected-absent
  ✓ 负向②：CDP 连不上时探针返回非零
  ✓ 负向③：源码比产物新时被判为陈旧（_build/stale_probe/src_new.mbt）
  ✓ 负向③对照：产物更新时不误判
  ✓ 负向④：端点连不上被判 unreachable（exit 4），没有当成「不放行」
  ✓ 负向④对照：结论行写的是 unreachable 而不是 blocked

pwsh -NoProfile -File scripts/proton/llm_origin_check.ps1 -Fix      # rc=0，14s
  - 已停 ollama（pid=35316）
  ✓ 已就绪（端口 11434），复检：当前端点：allowed（OPTIONS 204，ACAO=https://proton.localhost）

bash scripts/check_desktop_runtime.sh --deep                        # rc=0
  ✓ LLM 通路：起源白名单已放行（桌面壳能用上模型）
  ✓ 编排闭环：桌面端完成一次任务编排
  ✓ LLM 参与本轮解析：本地 Ollama（qwen3:8b）
  EVIDENCE: cond=verified+deep

bash scripts/quality_gate.sh                                        # rc=0
  ✓ 通过 16 / 16                                   （G10）
  ✓ 桌面壳真实启动 + 一次编排（LLM 真参与：本地 Ollama（qwen3:8b））  （G14）
  全部质量门禁通过（TESTING.md §3）
```

**这一轮的意义**：T028（proton 桌面产物）里挂了三十多轮的「LLM 参与编排」从未被验过，现在有了一条会自己复现的门禁——不是人工点一次截图，而是每次跑 G14 都真提交一次任务、真看模型有没有解析。

**诚实边界**：

① **这不是「LLM 全面可用」**。它证明的是「通路打开时，桌面壳会把任务交给本地模型并采用其解析结果」。模型答得好不好、超时怎么定、冷启动那条失败请求要不要重试，都还没做——本轮只是把「到底通不通」这件事从猜测变成读数。
② **同一轮里「参与」与「降级」可以并存**。现在门禁报的是「参与了，但有一条失败」，不是「这一次全对」。要把「哪一条失败、为什么」也变成门禁读数，得先让 `LlmChain` 把每次失败的请求单独计数——那是引擎侧改动，本轮没做。
③ **`-Fix` 会重启 Ollama**（停掉 `ollama` 与 `ollama app`，再以显式环境起 serve），这会中断正在跑的推理。它是有副作用的命令，所以只在显式 `-Fix` 时才动，`-Verify` 永远只碰临时端口。
④ **`setx` 那条路我没能证成可用**。写进用户级变量后，从托盘重启仍是 blocked（D64）。要在「双击托盘」这条路径上长期生效，得重新登录（或把变量写成系统级，那要管理员）。所以文档里推荐 `-Fix`，而不是 `setx`。
⑤ 本机改过用户环境变量 `OLLAMA_ORIGINS=https://proton.localhost`（D64 的取证需要）。撤销：`[Environment]::SetEnvironmentVariable('OLLAMA_ORIGINS',$null,'User')`。撤销后 `-Fix` 依然可用——它不依赖这个变量，而是启动时直接传。
⑥ 191 行起的 `desktop/app` 仍然 0 条单元测试。本轮新增的全是脚本与判据，`moon test` 覆盖不到；取证靠上面四段实跑输出。

⑦ 远端读数：`8e29c84` 三个 workflow 均 success（`pages-deploy` #52 36s / `stable_check` #52 1m26s / `ui_gate` #45 1m53s），`ci_status.sh --limit 2` rc=0。查这一次时公众号 HTTPS 到 github.com 连续三次 `WinError 10060/10054`、`TimeoutError`——**读不到就是读不到**，脚本 rc=2 如实说「证据不足」，等通了再判，没有把超时写成绿。

### 2026-12-16（第四十六轮）— T062：「慢」被报成了「坏」

**状态向量**：门禁 G1–G14 全绿（G14 `verified+deep`，这次的「LLM 参与」是在**冷启动**下拿到的）；测试 245/245（native/wasm/wasm-gc）、**260/260**（js，+3 条新用例）；覆盖率 93.1%。

上一轮的边界②留了一句话：「同一轮里『参与』和『降级』可以并存」。这一轮去查那条降级到底降的是什么。

**先量一台机器的真实速度**（这是本轮所有判断的地基）：

```
qwen3:0.6b   1.1 GB   100% GPU              冷启动 13.9s
qwen3:8b     6.0 GB   31%/69% CPU/GPU       冷启动 187s（>180s 直接把我 180s 的请求超时打断）
```

`ollama ps` 的 `PROCESSOR` 那列说明了原因：**8B 的 6.0GB 装不进这台机器的显存**，31% 溢出到 CPU 上跑。而默认模型就是 `qwen3:8b`（`shell/app/app.mbt`），预取超时是 **12 秒**。

于是每次冷启动都必然发生：12 秒超时 → 判「失败」→ 上屏「LLM 请求失败，本条任务按规则解析」→ 引擎再用同步 XHR 重走一遍（无超时，硬等 187 秒）→ 成功。

**用户看到的是**：先是红字告警说 LLM 坏了、这条按规则解析；紧接着同一个任务又写着「（LLM 解析：本地 Ollama（qwen3:8b））」。**两句话互相打脸，而两句都是系统自己写的。**

| 编号 | 现象 | 根因 | 修法 |
|---|---|---|---|
| D66 | 冷启动时先报「LLM 请求失败，本条任务按规则解析」，随后同一任务又显示「LLM 解析：本地 Ollama（qwen3:8b）」 | 预取超时 12s 被当成「不可用」上报，而它只是「加速通道没等到」。超时后引擎本来就会用它自己那条同步通道再试一次，那次是成功的。**把「慢」报成「坏」，人就会照着文案去查网络和 CORS** | 预取超时 → 新增 `UiMsg::LlmSlow`，以**系统角色**（不是告警色）上屏「没有在 30 秒内返回，改走同步通道继续等（**不是降级**）」，并给出真因（100% GPU 13.9s / 显存装不下 187s）与下一步（换小模型 / `ollama run <模型>` 预热）；只有 HTTP 4xx/5xx 与网络错才走降级文案 |
| D67 | 改完文案，`desktop_smoke.ps1` 仍打印「同轮另有请求失败后降级」 | 判据 grep 的是「降级」二字，而新文案里写着「不是降级」——**关键词判据把否定句也算成命中** | 判据改成降级文案的专属句 `本条任务按规则解析`；「慢」单独一档 |
| D68 | 第一次改完，慢提示根本没出现，页面照旧是「LLM 请求失败」 | `fetch` 的 `abort()` 会让 promise 先 reject，`catch` 拿到的是 `AbortError`，走 `String(e)` 那条分支——「预取超时」这个 reason 只有守卫定时器才会产生，而它永远慢一步 | js 侧加 `timedOut` 标志，`catch` 里据此把 reason 归一成「预取超时」，MoonBit 侧才判得出来 |

**超时改成 30s 的理由**：只为覆盖「全 GPU 的小模型冷启动」（13.9s），不是为覆盖 8B（187s，给多长都不该等——等着界面就是死的）。所以 8B 仍然会超时，但那时它说的是一句真话。

**取证**（卸掉模型制造真冷启动，再跑 deep）：

```
bash scripts/check_desktop_runtime.sh --deep      # rc=0
  ✓ LLM 通路：起源白名单已放行（桌面壳能用上模型）
  ✓ 编排闭环：桌面端完成一次任务编排
  ✓ LLM 参与本轮解析：本地 Ollama（qwen3:8b）
  EVIDENCE: cond=verified+deep

# 同一轮页面消息（_build/desktop_deep.log）
[系统]本地模型没有在 30 秒内返回，本条任务改走同步通道继续等（不是降级）。
[主编排]任务已受理：撰写技术方案（任务 task-44，拓扑 |>，参与 doc-agent,model-agent）（LLM 解析：本地 Ollama（qwen3:8b））
```

这两行放在一起才是这轮要证明的事：**先说「慢」，然后结果照样来自模型**——不是「先说坏了，然后偷偷好了」。

**新增 3 条单元测试**（`shell/app/llm_notice_wbtest.mbt`，`shell/app` 首次有用例）：慢提示必须含「不是降级」、**不得**含「OLLAMA_ORIGINS」「Failed to fetch」（那是「坏」的排查方向）、必须带模型名与等待秒数；降级提示则必须指白名单且不复用「不是降级」的措辞。这组断言守的是「两种事不许说成一句话」。

**诚实边界**：

① **8B 在这台机器上依然慢**（187s 冷启动，28%/72% CPU/GPU）。本轮没有改默认模型——那是产品决策，不是缺陷修法；但提示现在会告诉你「换 qwen3:0.6b」或「先 `ollama run` 预热」。
② 预取超时 30s 是**实测得出的保守值**，不是自适应。换一台更慢的机器，小模型也可能超 30s，那时会进「慢」档（诚实），但不会更聪明。
③ 同步通道仍然**没有超时**，8B 冷启动时界面会冻结约三分钟。这是引擎同步契约的代价（`HttpTransport::post_json` 是同步的），要根治得等引擎支持异步适配器——那是另一件事，仍挂在待办里。
④ 本轮的三条用例只覆盖文案与判据的措辞，不覆盖「超时真的发生」。超时行为靠 deep 的实跑取证，不靠断言。
⑤ 冷启动取证会**卸载模型**（`ollama stop`），所以这一轮结束后你的模型是热的；想复现要再 `ollama stop qwen3:8b`。

⑥ 远端读数：`4b52fbc` 三个 workflow 均 success（`pages-deploy` #54 36s / `stable_check` #54 1m46s / `ui_gate` #47 1m44s），`ci_status.sh --limit 2` rc=0。查的时候连吃四轮 `WinError 10060/10054`、`TimeoutError`、SSL 握手超时，脚本每次 rc=2 说「证据不足」——**超时不是绿**，等通了才判。

### 2026-12-16（第四十七轮）— T063：把「冻结三分钟」换成「看得见的三分钟」

**状态向量**：门禁 G1–G14 全绿（G14 `verified+deep`，且这次是**真冷启动**下全程走异步通道）；测试 245/245（native/wasm/wasm-gc）、**267/267**（js，+7 条）；覆盖率 93.1%。

上一轮的边界③写着：「同步通道仍然没有超时，8B 冷启动时界面会冻结约三分钟」。这一轮就是把这句话消掉。

**先说清冻结是怎么来的**：预取是异步的（界面活着），一旦它超时，装配层就发 `TaskReady`，引擎随即用**同步 XHR** 再请求一次——而同步 XHR **没有可用的超时**（`xhr.timeout` 对同步请求按规范无效）。于是那 187 秒全部落在主线程上，界面彻底不动。

所以修法不是「给同步通道加超时」（做不到），而是**别让它进去**：

| 编号 | 现象 | 根因 | 修法 |
|---|---|---|---|
| D69 | 8B 冷启动时界面冻结约 187 秒，期间点任何东西都没反应 | 预取超时 30s 后转同步 XHR 硬等，同步通道无超时可用 | 预取超时 30s → **240s**（覆盖实测 187s），让「等」尽量留在异步阶段 |
| D70 | 把等待拉长到 240s，又变成「点完任务三分钟没有任何反馈」——和卡死在用户眼里一样 | 长等待没有进度就没有语义：用户会以为点漏了、去点第二遍第三遍 | `fetch_post_json_async` 增加 `on_tick(elapsed_sec)`，每 15 秒报一次；新 `UiMsg::LlmWaiting` 以系统角色上屏「仍在等…已等 N 秒（界面可用，可以继续操作）」 |
| D71 | 进度每 15 秒一条，240 秒会堆 16 条，把真正的编排消息挤出屏幕 | 追加式写消息流 | `replace_last_waiting`：**只替换自己写的上一条**（按「仍在等 」前缀认，不按位置），别人的消息一条不动 |

**三档进度文案**（都写在 `llm_waiting_notice` 里，有用例守）：<30s「模型可能正在加载到显存」；<90s「仍在生成（小模型正常，大模型首次会久）」；≥90s「很慢：多半是显存装不下、部分层跑在 CPU 上（用 `ollama ps` 看 PROCESSOR 列）」。

**取证**（`ollama stop qwen3:8b` 制造真冷启动，`--deep` 默认超时同步提到 420s）：

```
bash scripts/check_desktop_runtime.sh --deep      # rc=0
  ✓ LLM 通路：起源白名单已放行（桌面壳能用上模型）
  ✓ 编排闭环：桌面端完成一次任务编排
  ✓ LLM 参与本轮解析：本地 Ollama（qwen3:8b）
  EVIDENCE: cond=verified+deep

# 同一轮页面消息（只这一条进度，后面直接是结果）
[系统]仍在等 本地 Ollama（qwen3:8b）：已等 150 秒（界面可用，可以继续操作）。
[主编排]任务已受理：撰写技术方案（任务 task-50，拓扑 |>，参与 doc-agent,model-agent）（LLM 解析：本地 Ollama（qwen3:8b））
```

**注意这两行之间的空白**：15/30/…/150 一共十条进度，页面上只留了**最后一条**——替换逻辑真的在工作，不是「写了一大堆然后看起来像一条」。而且这一轮里**没有出现**「同轮混合」也没有「不是降级」的结论，说明它全程没进同步通道：**界面那 150 秒是活的**。

**新增 7 条用例**（js 260→267）：

- `shell/app/llm_notice_wbtest.mbt`（+4）：进度文案必须带「已等 N 秒」与「界面可用」、不得出现「降级」「失败」；三档随等待时长真的变化（15s 说加载、60s 说生成、150s 指 PROCESSOR）；进度与结论不互相冒充（「仍在等」vs「没有在 N 秒内返回」）。
- `shell/ui/waiting_wbtest.mbt`（+4，新文件）：第一条进度是追加、第二条是替换且不新增、别人的消息一条不动、进度夹在中间也不越界。

**诚实边界**：

① **这只是把等待挪到能动的地方，不是把等待消掉**。8B 冷启动仍然要 187 秒，只是这 187 秒里界面可用、有进度。要真的快，只能换小模型或预热——提示里已经这么写了。
② **超过 240s 仍会转同步通道并冻结**。那时 `LlmSlow` 会如实说「没有在 240 秒内返回，改走同步通道继续等」，用户至少知道接下来会卡。
③ 进度是**每 15 秒**，不是实时的；也没有「模型已加载 x%」——Ollama 的非流式 `/v1/chat/completions` 不提供进度，要做得流式化，那是另一件事。
④ `on_tick` 只在本机验证过（`setInterval` + `Date.now()`）。CI 上不跑桌面壳，所以这条链路的自动化覆盖仍然是零——靠的是上面那段实跑。
⑤ `--deep` 的默认超时从 240s 提到 420s：因为现在「等到 187s 才成功」是**正常路径**而不是失败路径，门禁不该把它判成超时。

---

### 2026-12-16（第四十八轮）— T064：「平台侧」一句话掩盖了两种相反的处置

**触发**：T063 推上去后，`stable_check` 连红两次（`#55` 47cb8b6、`#56` 0694d78），都是 `failure 15m 3s`。第一次的判断是「macOS arm64 又拿不到机器了，T051 的老问题」。第二次不忍了，把 job 名打出来看，发现**6 个 job 全都挂了**：

```
escape-rate (outer loop)：internal-server-error
requirement-trace (three-point alignment)：internal-server-error
coverage：internal-server-error
check (macos-latest)：internal-server-error、runner-not-acquired、capacity
check (windows-latest)：internal-server-error
check (ubuntu-latest)：internal-server-error
```

`coverage`、`escape-watch`、`traceability` 全是 `ubuntu-latest`。4 个 ubuntu job 一起挂，那不可能叫「macOS 容量」。

**两个缺陷**：

| 编号 | 现象 | 根因 |
|---|---|---|
| D72 | 退出码 3 只有一句「平台侧」，把「整 run 全挂」和「一台机器没给到」混成一句 | 判定只看「有没有 step 失败 + 有没有平台注解」，**没看带注解的 job 占 run 的多少** |
| D73 | 归因里 6 行全是 `job 153496344952` 这种数字 id，读不出哪台机器 | job 名不在 job 页（它的 `<title>` 只有提交信息），从没去 run 页的卡片里配过 |

这两个错误都不会让命令报错，只会让人朝错的方向改 workflow——D72 会让人去换 `macos-15-intel` 或降级 macOS job 白费功夫；反过来的误读会让人一直等一个不会自己好的队列。

**修法**：

1. `classify_infra(notes, total)` 把「平台侧」拆三种：`server-all`（带注解 job ≥ 总数且有 `internal-server-error`）、`capacity`（部分 job 带 `capacity`/`runner-not-acquired`）、`server-part`（部分 job 服务端错误）。每种配一句 `INFRA_NEXT` 说明处置方向。
2. job 名从 **run 页的 job 卡片**里配：`data-job-id="…"` 后跟指向 `/job/<数字>` 的 `<a>`，矩阵 job 的名字藏在 step 链接的 `<strong>check (ubuntu-latest)</strong>` 里——两路正则都要抓（只抓一路时实测非矩阵 3 个能配到、矩阵 3 个配不到）。
3. 新增 `--selftest`（6 条纯本地用例），并挂成 **G15**（不进网络、不依赖 Actions 当时状态）。
4. `-h` 的 `sed -n '2,24p'` 改成 `sed -n '2,/^set -euo/p' | sed '$d'`——注释块变长后固定行号会让帮助文本一半是代码。

**取证（真实数据，五个样本逐个重判）**：

| run | 提交 | 重判结果 |
|---|---|---|
| #21 | 早期样本 | `server-all`（6/6，其中一个带 capacity） |
| #39 | 356c850 | `server-all`（6/6） |
| #40 | 2368ada | `server-all`（6/6） |
| #55 | 47cb8b6 | `server-all`（6/6） |
| #56 | 0694d78 | `server-all`（6/6） |

**这顺带推翻了 T051 的前提**：这个仓库至今**没有一次真正的 runner 容量不足**。`check (macos-latest)` 只是恰好带了一个 `capacity` 注解，而它同一 run 里的 4 个 ubuntu job 也一起挂了。T051 剩下的两个方向（换 `macos-15-intel` / 把 macOS job 标成非阻塞）**一直没有真实依据**，本轮把它们从「待定」改成「依据不成立」。

**G15 自检 6 条**：整 run 全挂（#56 实况）→ `server-all`；整 run 全挂且其中一个还带 `capacity`（#56 的真身）→ 仍 `server-all`；只有一个 job 没拿到机器 → `capacity`；局部服务端错误 → `server-part`；容量与服务端错误并存但没全挂 → `capacity`；有 step 级失败 → 真红优先，不进平台侧分支。第 2 条和第 6 条是反例。

**诚实边界**：

① `capacity` 与 `server-part` **没有真实样本**，只有 fixture——判据成立但未被现实验证过，真出现时要回来核对。
② 只判「这一次 run 的形态」，不解释平台为什么坏；`Correlation ID` 只对 GitHub 支持有意义，我们没有用它做任何判断。
③ 归因读的是公开 HTML，GitHub 改版会让 job 名那一级正则失效；失效时退回 job id，**不会因此把红判成绿**（`server-all` 靠注解计数，不靠名字）。
④ `#23`/`#27`/`#21` 已滑出默认 25 次窗口，`--run` 找不到时如实走退出码 2，不假装看过。
⑤ **这一轮的远端结论仍然不是绿**：`#55`/`#56` 判 `rc=3`（平台侧），`pages-deploy` 与 `ui_gate` 是 success。要等平台恢复后用同一提交重跑才能拿到那条绿——本轮没有假装它已经绿了。

**远端读数（本轮提交 `89942fa` 跑完之后补）**：`#57` 三个 workflow 全绿——`stable_check` **success 1m 50s**、`pages-deploy` success 39s、`ui_gate` success 1m 47s，`ci_status.sh --limit 2` 判 **rc=0**。

这条读数本身又是一份证据：**同一份代码，`#56` 是 15m3s 的红，`#57` 是 1m50s 的绿**。中间没有任何代码改动（`#57` 的 diff 只加了分类器、自检与文档）。这正是 `server-all` 那句判词想说的——它不是我们的门禁坏了，是平台那段时间坏了。

---

### 2026-12-17（第四十九轮）— T065：超时之后不要再进那扇会冻住人的门

**触发**：T063 的边界②写着「超过 240s 仍会转同步通道并冻结」。这一轮就是去消掉它。

**先想清楚能修什么**：给同步通道加超时这条路**走不通**——`XMLHttpRequest` 在同步模式下按规范忽略 `xhr.timeout`，写上去不生效，等于贴了一行假代码。所以方向反过来：不是让同步通道学会超时，而是**别让它进去**。T062 时「超时后再用同步通道试一次」是对的，因为那时超时是 12s/30s，模型只是慢；现在超时已经是 240s，比实测最慢冷启动（187s）还宽，再超时就不该再拿主线程赌一遍。

**修法**：

1. `Engine` 新增 `mut skip_sync_llm_for : String` 与 `pub fn Engine::skip_sync_llm_for(self, task_text)`——标记「这一条任务不要再走 LLM」。
2. `run_task_text` 的 `_ =>` 分支前置判断：命中标记就在 `rule_breakdown` 之上写一句「（LLM 在限时内没有返回，本条任务按规则解析）」，`used_llm=false`，**根本不调 `self.llm`**。
3. 装配层超时分支先做标记再发 `TaskReady`（同一队列、顺序成立），文案改成「本条任务按规则解析（**不是降级**）」+ 不再承诺同步等待 + 明说「再提交一次通常几秒内有结果」。
4. 新增诊断开关 `?llm_timeout=<ms>`（`@js.query_int`，与 `?hb=`、`?demo=` 同一族）：只改数字，不改判定逻辑——这样能用 500ms 把「超时之后」压缩成一次几十秒的取证，而不用每次真等 240 秒。

**四个缺陷**：

| 编号 | 现象 | 根因 |
|---|---|---|
| D74 | 预取超时后装配层发 `TaskReady`，引擎拿同步 XHR 再问一遍，187 秒全砸在主线程 | 超时的语义是「这条别再等」，实现却是「换条路再等一遍」 |
| D75 | 负向版量到 `4846ms` 主线程被占住，探针却报「本轮验不到」`rc=3` | 判据顺序写反：先判「有没有抓到超时专属文案」，文案没抓到就落进缺席分支——**硬读数被软文案否决** |
| D76 | 恢复代码、重新打包、复测仍报 `3541ms`，与预期相反，查了很久引擎 | 打包时 `apo.exe` 还在跑，`rename` 旧目录 `Access is denied`、rc=1；错误行被我自己的 `Select-Object -Last 2` 挤掉，`$LASTEXITCODE` 又被后一条命令覆盖——**跑的是上一版产物** |
| D77 | 给打包加「进程占用就先报错」的保护，第一次实现静默失效 | git-bash 把 `tasklist /FI` 的 `/FI` 当路径转成 `C:/Program Files/Git/FI`，tasklist 报 `Invalid argument/option`，grep 自然什么也匹配不到 |

D76 是本轮最贵的一条：它让「代码对不对」这个问题污染成「产物是不是新的」。**探针的结论只对某一份产物成立**，而产物新旧当时只靠眼睛看 mtime。

**修**：

- `desktop_smoke.ps1` 增 `-TimeoutProbe`：`history.replaceState` 注入 `?llm_timeout=500` → 提交 → 每 300ms 新建一条 CDP 连接测一次 `Runtime.evaluate` 往返 → 收 `worst` / `samples` / `sawTimeout` / `llmTagged`。判据是**测量**不是读文案。
- 判据顺序改为：**先 `worst -ge 3000`（硬读数），再 `sawTimeout`（软证据）**——主线程被占住不需要文案背书。
- 新增 `Assert-FreshArtifact`：`-TimeoutProbe` 开跑前比 `apo.exe` 与 `shell/app|js|ui` 的 mtime，旧了直接 `exit 4` 并说「先重新打包，且打包前要关掉在跑的 apo.exe」。
- `package.sh --release` 增占用前置检查：`tasklist | grep -qi '^apo\.exe'` 命中就 `exit 5` 并把「关掉它」的命令打出来（不传 `/FI`，注释里写清 git-bash 的路径转换）。
- `check_desktop_runtime.sh` 增「超时路径」段与 `exit 4` 分支（产物旧 → 判红，不是 skip）；顺手把 `skip` 文案的「1500ms」改成实际的「500ms」（**D78**：文案与实现不同步，这种错不影响判据，但会让人按错的数字去理解）。

**取证（三态逐个走到）**：

| 方向 | 做法 | 读数 |
|---|---|---|
| 正向 | 新产物 + HTTP `keep_alive:0` 卸载模型 → `-TimeoutProbe` | `worst=14ms samples=3`、`sawTimeout=是`、`llmTagged=否` → `rc=0`，页面写着「（LLM 在限时内没有返回，本条任务按规则解析）」 |
| 负向 | 注释掉 `skip_sync_llm_for` 调用 + 卸载模型 | `最慢往返 3528ms`「主线程被占住了 3528ms——同步通道还在参与」→ `rc=1` |
| 缺席 | 模型热的（比 500ms 快） | `worst=1773ms` 但没抓到专属句 → `rc=3`「本轮验不到，如实报缺席」 |
| 产物旧 | 把 `apo.exe` 的 mtime 改到 2020 年 | `rc=4`「比 shell\app\app.mbt 旧——先重新打包」，随后 mtime 已复原 |
| 占用 | 起壳后再跑 `package.sh --release` | `rc=5`「有 apo.exe 正在运行：先关掉再打包」 |

**全量门禁（本机，`quality_gate.sh`）rc=0**：G1 fmt、G2 `check native --deny-warn`、G3 四目标、G4 测试（native/wasm/wasm-gc **247**、js **270**，失败 0）、G5 release 同数、G6 `moon info`、G7 覆盖率 **93.1%**（≥90%）、G8 三点对齐无缺口、G9 Edge 矩阵对齐、G10 GUI **16/16**、G11 分发形态、G12 多字节 0 处、G13 桌面契约、**G14 deep**（`✓ 超时路径：超时之后没有进同步通道…` + `TIMEOUT_PROBE: ok worst=15ms samples=3`）、G15 归因自检 6 条。

**诚实边界**：

① 被切断的只是「**超时之后**再进同步通道」这一条路。`SyncTransport` 本身还在——预取失败（HTTP 4xx/5xx）、或某条任务压根没预取时，仍会用同步 XHR。真正异步化要引擎侧支持，不在本轮。
② `skip_sync_llm_for` 是**引擎级一次性标记**，按 `task_text` 精确匹配：同一句话在标记后又被提交，会一直按规则解析，直到下一次预取成功覆盖。这是有意的（同一句话在同一时刻不该有两次相反的处理），但它不是「按任务 id 记」——重名任务会互相影响，语料里没有同文本并发任务，**没有实证过**。
③ 探针是**测量**，所以它对环境敏感：模型比 500ms 快就如实 `rc=3` 缺席（G14 里这一项因此可能 skip），冷启动越慢越容易命中。为了不让门禁自己去卸载别人的模型，探针**不做副作用**，冷启动由人制造。
④ 判据阈值 3000ms 是实测值附近的经验线（正常往返 13–15ms，冻结 3528–4846ms，两个量级差 200 倍），不是从规范推出来的。
⑤ `-TimeoutProbe` 只覆盖 Windows 桌面壳（CDP + WebView2）。CI 不跑桌面壳，这条链路在 CI 上仍然**零自动化覆盖**。

**远端读数（本轮 `f45df88` 跑完之后补）**：`#59` 三个 workflow 全绿——`stable_check` **success 1m 45s**、`pages-deploy` success 29s、`ui_gate` success 1m 49s，`ci_status.sh --limit 2` 判 **rc=0**。

顺手又收到一个平台侧样本：`#58`（`d3f58a1`，T064 的补读数提交）`stable_check` 是 **failure 15m 5s**，`--run 58 --workflow stable_check.yml --steps` 判 `server-all`——6/6 个 job 全报 `Internal server error`，`check (macos-latest)` 又同时带 `runner-not-acquired` 与 `capacity`。这是第六个 `server-all` 样本，形态与 `#55`/`#56` 完全一致，继续支持 T064 的结论（那个 `capacity` 注解是伴随物，不是主因）。

**逃逸登记**：D76 属 L3（门禁漏判）——G14 本来就有「产物比源码旧就判红」，但那是在门禁里；**手工单跑探针时没有任何一层在管产物新旧**，于是「我在取证」这个动作本身可以拿旧产物下结论。补强落成 `Assert-FreshArtifact`（探针侧硬断言）+ `package.sh` 占用前置检查（源头提前报错），两条都是这一轮新加的门禁/脚本行为，不是靠「下次注意」。

---

### 2026-12-17（第五十轮）— T066：让「不该发生」变成读数，而不是承诺

**触发**：T065 的边界①写着「被切断的只有『超时之后』这一条路，`SyncTransport` 本身还在——预取失败、或压根没预取时，仍会用同步 XHR」。这一轮去收窄它。

**先看清楚还剩几条路**：界面提交任务时，装配层先异步预取；预取**成功**走槽位（不碰同步），预取**超时**已经被 T065 拦掉。剩下的第三条是**预取确定失败**（HTTP 4xx/5xx、网络错）——那时装配层只打一句降级文案，然后照旧发 `TaskReady`，引擎于是拿同步 XHR 再问一遍。它几乎必然同样失败，但那一次仍然压在主线程上。

**两个缺陷**：

| 编号 | 现象 | 根因 |
|---|---|---|
| D79 | 预取确定失败后，引擎仍用同步通道重问一遍 | 「失败就交给引擎」等于「失败就进主线程」——把降级当成一句文案，没把它当成一次路径选择 |
| D80 | T065 的判据只有「往返耗时 > 3000ms」一条 | 500ms 超时窗口里的同步调用可能**很快**返回（连不上就是连不上），耗时判据测不到「进去过」；用「有没有卡」推断「有没有进」，在快失败时必然漏判 |

D80 是这一轮真正的收获：**判据选错了维度**。界面被冻住是「同步通道被用」的一个后果，不是它的定义；用一个后果去反推原因，只在「原因一定会造成后果」时成立——而快失败恰恰不造成后果。

**修法**：

1. `Engine` 新增 `mut sync_llm_calls : Int` + `pub fn Engine::sync_llm_calls(self)`。计数放在**调用 `self.llm` 之前**：调用抛不抛、返回什么都不影响「它被用过一次」这个事实。
2. 预取失败分支也调 `engine().skip_sync_llm_for(text)`——与超时同一条处置：这一条按规则解析，把原因说清。界面路径上于是**没有任何一处**会进同步通道。
3. 装配层在 `TaskReady` 处理里比前后计数，增加了就 `@js.prefetch_stat("sync")`（页面已有的 sessionStorage 统计，`globalThis.__apoPrefetchStat`）。
4. `desktop_smoke.ps1 -TimeoutProbe` 增 `Get-SyncCount`：提交前记基线、结束后取差值，**只要差 > 0 就判红**（`rc=1`），并把 `sync=N` 写进 `TIMEOUT_PROBE: ok` 行。用差值不用绝对值——sessionStorage 在一场会话里是累积的。

**取证**：

| 方向 | 做法 | 读数 |
|---|---|---|
| 正向 | 新产物 + `keep_alive:0` 卸载模型 → `-TimeoutProbe` | `采样 3 次，最慢往返 7ms…同步通道 0 次` → `TIMEOUT_PROBE: ok worst=7ms samples=3 sync=0`，`rc=0` |
| 负向 | 注释掉超时分支的 `skip_sync_llm_for` → 重新打包 → 卸载模型 → `-TimeoutProbe` | `采样 19 次，最慢往返 6152ms…同步通道 1 次` → 「超时之后主线程被占住了 6152ms——同步通道还在参与」，`rc=1` |

负向这一次**同时给出了两种读数**（卡 6152ms + 计数 1），正向是 0 与 7ms。两者独立成立、方向一致，比 T065 只靠耗时更结实。

**新增 2 条用例**（native 82 → 84，`core/engine/prefetch_test.mbt`）：`sync_llm_calls_stays_zero_when_prefetched_or_skipped`（预取命中 0、跳过标记 0）、`sync_llm_calls_counts_the_unprefetched_path`（无预取无标记 = 1）。第二条是反例——没有它，这个计数可能是个永远为 0 的装饰。

**全量门禁 rc=0**：native/wasm/wasm-gc **249**、js **272**、覆盖率 **93.1%**、G10 **16/16**、G14 deep `✓ 超时路径…` + `TIMEOUT_PROBE: ok worst=7ms samples=3 sync=0`。

**诚实边界**：

① 界面路径上已经不用同步通道，但 `SyncTransport` 这个实现**还在**：非界面入口（比如删除后重建、协同轮次里的收敛判断）仍可能走到引擎的同步解析，只是它们不在「提交任务」这条路上，本轮**没有逐条排查**。② `sync_llm_calls` 是引擎级累计计数，不区分「哪条任务」，也不记录耗时——它回答的是「有没有进去」，不回答「进去多久」。③ 探针依赖页面 `sessionStorage` 里的统计，用户若手动清了 sessionStorage，差值会失真（视为 0）。④ 预取失败不再重试一次，意味着**一次网络抖动就直接按规则解析**；这是有意的取舍（宁可快而诚实），但如果将来把失败重试做成异步的，这条处置要同步改。⑤ 仍然只覆盖 Windows 桌面壳，CI 上这条链路零自动化覆盖。

**逃逸登记**：D80 属 L3（门禁漏判）——T065 新加的判据本身漏了一个维度，且是**在同一条链路上**漏的。补强是 `sync_llm_calls` 计数 + 探针的差值断言 + 两条用例，都是「这一轮新加的门禁行为」。

---

### 2026-12-17（第五十一轮）— T067：计数器漏了一个出口，等于给了它一道后门

**触发**：T066 的边界①写着「非界面入口（删除后重建、协同轮次里的收敛判断）仍可能走到引擎的同步解析，没有逐条排查」。这一轮去排查，并把结果钉成门禁。

**排查结果（两处，不是一处）**：

| 位置 | 调用 | 是否记账（T066 时） |
|---|---|---|
| `engine.mbt` `run_task_text` | `llm_task_breakdown_with_vocab`（任务解析） | 记了 |
| `execution.mbt` `execute_discussion` | `llm_converged(adapter, history)`（协同收敛判断） | **没记** |

**D81**：`sync_llm_calls` 只记了提交任务那条路。于是「界面路径 sync=0」这个读数，实际只证明了任务解析没进同步通道——**协同轮次里每一次收敛判断仍可能是同步 XHR**，而计数照旧是 0。读数漏一个出口，就等于给「不该发生」开了一道后门：门禁越绿，越没人去查那条没被记的路。

**D82**：给这件事新写的静态门禁，第一版用 `grep -q sync_llm_calls` 判「有没有记账」。负向取证时我把记账那行**注释掉**，它照样通过——注释里也含这个词。这是 D67 的老病复发：**关键词判据把「被注释掉的代码」也算成命中**。判据必须认**有效语句**（行首赋值），不能认「出现过这个词」。

**D83（本轮意外收获）**：新脚本写好后跑全量门禁，G12 直接把它拦了下来——`'$TARGET：'` 这种多字节字符紧邻变量展开，在 macOS bash 3.2 下会读串变量名、`set -u` 直接退出。**G12 是两轮前为同一个病加的**（D55），这次抓的是它自己人的新代码。一条门禁能在别人的新代码上打中，才算真的活着。

**修法**：

1. `execution.mbt` 的收敛判断先记账再调用（与任务解析同一写法：计数在调用之前）。
2. 新增 `scripts/check_sync_llm_paths.sh`，挂成 **G16**：扫 `core/engine/*.mbt`（跳过 `*_test/_wbtest`），每个 `match self.llm {` 之后的 6 行内必须出现**行首赋值** `self.sync_llm_calls = …`。
   - 判据挂在**必然出现的形状**上（`match self.llm`），而不是函数名——新增调用点的人不会记得改门禁，但他一定会写这个 match。
   - `total = 0` 判红：「扫不到」不是「没问题」，是扫描本身失效了。
   - `--selftest` 三条：记账通过（1/0）、未记账被抓（1/1）、无调用点报 0（由主流程判红）。
3. G16 进 `quality_gate.sh`，自检与主检各一条。

**取证**：

```
$ bash scripts/check_sync_llm_paths.sh
✓ 引擎里 2 处同步 LLM 调用全部记账（读数不漏出口）                    # rc=0

# 负向：把 execution.mbt 的记账行注释掉
UNACCOUNTED core/engine/execution.mbt:467
✗ 1/2 处同步 LLM 调用没有记进 sync_llm_calls                          # rc=1
```

第一版判据在同一个负向里**放行**了（注释也算命中）——这条负向是这轮最重要的产物：没有它，G16 会是一道永远绿的假门禁。

**诚实边界**：

① 第二处记账目前只有**静态门禁**保证「写法正确」，没有运行时用例证明它在真实讨论轮次里真的 `+1`——构造一条会走到 `execute_discussion` 的任务要注册多 Agent 并跑到轮次上限，成本高于本轮收益，如实留空。
② G16 是**形状判据**：如果有人把 `match self.llm` 改写成 `if self.llm is Some(...)`，门禁会扫不到（`total` 变化会暴露，但需要人看读数）。这是有意的取舍——形状判据便宜且难绕过，语义判据（AST）在这个仓库里没有工具链支撑。
③ 6 行窗口是经验值：两种现有写法分别在 `+1` 与 `+4` 行内记账，留了余量；写法变得更啰嗦时会误报，那时应当改窗口而不是删门禁。
④ `sync_llm_calls` 仍是引擎级累计计数：不区分任务、不记耗时、不记录「是哪一处加的」。要看「协同路径用了多少次」得再加分项计数，本轮没做。

**新门禁的第一次失败记录（D83）**：`check_sync_llm_paths.sh` 写完后第一次进全量门禁，**G12 把它拦在门口**——脚本里 `'$TARGET：'` 是多字节字符紧邻变量展开，在 macOS 的 bash 3.2 下会把中文首字节并进变量名、`set -u` 直接退出；在 Linux/Windows 的 bash 5 上完全看不出问题。G12 是 T0xx（D55）为同一个病加的门禁，这次它抓的是**自己人的新代码**。改成 `${TARGET}` 后复跑 G12 与 G16 均绿。这条也说明一件事：门禁的价值不在「我这轮写的代码对不对」，而在「下一轮别人（包括我自己）写的代码会不会被它挡下来」。

**逃逸登记**：D81 属 L2（未观测）——不是判据错，是**读数只覆盖了一部分出口**，而这种缺失恰恰让已有的绿变得不可信。D82 属 L3（门禁漏判），且是同一轮新写的门禁自带的漏判。两条补强都落在 G16 + 记账本身。

---

### 2026-12-17（第五十二轮）— T068：抑制只顶了一次，冻结就从解析挪到了讨论

**触发**：上一轮边界①写着「第二处记账只有静态门禁，没有运行时用例」。这一轮先补那条用例，补的过程中撞到一件更实的事。

**第一半：让第二处记账有运行时证据**。新增 `sync_llm_calls_counts_discussion_convergence`：注册 `a-1`/`a-2` 两个「评审方案」能力 Agent → 预取命中把任务解析摘出同步通道 → `submit("评审方案")` 走 CrossCheck/自由研讨 → 断言 `mock.parse_calls() == 0` 且 `sync_llm_calls() >= 1`。负向：把 `execution.mbt` 的记账行注释掉，该用例在 `prefetch_test.mbt:226` 断言失败（`85 total / 84 passed / 1 failed`，rc=2）。至此「第二处确实会 +1」不再是推理，而是读数。

**D84（本轮主体）**：补用例时顺着手看下去才发现——`skip_sync_llm_for` 是**一次性指令**：`run_task_text` 读到就当场清空。但一条任务的执行链并不止解析这一下：规则解析下「评审/研讨/校验」这类关键词照样给出 `CrossCheck`，研讨组仍会建起来，而轮次中间的收敛判断（`execute_discussion` 里的 `llm_converged`）**又是一次同步 XHR**。

于是超时路径的实际效果是：解析按规则走了，文案也写了「按规则解析（不是降级）」，然后界面在讨论轮次里**又冻一次**。**抑制等于只顶了一次**——冻结没被消掉，只是从解析挪到了讨论。T065/T066 的探针看不出来：`-TimeoutProbe` 提交的是单 Agent 任务，压根不会进研讨。

**修法**：把「抑制」从一次性指令改成**执行期间的生效状态**。

1. `Engine` 新增 `mut llm_suppressed_for : String`（记当前被抑制的任务文本）。原来的 `skip_sync_llm_for` 保留语义不变——它是装配层下达的**待消费指令**；`llm_suppressed_for` 是**已生效状态**。
2. `run_task_text` 变成一层薄壳：`run_task_text_inner(text)` 跑完主体后清空 `llm_suppressed_for`。抑制因此覆盖「解析 → 组队 → 研讨 → 汇总」整段，而不是解析那一下。收尾放在壳上，是因为主体有多个返回点（受理/高风险挂起/边界拒绝），逐个加清理必然漏一个。
3. `execute_discussion` 的收敛判断先看 `llm_suppressed_for`：非空就 `None`，退回会话自身收敛规则（保守基线，SC-008「不中断研讨」语义不变）。

**D85**：补这条用例时一开始想把它塞进上一条（同一个测试里断言「有抑制 → 0」「无抑制 → ≥1」）。后来分开写——**一个行为一条用例**。合在一起的话，负向取证只会红一次，你分不清是记账丢了还是抑制失效；分开之后，两条负向各自指向一个具体代码行（记账行 / `if` 条件），红在哪一眼能看出来。

**取证**：

```
$ moon test core/engine --target native
Total tests: 86, passed: 86, failed: 0.

# 负向一：注释掉 execution.mbt 的记账行（此时只加了第一条用例）
[walkzzz/apo] test core/engine/prefetch_test.mbt:195 ("sync_llm_calls_counts_discussion_convergence") failed
Total tests: 85, passed: 84, failed: 1.                                    # rc=2

# 负向二：把研讨侧的抑制条件改成 if false
[walkzzz/apo] test core/engine/prefetch_test.mbt:236 ("skip_sync_llm_also_suppresses_discussion_verdict") failed:
prefetch_test.mbt:260:3-260:44  FAILED: `1 != 0`                            # rc=2
```

负向二那句 `1 != 0` 就是 D84 的完整形状：**一次**多余的同步调用，正好发生在该被抑制的时候。恢复代码后复跑 86/86，G16 仍报「2 处同步 LLM 调用全部记账」。

**诚实边界**：

① 抑制期间研讨只能靠**会话自身启发式**判收敛（两轮以上且末轮无「异议」关键词）。这与「LLM 判未收敛不阻断」的既有语义一致，但确实意味着：超时路径下的研讨可能比正常路径多跑或少跑一轮。语义没坏，体验有别，本轮不假装等价。
② `llm_suppressed_for` 按**任务文本**匹配（与 `skip_sync_llm_for` 同口径）。引擎是单线程、一条任务跑完才收尾，两条同文本任务并发抑制不会串；但这是**依赖调用时序**的保证，不是类型层面的保证。
③ `-TimeoutProbe` 仍只覆盖「单 Agent 任务解析」这条路径，**研讨路径没有桌面壳级探针**：要验它得先注册两个 Agent 再提交评审任务，探针复杂度翻倍。本轮的证据到「引擎层计数为 0」为止，没到「界面上真的没卡」。
④ 抑制是「本任务期间一律不问模型」，不是「这次超时就这次不问」。若用户在超时之后立刻重提同一条任务，新任务会重新尝试 LLM（`run_task_text` 收尾已清空状态）——这是有意的：抑制不该跨任务记忆。

**远端读数（补）**：本轮推送时网络恢复，一次读到了两件事——`521035e`（T067，上一轮）三个 workflow 全绿：`stable_check` #62 success 1m39s、`pages-deploy` #62 success 27s、`ui_gate` #55 success 1m43s；`d2b23c1`（T068）推送后 `stable_check` #63 success 1m28s、`pages-deploy` #63 success 33s、`ui_gate` #56 success 1m43s，`ci_status.sh --limit 1` rc=0。**T067 那一轮「读数缺失」的悬置项到这里才真正闭合**——不是它变绿了，是终于能看见它是绿的。

**逃逸登记**：D84 属 L2（未观测）——T065/T066 的探针测的是「这条路径冻不冻」，而缺陷在**另一条没被探针覆盖的路径**上；绿不是假绿，是**范围外的绿**。补强落在抑制状态本身 + 两条行为级用例；探针侧的缺口按边界③如实留空。

---

### 2026-12-17（第五十三轮）— T069：把「研讨不冻」也变成界面级读数

**触发**：上一轮边界③写着「`-TimeoutProbe` 仍只覆盖单 Agent 任务解析这条路径，研讨路径没有桌面壳级探针」。这正是 D84 藏身的地方——缺陷长在探针没看的那条路上。这一轮去补那条探针。

**做法**：`desktop_smoke.ps1` 新增 `-CollabProbe`。

1. 注入 `?llm_timeout=500`（复用 T065 的诊断开关，只改数字）。
2. `/unload a-1`、`/unload a-2` → `/register` 两个「评审方案」能力 Agent（顺序的理由见 D86）。
3. 提交「评审方案」→ 规则解析给 `CrossCheck` → 协同组建立 → 讨论轮次。
4. 每 300ms 新建 CDP 连接量一次往返，同时从 `.apo-line` 增量里读三件事：抑制文案（`LLM 在限时内没有返回`）、**研讨痕迹**（`协同组已建立` / `【a-1】`）、任务完成。
5. 判据顺序：`worst >= 3000` → 红；无抑制文案 → 缺席；**没进研讨 → 缺席**；出现「LLM 解析：」→ 红；`sync` 差 > 0 → 红。

**D86**：探针第一版没加 `unload`。第二次跑就撞上 `DuplicateRegistration`，页面随后报「以下能力暂无在线 Agent：评审方案，请注册对应能力的 Agent」——而 `/list` 明明列着 `a-1`、`a-2` 且能力就是 `[评审方案]`。两件事：

- 对探针：缺席原因（注册失败）跟被测缺陷毫无关系，**一条探针的缺席只能对它要测的那件事成立**。
- 对产品：恢复回来的 Agent 心跳已过期被判离线（这是对的，页面重启后没人给它发心跳），但提示语让用户「注册对应能力的 Agent」——用户去注册会撞 Duplicate，得到一个和状态无关的错误。**一句文案盖了「没这个能力」和「有这个能力但不在线」两件事**，修法不同（一个去注册、一个去上线）。本轮只登记，不修。

**D87**：`-CollabProbe` 第一次跑根本没进探针——`$Task` 为空，脚本先落进「只读探针」分支就 `exit 0` 了。**新开关加进一个「按输入分派」的脚本，分支顺序本身就是判据**：先判「有没有活要干」，再判「干哪一条」。这类顺序错误在 T065 已经用另一种形式踩过一次（先判文案还是先判硬读数）。

**D88（同一类病复发）**：负向打包第一次 rc=1，但输出被 `Select-Object -Last 2` 裁成 `sign: no / notarize: no` 两行——**错误行在中间，被裁掉了**，我只好重跑一遍（这次成功）。D76 记的就是「`Select-Object -Last N` 会把失败行裁掉」，两轮后自己又用了一次。改成 `Tee-Object` 落日志再 grep 才稳。

**取证**：

```
# 正向（T068 的抑制在位）
COLLAB_PROBE: ok worst=4ms samples=3 sync=0 collab=yes done=1
研讨痕迹：[主编排]协同组已建立：g-4（成员 a-1,a-2，策略 自动发言）

# 负向（把 execute_discussion 的抑制条件改成 if false，重打包后重跑）
采样 3 次，最慢往返 4194ms；抑制文案：是；进过研讨：是；任务完成：是；同步通道 1 次
结论：研讨阶段主线程被占住了 4194ms——协同轮次仍在走同步通道          # rc=1
```

负向同时给出两种读数（主线程 4.2 秒 + 计数 1 次），且「进过研讨：是」——所以这次的红不能再用「压根没进研讨」来辩解。

**接进门禁**：`check_desktop_runtime.sh --deep` 增「研讨路径」段（`_build/desktop_collab_probe.log`，rc 0/3/4/1 四分支），`EVIDENCE` 增第三条「研讨路径也验过」。全量门禁 rc=0：

```
✓ 研讨路径：超时之后研讨轮次也没再进同步通道（主线程全程毫秒级响应）
COLLAB_PROBE: ok worst=4ms samples=3 sync=0 collab=yes done=1
```

**诚实边界**：

① 探针会 `/unload` + `/register` 两个 Agent 并落一条任务——deep 本来就是写操作（它已经会落任务），但现在**你的注册表里会固定多出两个评审员 Agent**。要清就 `/unload a-1` `/unload a-2`。
② 它验的是「抑制生效之后研讨不冻」，不是「LLM 收敛判断正常工作时的性能」。500ms 超时保证抑制必然生效——这是有意的：被测的是「超时之后的处置」，不是「模型有多快」。
③ 规则解析下拓扑由关键词决定（「评审/研讨/校验」→ `CrossCheck`），所以研讨一定会建；如果哪天规则适配器的关键词表改了，探针会退化成「没进研讨 → 缺席」而不是假绿——这是判据里 `sawCollab` 的用处。
④ D86 那条产品文案缺陷（「请注册对应能力的 Agent」出现在「已注册但离线」时）本轮**只登记未修**，影响面是恢复后的首条任务提示；修它要动编排边界文案 + 用例，留到下一轮。
⑤ 探针仍只覆盖 Windows 桌面壳，CI 零覆盖（这条老边界没变）。

**逃逸登记**：D86 属 L1（文案/判定耦合）——不是判据错，是**一句话盖了两种状态**，让用户照着提示做事必然失败；它同时污染了探针的缺席语义，所以这一轮把它记在这里而不是「待办」。D87/D88 属 L3（门禁/工具本身的判据错），补强分别是「分支顺序显式化」与「输出先落盘再筛」。

---

### 2026-12-17（第五十四轮）— T070：一句文案把人送进了一条必然失败的路

**触发**：上一轮的 D86——「探针第二次跑撞 `DuplicateRegistration`，页面报『请注册对应能力的 Agent』，而 `/list` 里那两个 Agent 就在」。上一轮只登记不修，这一轮修它。

**场景复盘（这次是真的复现了）**：重打包、重启壳，注册表恢复 4 项、`/status` 报「在线 2｜离线 2」；提交「评审方案」——恢复回来的 `a-1`、`a-2` 心跳已过期被判离线，于是页面报「以下能力暂无在线 Agent：评审方案，**请注册对应能力的 Agent**」。用户照做会拿到 `DuplicateRegistration`。**一句话盖了两种状态，而这两种状态的修法完全相反**：没有这个能力 → 去注册；有这个能力但不在线 → 去看状态、把它接回来。

**修法**：

1. `registry` 新增 `find_offline_by_capability`：**不改组队口径**（`find_by_capability` 仍然只返回在线），只是给文案提供「离线侧有没有人」这个事实。
2. `orchestration` 新增 `boundary_message_with_offline(outcome, offline)`：`offline` 为空时原样返回旧文案（不回归），非空时改成——「能力「X」已有 N 个 Agent 注册但都不在线（a-1、a-2）——心跳超时即判离线，不代表能力缺失；先 /list 看状态，要重新接入请先 /unload 再 /register（直接 /register 会撞重复注册）」。
3. `engine` 新增私有 `boundary_text`：判定放在引擎而不是 orchestration——**只有引擎拿得到注册表**，能回答「这些能力有没有人注册过、他们现在在不在线」。orchestration 那边只知道「组不出队」。

**D89（本轮观察，不是缺陷）**：本想去界面验「确实没这个能力」那一半的旧文案，提交「翻译文档」却**被受理并跑出了三个任务**——因为能力匹配是「任一标签相交」，而示例团队的能力标签很宽（`撰写技术方案,撰写评审文档`）。这解释了 D86 为什么能活这么久：**能力缺口提示在真实使用里几乎只在「已注册但离线」时出现**，所以「请注册」这句话的错，恰好落在它最常出现的那条路上。

**取证**：

```
# 引擎层（新增 1 条用例，负向指向一行代码）
$ moon test core/engine --target native
Total tests: 87, passed: 87, failed: 0.

# 负向：把 boundary_text 的离线名单换成 []
("capability_gap_says_registered_but_offline") failed  engine_test.mbt:378   # rc=2

# 界面层（重启壳、注册表 4 项在线 2/离线 2，提交「评审方案」）
[主编排]能力「评审方案」已有 2 个 Agent 注册但都不在线（a-1、a-2）——心跳超时即判离线，
不代表能力缺失；先 /list 看状态，要重新接入请先 /unload 再 /register（直接 /register 会撞重复注册）
```

界面那一行是本轮最有说服力的证据：同样的操作、同样的状态，修前是「请注册」，修后是「注册了但不在线，怎么办」。**文案修没修对，看它把人指向哪条路**。

**诚实边界**：

① 文案里写死了「心跳超时即判离线」这句因果。它现在是对的（阈值 60s、页面重启后没人发心跳），但如果将来做了「恢复时自动上线」，这句话会变成谎言——那时要改的是判定，不只是文案。
② `find_offline_by_capability` 只匹配 `Offline`，不匹配 `Revoked`。被吊销的 Agent 不该出现在「接回来」的提示里（吊销是主动处置，不是掉线）——这是有意的区分，但只在代码注释里，没有用例钉住。
③ 能力匹配是「任一标签相交」：`missing` 里只要有一个能力和某个离线 Agent 的任一标签相交，它就算「离线侧有人」。文案说「已有 N 个 Agent 注册但都不在线」时，N 的口径是「具备其中任一能力」而不是「具备全部」。demo 场景够用，精确语义没做。
④ 这条路径仍没有桌面壳级自动化：D89 那次「翻译文档」被受理说明界面级复现**依赖注册表状态**，做成脚本得先造出「注册但离线」的状态，成本和 `-CollabProbe` 差不多，本轮用人工复现 + 引擎用例代替。

**逃逸登记**：D86 属 L1（文案与判定耦合）——上一轮登记、这一轮修完；它不是判据错，而是**把两种状态说成一句**，于是「按提示做事」必然失败。D89 属「认知偏差」：以为缺口提示代表「没人」，实际代表的多是「人不在线」——这一条不修代码，改的是文档里的默认假设。

---

### 2026-12-17（第五十五轮）— T071：两个方向被自己的证据否掉，只剩下「把话说全」

**触发**：上一轮结尾留了一句建议——「下一轮可以做恢复时自动上线，它能把这句文案的因果前提真正消掉」。这一轮先按它做，结果**它站不住**；换第二个方向，**也站不住**。这一轮的价值不在于加了什么，而在于两次都拿证据停住了，并把自己写下的建议改成可核对的结论。

**方向一：恢复时自动上线——被规范否掉**

| 证据 | 读数 |
|---|---|
| `registry.restore` 注释 | 「在线状态 / 最后心跳时间原样保留，保证恢复后注册表与持久层 0 差异」——改动即破坏该语义 |
| `heartbeat_test.mbt` 既有用例 | 「注册 → 阈值 0 → 判离线 + 告警 + 审计」是正式用例，说明「心跳 = 在线」是 US-2 AC2 的规范行为，不是缺陷 |
| `sweep_heartbeats_at` 判据 | `!self.runners.contains(agent_id)`——只跳过显式注入 runner 的条目；而 `/register` 的条目由 `virtual_runner` 代执行，于是「没心跳 ⇒ 没执行体」这个前提对它们并不成立 |

前两条是硬的，第三条只是把问题挪到别处（要么放弃「心跳 = 在线」，要么给 `/register` 绑 runner 让心跳判定对本地 Agent 永久失效）。两条都会推翻既有规范，**不做**。

**方向二：幂等重注册 = 重挂——写完代码才撞到既有裁决**

方向一的替代方案是「同 id、同名、同能力集的再次 `/register` 视为重新挂接」，它不碰恢复语义、也不加命令。代码写完、用例跑起来：

```
$ moon test core/engine --target native
[walkzzz/apo] test core/engine/heartbeat_test.mbt:73 ("offline_agent_is_not_revived_by_duplicate_register") failed: :88
Total tests: 89, passed: 88, failed: 1.
```

用例名本身就是答案。回查历史，第十八轮 D19 早已裁决过这件事：

> 复活入口在 registry 层（`heartbeat`），引擎层没有也不该有；把「重注册」当成「心跳」是概念混用。

也就是说，这不仅是一条旧用例，而是**已经写进质量日志的裁决**。我这一轮改的不是缺陷，是规范。回退（`git checkout` + 删除新用例文件）比辩护划算。

**D90（本轮观察）**：上一轮结尾那句建议，是在**没看恢复路径代码**的情况下写的。它的方向感是对的（文案里的因果需要一个出口），但它指向的落点（改判定）恰好是规范守着的地方。教训很具体：**「上一轮留下的建议」不是待办，是待验证的假设**——它跟别人的需求一样需要取证。

**真正剩下的问题：话说得不够全**

两个方向都否掉之后，重复注册这条路仍然是通的（`/unload` 再 `/register` 能回来，上一轮的文案也是这么写的）。但**撞上重复注册的那一刻**，用户看到的仍是 `error_text` 的裸输出：

```
[告警]注册失败：a-1——重复注册：a-1
```

它没说「你这次注册什么也没改变」，也没说「想回来该走哪条路」。D19 的裁决活在一个用例名字里，活不到用户眼前。

**修法（只补文案，一个字节的语义都没动）**：`cmd_register` 的 `Err` 分支追加 `duplicate_register_hint(e)`——只在 `DuplicateRegistration` 时返回：

> （该 id 已在注册表里；重复注册不会刷新状态、也不会复活离线条目——要重新接入请换一条链路：先 /unload 再 /register）

其余错误（未找到 / 签名失败）返回空串：给所有失败都挂同一句话，会让人以为它们是同一种问题。

**取证**：

```
# 正向（新增 1 条黑盒 + 1 条白盒）
$ moon test core/engine --target native
Total tests: 89, passed: 89, failed: 0.
$ moon test --target native
Total tests: 254, passed: 254, failed: 0.

# 负向一：把提示文案改成 ""（语义不变，只删话）
("duplicate_register_hint_names_the_way_back") failed  dup_register_test.mbt:30   # rc=2

# 负向二：去掉 is 判断，让所有失败都挂这句话
("duplicate_register_hint_only_attaches_to_duplicates") failed  dup_register_wbtest.mbt:14   # rc=2
```

负向二第一次写错了：黑盒拿 `/register`（不带参数）去造「非重复失败」，结果它走的是用法告警，**根本不进 `cmd_register` 的 `Err` 分支**，去掉 `is` 判断也照样全绿——一条永远不会红的用例。改成白盒直连私有 fn 才对得上判据。

**诚实边界**：

① 这条文案把「先 /unload 再 /register」写成了唯一的回来路径。它是对的（`unregister` 删表项 → 重注册拿到新凭证、心跳刷新），但如果将来真的做了「恢复时自动上线」，这句话要一起改。
② 白盒用例直连 `duplicate_register_hint`，属形状测试：它守的是「只有重复才挂话」，守不住「这句话是否写得让人看得懂」。
③ 本轮**没有**任何界面级取证：改的是告警文案，引擎用例已能完整读到那句话，桌面壳再跑一遍只多一层确认，不增信息。这与前两轮的判断标准一致（那两轮需要界面，是因为缺陷只在界面层成立）。
④ 两次方向被否意味着**本轮没有产出功能**。它产出的是一个结论（这两个方向都别走）和一句把既有裁决带到用户眼前的话。

**逃逸登记**：D90 属「自我建议未经取证」（L2 类：判断层）。它不修代码，改的是下一轮读到自己建议时的默认态度。

---

### 2026-12-17（第五十六轮）— T072：结算一条永远不会发生的状态

**触发**：T071 留下两条边界，其中一条是 T070 边界②——「`find_offline_by_capability` 只认 `Offline` 不认 `Revoked`，这条区分只在注释里、没钉用例」。这一轮本想去钉它，先取证，结果取证把这条边界本身推翻了。

**取证先于改动：`Revoked` 在运行时到不了**

| 读数 | 结论 |
|---|---|
| `CredentialLifecycle::revoke_and_sync` | 做两件事：`revoke(credential_id, now)` + `registry.unregister(agent_id)`（带 `try/catch`，注释写「表项可能已离线清除：同步幂等」） |
| `Registry` 里所有写 `online` 的地方 | 只有 `mark_online`（`Online`）、`mark_offline`（`Offline`）、`sweep_offline`（`Offline`）——**没有一处写 `Revoked`** |
| 全仓 `OnlineStatus::Revoked` 命中 | 除 `types_test.mbt` 的 roundtrip 外为零 |

所以 T070 那句边界要更正：不是「没钉用例」，是**钉不出来**——那个分支永远不成立。吊销在用户侧的真身是「表项从注册表里消失」，`/status` 的 Agent 总数会减 1。

**但这不等于可以放着**：`cmd_status` 当时写的是

```moonbit
if summary.online is @types.OnlineStatus::Online { online = online + 1 } else { offline = offline + 1 }
```

「非在线 ⇒ 离线」今天等价于「离线 ⇒ 离线」，但两者在 `Revoked` 可达那天会给出**相反的建议**：算进「离线」等于告诉运维「它掉线了，接回来」；而吊销的人话是「它被撤了，不能再接」（D1 的语义：吊销后连 `/register` 都拒绝）。**同一个 else，两种结局。**

**修法（三处，都不改行为，只把决定写成读得到的）**：

1. `cmd_status` 改成三态显式 `match`：`Online` / `Offline` / `Revoked` 各自计数。
2. 读数里「吊销」单列，且**只在 `revoked > 0` 时出现**——恒为 0 的一栏只会让读数变长、不变准。
3. 「离线 N，」这个片段保持连续（`Revoked` 栏插在它后面），既有断言与 grep 口径不受影响。

**D91（本轮登记）**：`OnlineStatus::Revoked` 是不可达状态。它是 plan.md 要求的三态之一，运行时只有两态。两条路都不走：删掉该变体 = 改规范；让吊销置 `Revoked` 而不移除表项 = 改 D1 的语义与 `revoke_and_sync` 的幂等设计。**有意悬置**，只把「不可达」写成用例与文档，让下一个人不会以为它有运行时含义。

**D92（本轮观察）**：写用例时第一版把断言写成「暂无在线 Agent」，实际文案是「注册表为空：请先注册 Agent（提供能力标签），再提交任务」——因为吊销后表项被移除，`orchestrate` 走到 `RegistryEmpty` 而不是 `NeedRegistration`。这条差异恰好是「吊销 ≠ 掉线」的证据：**掉线走能力缺口那条路（T070 的文案），吊销走注册表为空那条路**。

**取证**：

```
# 正向（新增 3 条白盒）
$ moon test core/engine --target native
Total tests: 92, passed: 92, failed: 0.
$ moon test --target all
257 [wasm] / 257 [wasm-gc] / 280 [js] / 257 [native]，失败 0

# 负向一：把 Revoked 并回 offline
("status_counts_revoked_separately_from_offline") failed  status_revoked_wbtest.mbt:46   # rc=2

# 负向二：吊销栏恒输出（去掉 revoked > 0 判断）
("status_hides_revoked_column_when_zero") failed  status_revoked_wbtest.mbt:56          # rc=2
("revoke_removes_entry_so_status_never_reports_revoked") failed  status_revoked_wbtest.mbt:76  # rc=2
```

负向一第一次没跑成：把 `revoked` 并入 `offline` 之后 `let mut revoked` 成了 `unused_mut`，编译直接报错（`--deny-warn` 下即红）——**编译器比我更早发现那个计数没人用**。把变量一并删掉，才得到真正的「旧写法」形态，用例随即在 `:46` 红。

**诚实边界**：

① 造 `Revoked` 条目靠白盒直接改 `engine.registry.entries`——这是**测试专用通道，不是产品能力**。用例守的是「如果它可达」，不是「它现在可达」。
② `/status` 是给人看的字符串，UI 层不解析它（只显示），所以加一栏不影响界面；但脚本若 grep「离线 N」，依赖的是「｜离线 N，」这个片段连续——本轮保持它连续，这条约束没有门禁守着，只在注释里。
③ 没有把 `Revoked` 变成可达，也没有删掉它。这条不决断留在类型层，是**有意的悬置**：改哪边都要动规范。
④ 本轮无界面级取证。`-All` 的 US-2 story 断言「在线 2｜离线 0」是子串匹配、会照常跑到；但「吊销 1」这一栏在界面上**造不出来**（见①），所以它只有引擎层读数。

**逃逸登记**：D91 属「类型与运行时脱节」——一个声明存在的状态，没有任何写入口。它不修，但被记成了读数。D92 属「文档偏差」：T070 边界② 的表述（「没钉用例」）本身是错的，本轮更正为「钉不出来」。

---

### 2026-12-17（第五十七轮）— T073：把「我们说过的话」变成一道门禁

**触发**：前几轮一直在做同一件事——把说过的话变成可核对的读数。但有一类话一直没人守：**文档里复述的数字**。

它们长这样：

| 说法 | 出现在 | 唯一的代码真值 |
|---|---|---|
| 「命令表（16 条斜杠命令）」 | README §3 | `/help` 文案里的 `APO 命令表（16）：` |
| 「心跳阈值（`?hb=<秒>`）：默认 60 秒」 | README §6 | `DEFAULT_HEARTBEAT_TIMEOUT_MS = 60_000L` |
| 「达到轮次上限 10 未收敛」 | README 示例 | `DEFAULT_MAX_ROUNDS = 10` |

这三个数字被复述了很多轮。改动其中任何一个常量，README 会立刻变成假话，而 **G1–G16 全都还是绿的**——没有一道门禁读文档。

**做法**：`scripts/check_doc_constants.sh`，挂成 **G17**。它不是全文数字扫描（那会把 quality-log 里「阈值压到 4s 实测」这类一次性读数也当成契约，最后只能逼人删掉有用的证据），只核对**有唯一真值**的三组：

1. `/help` 文案**自洽**：自称 N 条，文案里真实列出的命令数必须也是 N（先抓「文案自己撒谎」）。
2. 命令条数：`/help` 实际条数 = README「命令表（N 条…）」。
3. 默认心跳：「默认 N 秒」 = `DEFAULT_HEARTBEAT_TIMEOUT_MS / 1000`。
4. 轮次上限：「轮次上限 N」 = `DEFAULT_MAX_ROUNDS`。

文档没写某项 → 跳过（不强制必须复述，只要求「写了就得对」）。

**D93（本轮抓到的第一个自己的错）**：命令数第一版是 `grep -oE '(\||：)/[a-z]+'` 扫**整个 engine.mbt**，得到 16——正好等于真值。但真值其实是 16 个**别的行**里的 `/xxx` 凑出来的，`/help` 那一行的分隔符是 `" | /exit"`（`|` 和 `/` 之间有空格），根本匹配不上。**一个凑巧对上的读数比错的读数更危险**：它不会红，也不会让人发现判据是错的。直到 `--selftest` 用两命令的最小样例跑出 `自称 2 条、实际 1 条`，才把它抓出来。

**取证**：

```
# 正向
$ bash scripts/check_doc_constants.sh
  ✓ 命令表自洽：/help 自称 16 条，实际列出 16 条
  ✓ 默认心跳：代码 60s = README 60s
  ✓ 轮次上限：代码 10 = README 10
  ✓ 命令表条数：代码 16 = README 16
✓ 文档读数与代码常量一致（命令 16 条 / 心跳 60s / 轮次上限 10）

# 负向一：README 的「默认 60 秒」改成「默认 45 秒」
  ✗ 默认心跳漂移：代码 60s ≠ README 45s（README.md）        # rc=1
# 负向二：代码常量改成 90_000L（改常量、忘改文档）
  ✗ 默认心跳漂移：代码 90s ≠ README 60s（README.md）        # rc=1

# 自检三条（含造出来的最小仓库）
$ bash scripts/check_doc_constants.sh --selftest
  ✓ 一致时不报错
  ✓ 心跳不一致会红
  ✓ 命令数不一致会红
```

两个负向分别从「文档改错」和「代码改错」两个方向打：**门禁要能在任何一侧漂移时红，而不只是被人改文档时才红**。负向二尤其重要——它模拟的正是这道门禁存在的理由：有人改了常量，README 没跟上。

**D94（观察）**：这个脚本第一次跑进全量门禁时，是 **G12** 先红的——`$doc_rounds（` 这种「多字节字符紧跟变量展开」的写法，在 macOS 的 bash 3.2 上会把变量名读串。我自己写过这条门禁、也写过它的说明，还是在**新脚本里**犯了同一个错。G12 的价值不在于它抓过多少次，而在于它抓得住**写门禁的人**。

**诚实边界**：

① 只核对三个数字。它们是我挑的「被复述最多、真值唯一」的，不是「所有该核对的」——`MAX_PLAN_DEPTH`、`DEFAULT_MAX_CLOCK_SKEW_MS` 等在文档里没有稳定句式，硬加只会做出误报。
② 判据是正则 + 句式约定。README 里把「默认 60 秒」改写成「默认一分钟」，门禁会当成「没复述」而跳过——**它守不住语义，只守得住格式**。
③ 结果**不进 CI**：与 G16 同理，判据是仓库内部的源码与文档形状，本机与 CI 读同一份，跑两次不增信息。
④ 它守的是「文档与代码一致」，不是「文档说得对」。如果代码本身错了，门禁只会帮着一错到底。

**逃逸登记**：D93 属「凑巧通过」（判据错误但结果正确），是这一轮最有价值的发现；D94 属「自己绕过自己的门禁」，由 G12 当场拦下。

---

### 2026-12-17（第五十八轮）— T074：「卸载」只卸了半个身子

**触发**：不是从边界来的，是一个问句——`/unload` 到底卸载了什么？

**取证**：`cmd_unload` 只做一件事，`self.registry.unregister(agent_id)`。引擎里还有第二张表：`self.runners`（Agent 行为注入点，`set_runner` 往里写）。它没被碰过。而 `sweep_heartbeats_at` 的跳过判据，正是 `!self.runners.contains(agent_id.text())`。

两条后果，都用用例复现了（先红，再修）：

```
# ① 行为继承：注册 → 注入行为 → 卸载 → 重新接入 → 提交任务
("unload_drops_injected_runner_so_re_register_is_clean") failed  :36   `true` is not false
   交付物里出现了上一个实例的执行体输出「STALE-RUNNER：旧执行体」

# ② 心跳分岔：同一序列后 sweep(now + 120s)
("unloaded_agent_does_not_keep_skipping_heartbeat") failed  :52   `0 != 1`
   标记 0 条——这条 Agent 永不判离线；同样的命令在没注入过 runner 的 Agent 上照常生效
```

两条其实是同一件事的两面：**同一个 id 的命运，取决于它的历史，而不取决于它当下的配置**。用户以为「卸载 = 清空」，实际拿到的是一个带着前任执行体的新实例；而这条实例偏偏又是唯一不受「心跳超时判离线」管的那一种。

**修法**：`cmd_unload` 的成功分支加一行 `self.runners.remove(agent_id.text())`。

```
# 修复后
$ moon test core/engine --target native
Total tests: 94, passed: 94, failed: 0.
$ moon test --target all
259 [wasm] / 259 [wasm-gc] / 282 [js] / 259 [native]，失败 0
```

**D95（本轮登记）**：卸载半个身子。从 T017（执行链接入）起就在，一直活到今天——**它没被任何门禁发现，因为它不改变任何一条既有断言**：既有用例里 `/unload` 与 `set_runner` 从未同时出现。这是「用例覆盖面」与「状态空间」之间那道永久的缝：每个用例各自成立，交叉处没人去过。

**D96（观察）**：修完之后还有一条顺序依赖——`set_runner` 是覆盖式写入，不检查该 Agent 是否在注册表里。于是「先注入、后注册」仍然能造出「runner 在、条目在、但没人知道它属于哪一次接入」。这条本轮**不改**：拒绝注入会牵动装配层的初始化顺序（demo 团队是先注入后注册还是反过来，要重新核），而修它带不来用户可见的差别。登记，不修。

**诚实边界**：

① 修完之后「重新接入 = 干净实例」成为规范。若将来把 `runners` 持久化（现在不持久化，恢复后全走虚拟执行），这条要一起改。
② 没有界面级取证：这条路径在界面上需要「给同一个 id 先注入行为、再卸载」，而演示壳只有两种入口——demo 团队（自带注入）与 `/register`（无注入），**造不出这个操作序列**。只有单元层能表达它。
③ `sweep_heartbeats_at` 的跳过判据（`!runners.contains`）本身没变。它现在含义更清楚了：**「有本地执行体」的条目不由心跳判定生死**。但本地执行体只存在于同一进程生命周期内，所以恢复出来的 Agent 一律走虚拟执行、一律受心跳管——这条不对称仍然在，只是不再被卸载路径污染。
④ 卸载仍不吊销凭证（`/unload` ≠ 撤销接入）。同一主体再接入会得到新凭证，旧凭证在 lifecycle 里仍是 Active。这是 D1 之前定下的分工（吊销才是撤销），本轮没动。

**逃逸登记**：D95 属「状态交叉覆盖缺口」（L1：两个状态各自对，交叉处错）；D96 属「顺序依赖未加守卫」，登记不修。

---

### 2026-12-17（第五十九轮）— T075：`/status` 不知道有人在等它

**触发**：一个运维视角的问题——我在这台机器前坐下，第一件事敲什么？答案应该是 `/status`。那么这一行读数，够不够回答「现在有没有事等着我」？

**取证**：不够。`/status` 报 `Agent N 个（在线…｜离线…）｜任务 N 个｜时钟 N`。任务数是**总量**，不是**待办量**。而 `TaskStatus` 里有十二个状态，其中只有一个是「不看不知道、看了必须动手、不处理就一直停在原地」的：`WAIT_HUMAN`（失败上报、高风险未审批都落在这里）。其余状态要么在跑、要么已经结束。于是「有事在等人」这件事，在读数里和「没事」长得一模一样。

先取当下的实际读数（临时插一行 `println`，读完即删）：

```
DBG1=系统状态：Agent 2 个（在线 2｜离线 0，心跳阈值 60s）｜任务 3 个｜时钟 0
DBG2=系统状态：Agent 2 个（在线 2｜离线 0，心跳阈值 60s）｜任务 2 个｜待人工 1｜时钟 0
```

第一条还顺手纠正了一个我自己的错判：提交「写技术文档」跑出的是 **3** 个任务节点（父任务 + 两级子任务都在 `tasks` 表里），不是 1 个。第一版用例照着「任务 1 个」写，红在 `:33`——**断言里的数字是我猜的，不是读出来的**。（改法是断言只认「｜任务 」这个栏位存在，不锁具体数量：数量属于拓扑，栏位才属于契约。）

**修法**：`cmd_status` 里现算一遍待人工数，`> 0` 才出一栏，插在「任务 N 个」之后、「｜时钟」之前。

```
let mut waiting = 0
for node in self.tasks.all() {
  if node.status is @types.TaskStatus::WAIT_HUMAN {
    waiting = waiting + 1
  }
}
let waiting_note = if waiting > 0 { "｜待人工 " + waiting.to_string() } else { "" }
```

与上一轮「吊销」栏同一条原则：**恒为 0 的一栏只让读数变长，不变准**。

**负向取证（两向都带电）**：

```
# ① 把栏位拆掉（"｜待人工 " + waiting.to_string() → ""）
("status_reports_waiting_human_and_clears_after_approve") failed  :50   `false` is not true
   读过「待人工 1」，不出现就红——这一栏不是摆设

# ② 把条件放宽成恒输出（waiting > 0 → waiting >= 0）
("status_has_no_waiting_column_when_nothing_waits") failed  :34   `true` is not false
("status_reports_waiting_human_and_clears_after_approve") failed  :56   `true` is not false
   没事的时候出现、批准之后不消失，两处都红
```

两向合起来才说明：这一栏**该出现的时候出现、该消失的时候消失**。只做一向（比如只验「有等待时出现」），把条件写成恒真也能过。

**门禁全量（rc=0）**：

```
moon test --target all        261 [wasm] / 261 [wasm-gc] / 284 [js] / 261 [native]，失败 0
覆盖率（native）              93.3% ≥ 90%
G8 trace_matrix --enforce     绿
G9 check_edge_matrix --enforce 绿
G10 ui_story_check -All       16 / 16
G14 deep  TIMEOUT_PROBE       ok worst=12ms samples=3 sync=0
G14 deep  COLLAB_PROBE        ok worst=4ms samples=3 sync=0 collab=yes done=1
G16 同步 LLM 调用记账         2 处，全部记账
G17 文档读数                  命令 16 条 / 心跳 60s / 轮次上限 10，与代码一致
```

**远端（`860410e`）**：`stable_check` #71 success 6m12s、`ui_gate` #64 success 2m0s、`pages-deploy` #71 success 37s。三条都读到时为止没有红；最后几次读 `pages-deploy` 撞上 `ConnectionResetError`／`TimeoutError`（同一 sha 早前已读到 success），按「读不到既不是绿也不是红」不重判。

**D97（本轮登记）：这一栏是「拉」的，不是「推」的。** 任务进入 `WAIT_HUMAN` 的那一刻，没有任何东西主动发声；界面不会跳，提示不会响，只有人主动敲 `/status` 才看得见。加一栏解决的是「看了能知道」，没有解决「不看也能知道」。要往前一步得先有「谁在盯」的答案（引擎没有后台时钟，事务性推进全由 `/` 命令驱动），这是架构级改动，不在本轮射程内。

**D98（观察）：报的是个数，不是是谁。** `待人工 3` 之后仍要逐条 `/task` 才知道是哪三个。要不要把 task_id 列进这一行？本轮**不列**：`/status` 是一行读数，塞进不定长列表会把它变成第二个 `/task`；而「哪几个」`/task` 树本来就有。登记，不改。

**D99（观察）：`ABORTED` 也是「事在等人」，但它不在这一栏里。** 两处会产生 `ABORTED`：人主动 `/abort`，和 `Engine::restore` 把未完成任务被动标掉（FR-025）。前者不该进「待人工」（是人自己停的），后者该进（要人 `/retry`）。但**状态位来自同一个变体，引擎不记「是谁让它中止的」**——所以这一栏刻意只认 `WAIT_HUMAN`，宁缺勿误。要修得先给 `TaskNode` 加一个「中止来源」字段，那是一次规范变更。登记，不修。

**诚实边界**：

① 没有界面级取证。界面上造 `WAIT_HUMAN` 需要「给某个 Agent 注入恒失败执行体」，而演示壳只有两种入口（demo 团队自带注入、`/register` 无注入），**造不出**——与 T074 撞的是同一道坎。（G10 16/16 与 G14 deep 验的是界面回归没被这一行改坏，不是新栏在界面上长什么样。）

② 这一栏的准确性依赖 `tasks.all()` 里每个节点的 `status` 是权威值。若有代码路径改了节点状态却不同步到 `tasks` 表（历史上没有，但没有门禁守这一点），读数会漂。

③ `/status` 的「在线 N｜离线 N，」片段连续性仍无门禁守（T072 边界②遗留），本轮新增的 `waiting_note` 也只是**位置**上稳定，不是由门禁锁住的。

**逃逸登记**：三条都不是逃逸缺陷（无上线后暴露）。D97 属「规范缺失（无推送通道）」、D98 属「读数表达粒度」、D99 属「状态位语义不足」，均登记不修。

---

### 2026-12-17（第六十轮）— T076：横幅是记忆，不是事实

**触发**：上一轮结尾写「下一轮该先回答『谁在盯』」。先取证这句话到底指什么，结果发现「后台」并不缺：`shell/app/app.mbt:75` 每秒把 `HeartbeatTick` 接到 `sweep_heartbeats`；界面上还有红色横幅 `awaiting`（`view.mbt:28`），失败上报那一刻就亮。那么「不看就不知道」还剩下什么？

**界面取证（旧产物 + CDP，两个动作）**：

```
# ① 提交「高风险：撰写技术方案三」→ 横幅亮起
banner=⚠ 等待人工裁决：任务 task-201 高风险：需人工裁决（能力缺口：…）
# ② 只敲一条无关命令 /list
banner=<none>        ← 但任务 task-201 仍在等（/status 里「｜待人工 1」）
```

```
# ③ 刷新页面（location.reload）
banner=<none>、chip=<none>
/status   → 系统状态：Agent 4 个（…）｜任务 204 个｜时钟 …      ← 没有「待人工」
恢复摘要   → 「已从持久层恢复：…任务 204 条（其中 1 条标记为可重试中断态）…」
```

两条是同一个病：`awaiting` 是**事件流的记忆**——`TaskStatus::WAIT_HUMAN` 置位、`Submit` 清空，它从不去问引擎「现在还有谁在等」。于是敲任何命令都会把横幅摸掉（哪怕 `/list`），刷新之后更是彻底没有。

②的根因在界面层；③的根因在恢复层（FR-025：协同组不重建，批准后没有组可以继续跑，所以恢复把未完成一概标 `ABORTED`）。

**修法（三层，都是「让说法跟着事实走」）**：

1. 引擎给唯一真值出口 `Engine::waiting_human_ids()`；`/status` 的计数改成用它（此前自己遍历一遍）——同一条事实两个算法，迟早对不上。
2. 界面横幅改成引擎状态的投影：新增 `UiMsg::AwaitingSynced(String?)`，装配层在首屏与每轮命令之后灌入 `awaiting_now()`；`Submit` 不再清空横幅。
3. 恢复摘要补一句：被标中断的那几条里，有几条原本是「在等你裁决」。

**读数（改造后，同一台壳、同一串动作）**：

```
提交高风险 → banner=⚠ 等待人工裁决：任务 task-204 等待人工裁决（可执行 /approve …）
/list     → banner=（同一条，仍在）
/status   → banner=（同一条）；该行内含「｜待人工 1」
/approve  → banner=<none>    ← 事实变了（任务已中止），横幅才跟着走
reload    → banner=<none>；恢复摘要「…1 条标记为可重试中断态；含 1 条原本在等你裁决：
             刷新不会替你批准，/task 查看后 /retry 重跑」
```

**负向取证（三条，都在要点上）**：

```
① 拆掉 awaiting_note 的空列表守卫
   ("awaiting_note_is_none_when_nothing_waits") failed  越界（ids[0]）
② AwaitingSynced 改成不生效（(self, [])）
   ("awaiting_synced_overrides_event_memory") failed  :213  `Some("任务 task-1 协同失败") != None`
   ("submit_keeps_awaiting_banner") failed            :230  `None != Some("任务 task-1 等待人工裁决")`
③ 恢复摘要的 waiting_note 恒空
   ("interrupted_task_marked_retryable_after_restore") failed  persist_test.mbt:157
```

**门禁**：`moon test --target all` 264/264（js 292，T075 后 261/284）；覆盖率 93.3%；G10 首轮 14/16（本地模型未在线，2 条跳过不算红），起 Ollama 后重跑 **16/16**；G14 deep 双探针 `7ms`/`5ms`，均 `sync=0`；G16 2 处记账；G17 三读数一致；全量 rc=0。

**D100（本轮最该记住的一条）：刷新把「等你裁决」改写成「等你重跑」。** 恢复后横幅消失、`/status` 不报待人工，这是**对的**——那一刻引擎里确实没人等。变的是性质：从「等你决定」变成「等你重跑」。没把它修成「保留等待态」的理由：`/approve` 复执要协同组，而 FR-025 明确不重建组；保留 `WAIT_HUMAN` 会造出「批准了却跑不动」的死路。要修必须连带处理「组恢复 / 重跑语义」，属规范变更。所以本轮把这件事**说出来**（恢复摘要那句），没有假装它还等着。

**D101（取舍）：横幅文案变短了。** 事件原文带完整原因（「高风险：需人工裁决（能力缺口：…）」），派生文案只有「任务 task-204 等待人工裁决」。一行读数不该复述整段原因——消息流里两条告警都在——但代价是横幅不再自带「为什么」。

**D102（观察）：`AwaitingSynced` 与 `EngineEventReceived` 同批发出。** 同步执行下横幅只会按正确值渲染；若将来任务改成异步推进，这个顺序会变成真实竞态（先渲染一帧旧横幅再纠正）。登记，等异步化时一起处理。

**远端（`83b7170`）**：`pages-deploy` #73 success 59s、`stable_check` #73 success 1m45s、`ui_gate` #66 success 1m51s，三条全绿（前两次读时 `ConnectionResetError`/`URLError` 属网络抖动，未据此判红也未据此判绿）。

**诚实边界**：

① 界面取证只在 Windows 桌面壳（CEF）上做，浏览器 Pages 版没单独验——同一份 `main.js`，但 IndexedDB 与 reload 时序不同。
② 刷新后仍不能保留等待态（D100）。
③ 我用「高风险」路径造 `WAIT_HUMAN`（受理即挂起，不需要失败执行体）；真实「流水线失败上报」的等待在同一会话内行为一致，恢复后同样转中断。

**逃逸登记**：三条都不是逃逸缺陷。D100 属「恢复语义的粒度」（L1 规范面）；D101/D102 属取舍与观察。

---

## 第六十一轮（T077）：用 Lean 证「公理」——先分清哪些是假设

**入口是一句话**：「请你 lean 进行证明 公理」。没有范围，也没有交付形态。所以第一步不是写证明，而是回答「这个系统里，什么才算公理」。

**取证（先看有没有现成清单）**：`spec/apo-orchestrator/*.md` 里搜「公理 / 不变式 / invariant / axiom」**零命中**——规范里没有一份公理表。于是公理只能从代码里读出来。真正撑得住「不变式」三个字的有两处：任务状态机的十三态迁移表（`core/task/task.mbt:13`）与审计哈希链（`core/audit/audit.mbt`）。协同、LLM 降级、准入链这些，要么没有可陈述的全局性质，要么性质里裹着时间与并发——那是另一个量级的工作。本轮只做前两处，并把「没做哪些」写进 README。

**做出来的东西**：`proof/` 一个独立 Lake 工程（`leanprover/lean4:v4.36.0`，**不引 mathlib**），32 条定理，**零 `sorry`**。

- `Apo/Status.lean`：十三态 inductive + `next` 表，逐条抄 `legal_transitions`（出边集合逐项对得上）
- `Apo/StatusTheorems.lean`：终态无出边 / 终态不可迁移 / 非终态必有出边（无死锁）/ 终态集合恰好两个 / 离开 WAIT_HUMAN 只有两条路 / COMPLETED 唯一出口是落审计 / COMPLETED 不能中止 / 十三态全可达 / 无边指回 INIT
- `Apo/Digest.lean` + `Apo/Audit.lean`：`ChainOk`（`verify` 的模型）+ 三条篡改定理（改内容不重算 hash 必被发现 / 改了还重算必在下一环断 / 连线被强制）
- `Apo/Axioms.lean`：三条公理集中一页——A1 摘要函数、A2 碰撞自由、A3 模型与实现一致

**本轮最值钱的产出不是定理，是公理的边界**：A2（`digest_injective`）是唯一撑起「篡改必被发现」的假设，而 SHA-256 碰撞自由至今无人证明。若它某天被攻破，`tamper_body_detected` **依然是定理**，但它保证的就不再是「篡改会被发现」，而是「能找到碰撞的人可以让篡改不被发现」。**证明不会因为世界变了而失效，是解读要跟着变**——这句写进了 `proof/README.md` 与 `Apo/Axioms.lean` 的正文，而不是藏在脚注里。

**负向取证（三条，要求红在目标定理自己的行号上）**。第一版只看 rc：三条都红了，但红在语法崩——那只能证明「文件被改坏了」，证明不了定理在盯东西。收紧判定后（解析 `error: 文件:行:列`，要求落在目标定理的行区间内）：

```
N1 把 next COMPLETED 改成 [AUDIT_PERSIST, ABORTED]
   StatusTheorems.lean:44-53 区间 命中 48（completed_only_goes_to_persist 的 exact h）
                              与 50（completed_cannot_abort 的 rfl）双红
N2 把公理 digest_injective 改名（假设没了）
   Audit.lean:50-65 区间 命中 60  Unknown identifier `digest_injective`
N3 把 ChainOk 的「hash = digest body」换成恒真
   Audit.lean:43-49 区间 命中 44（wellformed_head_hash）
恢复后 rc=0
```

N2 是这组里最有意义的一条：它证明篡改定理**真的依赖**那条公理。一条不依赖任何假设就能证的「篡改必被发现」，只可能是在说废话。

**门禁 G18**（`scripts/check_proof.sh`，已接进 `quality_gate.sh`）：两件事——逐项比对两张状态表的出边集合；把证明编一遍。第一版只比「每态有几条出边」，写自检时自己撞见了盲区（`WORKING => [CONVERGED,…]` 改成 `[AGGREGATE,…]`，条数一样、语义全变，门禁会绿），于是改成**比对集合**并补上第五条自检「同数异向必须红」。这也是 D105 的由来：**只数个数是在给「改坏了但数字对得上」留后门**，与 D93（凑巧对上的读数比错的更危险）是同一族。

**读数**：`bash scripts/check_proof.sh` → 13 态出边逐条一致 / 模型侧定理 32 条 / `lake build` 通过，rc=0；`--selftest` 5/5 绿；负向 3/3 精确红。全量门禁见下。

**D103（本轮最该记住的一条）：代码注释说得比表宽。** `core/task/task.mbt:12` 写着「任意活跃态可 → ABORTED」，而 COMPLETED 既不是终态（它还有 AUDIT_PERSIST 一步）也没有 ABORTED 出边。写 `completed_cannot_abort` 时才撞上。表是对的，注释含糊。处理：定理把表的话钉住，注释同步收紧为「例外：COMPLETED 不是终态却也不能中止」——这是形式化反过来修了代码文档的一例，且是唯一一处本轮动到生产代码的地方（只动注释，不动行为）。

**D104（观察，未处理）：模型与实现的组织方式不同。** `is_terminal` 在 MoonBit 侧位于 `core/engine/commands_query.mbt:68`，离 `TaskStatus` 定义很远；Lean 侧 `isTerminal` 与 `Status` 同文件。这不是缺陷，但意味着「改状态机」的人未必会打开 `commands_query.mbt`——G18 只守 `legal_transitions` 这一张表，`is_terminal` 的集合一致性仍靠人（`terminal_iff` 只在模型内部自证）。

**D105（已修，见上）：只比条数的门禁会放过「同数异向」。** 自检第五条专守这个形状，且这条自检本身就是先写门禁、再被门禁自己的盲区打回来才加的。

**诚实边界**：

① 证明的是**模型**，不是 MoonBit 二进制。模型与实现一致是显式公理 A3，靠 `proof/README.md` 的逐条对照表加人；机器只能比对出边集合，比对不了语义。
② **签名、重放、时间窗、并发全部没进模型**。`verify` 只被建模到「prev 指针 + 摘要」这一层，`AuditRecord.signature` 与套件校验一个字都没写。
③ `Reachable` 是「存在一条路径」，不是「调度器一定会走」。形式化证明规则自洽，证明不了规则被正确执行——后者仍归 264 条测试与二十道门禁管。
④ 本机有 Lean 4.36.0，**CI 上没有**。G18 在无 lake 的环境打印 `SKIP lake build` 而不红（`--strict` 才强制）。这是如实标注而非掩盖：**CI 绿不等于证明编过了**。
⑤ 第一版负向取证的红是语法崩，属「假红」；收紧判定后才算取证。这条写在这里，是因为它下次还会犯。

**门禁（全量 rc=0）**：四目标 264/264（js 292）失败 0、覆盖率 93.3%、G10 **16/16**（Ollama 在线）、G12 **0 处**、G13/G14/G15/G16/G17 全绿，**G18 自检 5/5 + 正跑「13 态 / 32 条定理」**。两处反常值得记：① G12 抓到了本轮新写的两处 `$EXPECT）`（全角括号紧邻变量，macOS bash 3.2 会 unbound）——**新门禁先咬了写它的人，这正是它该做的事**；② 第一版 G18 的 pass 文案只列了 4 条自检而实际跑 5 条，属「读数与实物不符」，同轮改正并重跑，没有让日志里的 5 与文案里的 4 并存。

**远端（`a391927`）**：`pages-deploy` #75 success 33s、`stable_check` #75 success 2m 9s、`ui_gate` #68 success 1m 45s，三条全绿（首读时两个 queued、一个 in_progress，按规矩「没有结论就不判」，等跑完才记）。`stable_check` 比上一轮慢 24 秒：CI 上没有 lake，G18 走到 `SKIP lake build` 后几乎不耗时，慢的是 checkout 与 moon 构建的抖动——**这恰好印证边界④：CI 绿只说明对表过了，不说明证明编过了。**

**逃逸登记**：无逃逸缺陷。D103 属注释粒度（L1 规范面，当轮修）、D104 观察、D105 当轮修掉。

---

## 第六十二轮（T078）：模型自己对表，撞出一个真实缺口

**入口**：上一轮结尾留了 D104——「`is_terminal` 与 `TaskStatus` 分居两文件，G18 只守 `legal_transitions`，集合一致性靠人」。这一轮就去把这条补上：给 G18 加一组「终态集合对表」。补的过程比补完更值钱。

**取证（三份证据，互相打架）**：

```
① core/engine/commands_query.mbt:68   is_terminal = {COMPLETED, ABORTED, AUDIT_PERSIST}   三个
② proof/Apo/Status.lean（上一轮）      isTerminal  = {ABORTED, AUDIT_PERSIST}              两个
③ 全仓 grep 'advance_push(' 的目标    没有任何一处是 AUDIT_PERSIST                       ——
```

三条合起来说明：**上一轮的模型抄错了**（②少一个），而且**状态表里 `COMPLETED → AUDIT_PERSIST` 这条边从来没有被走过**（③）。第三份证据是这一轮才去看的——上一轮的 `every_status_reachable` 说 AUDIT_PERSIST 可达，那只是**表上可达**：`Reachable` 是「存在一条路径」，不是「引擎会走」。这正是上一轮自己写下的边界③，一轮之后被自己的模型撞上了。

**D106（本轮最该记住的一条）：两个真值源对 COMPLETED 给了不同答案。**

`is_terminal` 管的是「还能不能变」，它说 COMPLETED 不能再变；`legal_transitions` 管的是「允许往哪走」，它说 COMPLETED 还能走一步。两者不是同一个谓词，却被同一个名字叫「终态」。

**为什么不直接改一边**：把 COMPLETED 移出 `is_terminal`（改成两态）看起来最干净，但 `persist.mbt:273` 用 `!is_terminal(node)` 决定「恢复时要不要把这条任务标成中断并置 ABORTED」——已完成的任务会在刷新后变成「中止」。那不是修，是制造更大的错。反过来删掉 `COMPLETED → AUDIT_PERSIST` 要改 FR-013 的十三态与「审计存证」语义，属规范变更。

所以本轮**不动行为**，做三件事：

1. **模型对齐实现**：`isTerminal` 改成三态，并按实现逐字对齐；另引入 `isSink` 表示「表意义上的终点（无出边）」，把两个概念分开（D108）。
2. **把矛盾变成一条会自爆的定理**：

```
theorem completed_is_terminal_but_has_exit :
    isTerminal COMPLETED = true ∧ next COMPLETED = [AUDIT_PERSIST] := ⟨rfl, rfl⟩
```

它现在能证，因为两件事都成立。它的用处不是「说明系统正确」，而是**一枚会自己爆掉的提醒**：谁哪天修好了一半，这条就编译失败，逼他回来改结论。负向 N4 就是模拟「修好一半」，红在 `StatusTheorems.lean:38`，正是这条定理。

3. **G18 加两组检查**：终态集合对表（③的教训）＋ **死状态扫描**（表里有、`advance_push` 里没人写的状态）。第二组直接把这轮的发现固化成读数：

```
✓ 13 态出边逐条一致（含指向，不只是条数）
✓ 终态集合一致：ABORTED AUDIT_PERSIST COMPLETED
✓ 死状态扫描：AUDIT_PERSIST 从未被写入（已登记，见 D106）
✓ 模型侧定理 33 条
✓ lake build 通过
```

**D107：模型抄错了一次，而 A3 挡不住。** 上一轮 `isTerminal` 写成两态，与实现的三态不符；如果没人去对，A3（模型≡实现）就是空话，而 `terminal_iff` 会一直「证明」一个实现里不成立的结论——**定理全绿、结论全错**，这是形式化最丢人的失败方式。现在 G18 对表终态集合，自检第 6/7 条分别守两侧漂移。

**D108：`isSink` 与 `isTerminal` 必须分开。** 表意义上的终点只有 {ABORTED, AUDIT_PERSIST}，代码意义上的终态有三个。把两者混成一个谓词，正是 D106 的来源。现在 `sink_has_no_exit` / `sink_cannot_transition` 对 sink 说，`terminal_iff` 对 `isTerminal` 说，谁也不替谁背书。

**负向 4/4 精确红**（新增 N4）：

```
N1 next COMPLETED 加 ABORTED        → StatusTheorems.lean:58 / :60（区间 54-63）
N2 公理 digest_injective 改名       → Audit.lean:60
N3 ChainOk 的 hash 项换恒真         → Audit.lean:44
N4 COMPLETED 移出终态（修好一半）    → StatusTheorems.lean:38（completed_is_terminal_but_has_exit）
```

**门禁 G18 自检 8/8**：一致不报错 / 代码侧多一条出边 / 模型侧多一条 / 模型侧少一态 / 同数异向 / 模型侧终态漂 / 代码侧终态漂 / 新出现死状态。

**诚实边界**：

① 死状态扫描只认 `advance_push(` 的实参。若有人绕过它直接 `transition` 改状态，扫描会漏——本轮只做这一种形状，因为它覆盖了引擎里全部 40 处推进。
② 「AUDIT_PERSIST 从未被写入」是**当前代码**的事实，不是设计意图；它到底是「未接线的功能」还是「该删的状态」，要规范层面回答，本轮只登记。
③ 模型与实现的一致性仍是 A3（人），这一轮只是把其中一个可机器化的角落（终态集合、出边集合、死状态）搬进了门禁。

**D109（门禁自己的偶发红）：一个会偶发红的门禁，比没有门禁更坏。**

本轮全量门禁第一遍 **rc=1**，红在 G14：

```
✗ 只读探针返回 1
  [1/4] 已连上页面： — https://proton.localhost/index.html
  TypeError: Cannot read properties of null (reading 'innerText')   at <anonymous>:1:15
```

这一轮**没有改任何 UI 代码**——「红的理由与本轮改动无关」本身就是第一个信号。同一份产物单独重跑 `check_desktop_runtime.sh --deep` → rc=0，全绿。

定性：竞态。CDP `/json/list` 已能列出 page 目标（CEF 建帧了），但那一帧的 DOM 还没提交，此时 `document.body` 是 null，`document.body.innerText` 抛 TypeError，探针判红。**这不是证据，是时序。**

为什么必须当缺陷修：偶发红会训练人「红了就重跑」，而下一次**真红**也会被当成偶发吞掉——门禁的可信度就是这么一点点没的。

修法（`scripts/proton/desktop_smoke.ps1` 新增 `Wait-DomReady`）：首屏之前轮询 `document.body ? readyState + childElementCount : "null"`，等 body 出现且离开 `loading`（上限 15 s，200 ms 一次）；**等不到照样抛错判红**——真白屏不能被这个闸放过。

负向取证（证明闸不是恒绿）：把 `Wait-DomReady` 的默认超时临时改 0 → G14 rc=1，错误精确落在那道闸自己的抛错点：

```
Exception: scripts\proton\desktop_smoke.ps1:150
  throw "页面 ${TimeoutSec} 秒内没交出 body / 一直停在 loading（真白屏，不是竞态）"
```

恢复后 `RESTORED=True`（哈希与备份一致），再跑 deep rc=0。

**顺带查出一个更坏的形状**：只读分支原本**没有**「首屏为空就判红」的判据——它只数 `身份码` 行。也就是说，那次竞态如果读到的是**空串**而不是抛错，探针会**绿**。抛错至少会响，空串会安静地过。这一条本轮只登记，未加判据（加「首屏非空」要同时决定「什么样的非空算正常」，属下一个增量）。

**这条负向能证与不能证**：它证明「闸会红」，**没有**证明「复现了那次竞态」——竞态是一次性的，没被复现。所以本轮只能说「加闸后连跑两次 G14 deep 都绿」，不能说「竞态已消除」。

**D110（门禁文案与读数不符）：门禁自己犯了它想治的病。**

G18 的自检条目这一轮从 5 条加到 8 条，但 `quality_gate.sh` 里那句 pass 文案还写着「（一致 / 代码侧漂 / 模型侧漂 / 少一态 / 同数异向）」——门禁在「8 条全绿」的同时对外**宣称 5 项**。读数与文案不符，正是 G17（文档常量对齐）与 G18（模型对表）各自要治的病。

修法：不再是人工维护的文本——条目名从这一轮的日志里取：

```bash
pass "证明对表自检 $(grep -c '^  ✓' _build/gate_proof_selftest.log) 条（$(grep '^  ✓' ... | sed -e 's/^  ✓ //' -e 's/会红$//' | paste -sd'/' -)）"
```

现在的读数：`证明对表自检 8 条（一致时不报错/代码侧多一条出边/模型侧多一条出边/模型侧少一个状态/同数异向/模型侧终态集合漂移/代码侧终态集合漂移/新出现的死状态）`。以后再加检查项，这句不用改。

**边界**：动态文案只保证「说了几条、叫什么」与实测一致，**不保证**「每一条真的在验它名字所说的东西」——名字仍是人手写的。名字撒谎这一层，只有读 `check_proof.sh` 才管。顺带把 G18 的 step 标题也补全为「13 态出边 / 终态集合 / 死状态 / lake build」。

**逃逸登记**：无逃逸缺陷。D106 属规范与实现的分歧（L1，已登记待规范决定）、D107 是上一轮自己的模型错误（当轮修）、D108 是概念分离（当轮修）、D109 是门禁自身的偶发红（当轮修 + 负向取证）、D110 是门禁文案写死（当轮修成动态取日志）。

**门禁（终版全量，rc=0）**：用例 264/264（js 292）、覆盖率 93.3%、G10 16/16、G12 0 处、G14 实测「桌面壳真实启动 + 一次编排（LLM 真参与：qwen3:8b）」、G16 引擎 2 处同步 LLM 调用全部记账、G17 命令 16 条 / 心跳 60s / 轮次上限 10、G18 13 态一致 + 33 条定理 + 自检 8 条（`proof/README.md` 的对照表与定理计数同轮已同步）。

**远端（6701e5e）**：`pages-deploy.yml #77` 38s、`stable_check.yml #77` 1m 31s、`ui_gate.yml #70` 1m 45s——三个 workflow 均 success，`ci_status.sh --expect-sha 6701e5e` 退出码 0。首读时三者都还 queued（退出码 2，证据不足），等了约 4 分钟后才读到结论。

**远端（补记 88de01b）**：`pages-deploy.yml #78` 53s、`stable_check.yml #78` 1m 35s、`ui_gate.yml #71` 1m 44s——同样三绿。首读时该 sha 还没出现在记录里（脚本明确报「没有出现」，不据此判绿），约 2 分钟后再读才拿到结论。

---

## 第六十三轮（T079）：白屏会被读成「0 个 Agent」

**起因**是上一轮 D109 的顺带查出：只读探针只数「身份码」行，没读首屏内容，也没判首屏是否成立。上一轮只登记、没修，理由是「加判据要同时定义什么算正常首屏」。这一轮把那个定义做掉。

**先取证，不先改。** 把桌面壳的页面导航到 `about:blank`（真白屏），再跑 **HEAD 版**探针（`git show HEAD:` 导出到 `_build/smoke_before_t079.ps1`）：

```
[1/4] 已连上页面：about:blank — about:blank
[2/4] 首屏：
[3/4] 已注册 Agent：0 个
[4/4] 只读探针结束（未提交任务）
rc=0
```

**D111：一个合法的读数会让假绿隐身。**「0 个 Agent」本来就是一个正常读数（新 profile 就是这样），所以它不会响——白屏和空配置给出的结论一模一样。判据必须**先于读数**：任何「界面上的数字」都以「界面渲染了」为前提。

**判据怎么定的（要窄，不能脆）**：只问骨架在不在，不数内容多少——

| # | 判什么 | 为什么是这条 |
| --- | --- | --- |
| 1 | 非空（纯空白也算空） | 白屏 / 半渲染的第一道 |
| 2 | 顶栏标识「APO 编排台」 | 页面是自己的，不是别人的错误页 |
| 3 | 顶栏计数「任务 N」 | 引擎状态栏渲染了 |
| 4 | 顶栏计数「消息 N」 | 消息区渲染了 |
| 5 | 四个分区标题齐全 | 页面骨架完整，不是只画了个头 |

**故意不判**「Agent 有几个、任务几条、审计多少条」——那些是被测状态，不是「界面是否渲染」。把它们写进判据，判据就会因为一次正常的空配置而红。

**改完再取一次证（同一场景，两份脚本）**：

```
修后： [3/4] 首屏判据不成立：首屏为空（页面交出了 body，但一个字也没有）
       [4/4] 判红：首屏不像编排台，因此不做任何「读数」      rc=1
```

**判据的自检（不需要壳，所以便宜）**：`desktop_smoke.ps1 -Selftest` 六条——正样本取自 T079 用 CDP 抓的真实首屏骨架；负向五条是「看着像页面、其实没渲染」的形状：空串 / 纯空白 / 只剩标题 / 缺「审计日志」分区 / HTML 源码片段。实测 `SELFTEST: firstscreen 6/6`。

自检接进 G14 常态段，位置在**产物检查之前**——CI 上产物永远不在位，但「这条判据会不会红」在那里一样能验。产物缺席时 `exit` 从固定的 `0` 改成 `exit "$STATUS"`：产物不在不等于前面所有自检都可以忽略。

**边界（三条）**：

① 判据是**形状判据**，不证明内容正确。它挡住「没渲染」，挡不住「渲染了但数字算错」——那归 G10 与 G4。
② 端到端负向只验了「全空（about:blank）」；「只渲染一半」只有纯文本级自检（负向④）覆盖，没有在真壳上做。要在真壳上删掉一个分区，得先约定那块 DOM 的结构，那是另一件事。
③ 六条自检里五条负向都是**我构造**的样本，不是历史事故的实录。它们的价值是「判据会红」，不是「这些形状真的发生过」。

**门禁**：全量 rc=0——264/264（js 292）、覆盖率 93.3%、G10 16/16、G12 0 处、G14「首屏判据自检 6/6 + 窗口能开 + 持久层可恢复 + 深验三个探针 sync=0」、G16 2 处同步调用全部记账、G17 命令 16 / 心跳 60s / 轮次 10、G18 13 态 + 33 定理 + 自检 8 条。

**远端（cd6f54b）**：`pages-deploy.yml #80` 42s success、`ui_gate.yml #73` 1m 41s success；`stable_check.yml #80` 首读时 **queued**，随后四次重读全部失败（`URLError` / `TimeoutError` / `ConnectionResetError`）——**没有拿到结论，不判绿**。按「读不到既不是绿也不是红」处理，如实记为证据不足。

**逃逸登记**：无逃逸缺陷。D111 是上一轮登记、本轮修掉的假绿通道（L0/L1：门禁读数的前置条件缺失）。

## 第六十四轮（T080）：判据在自检里会红，不等于它在真壳上会红

**起因**是上一轮自己写下的边界②：「端到端负向只验了全空，半渲染只有纯文本自检覆盖」。这条边界摆在那里就等于没验——自检喂的是**构造字符串**，真壳里同一段文本由渲染器产出、落在具体 DOM 上，中间隔着一条渲染路径。

**先看清结构，再动手**。用 CDP 抓首屏 DOM 骨架（`_build/dom_outline6.txt`）：

```
<div#app> APO 编排台
  <div.apo-app>
    <header.apo-head>  APO 编排台 / 任务 0 / 消息 3
    <div.apo-body>
      <div.apo-main>  消息流 + 输入框
      <aside.apo-side>
        <section.apo-panel> Agent 列表（在线状态）
        <section.apo-panel> 任务树 / 状态
        <section.apo-panel> 协同组
        <section.apo-panel> 审计日志
```

四个分区是并列的 `section.apo-panel`，各自有一个 `h3` 标题——所以「删掉一块」是一次**局部的、可控的**操作，不会把整页拆掉。这就是半渲染负向能做成的前提；没有这个前提，注入一次会把「全空」再验一遍。

**注入取证**（`bash scripts/check_desktop_runtime.sh --inject`）：

```
▶ 注入取证：删掉一个分区，看首屏判据会不会红
  ✓ 「审计日志」已从页面移除（剩余 3 个分区；壳需重启才能恢复）
  ✓ 删掉分区后探针判红，且原因指向具体分区
      [3/4] 首屏判据不成立：缺分区（匹配 /审计日志/）
  重启壳（注入已改变页面状态）
  ✓ 重启后首屏恢复（判据通过）
EVIDENCE: cond=verified+inject
```

**D112：判据在自检里会红，不等于它在真壳上会红。** 二者之间隔着渲染路径与 DOM 结构。自检证明「这条判据对该字符串有效」；注入取证证明「在这套界面里，少一块会被精确指出来」。

所以判据里三条同时成立才算证据，少一条都不算：**探针红**、**原因指向那个分区**、**重启后能恢复**。只看 rc 的话，「把整个页面删坏」和「精确认出缺哪一块」会被读成同一件事——那正是本项目反复踩的「范围外的绿」的镜像：**范围外的红**，红得对但不是因为你在验的那件事。

**这一轮最值钱的一条，是我自己的 bug。** 注入脚本写了三版才对，前两版各错一种：

第一版把表达式直接写进双引号 here-string，`eval` 报 `SyntaxError: Unexpected token ';'`——原因我没有追到底（换写法比追它更省），但它至少**大声**失败了。

第二版改成「拼接」：

```powershell
var want = " + (ConvertTo-Json $Title) + ";
```

在双引号 here-string 里这**只是字面文本**：`$Title` 会被展开，`(ConvertTo-Json …)` 不会执行。于是 `want` 成了一个永远不相等的怪字符串，而 `Runtime.evaluate` **照样成功**（它仍是合法 JS），脚本报：

```
PANEL_NOT_FOUND: 标题「审计日志」不在页面上（现有分区：…|审计日志）
```

「不在页面上」和「现有分区里有它」同时出现在一行里——那是工具在撒谎。**取证工具的错误会被读成被测系统的错误**，这比它本来要找的缺陷更危险：第一版红得吵，第二版红得安静，而安静的错最像结论。改成先把 `$wantJson = ConvertTo-Json $Title` 算好再插，并把这段教训写进脚本注释。

**负向三条**（证明 `--inject` 自身不是恒绿）：

| 编号 | 情形 | 期望 | 实测 |
| --- | --- | --- | --- |
| N1 | `--inject --deep` 同时给 | rc=1，互斥 | `✗ --inject 与 --deep 互斥` rc=1 |
| N2 | 9223 上已有别的实例 | rc=1，拒绝注入 | `✗ --inject 需要独占端口 9223：那里已有实例，注入会破坏它的页面状态` + `EVIDENCE: cond=port-busy` |
| N3 | 注入后不重启直接继续 | 不允许发生 | 代码里没有这条路径：注入段结束前必重启并复核首屏 |

N2 值得单说：如果端口上是别人的壳，注入就是在**破坏别人的环境**，而那个被打坏的页面还可能被后面的门禁当成「跑过了」。所以这一条不是「跳过」，是**拒绝**。

**D113：一个函数把两样东西交给了调用方。** 写注入脚本时撞见 `New-CdpSocket` 的旧写法：

```powershell
$ws.ConnectAsync(...).GetAwaiter().GetResult()   # 返回值 VoidTaskResult 没被吞掉
return @{ Socket = $ws; Token = $cts.Token }
```

`GetResult()` 返回一个 `VoidTaskResult`，它跟着 `return` 一起进管道，调用方拿到的 `$conn` 其实是「VoidTaskResult + 哈希表」两项。`$conn.Socket` 照样取得到值（PowerShell 会做成员枚举），所以它一直没红——**那是运气，不是接口**。已加 `[void]` 并注明理由。

**边界（三条）**：

① 注入只删「一个分区」。两个分区同时缺、或分区缺但标题仍在（例如只删了内容 `pre`）这些形状没验。
② `.apo-panel` + `h3` 文本是**判据、自检、注入三者共用的假设**。UI 改结构（换标签、换标题措辞）时，`--inject` 会报「找不到分区」——那是「工具与界面不一致」，不是产品缺陷，读日志的人要能分开。
③ `--inject` **没有**接进 `quality_gate.sh`：它要多起一次壳、且依赖分区标题，收益是「这条判据在真壳上有效」——这类证据按需取，不必每轮取。每轮门禁仍只跑 `--deep`。

**门禁**：G14 常态/深验全绿（`EVIDENCE: cond=verified+deep`，三探针 `sync=0`），`--inject` 单独跑 `cond=verified+inject`；全量门禁见本轮读数段。

**远端（4a99c85）**：第一次读取时 `ui_gate.yml #75` 1m 48s success、`pages-deploy.yml` 同为 success（结论行 `success / queued / success`，pages 那行编号被输出窗口截掉）、`stable_check.yml #82` 仍 **queued**。随后两次重读全部失败（`TimeoutError` / `ConnectionResetError` / `URLError`）——**`stable_check` 没拿到结论，不判绿**，如实记为证据不足。下一轮开头可复查该 sha。

**逃逸登记**：无逃逸缺陷。D112 是上一轮自留边界的补齐（L1：证据范围不足）、D113 是脚本自身的返回值污染（当轮修）。

## 第六十五轮（T081）：同一个状态，两个出口叫两个名字

**起因是上一轮挂着的那条悬置**（D106：`AUDIT_PERSIST` 该接线还是该删）。翻状态文案准备给决策写论据时，先撞到一件更基础的事：

```
core/engine/commands_query.mbt:9   fn status_text(...)      → "审计存证"
shell/ui/ui.mbt:251                pub fn task_status_text(...) → "审计落盘"
```

同一个 13 态枚举，**两套文案表**。逐条对下来差异恰 5 条：

| 状态 | 命令层 `status_text` | 界面 `task_status_text` |
| --- | --- | --- |
| `INIT` | 初始化 | 待接收 |
| `CREATE_GROUP` | 建组中 | 组队中 |
| `ESCALATE_TO_TOP` | 逐级上报 | 上报主编排 |
| `HUMAN_RESOLVED` | 人工已决 | 人工已裁决 |
| `AUDIT_PERSIST` | 审计存证 | 审计落盘 |

**没有要求两套逐字一致**，这是有意的判断：一个是 `/task` 之类文本出口（列表里要短、要对齐），一个是面板上的状态 chip（要像人话，「待接收」比「初始化」更像在跟人说话）。硬凑一致等于把**产品文案的决定权塞进门禁**——门禁最不该干的事就是替人拍字眼。

所以判据改成一句话：**差异必须被记账**。新出现的分叉没人知道 → 红；登记了但差异已经消失 → 也红（这张表不许腐烂成过期的谎话，否则半年后没人敢信它）。

**D114：同一个概念在两个出口叫两个名字，说明这个概念自己还没收敛。** 这正好是 D106 的旁证——`AUDIT_PERSIST` 在两个出口分别叫「审计存证」和「审计落盘」，而它在实现里**一次都没被写入过**（G18 每轮报的 dead state）。命名没收敛、行为没接线、设计里却有它，三件事指同一个判断：这一态目前是**规范里的意向**，不是实现里的功能。本轮只把这个事实钉进证据，不动行为。

**新门禁 G19**（`scripts/check_status_wording.sh`）：

```bash
extract_wording <file> <anchor>   # 从 anchor 行起，到第一个行首 "}" 为止，抽 "    STATE => "文案""
diff_rows  <cmd.tsv> <ui.tsv>     # LC_ALL=C join 后取两列不等的行
audit_pair <cmd> <ui> <allow>     # comm -23 求新差异、comm -13 求腐烂，任一非空即 rc=1
```

常态先断言「两套各 13 条」（防止解析锚点失效后比了个空集还判绿——这是本项目 G14/T079 踩过的同一类坑：**空读数最像合格**），再与 `spec/apo-orchestrator/status-wording.tsv` 对照。

**自检 4 条**（`--selftest`，纯本地构造 TSV，不读仓库）：

```
  ✓ 一致时不报错
  ✓ 未登记的差异会红
  ✓ 差异已登记时不报错
  ✓ 登记表腐烂（差异已消失）会红
SELFTEST: wording 4/4
```

**端到端负向**（在真仓库上，证明解析器读的是真源码而不是自检喂的字符串）：把 `shell/ui/ui.mbt` 的 `ABORTED => "已中止"` 临时改成 `"已取消"`：

```
  ✓ 两套文案表各 13 条（命令层 13 / 界面 13）
  ✗ 状态文案分叉与登记表不一致（见下）
    未登记的差异（新出现的文案分叉）：
      ABORTED	已中止	已取消
NEG_RC=1
RESTORED=True
```

改一处就精确指到那一行、那一个字，恢复后文件哈希一致。正跑读数：

```
  ✓ 两套文案表各 13 条（命令层 13 / 界面 13）
  ✓ 差异与登记表一致（已登记 5 条，没有未登记的分叉）
```

**边界（三条）**：

① 只覆盖这两个函数。若将来出现第三个出口（JSON 导出、日志、CLI 的 `--json`），门禁不会自动纳入——它比的是**两张表**，不是「全仓所有文案」。
② 只比文本，不比语义。两处都写「审计存证」而实际含义已经漂移，这条门禁看不出来（那是 D106 那类问题，得靠行为证据）。
③ 登记表里那 5 条差异**都需要产品拍板要不要统一**。本门禁保证的是「不会再悄悄多一条」，不是「文案已经定稿」。

**门禁**：G19 已接进 `quality_gate.sh`（自检 + 正跑两段，pass 文案从日志动态取条目名——上一轮 D110 的教训），首次接入即绿：

```
▶ G19 状态文案对照（check_status_wording.sh：13 态 × 命令层/界面）
  ✓ 文案对照自检 4/4 条（一致 / 未登记差异 / 已登记不报 / 登记表腐烂）
  ✓ 差异与登记表一致（已登记 5 条，没有未登记的分叉）
```

同一次全量：G18 自检 8 条 + 13 态 / 33 条定理一致、G10 16/16、G7 覆盖率 93.3%（≥90%）、四目标 264/264（js 292），全量 rc=0（`_build/gate_t081.log`）。本轮**不改 MoonBit 代码**，用例数与覆盖率因此不变——这不是「顺手跑的」，而是「确认新门禁没把既有链路带坏」。

**远端（06aab93）**：`stable_check.yml #84` **success 1m 49s**、`ui_gate.yml #77` **success 1m 48s**；`pages-deploy.yml` 三次都读不到（`ConnectionResetError` / `TimeoutError` / `URLError`），按规矩记**证据不足**，不写成绿。

复查时顺手把悬了两轮的账结清：上一轮结束时 `stable_check #82`（`4a99c85`）只读到 queued，T079 补记的 `#81`（`8f9c6f3`）同样没结论。这次读到了 job 页——

```
⚠ stable_check.yml #82（4a99c85）：平台侧 · 服务端故障（整 run：6/6 个 job 都报 Internal server error）
    时长 903s，同一 workflow 成功 run 的中位数 108s（8.4×；旁证，不作判据）
    escape-rate / requirement-trace / coverage / check (macos) / check (windows) / check (ubuntu)：internal-server-error
⚠ stable_check.yml #81（8f9c6f3）：同上（6/6，906s）
```

两次都是**平台侧整 run 故障**（含 4 个 ubuntu job 一起挂），按既有分类退 3 —— 不构成门禁结论。所以 T079/T080 当时记的「证据不足」在事实层面站得住；现在它可以升级成「平台侧红」，而不是继续挂着「不知道」。

**D115：把「已知红」写成「没有结论」（当轮修）。** 上面这两次复查，第一次读 job 页时网络失败，脚本落进旧分支：

```
? stable_check.yml 最近一次 #82（4a99c85）不是 success，且job 页读不到：URLError
判定：1 个 workflow 的证据不足，不能判红也不能判绿（退出码 2）
```

问题不在退出码 2（归因读不到，确实无法区分门禁红与平台侧），而在**这句话说的是错的**：GitHub 已经把结论给了，`failure` 是事实，读不到的只是「红在哪一步」。旧代码把这类塞进 `unknown`——那是给「还在排队、没有结论」用的容器——于是两类完全不同的东西共用了一句「不能判红也不能判绿」。读起来都像「不确定」，而下一步动作正好相反：没结论就等它跑完，已知红要么改代码、要么重跑。

修法三条：① 独立容器 `attribution_unknown`，与 `unknown`（没结论）分开；② 判定文案抽成 `attribution_verdict()`，写明「红是结论不是猜测，缺的只是红在哪一步」；③ 自检加第 7 条，直接断言这句话里**含**「结论为 failure」且**不含**「不能判红也不能判绿」——`ci_status.sh --selftest` 7/7 通过。

诚实标注一条：这次修**没有**把 #82 判成红。修完再读，#82 的 job 页读到了，是平台侧 6/6。所以本轮并没有「救回一次误判的门禁红」——救回的是**一句话的口径**：下次真读不到时，它不会再假装自己没有结论。

**远端补记（401085c）**：等 `stable_check` 排完队再看，三条全绿——

```
pages-deploy.yml  ✓ #85  success  40s      401085c
stable_check.yml  ✓ #85  success  6m 15s   401085c
ui_gate.yml       ✓ #78  success  1m 48s   401085c
判定：3 个 workflow 最近一次均为 success（退出码 0）
```

同时订正上一段的一句：`pages-deploy` 对 `06aab93` 当时是**读不到**，后来读到 `#84 success 1m 8s`。所以那一格不是红，只是没读到——与本轮 D115 治的是同一件事的两面：读不到要说「读不到」，说准了才不会在事后被误读成别的。

**逃逸登记**：无逃逸缺陷。D114 属 L1（规范缺失：两套文案从没有对照表），本轮补齐并加了会自爆的门禁。

## 第六十六轮（T082）：把「将来可能有第三张表」变成「现在拦住第三张表」

**起因是上一轮自己写的边界①**：「只覆盖这两个函数，将来出现第三个出口（JSON 导出、日志、CLI 的 `--json`），门禁不会自动纳入」。这条边界摆着就等于没验——而它其实**已经不是「将来」**了，只是没人去看。

**先取证，数清全仓有几张表**。判据不能是「搜中文词」（那会命中消息与注释里的自然语言），而要是「状态构造子到字符串的映射」：

```bash
grep -rnE --include='*.mbt' "(INIT|PLANNING|CREATE_GROUP|…|AUDIT_PERSIST)[[:space:]]*=>[[:space:]]*\"" core shell desktop
```

```
     13 core/engine/commands_query.mbt
     13 core/engine/zz_debug_test.mbt
     13 shell/ui/ui.mbt
```

三处，不是两处。第三处是 `core/engine/zz_debug_test.mbt:65 fn status_debug`——baseline 就带的调试辅助，13 个分支输出的是**英文构造子名**（`"INIT"`、`"AUDIT_PERSIST"`），不是文案。

**所以「第三张表」的准确形状是：有第三张映射表，但它不写文案。** 这一条差别决定了判据该怎么写：

- 拦「所有构造子映射」→ 会误伤 `status_debug`，而那个函数其实在帮我们：match 无 `_` 分支，**新增第 14 态会让它编译失败**，是穷尽性守卫。
- 拦「右侧含中文的映射」→ 精确。文案表必须是中文（这是给中文界面用的），英文标识符映射不是文案。

于是 G19 加了第三段扫描：`third_hits` 全仓抓 `构造子 => "…中文…"`，每条命中必须落在**已登记的两个函数体行区间**内，否则红。

行号在这里是必需的（要判「这行在不在函数里」），但不能硬编码——`range_of` 用与 `extract_wording` 同一套 anchor→首个行首 `}` 规则现算区间，函数改名或行号漂移都会让区间算错，**错就红**（`定位不到函数体区间` 单独一条早退），而不是安静地比错范围。

**自检 6/6**：

```
  ✓ 一致时不报错
  ✓ 未登记的差异会红
  ✓ 差异已登记时不报错
  ✓ 登记表腐烂（差异已消失）会红
  ✓ 第三张表落在登记函数区间内 → 不报
  ✓ 第三张表落在区间外 → 红
SELFTEST: wording 6/6
```

⑤⑥ 喂的是 **grep 的输出形状**（`path:line:text`），不是构造 TSV——这道检查的输入就是 grep 输出，绕开它等于绕开被测对象。

**端到端负向**（真仓库）：往 `shell/ui/view.mbt` 末尾追加一个假函数，里面写 `INIT => "初始化中"`：

```
  ✓ 两套文案表各 13 条（命令层 13 / 界面 13）
  ✓ 差异与登记表一致（已登记 5 条，没有未登记的分叉）
  ✗ 出现未登记的第三处状态文案出口（见下）
    未登记的第三处文案：shell/ui/view.mbt:81:    INIT => "初始化中"
NEG_RC=1
RESTORED=True
```

正跑读数：

```
  ✓ 两套文案表各 13 条（命令层 13 / 界面 13）
  ✓ 差异与登记表一致（已登记 5 条，没有未登记的分叉）
  ✓ 全仓没有第三张状态文案表（26 条中文映射，全在这两个函数里）
```

26 = 13×2，正好是两张表；`status_debug` 那 13 条英文的没被数进来，符合判据。

**D116：把「将来会有的问题」写成边界，就等于把它留给了将来。** 上一轮写边界①时，我心里想的是「JSON 导出还没做，所以暂时不用管」；实际一 grep，第三个出口**早就在仓库里**（只是它恰好不写文案）。边界写下之后，它从「待查的事」变成了「已经交代过的事」——这是边界最容易被误用的地方：**它保护的是写它的人，不是读它的人**。

**门禁（三遍，第一遍红，红的理由值得记）**：

```
第一遍：rc=1
  ✓ 首屏判据自检 6/6 条（…）
  ✗ 产物落后于源码：shell/ui/view.mbt 比 desktop-dist/apo/apo.exe 新——这一条验的是旧产物，等于没验当前代码
EVIDENCE: cond=stale-artifact
```

原因不是代码坏了，而是**负向实验本身**：往 `view.mbt` 追加假函数、验完再 `git checkout` 恢复，内容回到 HEAD，但 **mtime 变新了**。G14 判「产物是否落后于源码」用的是 mtime，不知道内容，于是判陈旧。

**D117：mtime 判据把「改了又改回来」判成「产物陈旧」。** 方向是对的——宁可要求重打包，也不让旧产物冒充当前代码；代价是任何「改文件 → 验 → 恢复」的负向实验之后都必须重打包一次。本轮照做（`package.sh --release`，17:5x 产物）后复跑：

```
第二遍：rc=0
  ✓ 文案对照自检 6/6 条（一致 / 未登记差异 / 已登记不报 / 登记表腐烂）   ← 这里就是 D110 的重演
  ✓ 差异与登记表一致（已登记 5 条…）；全仓没有第三张状态文案表（26 条中文映射，全在这两个函数里）
  ✓ 覆盖率 93.3% ≥ 告警线 90%        全部质量门禁通过
```

**第二遍的 pass 文案还写着 4 项**——自检明明已经 6 条。这就是 G18 在 T078 治过的 D110（「门禁文案与读数不符」），同一个位置我又犯了一次：加检查项时改了脚本、忘了改 `quality_gate.sh` 里那句名字列表。修法与 G18 一致：条目名从日志动态取（`grep '^  ✓' | sed | paste -sd'/'`），以后加条不用改文案。

```
第三遍：rc=0
  文案对照自检 6/6 条（一致时不报错/未登记的差异会红/差异已登记时不报错/登记表腐烂（差异已消失）会红/
  第三张表落在登记函数区间内 → 不报/第三张表落在区间外 → 红）
```

更值得记的是这件事的**形状**：D110 当时我在 quality-log 里写过「门禁自己犯了它要治的病」；一轮之后，同一个门禁的同一个位置再犯一次。这说明「记住教训」不等于「不再犯」——**只有把名字从日志里取，才真的不用再记**。

**边界（三条，比上一轮窄）**：

① 只抓 `构造子 => "…"` 这一种写法。用 `if/else`、或把文案拼进变量的写法抓不到——静态文本扫描的固有上限；能抓的是「复制粘贴再改一张表」这种最可能的形态。
② `[一-龥]` 依赖 UTF-8 locale 下的 grep 区间。若换到 C locale，中文匹配会失效——**失效的表现是命中变少**，所以命中数（26）被打印出来：数字掉了，人就该问为什么。
③ 扫描范围是 `core/ shell/ desktop/` 下所有 `*.mbt`，**包括测试文件**。这是有意的：在测试里复制一张文案表，同样会让「改文案」多出一处待改点；`zz_debug_test.mbt` 之所以合法，是因为它写英文，不是因为它叫 test。

**远端（74376a4）三绿**：`stable_check #87` success 2m 2s、`pages-deploy #87` success 38s、`ui_gate #80` success 1m 45s，判定三个 workflow 均为 success（退出码 0）。

**逃逸登记**：无逃逸缺陷。D116 属 L1（规范缺失：第三个出口从来没有出口清单），本轮把「出口清单」变成可执行的扫描；D117 是判据保守性（当轮记录 + 重打包，不改判据）；D110 重犯一次（当轮修，改成动态取条目名）。

## 第六十七轮（T083）：把 mtime 换掉——代理指标错的是方向，调不准

**起因是上一轮自己记的 D117**：G14 判「产物落后于源码」用 mtime，于是「改一行 → 验 → `git checkout` 改回来」这种负向实验会让它判 `stale-artifact`：内容与 HEAD 一致、产物也确实是同一份源码打的，只是文件被碰过。

上一轮我把它记成「判据的保守性」，并写「方向是对的（宁可要求重打包，也不让旧产物冒充当前代码）」。**这一轮我要改口**——不是翻案，是证据变了：笼罩在这句话背后的代价，本轮被量出来了。

**代价**：每次负向实验之后必须重打包（约 2 分钟）再跑全量门禁（约 13 分钟）。而收益——「不让旧产物冒充当前代码」——用内容指纹可以**无损**拿到。一个判据如果每次正常实验都要额外付出，人就会开始绕开它（「这次就不跑了」），而绕开一次，它守的东西就没了。

**先看清它在哪一层错**。mtime 不是「不够准」，是**方向**错：它无法区分

| 发生了什么 | mtime | 应判 |
| --- | --- | --- |
| 改了内容、没重打包 | 新 | 陈旧 |
| 只碰了文件（保存/checkout/touch） | 新 | **不陈旧** |
| 重打包了 | 新 | 不陈旧 |

第一列到第二列，mtime 给出同一个读数，而正确答案相反。调阈值、加容差都修不了——它没有「内容」这个维度。

**修法：让产物自己记「我是用哪份源码打的」**

```bash
# scripts/proton/source_fingerprint.sh（一份算法，两个调用方）
apo_source_fingerprint() {          # dist shell desktop/app core 下 *.mbt/*.js
  find $APO_FP_PATHS -type f \( -name '*.mbt' -o -name '*.js' \) \
    | LC_ALL=C sort \
    | while read -r f; do printf '%s  %s\n' "$(sha256sum "$f" | cut -d' ' -f1)" "$f"; done \
    | sha256sum | cut -d' ' -f1
}
```

路径要进哈希——否则「a.mbt 的内容挪到 b.mbt」会被算成没变。

`package.sh --release` 末尾写 `desktop-dist/apo/build-fingerprint.txt`（`files=87` + `sha256=…`）；G14 启动壳**之前**先比：

```
无指纹（老产物）  → 退回 mtime，并打印「退回 mtime 判断」这句话
指纹一致          → ✓ 产物指纹与当前源码一致（…；mtime 不参与判定）
指纹不一致        → ✗ 产物落后于源码：产物 4398d968184b… / 源码 3743a82dec56…（cond=stale-artifact）
```

三条都实测过。第一次跑（产物还是 T082 那版、没有指纹）打印的是：

```
- 产物没有指纹（desktop-dist/apo/build-fingerprint.txt 不在位），退回 mtime 判断：没有源码比产物新
```

**回退必须说出来**——否则「没有指纹」和「指纹一致」在日志里长得一样，下次读日志的人会把「没验」当「验过了」。

**负向（这是 D117 修复的直接证明）**：给 `shell/ui/view.mbt` 追加一行注释，不重打包：

```
  ✗ 产物落后于源码：产物指纹与当前源码不一致（产物 4398d968184b… / 源码 3743a82dec56…）
EVIDENCE: cond=stale-artifact
NEG_RC=1
```

注意它**连壳都没起**——stale 段在启动之前，所以「验了一个不存在的当前代码」这件事不会发生。然后 `git checkout` 改回来（mtime 仍然是新的）：

```
  ✓ 产物指纹与当前源码一致（4398d968184b…，87 个源文件；mtime 不参与判定）
BACK_RC=0
```

**同一个场景，上一轮红、这一轮绿，而产物的内容一个字都没变。**这就是一直在说的那句话：不是「这次运气好」，是判据换了。

G14 自检从 4 条加到 6 条（`--selftest` 8 条 ok）：

```
  ✓ 负向⑤：只碰了 mtime、内容未变 → 不判陈旧（D117 的修法）
  ✓ 负向⑥：内容一变就判陈旧
```

⑤ 先写指纹、再 `touch` 同一个文件，然后判——直接对准 D117 的发生条件；⑥ 改内容后判不一致，证明指纹不是恒真的。

**D118：代理指标的问题不是「不够准」，而是「错的方向调不准」。** mtime 在 T060 是对的——它抓到了「exe 是 12/14 打的、main.js 是 12/16 的」那种真陈旧。但当「碰文件」变成常见动作（负向实验、编辑器保存、`git checkout`），它就系统性地产生假红。判据要跟着**工作方式**变，不是跟着精度调。

**边界（四条）**：

① 指纹只覆盖 `dist shell desktop/app core` 的 `*.mbt` / `*.js`。换字体、图标、样式表这类资源不在内——它们本来也不在 mtime 判据的范围内，不是本轮新增的洞。
② 产物目录被整体替换或手动拷 `apo.exe` 到别处时没有指纹，走 mtime 回退。**回退路径不减配**：仍是「源码比产物新就红」。
③ 指纹存在产物目录里，随目录一起分发；`desktop-dist/` 在 `.gitignore` 内，所以它不进仓库、不影响 CI。
④ CI 上产物一切缺席（`EVIDENCE: cond=expected-absent`），这条判据在 CI 不生效——与 T060 以来的边界一致，不是本轮引入。

**门禁（两遍都绿）**：本轮的改动全在脚本层（`source_fingerprint.sh` 新增、`package.sh` 写指纹、G14 换判据、`quality_gate.sh` 摘要带指纹），不改 MoonBit 代码，用例数与覆盖率因此不变。

```
▶ G14 桌面壳真实启动（check_desktop_runtime.sh：产物 + CDP + 一次真实编排）
  ✓ 桌面壳真实启动 + 一次编排（LLM 判定缺席，见 _build/desktop_deep.log）
    ；产物指纹 4398d968184b…（内容判据，不用 mtime）
  ✓ 覆盖率 93.3% ≥ 告警线 90%
  全部质量门禁通过（TESTING.md §3）
```

摘要里那句指纹是**故意加的**：判据换了却只在明细日志里可见，读摘要的人会以为还在用 mtime——那个正是上一轮误判的判据。门禁摘要必须能自证「我用的是哪个判据」。

深验这一轮 LLM 判定缺席（端点连不上，与本轮改动无关），编排闭环按规则解析跑通、`sync=0`——与 T082 的读数一致。

**远端（645333e）三绿**：`stable_check #89` success 1m 52s、`pages-deploy #89` success 42s、`ui_gate #82` success 1m 40s，判定三个 workflow 均为 success（退出码 0）。

**逃逸登记**：无逃逸缺陷。D117 属 L3（门禁判据本身错方向），本轮修判据并补两条负向；D118 是把「保守」这个说法纠正成「方向错」的记录。

## 第六十八轮（T084）：一张登记表只守一个方向，等于没守

### 起因：D106 悬了两轮，先去查它到底是哪种问题

`AUDIT_PERSIST` 被挂了两次（T078 撞出「从未被写入」、T079 记成「未接线 or 该删」），每次都写「等规范拍板」。这一轮不先改代码，先把它是什么查清楚——查三处，结论是第三种：

| 查的地方 | 事实 |
| --- | --- |
| `spec.md` | 13 态清单里有它；**没有任何一条 FR 说它何时进入、进入后做什么**（全仓 `AUDIT_PERSIST` 在 spec 里只出现 1 次，就在那行枚举里） |
| `core/engine/persist.mbt:127` | `port.save(NS_AUDIT, PersistedAudit{...})` + `restore` 读回 —— **审计链是真的落盘的**，作为 persist 的伴随动作完成，不需要一个状态去代表它 |
| `proof/Apo/Axioms.lean:47` | 只有 `model_status_count = 13` 这条计数；**没有「它不可达」的定理** |

所以它不是「未接线的功能」（落盘已经做了，只是不需要这个状态），也不是「该删的状态」（删要动 13 态需求）。它是**规范里的一个空洞**：状态进清单了，语义没写。规范没定义的事，实现不去接线是对的——凭实现凭空造语义才危险。

结论：D106 的题目要改写。真正的问题不是「接线还是删」，而是「**谁有权把这个问题关掉**」。

### D119：G18 的死状态白名单只判一个方向

G18 从 T078 起有死状态扫描，`APO_PROOF_KNOWN_DEAD` 默认 `AUDIT_PERSIST`。它守的是「出现未登记的死状态 → 红」。

负向取证（真实树，往 `core/engine/execution.mbt` 追加一句 `advance_push(..., AUDIT_PERSIST)`）：

```
  ✓ 死状态扫描：每个状态都有写入点          ← 改前：接线了，门禁变绿
✓ 模型与代码对表一致（13 态 / 33 条定理）   WIRE_RC=0
```

**一行 advance_push 就把 D106 关掉了**：扫描从「AUDIT_PERSIST 从未被写入（已登记）」翻成「每个状态都有写入点」，门禁绿、登记表还在说它死着。一个需要规范拍板的问题被一行代码替规范做了决定，而门禁替这行代码签了字。

这就是 T081 给 G19 定过的那条规矩的后半句（登记了但差异消失 → **也**红）。规矩写在 G19 的注释里，G18 自己那张同类登记表没照做——**规矩只写在一处门禁里，别处就不会守**。

### D120：自检里五条负向用例共用同一处污染

给 G18 加第十条（复活检测）时，我先写了一条「前提自证」：树里没有死状态时必须是绿的，否则第十条的红不能归因。它立刻失败了——查下去发现是**旧自检第④条的恢复写错了位置**：

```bash
sed -i '/| AUDIT_PERSIST => \[\]/d' "$tmp/proof/Apo/Status.lean"
...
printf '%s\n' '  | AUDIT_PERSIST => []' >> "$tmp/proof/Apo/Status.lean"   # ← 补到了文件末尾
```

补到了 `isTerminal` 之后，`next` 里从此再没有 `AUDIT_PERSIST`。实测那棵树的正版判断：

```
  ✗ 模型侧解析到 3 条状态出边（应为 4）
  ✗ 状态出边不一致（< 代码 / > 模型）：  < AUDIT_PERSIST:
```

也就是说 ⑤（同数异向）⑥⑦（终态漂移）⑧（新死状态）四条负向用例，**红的原因全是「模型比代码少一条出边」**，与它们各自要测的规则无关。四个 ✓ 读起来像四条证据，其实只有一条，还被贴了四个标签。

这是本轮最值钱的一条：**负向用例的红不构成证据，除非能证明「没有这条规则时它是绿的」。** 修法不是把 `>>` 挪对位置就算了（下次还会有人写错），是让每条用例从**同一处基线**出发：

```bash
reset_tree() { ...四份文件全量重写... }   # 基线只有一处定义
一：reset_tree; probe                    # 绿
二：reset_tree; sed 改代码出边; probe     # 红
...
八：reset_tree; sed 去掉一处写入; probe    # 红
九：reset_tree; 写全四态; probe            # 绿 ← 八的对照组
十：九的树 + 白名单点名; probe_dead         # 红 ← 白名单的对照组
```

「改完再改回来」这个模式本身就脆：恢复语句和修改语句隔了几十行，中间任何一次 sed 写偏，后面全歪。**重置比恢复可靠**。

### 修法

`scripts/check_proof.sh`：

1. 新增 `reset_tree()`（四份临时文件的全量基线），十条用例每条开头调用；
2. 新增反向判定 `revived`（登记了但实际不在 dead 里 → 红），文案直说「代码可能没错，错在账：D106 的结论要重写，别让一行 advance_push 替规范拍板」；
3. 自检 8 → **10 条**，新增⑨（八的对照组：补回写入必须绿）与⑩（白名单点名必须红）；
4. 真实树正跑从 4 条 ok 变 5 条，新增 `✓ 登记的死状态仍然没人写入：AUDIT_PERSIST （账没烂）`。

### 负向读数（同一注入，改前改后对照）

```
改前：✓ 死状态扫描：每个状态都有写入点            WIRE_RC=0
改后：✗ 登记的死状态已经被写入：AUDIT_PERSIST      WIRE_RC=1
      代码可能没错，错在账：D106 的结论（接线还是删状态）要重写，别让一行 advance_push 替规范拍板。
恢复：✓ 模型与代码对表一致（13 态 / 33 条定理）    BACK_RC=0
```

自检十条：

```
  ✓ 一致时不报错
  ✓ 代码侧多一条出边会红
  ✓ 模型侧多一条出边会红
  ✓ 模型侧少一个状态会红
  ✓ 同数异向会红
  ✓ 模型侧终态集合漂移会红
  ✓ 代码侧终态集合漂移会红
  ✓ 新出现的死状态会红
  ✓ 补回写入后（无死状态）为绿
  ✓ 登记的死状态复活会红
SELFTEST=0
```

### D121：内容指纹对行尾敏感，于是 `git checkout` 之后必须重打包

第一次跑全量门禁就红了：

```
✗ 产物落后于源码：产物指纹与当前源码不一致（产物 4398d968184b… / 源码 14add10d7998…）
```

按 T083 的说法，源码没改、产物是同一份源码打的，这条应该是绿的。而且我确实改了内容又恢复过（`core/engine/execution.mbt` 注入负向探针后 `git checkout`）。查下去：

```
core.autocrlf = true
工作区 execution.mbt：21513 字节，含 653 个 CR（CRLF）
HEAD 里的同一文件：18473 字节，纯 LF
git diff --stat：空（git 认为内容没变）
```

三方的判据各不一样：**git 归一行尾后比较 → 没变；编译器不看行尾 → 产物不变；指纹按字节 → 变了。** 后两者才是这道门禁要回答的问题（「这一版产物是不是这批源码打的」），所以错的是指纹——它多算了一个与答案无关的维度。

这不是理论风险，是每轮都会撞：`git checkout` / `git stash pop` 恢复源码是最常见的负向实验收尾动作，而它在这台机器上每次都把工作区写成 CRLF。T083 刚免掉的那笔附加费（重打包 2 分钟 + 全量门禁 13 分钟），会从这里原样回来。

修法与 D118 同一条原则——**判据对准它要回答的问题，不对准代理**：

```bash
printf '%s  %s\n' "$(tr -d '\r' < "$f" | sha256sum | cut -d' ' -f1)" "$f"
```

只归一 CR，其余任何字节都算变。这里放宽的是行尾，不是「差不多就算一样」。实测同一棵树两种形态：

```
CRLF 状态=165799a2ae18f4978839e699f26e1ffeb614847060e94a0db1edd062bf04f8e4
LF 状态  =165799a2ae18f4978839e699f26e1ffeb614847060e94a0db1edd062bf04f8e4
产物记录 =165799a2ae18f4978839e699f26e1ffeb614847060e94a0db1edd062bf04f8e4
```

G14 自检 6 → 7 条，新增⑦「行尾由 LF 变 CRLF → 不判陈旧」。

顺带记一条：指纹**算法**本身变了（100 位 hex 从 `4398d968…` 变成 `165799a2…`），所以这一轮必须重打包一次——旧产物记的是旧算法算的数，两者不可比。这类「判据升级要重建基线」的动作以后要显式说出来，否则下一次有人看到指纹对不上，第一反应会是「源码被人动了」。

### 门禁读数

第一遍跑全量就红了——红在 G14 的 D121，**而红因与本轮改动无关**（改的是 `scripts/`，没动一个字节的 MoonBit）。这正是 D118/D121 这条线的价值：判据开始能区分「源码真变了」和「只是有人碰了文件」。

修完 D121、重打包、起本地 Ollama 之后，两遍 rc=0：

```
▶ G10 GUI 验收门禁（无人值守）        ✓ 通过 16 / 16
▶ G14 桌面壳真实启动                  ✓ 桌面壳真实启动 + 一次编排（LLM 真参与：本地 Ollama（qwen3:8b））
                                        ；产物指纹 165799a2ae18…（内容判据，不用 mtime）
▶ G18 形式化模型与代码对表            ✓ 证明对表自检 10 条（…/补回写入后（无死状态）为绿/登记的死状态复活）
  ✓ 覆盖率 93.3% ≥ 告警线 90%
  全部质量门禁通过（TESTING.md §3）
```

一句要记住的：**第一遍 G10 是 14/16（两条因本地模型探测失败而跳过）**。跳过不是通过——`!` 与 `✓` 分开写，就是为了让人看见「这 2 条没被判过」。起了 Ollama 之后同一套断言 16/16，两条跳过变成真通过，说明它们跳过的原因确实是环境而不是回归。

**远端（623a500）三绿**：`stable_check #91` success 1m 46s、`pages-deploy #91` success 38s、`ui_gate #84` success 1m 45s，判定三个 workflow 均为 success（退出码 0）。

### 边界

① 本轮不改 MoonBit 代码，用例数 264/292 与覆盖率 93.3% 不变；② `revived` 只在白名单非空时判——空表没什么可烂的，不制造空转的 ✓；③ 复活检测只覆盖 `advance_push(` 这一种写入形式（`transition(` 也扫，但若将来有别的迁移入口，它看不见——这一条与死状态扫描同源同限，写在脚本注释里）；④ **D106 仍未关闭**：本轮只做到「谁想悄悄关掉它，门禁会拦住并要求改写结论」，改不改规范、接不接线，仍是人的决定。

**逃逸登记**：D119 属 L3（门禁只守单向，与 T081 同型）；D120 属 L3+（自检自身的证据链断在「恢复」上，五条用例共享一个红因）。两条都不是产品缺陷，是**取证工具的缺陷**——它比产品缺陷更该先修，因为它决定其余一切结论可不可信。

## 第六十九轮（T085）：规范从来没参与过对表

### 起因：D106 的一个旁注

上一轮查 `AUDIT_PERSIST` 为什么没有语义时，顺手在 `spec.md` 里搜它——全仓只出现 1 次，就在 US-3 那句「十三态状态机（INIT / … / AUDIT_PERSIST）」里。当时把它记成「规范里的空洞」。

这一轮再看那句话，发现洞比想的深：**不只 `AUDIT_PERSIST`，十三个状态全都只有名字，没有一条进入条件、没有一张过渡表。** FR-013 写的是：

> 任务状态机 MUST 覆盖十三态及**全部合法迁移**（含 WORKING→CONFLICT_ESCALATE→ESCALATE_TO_TOP→WAIT_HUMAN→HUMAN_RESOLVED/ABORTED 分支）

「全部合法迁移」——这五个字声称覆盖了一个集合，而那个集合在规范里从来没有被列出来过，只给了一个分支当例子。

### 取证：G18 守的是两份抄本，规范不在环里

| 位置 | 有没有那张过渡表 |
| --- | --- |
| `spec.md` | **没有**（只有名字清单 + 一句「全部合法迁移」） |
| `plan.md` | **没有**（只有「TaskStatus 十三态：…」一份名字清单） |
| `core/task/task.mbt` | 有，`legal_transitions`，13 条 |
| `proof/Apo/Status.lean` | 有，`next`，13 条（抄本） |

G18 从 T077 起守的是最后两行之间的一致性。这两行**抄的是同一份东西**——代码是源，Lean 是抄本。于是有个形状很难看的事实：改一条边，`task.mbt` 与 `Status.lean` 一起改，两边一起绿，**规范一动不动，也完全说得过去**。

「规范说了什么」与「代码做了什么」之间，从来没人对过表。A3（模型 ≡ 实现）说的就是这条断链，但 A3 一直只有一张人写的对照表，没有机器判据。

### 修法：把规范拉进环里

`spec.md` 在 FR-028 之后新增一节「FR-013 附：状态过渡表」，13 行穷举：

```
| 从状态 | 合法目标状态 |
| `WORKING` | `CONVERGED`, `CONFLICT_ESCALATE`, `ABORTED` |
| `COMPLETED` | `AUDIT_PERSIST` |
| `ABORTED` | （无出边，终态） |
```

`check_proof.sh` 新增 `spec_counts()`（锚 `^#### FR-013 附`，按 `|` 分列，右侧抓反引号构造子），与 `moonbit_counts` 逐条比。三方成环：**spec ←→ 代码 ←→ Lean**。正跑读数：

```
  ✓ 13 态出边逐条一致（含指向，不只是条数）          ← 代码 ←→ Lean（T077 起的）
  ✓ 规范过渡表与代码逐条一致（13 态，spec.md ←→ task.mbt）   ← 本轮新增
```

**必须写在明面上的代价**：这张表是**从既有实现追认来的，不是从需求推导来的**。追认会带来一个副作用——它把「实现已经这样了」写成「需求本来如此」。所以本轮只做穷举，一条边都没改；要不要改边是另一件事，那件事现在至少有了一个能被指着的对象。

追认也有立刻的收益：**表上能看到两件在代码里读不出来的事**。

1. `COMPLETED` 有一条出边、`ABORTED` 没有。所以 task.mbt 第 12 行那句注释「任意活跃态可 → ABORTED」对 `COMPLETED` 不成立——代码里它是一个 `match` 分支，读起来不刺眼；排成表，13 行里只有它「又不是终点、又不能中止」。
2. `COMPLETED → AUDIT_PERSIST` 是全表唯一一条通向「规范无定义状态」的边（D106）。它现在显形在规范里，而不是埋在某个 `advance_push` 的调用点上。

### D122：自检的样本形状不等于真实形状

第一版解析器的退出条件是「遇到第一个非表格行就结束」。自检 12 条全绿，正跑却：

```
✗ spec 侧解析到 0 条状态出边（应为 13）
```

因为真实那张表**上面有三段说明文字**（我特意写的「诚实标注」），锚与表之间第一个非空非表格行就把它关掉了；而自检的临时表里锚下面紧跟就是表——**自检样本比真实样本干净，于是自检绿、正跑红**。

这与 D120 同族：那一次是五条负向用例共享一个红因，这一次是自检样本长得跟真实样本不一样。修法：退出条件改成「遇到下一个 `#` 标题」，并在注释里写下这次踩坑——锚与表之间允许写说明，否则「一加注释门禁就瞎」。

一条可复用的判据：**解析器的结束条件应该由结构定（下一节标题），不由内容形状定（第一个非表格行）。** 前者是文档的骨架，后者是人的排版习惯，后者会变。

### 负向读数（真仓库，改一条边）

把 spec 表里 `WORKING` 的 `CONVERGED` 改成 `AGGREGATE`（条数不变、指向变了）：

```
✗ 规范过渡表与代码不一致（< spec / > 代码）：改状态表就要改 spec.md 的「FR-013 附」，反之亦然
    < WORKING:ABORTED,AGGREGATE,CONFLICT_ESCALATE
    > WORKING:ABORTED,CONFLICT_ESCALATE,CONVERGED
NEG_RC=1
恢复后：✓ 规范过渡表与代码逐条一致（13 态，spec.md ←→ task.mbt）  BACK_RC=0
```

只报一行差异——13 条里只错一条时，说「不一致」不够，得说清哪一条。

自检 10 → 12 条（⑪ spec 侧多一条出边会红、⑫ spec 侧少一个状态会红）。

### 门禁读数

本轮不改一个字节 MoonBit，源码指纹与产物指纹仍相等（`src_fp = prod_fp = 165799a2ae18…`），省掉了重打包。两遍全量 rc=0：

```
▶ G10 GUI 验收门禁（无人值守：ui_story_check.ps1 -Bootstrap -All）   ✓ 通过 16 / 16
▶ G14 桌面壳真实启动  ✓ 桌面壳真实启动 + 一次编排（LLM 真参与：本地 Ollama（qwen3:8b））
                       ；产物指纹 165799a2ae18…（内容判据，不用 mtime）
▶ G18 形式化模型与代码对表 + Lean 证明编译
                       ✓ 证明对表自检 12 条（…/spec 侧多一条出边/spec 侧少一个状态）
  ✓ 覆盖率 93.3% ≥ 告警线 90%
  全部质量门禁通过（TESTING.md §3）
```

一句值得记的：**T084 那笔「判据升级要重建基线」的附加费，这一轮没有再来一次**。判据没动、源码没动，指纹就一直是那个数——门禁安静不等于它没在工作，恰恰是它在正确的地方安静。

**远端（7038bcf）三绿**：`stable_check #93` success 11m 11s、`pages-deploy #93` success 38s、`ui_gate #86` success 1m 41s，判定三个 workflow 均为 success（退出码 0）。前 10 分钟三条都在 `queued`，`ci_status.sh` 连续报「证据不足，不能判红也不能判绿（退出码 2）」——排队不是红也不是绿，这个三态在这轮被真用了一次。

### 边界

① 规范侧只对「过渡表」这一件事，FR 里其余那句「MUST 覆盖全部合法迁移」仍然靠人读；② 追认性质未变——这张表说明的是「现在是什么」，不是「应该是什么」，若产品认为某条边不该存在，红的会是代码而不是表；③ 解析器认的是 markdown 表格形状，把表改成列表或改锚点标题会让它解析到 0 条——`sp_n -ne EXPECT` 那条检查会先红，不会静默比空集；④ 本轮不改 MoonBit 代码，用例数与覆盖率不变。

**附带修复（本轮自己造的缺陷，D123）**：写 6.45 那次 Edit 拿 `## 7. 规范漂移迁移说明` 当 `old_string`，而 `new_string` 里没把它带回去——标题被删、正文还在，§7 变成挂在 6.45 后面的一堆无主段落。文件语法正确、渲染正常、门禁不查标题，所以它只在**下一次有人导航**时露出来（本轮写 6.46 时发现并补回）。同类事故本仓第三次：`quality-log` 的「## 逃逸缺陷回写通道（L4 外环）」标题也在第六十九轮写作中被同样手法删掉又补回。**可复用判据：用标题行当替换锚点时，`new_string` 末尾必须把那个标题接回去**；更稳的做法是拿「标题 + 其下一行」两行当锚点，且 new_string 里原样保留。这一条属于 L2（文档结构），门禁覆盖不到，只能靠人——所以登记在案，不声称已解。

**补一句更难看的**：就在写上面这段「用标题行当锚点要把它接回去」的时候，同一轮里我又犯了一次——把「### 边界」连同它下面那句① 一起当 `old_string`，`new_string` 只写到「### 边界」，于是 ① 被吃掉、标题与 ② 粘成一行（`### 边界；② 追认性质未变…`）。当场发现并修回。**同一门槛一轮连撞三次**（TESTING §7 标题、L4 标题、这处边界①），说明它不是手滑，是**这个动作本身没有护栏**：`Edit` 的 `old_string`/`new_string` 是一对字符串，工具只保证「旧串被新串替换」，不保证「你想保留的部分在你写的新串里」。真要挡，得在提交前跑一道结构检查（章节标题清单、`<p>`/`<div>` 配平之类），而这轮还没有它——**登记为下一轮的候选**，不写成「已解决」。

**逃逸登记**：D122 属 L3（取证工具的自检样本失真）。与 D120 同一族，两轮连着撞同一族，说明「自检要跟真实形状同构」这条还没变成默认动作——下一轮再遇到自检，先问一句「临时样本和真样本差在哪」。

## 第七十轮（T086）：把「只能靠人」变成一道门禁——以及它第一次跑就抓到了我

### 起因：上一轮留下的那句话

第六十九轮结尾我把 D123 写成：「这一条属于 L2（文档结构），门禁覆盖不到，只能靠人——所以登记在案，不声称已解。」

写完这句，它就成了本轮的任务。**「覆盖不到」是一个待办，不是结论。**

### 取证：三次事故是同一个动作

| 次数 | 被吃掉的 | 变成什么 |
| --- | --- | --- |
| 1 | `## 7. 规范漂移迁移说明` | 正文还在，§7 变成挂在 6.45 后面的无主段落 |
| 2 | `## 逃逸缺陷回写通道（L4 外环）` | 同上 |
| 3 | `### 边界` 下的第 ① 条 | 标题与 ② 粘成 `### 边界；② 追认性质未变…` |

三次都是「用一行标题当编辑锚点、替换时没把它带回去」。三次都被当场发现、当场修回——而「当场发现」靠的是恰好又写到附近。文件语法正确、Markdown 渲染正常、其它门禁一律绿，**没有任何一层会拦**。

### 修法：G20 只问结构，不问内容

`scripts/check_doc_structure.sh`：

- **二级标题清单对齐**：基线存 `spec/apo-orchestrator/doc-structure.tsv`（按文件分段、按出现顺序）。删一节 → 第 N 个标题对不上；改名 → 同位置文本不同；中间插一节 → 后面全部错位。三种都报「基线 / 实际」两行原文。
- **报告 HTML 标签配平**：19 类成对标签开闭必须相等。
- **一节一个 `<h2>`**：比配平更严，能抓出「段尾被截断、整节丢了半截」。

正跑读数：

```
  ✓ 二级标题清单与基线逐条一致（66 条，6 个文件）
  ✓ 报告 HTML 标签配平（19 类标签开闭相等）
  ✓ 报告小节数 == 标题数（71 节）
✓ 文档结构完好（标题清单对齐 + HTML 配平 + 一节一标题）
```

### D124：「差 15 为既有基线」——一个错数被自己合法化了三十多轮

报告配平我手工打印了三十多轮，每轮 `p=459/474`，每轮写「差 15 为既有基线」。这一轮把它写进脚本，才第一次去查那 15 是哪来的：

```
<p>        459
<p class=   15   ← 这 15 个从来没被数过
</p>       474   459 + 15 = 474
```

差额全部来自 `<p class="callout">`：我的正则用精确的 `<p>`，漏掉带 class 的开标签。改成正则 `<p[ >]` 之后，19 类标签**全部差 0**。

与 D118（mtime）、D121（行尾）同族——判据对不准它要回答的问题。但这次更难看：那两次是**选错了代理指标**，这次是**数数数错了，然后用「基线」两个字把错数固定成了正常**。一个从未被解释的读数，重复三十遍就会长成事实。

### 自检七条：第 ⑥ 条专门防这件事退回

```
✓ 标题与基线一致、标签配平时不报错
✓ 删掉中间一节会红（第 2 个标题对不上）
✓ 标题改名会红
✓ 插入一节会红（条数 3 → 4）
✓ 少一个 </div> 会红
✓ <p class="…"> 被算成一个开标签（p 开 1 / p 闭 1；正则不是精确的 '<p>'）
✓ 把 </div> 补回后为绿（⑤ 的对照组）
SELFTEST: docstruct 7
```

⑥ 有两个刻意的设计：**样本里故意不写裸 `<p>`**（若正则退回 `<p>`，开标签数成 0，立刻红）；**直接断言计数而不是脚本退出码**（① 已经在断言退出码了，两条只断言同一件事就等于只有一条，D120）。

自检样本也踩了一次 D122 的坑：第一版只造 `README.md`，其余五份登记文档不存在 → 第一条用例红在「缺少登记过的文档」，与它要验的东西无关。改成六份全造——**自检样本必须与真实样本同构**，上一轮刚记下的那句话，这一轮立刻用上了。

### 端到端负向（两条，真仓库）

```
删掉 TESTING.md 的「## 7. 规范漂移迁移说明」：
  ✗ TESTING.md：二级标题少了 1 条（基线 9 → 实际 8）——标题是不是被吃掉了？
  ✗ TESTING.md：第 8 个二级标题对不上
        基线：## 7. 规范漂移迁移说明
        实际：## 8. 成熟度与演进
NEG_RC=1            恢复后 ✓ 66 条一致  BACK_RC=0

从报告里删一个 </div>：
  ✗ 报告 HTML 标签不配平：<div> 403 个 / </div> 402 个（差 1）
NEG2_RC=1           恢复后 ✓ 配平      BACK2_RC=0
```

负面读数正好复述 D123 的原始症状——「标题被吃、正文还在」在门禁里长这样。

顺带一个方法论：`NEG2_RC` 第一次读到的是 **0**，因为我用 `| Select-Object -First 4` 接输出，管道提前终止把退出码吃了。改成 `*>` 重定向才拿到真值 1。**退出码必须从「没有被管道截断的那次调用」里取**——读数取错方式，和没有读数一样。

### 第四次，在新门禁被写出来的同一天

写 `TESTING.md` 的 6.47 节时，我又拿 `## 7. 规范漂移迁移说明` 当 `old_string`，`new_string` 里没把它带回去。这次不用等到下一次导航：

```
✗ TESTING.md：二级标题少了 1 条（基线 9 → 实际 8）——标题是不是被吃掉了？
RC=1
```

**这是本轮唯一一条不是构造出来的负向读数**：没有实验设计、没有「先改坏再改回来」，就是手又滑了，护栏把它接住了。四次全在同一个动作上——结论不是「下次小心」，是**这个动作没有护栏；护栏装上之后，它第一次滑就被抓住了**。

### 门禁读数

本轮不改 MoonBit 代码，指纹未动（`src_fp = prod_fp = 165799a2ae18…`），免重打包。G20 接在 `quality_gate.sh` 末位（自检条目名从日志取，沿用 D110 的写法），**全量两遍 rc=0**（`GATE1=0 / GATE2=0`；中间那次「第一遍绿、第二遍红」见下一节 D126）：

```
▶ G20 文档结构检查（check_doc_structure.sh：二级标题清单对齐 / 报告 HTML 配平 / 一节一标题）
  ✓ 文档结构自检 7 条（…/把 </div> 补回后为绿（⑤ 的对照组））
  ✓ 文档结构完好（标题清单对齐 + HTML 配平 + 一节一标题）；二级标题清单与基线逐条一致（67 条，6 个文件）
▶ G10 GUI 验收门禁        ✓ 通过 16 / 16
▶ G14 桌面壳真实启动      ✓ 一次编排（LLM 真参与：本地 Ollama（qwen3:8b））；指纹 165799a2ae18…
  ✓ 覆盖率 93.3% ≥ 告警线 90%
  全部质量门禁通过（TESTING.md §3）
```

报告配平读完这一次之后有了 0 差的读法：`sections 72/72、div 407/407、table 127/127、tr 640/640、pre 99/99、h2 72/72、h3 178/178、p 507/507`。**最后那个 507/507 是 D124 修好之后才第一次出现的**——之前每轮都是 `p=4xx/4xx+15`。

**远端（6c007b7）三绿**：`pages-deploy #95` success 39s、`stable_check #95` success 2m 13s、`ui_gate #88` success 1m 50s，判定三个 workflow 均为 success（退出码 0）。

顺带记一件：查这个读数时连续三次**读不到**——`TimeoutError: The read operation timed out` / `URLError: handshake operation timed out` / `ConnectionResetError: [WinError 10054]`，`ci_status.sh` 每次都判「证据不足（退出码 2）」，既不判红也不判绿。第四次才读到。**「读不到」和「红」被分开报**这条规矩（G15）在这一轮被真用了三次，而且它是对的：如果那三次被写成「失败」，我会去查代码；实际只需要再等一下网络。

### 同一轮的第二件事（D126）：CDP 就绪 ≠ 页面就绪

第二遍全量门禁红在 G14，而**第一遍是绿的**——同一份产物、同一份源码、指纹一致（`165799a2ae18…`）：

```
✗ 只读探针返回 1
    [1/4] 已连上页面： — https://proton.localhost/index.html
    [2/4] 首屏：正在加载 APO 编排台…
    [3/4] 首屏判据不成立：缺顶栏计数「任务 N」
```

单跑立刻绿。所以不是回归，是竞态。

根因：`check_desktop_runtime.sh` 等到「CDP 端口通」就跑探针，而 CDP 端口通的是 DevTools 协议，比「应用把 DOM 挂完」早得多；探针里的 `Wait-DomReady` 等的是 `document.readyState` 不为 `loading`——**应用自己的占位符「正在加载 APO 编排台…」已经满足这两条**。判据（D111 的 `Test-FirstScreen`）没错，错的是**去问它的时机**。

修法：判据一个字没改，改的是「什么时候去问」——不成立就再等 250ms 再看，直到成立或超时（`-FirstScreenWaitSec`，默认 12s）；超时仍不成立才红，且文案带上等待时长：

```
[3/4] 首屏判据不成立：缺分区（匹配 /审计日志/）（等了 12.2s / 上限 12s）
```

**「等不到」与「判据不成立」原本会读成同一件事**，现在能分开。

正向：`-Probe` 绿，且正常启动时**不打印**「首屏在 Xs 时成立」——第一次就读到了，等待没白等。

**负向（证明等待不会把真红等绿）**：`--inject` 删掉「审计日志」分区后跑同一个探针 → 等满 **12.2s** 仍红，原因精确指向那个分区；随后重启壳恢复。如果只是「多等一会」，这条会变成绿——它没有。

这条缺陷的价值不在于它被修了，而在于它是**两遍读数不一致**才暴露的。第一遍绿、第二遍红、第三遍绿——如果每轮只跑一遍，它会在某天以「门禁偶发红」的形态被人当成噪声重跑掉。**两遍不是仪式，是这条缺陷唯一能被看见的条件。**

**边界**：① 12s 是实测上限（冷启动 1–3s 出首屏），不是理论保证；机器更慢时该调大参数，不是放宽判据。② 等待只在「判据不成立」时发生，判据本身仍是硬判据。③「一次等 3 秒」（竞态）与「每次都等 3 秒」（启动慢）是两件不同的事，本条只保证前者不被误判成红；后者只在日志里留读数、不报警，要不要变成门禁，本轮不决定。

### 边界（四条）

① **它挡「无声消失」，不挡「有声变更」。** 每加一节都要 `--update` 重新登记，于是人会习惯性跑 `--update`；习惯性 update 之后，「有人偷偷删了一节」仍会被挡（删除没人会去 update），但「一轮内加了又删」这种往返它看不见。

② 只查二级标题。第 3 次事故吃的是三级标题下的条目，`### 边界` 那行本身没丢——那次能红是靠 HTML 配平那条。三级及以下要不要算结构，得先定义「哪些三级标题是契约」，本轮不做。

③ 只数标签个数，不验证嵌套。`<div><p></div></p>` 这种顺序错误它看不出来。

④ 开标签要求 `<tag` 后紧跟空格或 `>`，`<p` 后直接换行的写法逃逸。这是**现状描述**，不是保证。

### D125：锚点在正文里也出现，于是「第一个命中」插进了句子中间

把这一轮写进本文件时，用 `IndexOf("## 逃逸缺陷回写通道（L4 外环）")` 定位插入点。这个字符串在文件里有**两处**：一处是第六十九轮那句引用（「`quality-log` 的「## 逃逸缺陷回写通道（L4 外环）」标题也在…」），一处是真正的二级标题。`IndexOf` 取第一个 → 整节被插进那句引用中间，句子被切断，还凭空造出一个假的二级标题（`## 逃逸…」标题也在第六十九轮写作中被同样手法删掉又补回。`）。

用 `git checkout --` 恢复、改成 `LastIndexOf` 重插，才落对位置。

**这一条与 D123 同族但不同侧面**：D123 是「新串里丢了旧串的一部分」，D125 是「旧串选的位置不是我以为的那个」。两者合起来说明同一件事——**字符串替换这套动作没有任何位置保证**。

可复用判据：**插入/替换前先数锚点出现次数**（期望恰好 1）。多于 1 就加长上下文，或明确用「最后一个/第 N 个」，绝不用「第一个命中」当唯一性证明。这条也顺带解释了为什么 G20 只查「标题清单」而不查「正文完整性」：切断一句话，G20 只能从「多了一个假标题」旁证，抓不住那段正文本身。

**逃逸登记**：D124 属 L3+（判据计数错误，且被「基线」一词长期豁免）；D123 的第 4 次属 L2 但**已被新门禁当场拦截**，从「只能靠人」降级为「有人守着」。第七十轮的 D124 与第六十七/六十八轮的 D118/D121 是同一族第三次出现——「判据对不准它要回答的问题」这件事，正在变成这个仓库的固定毛病，值得单独盯。

## 逃逸缺陷回写通道（L4 外环）

定义：**逃逸缺陷** = 已通过全部门禁、但在真实使用/上线后暴露的缺陷。
`e = 逃逸缺陷数 / 全部缺陷数`（按迭代统计）。本通道使 `e` 从理论量变成可记录量。

回写四步：

1. **发现即登记**：任何人在生产/用户侧发现问题 → 在下表追加一行（只追因，不追责）。
2. **归因到层**：标记「本应拦截的层」——L1 规范缺失 / L2 未观测 / L3 门禁漏判 / L4 反馈缺失。
3. **补强才算闭环**：必须产出一条门禁或规范变更 **且** 一条回归用例，否则状态保持「待闭环」。
4. **迭代回算**：周期末更新状态向量 `e` 与本表趋势，进入外环校准。

| ID | 发现日期 | 环境 | 症状 | 本应拦截层 | 补强措施 | 回归用例 | 状态 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| — | — | — | （暂无逃逸缺陷） | — | — | — | — |

> 当前 `e = 0`：两轮累计 6 例缺陷均在提交前门禁发现，无上线后暴露。

## 待办（外环校准项）

- [x] 覆盖率基线数字化：基线 91.5%，告警线 90%，阻断开关 `COV_ENFORCE=1`。
- [x] 逃逸率回写机制：通道已建立（待首条真实缺陷验证闭环）。
- [x] 白盒与不变量用例补强：累计 10 例（`audit_wbtest`、`engine_wbtest`、`remote_wbtest` 等）。
- [x] 低覆盖热点补强：`commands_audit` 100%、`remote` 92.2%、`execution` 83.0%；剩余为不可达兜底，主动停止。
- [x] 逃逸率趋势自动化：`scripts/escape_watch.sh` + CI `escape-watch` job，默认 ≥3 条告警、非阻断，`ESCAPE_ENFORCE=1` 可阻断；三态实测通过。
- [x] CI 与本地门禁同源：补 `moon info` 接口门禁、覆盖率阈值检查，同源对照表见 `TESTING.md` §5。
- [x] 覆盖率告警线渐进收紧：基线升至 93.9%，仍维持 90% 告警线（留 3.9pt 波动余量）；继续观察若干迭代再上调。
- [ ] 异步 LLM 适配器：`SyncTransport` 同步 XHR 阻塞主线程（4–5s/次），需引擎侧支持异步执行后再替换为 fetch。
- [x] 逃逸告警阈值真实数据验证：`escape_watch.sh` 三态实测通过；待首条真实回写检验 `E-001` ID 约定。
- [x] D2 剩余三处安全契约接线（第六轮）：`validate_message` → 人工指令准入链、`enforce_suite_policy` → 准入首段 + 人工通道 HYBRID_1、`verify_allowed` → 执行调度准入（递归子计划）。回归 10 例见 §6.3。
- [x] 评估报告 D5（参数守卫，第六轮）：`parse_limit` 严格整数解析，`/audit 1.9`、`1e20`、超 Int32 上限一律用法错误。
- [x] `enforce_audit_suite` 接线（第七轮）：判定点落在「从存储恢复审计链」，快照套件声明非 ARCHIVE 一律拒绝恢复；回归 `wb_audit_snapshot_with_non_archive_suite_rejected`。
- [x] 三点对齐门禁（第七轮）：`scripts/trace_matrix.sh` + G8 + CI `traceability` job，34 条闭环、4 条白名单显式声明。
- [x] T024 示例 Agent（第八轮）：文档/建模双 Agent + 正常/超时/冲突三模式，5 例黑盒走完整链路；顺带修掉观测层缺陷 D8。
- [x] T025 rabbita 前端（第十轮）：纯函数 Model/Update/View，六类着色、十三态文案、待人工提示、四面板；FR-001/FR-003 出白名单。
- [x] T026 装配入口（第十一轮）：`shell/app` + `cmd/main` + `assets/index.html` + `scripts/build_web.sh`，真实浏览器端到端三链路通过；顺带修掉 D11（同步桥接元组失效）与 D10（能力词表语义路由）、收口 D6（边界拒绝不留 INIT 孤儿）。
- [x] T027 Pages 部署链（第十二轮）：`pages-deploy.yml` 实名链路（复用 `build_web.sh`、产物体检 `check_pages_bundle.sh`、artifact 直传 + `deploy-pages`）；线上 https → 本机 http 的 mixed content 约束已登记。
- [ ] T028 proton 桌面产物（第十二轮部分完成）：装配脚本 + README 已落地并实跑，`--build` 缺工具链未实测（exit 3），桌面窗口 / IndexedDB / LLM 未人工验证，故不勾选。
- [x] 评估报告 D6（第十一轮收口）：先补规范（spec.md Edge：边界拒绝须收终态 ABORTED 并记 `TASK_REJECT`），再让 `run_task_text` 在拒绝路径迁移任务状态；回归 2 例已改断言，`/task` 实测显示「[已中止]」。
- [x] T029 fmt+info 收口（第十三轮）：`moon fmt` 幂等、`moon info` 后 57 份 `.mbti` 哈希 0 diff、`moon info --target all` 无后端矛盾；js-only 4 包不产 canonical `.mbti` 属工具链设计边界。
- [x] T030 Edge 加固（第十三轮，交付形态变更）：不写同义用例，改为 `TESTING.md §4.2` 覆盖矩阵 + `scripts/check_edge_matrix.sh` 三重校验 + `quality_gate.sh` G9 + CI 步骤；反向两测（用例改名 / spec 新增 Edge）均 exit 1。

## 第七十一轮（T088）：小节编号断了 26 格，从来没人数过

### 起因：上一版 G20 的视野外

D123 的第 3 次事故吃的是三级标题下的条目（`### 边界` 下的第 ① 条），而 G20 只查二级标题。那个角落仍在视野外。于是想加一条「小节编号必须连号」——先取证，不安直接写判据。

### 取证：不是「26 节被删」，是「三十轮没编号 + 恢复时续错数」

```
### 6.N 序列：1 2 3 4 5 6 7 8 9 10 11 38 39 40 41 42 43 44 45 46 47 48
```

第一反应是「6.12–6.37 这 26 节被人删了」。查下去不是：

| 查的地方 | 事实 |
| --- | --- |
| `6.11` 那节的范围 | 从 `:333` 一直到 `:1164`，里面装着第三十二轮到第六十轮的**全部内容** |
| 中间的小标题 | 只有一个 `**第三十三轮：…**` 这样的加粗行，其余连小标题都没有 |
| `6.38` 是什么 | 第六十一轮（T077）恢复编号时写的第一节 |

所以真相是三件事叠起来：① 编号在第三十一轮之后**停了三十轮**（内容还在，只是不再编号）；② 恢复编号时按印象续写成 `6.38`，正确应是 `6.12`；③ **从来没有任何东西数过这个序列**，于是 26 格断口静静躺了几十轮。

### 判决：不补造，登记断口

那三十轮的真实记录在 `quality-log.md`。把 `6.11` 拆成三十节只会造出一堆「编号正确、内容搬过一次」的空壳，还会打断 6.11 里已有的证据链（它的负向三条、边界三条都是按一节写的）。

所以新增 `### 6.12 断口登记`，正文写清：**编号断在这里，原因是当时没编号，不是有人删了东西。**

这一节本身占了 `6.12` 这个号——不是「补上」，是「在断口上立一块牌子」。

### 判据设计：第一版对「删节」是瞎的

第一版只查「严格递增 + 无重复」。它能抓两件事：同一编号写两次、编号倒序。但拿真实场景一试就露了：

```
删掉 ### 6.47 整节的标题行：
  ✓ TESTING.md 小节编号严格递增（22 节）；跳号区间：13-37 47-47
```

**一路递增，只是跳号区间多了一格。** 判据给它打了绿——而「删掉一整节」正是 D123 的第 1、2 类事故，只不过发生在三级标题上。**一条对目标缺陷瞎掉的判据，比没有判据更糟：它给出了绿灯。**

第二版加上「跳号区间与基线一致」才闭合。设计上的关键取舍是：

- **跳号本身不判红。** 它是历史事实；硬要求连号只会逼人去补造编号，把一块诚实的牌子换成 26 个空壳。
- **跳号区间变了必须红。** 区间变了就等于「有一节被加或被删」。这一条把「不可判的历史」和「必须判的变更」分开。

```
✓ TESTING.md 小节编号严格递增（23 节）；跳号区间：13-37（跳号不判红，但区间要与基线一致）
✓ 跳号区间与基线一致（13-37）
```

### 负向：删掉 6.47 整节

```
✓ TESTING.md 小节编号严格递增（22 节）；跳号区间：13-37 47-47
✗ TESTING.md 的跳号区间变了：基线「13-37」/ 实际「13-37 47-47」——有一节被加或被删
NEG=1        恢复后 ✓ 一致（23 节，13-37）  BACK=0
```

两行连着读才有信息量：**第一行仍是 ✓**。这次删除能被抓住，全靠第二行那条区间比对。

### 自检 7 → 11 条

⑧ 编号重复会红、⑨ 编号倒序会红、⑩ 跳号区间变化会红、⑪ 跳号登记后为绿。⑪ 是 ⑩ 的对照组，也是本轮最该记住的一句：**跳号是事实，不是错误。**

### 两个自己造的坑

**又踩了一次 D122**：自检样本里 `--update` 写在「加 `### 6.N`」之前，于是基线登记的是「没有小节」的空区间，正跑读到的却是 6.1/6.2/6.3——基线登记与真实形状不同构。修法：把 `--update` 挪到加完小节之后。上一轮刚把「自检样本必须与真实样本同构」写进 TESTING，这一轮又撞上。

**判据自己也有一个「空值当缺失」的坑**：判断「基线里有没有登记跳号区间」原本用「值是否为空」，于是「登记为空」（= 没有跳号）与「未登记」分不开，一个正确的仓库会永远红。改成 `grep -q '^# @TESTING.md-gaps'` 判**键在不在**。

> **「空值」是一个合法的登记，不能拿它当「未登记」。** 这条和「读不到 ≠ 红」（G15）是同一族：**缺失与空值是两种不同的东西，把它们混在一个判断里，两种错会同时发生——该红的漏掉、该绿的永远红。**

### 门禁读数

本轮不改 MoonBit 代码，指纹未动（`165799a2ae18…`），免重打包。G20 自检 7 → 11 条。两遍全量读数见本节末尾。

### 边界（三条）

① 只查 `TESTING.md` 的 `### 6.N`。`quality-log.md` 的轮次标题格式前后不统一（早期是 `### 2026-12-16（第四十轮）`，后期是 `## 第七十一轮`），纳入会产生一堆假红，本轮不做。

② 编号是「严格递增」而不是「连续」。连号是期望，不是契约——这条区别是本轮全部设计的出发点。

③ 跳号区间进基线之后，若将来真要「填补旧跳号」，也必须 `--update`。这是有意的：填洞是一次结构变更，该被看见。

### 门禁读数（第七十一轮）

两遍全量 `quality_gate.sh` 均 `A=0` / `B=0`（`_build/gate_t088a.log` / `gate_t088b.log`）。关键读数：

| 项 | 读数 |
| --- | --- |
| 测试 | native / wasm / wasm-gc **264/264**，js **292/292** |
| 覆盖率 | **93.3%** ≥ 90% |
| G10 GUI 验收 | 通过 **16 / 16** |
| G19 文案对照 | 自检 6/6；已登记 5 条差异；全仓无第三张状态文案表 |
| G20 文档结构 | 自检 **11 条**；二级标题 **68 条**；报告 **73 节**；`### 6.N` **24 节**；跳号区间 **13-37** 与基线一致 |

指纹未动（`files=87`、`sha256=165799a2ae18f4978839e699f26e1ffeb614847060e94a0db1edd062bf04f8e4`），免重打包。

**远端**：本次提交推送后由 `ci_status.sh --expect-sha` 读三条流水线（`pages-deploy` / `stable_check` / `ui_gate`）。读数见下方补记。

**远端（补记，2026-12-22）**：提交 `3c52398` 已推送（`df9d6a5..3c52398`）。`ci_status.sh --expect-sha 3c52398 --workflow pages-deploy` **连读四次全部退出码 2**（`ConnectionResetError` ×2、`HTTPError 404` ×2，`--limit` 从 3 放大到 8 无变化）。按 G15 的判据，**退出码 2 是「读不到」，既不是绿也不是红**——这一轮不声称远端已绿，如实记「此刻读不到」，待网络恢复后补读。这是本轮唯一一条没有取到的证据。

## 第七十二轮（T089）：轮次台账，以及一个在统计失败时打印「通过」的判据

### 起因：上一轮自己写下的边界

§6.49 的边界①：「只查 `TESTING.md` 的 `### 6.N`。`quality-log.md` 的轮次标题格式前后不统一（早期 `### 2026-12-07（第二轮）— …`、后期 `## 第七十一轮`），纳入会产生一堆假红，本轮不做。」

写完这句它就变成了这一轮的第一件事。**「格式不统一」不是理由，只是「我还没想清该判什么」。**

### 取证：68 个标题，缺 1 / 32 / 35 / 36

按出现顺序取轮次号：`2 3 4 … 三十一 三十三 三十四 三十七 … 七十一`。四条缺口逐个查：

| 缺的 | 事实 | 判定 |
| --- | --- | --- |
| 1 | 第一轮那节标题是 `### 2026-12-07 — T023 收口 / 测试系统落地`，没写「第一轮」 | 格式差异，内容在 |
| 32 | 内容在，以 `**第三十二轮续（#23–#25）…**` 的加粗行挂在第三十一轮节里 | 与 TESTING 6.11 吞三十轮同族 |
| 35、36 | 标题写 `（第三十五~三十六轮）`：`第三十五` 后紧跟 `~` 不是「轮」，`三十六轮` 前没有「第」 | 显式合并 |

四条都是**登记的事实**，不是错误。所以判据不能要求「每轮都有标题」——那会逼人给第 32 轮补一个空壳标题，正是 D127 明令不做的事。

### 判据：只判顺序，不判次数

- 去掉同一轮次的连续重复后，序列必须严格递增（倒序/回退 = 标题被移动或复制）；
- 序列与基线 `# @quality-log-rounds` 逐项一致（删一轮、合并两轮、改写轮次号 → 台账变了）。

不判重复的理由很实际：`### 门禁读数（第七十一轮）` 这句小节标题重复轮次名，完全合法。按「重复即红」判，这份文档从第一轮起就在违例。

> **一条判据如果第一天就得关掉，它等于不存在。**

### D129：门禁慢到没人愿意跑，等于没有门禁

加完判据顺手计时，才发现 **G20 一次正跑 18.3 秒**。慢在两处老代码：二级标题逐条比对（`while` + 每行两次 `sed -n`，68 行 = 136 个进程）、报告配平（19 标签 × 2 次 `grep` + `wc` + `tr` = 76 个进程扫 390KB）。

改成一次 `cmp`（相同就零额外进程，红时才 `diff` 找首个差异）+ **一次 `grep -oE` 把 19 类标签全部抠出来** → `sort | uniq -c` → 一次 awk 排版。

```
正跑 18.3s → 4.4s；自检 13 条：由「超 120 秒被系统挂起」→ 73 秒
```

中途试过一版「一次 awk 扫描 + 每行 38 次 `match`」，反而 8 秒——`match` 是逐位置回溯。**性能不能靠感觉，得计时。**

### D130：统计一挂，判据就打绿灯

重写时 awk 里写成 `close[t]++`。`close` 是 awk 的内置函数名 → 整个 awk 语法错误、无输出；而那行带 `|| true`，于是：

```
tsv 空 → while 一次都不进 → html_bad 停在 0 → 「✓ 报告 HTML 标签配平」
                            → sec = h2 = 0   → 「✓ 报告小节数 == 标题数（0 节）」
```

**报告段三条判据全部假绿，而且「0 节 == 0 标题」看起来完全自洽。** 让我起疑的不是红，是「0 节」这个读数本身。

修法不是「下次小心」，是加前置守卫：统计出的类数必须 == 要统计的类数（`n_rows == n_tags`），且「配平通过」的条件从 `html_bad == 0` 改成 `html_bad == 0 && n_rows == n_tags`。

> **零输入不能算通过。** 与 D127 的「空值 ≠ 未登记」、G15 的「读不到 ≠ 红」同族：**输入没到齐时，唯一正确的输出是「不知道」，不能是「通过」。**

### 自检 11 → 13 条

⑫ 删一轮标题会红（断言「轮次序列变了」）；⑬ 轮次倒序会红（断言「轮次序号没有递增」）。两条断言的红因不同——若都只断言「红了」，它们就是同一个检查（D120）。

顺带把 `mkdocs()` 的 self-check 样本补上三个轮次标题（`### 第二轮/第三轮/第四轮`），**写在 `--update` 之前**（D122：自检样本必须与真实形状同构）。

### 门禁读数（第七十二轮）

两遍全量 `quality_gate.sh` 读数见下；本轮不改 MoonBit 代码，指纹未动（`165799a2ae18…`），免重打包。

| 项 | 读数 |
| --- | --- |
| G20 正跑 | 68 条二级标题 / 73 节 / 25 小节 / 跳号 13-37 / 轮次 67 项，`RC=0`，**4.4s** |
| G20 自检 | **13/13**，73s |
| 测试 | native / wasm / wasm-gc 264/264，js 292/292 |
| 覆盖率 | 93.3% ≥ 90% |
| G10 GUI | 16/16 |

### 边界（三条）

① 只认标题行里的轮次名；正文提到「第三十二轮」不算。
② 第 1、32、35、36 轮没有独立标题，这是登记的事实。判据只保证「不会被悄悄改变」，不保证「将来会补齐」。
③ 自检 73 秒仍偏慢（13 条各跑一次全量正跑）。要再快得把正跑拆成可单测的函数——本轮不做。


**上游对照（`gbz185.mbt` v0.15.1，2026-12-22）**

用户提到「上游 `git@github.com:walkzzz/gbz185.mbt.git` 有更新」。查证结果——**它和 apo 不是上下游**：

| 查的 | 事实 |
| --- | --- |
| 关系 | 独立仓库，262 提交；目录是 `aip / capability / discovery / identity / registry / signer / verify / wire`（GB/Z 185—2026 标准栈），与 apo 的 `core / engine / shell / desktop` 无重叠 |
| 共享历史 | 无（抽三个 sha 在 apo 里都不存在） |
| 依赖 | 不在 apo 的 `moon.mod` 里；它自己依赖 `moonbitlang/async`、`mooncry`、`mooncred`、`moonseed`、`mooncrypt` |
| apo 自己的远端 | `origin/main` 与本地 `0 / 0`（无新提交），所以「有更新」不是指这边 |

它最近在动两件事：0.15.1「身份码接线」（AIC 标准形态分配、外部正式码接入、`aic_parse` 自检失败即回退序号），以及几条脚本纪律——**默认不跑 `moon fmt`，避免 Windows 格式漂移阻塞发布**；`check_pages` 后恢复 `playground.js`。

**本轮不引入任何变更**，只登记三条候选，理由：跨仓库迁移要么动 `scripts/**`（影响所有门禁），要么动依赖图（牵动 13 态与 G18 对表），都不是「顺手」的量级。

候选一：**fmt 漂移不阻塞发布**。apo 的 pre-commit 是硬阻断（`moon fmt --check` 不通过就提交不了）。gbz185 的做法是「工具链版本漂移导致格式差异时，恢复已提交格式，不阻塞发布」。apo 目前没遇到，但本机 `moon 0.1.20261126` 与 CI `0.1.20261207` 不同版本——**这是一个已经摆着的差异，只是还没炸**。

候选二：生成物被工具改写后恢复。apo 的 G6（`moon info`）会重写 `pkg.generated.mbti`；本轮提交时 `core/orchestration`、`core/registry` 两处 `.mbti` 出现行尾告警但内容未变。若哪天内容被改写，现在的门禁只会「看见」，不会「退回」。

候选三：身份与凭证换成标准实现。apo 现在是自研的 `identity`/`credential`，与 GB/Z 185 的关系未定义。这条**需要先有规范判断**（apo 是否声称符合该标准），不是工程问题。

> 本轮对这三条**不声称任何对齐已完成**。它们只是被记下来，等待明确的方向。

## 第七十三轮（T090）：编号是手写的，所以顺序会错

上一轮把轮次顺序做成了判据。收尾时用同一条思路去看报告 HTML，问了一句从没问过的话：**74 个小节的编号是手工写的，那编号对不对？**

### 取证（D131）

```bash
grep -oE '<span class="n">[0-9]+</span>' 测试系统落地报告-apo.html | grep -oE '[0-9]+' | tr '\n' ' '
```

读数 `1 2 … 20 21 23 22 24 25 … 74`——**§23 被插在 §22 前面**。

§22 是「心跳：时钟不走，超时永远不成立」，§23 是「定时器接上去，心跳才从『碰巧被扫到』变成『自己会报』」，而 §23 的第一句是「上一轮把心跳做成了判定，但扫描挂在交互节奏上」——**它指的就是 §22**。读者会先读到结论，再读到它的前因。插 §23 时只确认了「插进去了」和「标签配平」，没有回头读顺序。

而当时 G20 的三条报告判据全绿：19 类标签开闭相等、`<section>` 数 == `<h2>` 数、每个 `<h2>` 都在。**三条判据没有一条会问「顺序」。** 这与 D128 同形：判据覆盖了「有没有」，没覆盖「是不是这个」。

### 修法

1. 按行交换两块（§23 块 → §22 块之后），行数 3646 不变，序列变 `1..74`。
2. 新判据：`<span class="n">N</span>` 必须 **1..N 连续且严格递增**，三条红因各自独立——读到 0 个（判据失效 / 写法变了）、个数 != `<h2>` 数（有标题没编号）、第 N 个 != 前一个 + 1（插错位置或改了号）。

判据取「连续」不取「递增」：这份报告是 1..N 流水号，少一个号说明一节被删或号被改；而 `TESTING.md` 的 `### 6.N` 是跨主题编号、跳号是历史事实（§6.12），那边的正确判据是「递增 + 跳号区间对基线」。**同一句话不能套两份文档。**

### 自检 13 → 15

样本从单节 `<h2>1</h2>` 改成两节带编号——单节样本验不出顺序（D122 第三次派上用场）。

- ⑭ 两节对调 → 红，断言「报告小节编号不连续」。
- ⑮ 抠掉第二节的 span（标题留着）→ 红，断言「有标题没编号」。

⑮ 的第一版用 `grep -v '<span class="n">2</span>'` 把**整行 h2 一起删了**，于是先红的是「`section` 2 个 / `h2` 1 个」，⑮ 打印「红了，但原因不是编号缺失」。判据没错，是负向样本撞到了另一条判据（D120）——**负向读数红了，不等于红的理由是你想验的那条。** 改成 `sed` 只抠 span、保留标题，红因才落对。

### 真实形状的负向

在真仓库上把报告里 `22` / `23` 两个号对调 → `✗ 报告小节编号不连续：第 22 个是 23，前一个是 21——有一节被插错位置或编号被改`，`RC=1`；还原后 `RC=0`。
### 自检与读数

| 项 | 读数 |
| --- | --- |
| G20 正跑（判据刚落地） | 74 节 / `1..74` 连续 / 19 类标签配平 / 68 项轮次，`RC=0` |
| G20 正跑（本节写完后） | 75 节 / `1..75` 连续 / 19 类标签配平 / 69 项轮次 / 70 条二级标题，`RC=0` |
| G20 自检 | **15/15**，85.8s（上轮 13 条 73s；多出的 12.8s 来自两条新用例各多跑一次全量正跑） |
| G12 | `RC=0` |
| 两遍全量门禁 | 每遍 31 个 ✓ / 0 个 ✗，末尾打印「全部质量门禁通过」 |
| 测试 | native / wasm / wasm-gc 264/264，js 292/292 |
| 覆盖率 | 93.3% ≥ 90% |
| G10 GUI | 16/16 |

本轮不改 MoonBit 代码，指纹未动（`165799a2ae18…`），免重打包（G14 照旧读到同一指纹）。

### 边界（三条）

① 它只保证「编号连续、和阅读顺序一致」，不保证「内容顺序合理」——一节该写在前还是后是叙事判断，门禁判不了。

② 编号仍然靠人写：新插一节忘写编号会被「个数 != `<h2>` 数」接住，写成重复号会被「连续」接住，但「两节内容同时对调、编号也一起对调」合法，这条不管。

③ 报告是单文件、单人流，判据不处理并发插入。
### 远端读数（2026-12-22 提交 e475363 后）

`ci_status.sh --expect-sha e475363` 连读五次（间隔 2.5~3.5 分钟）：`ui_gate.yml #94` success（1m48s）、`pages-deploy.yml #101` success，`stable_check.yml #101` 从 queued 起一直停在 queued，~13 分钟没有结论。按判据「读不到 ≠ 红」，退出码 2 = 证据不足：**2/3 有结论且都 success，1 个没跑完，不声称 CI 全绿。**

> **事后更正（第七十六轮 T092）**：`stable_check.yml #101` 不是「没有结论」，它的结论是 **failure，15m 4s**，红在平台侧（6/6 job 报 `Internal server error`）。当时读到的 queued 是真的，但它只是「我读的那一刻」的状态——我把那一刻当成了收工理由。这一句「2/3 有结论」的写法本身没错，错在没有再等一次。
## 第七十四轮（T091）：16 条命令写着四遍，从来没有人对过

### 起因

清待办时问了一句朴素的话：16 条斜杠命令一共有几个地方在写？四处：`engine.mbt` 的 `/help` 文案、同文件的 `parse` 分支、`README.md` §3 表格、`spec.md` 的 FR-002 清单与正文示例。各自演进，没有任何东西对过。

### 取证（D132）

规范正文第 68 行：`/escalate <group-id>`、`/humanjoin <session-id>`。实现：`/escalate <task-id>`、`/humanjoin [group-id]`。

| 命令 | 规范写的 | 实现收的 | 后果 |
| --- | --- | --- | --- |
| `/escalate` | `<group-id>` | `<task-id>` | 把「升级哪个任务」写成「升级哪个组」，照着敲会指错对象 |
| `/humanjoin` | `<session-id>` | `[group-id]` | 把「往哪个协同组插话」写成「哪个会话」；`SessionId` 类型存在，但那是审计里人工会话的编号，不是入参 |

三处不影响编译、不影响测试、不影响任何既有门禁。**它们只影响照着文档敲命令的人。**

### 修法

新门禁 G21 `scripts/check_command_table.sh`，真值取 `/help` 文案：

1. `/help` 表 == 基线 `spec/apo-orchestrator/command-table.tsv`；文案自称「命令表（N）」必须真的是 N 条；
2. `parse` 分支集合 == `/help` 表集合；
3. README §3 表格与 `/help` 表逐行逐字一致（命令、占位符、顺序）；
4. FR-002 清单 == `/help` 表集合；两份活文档里**任何带占位符的命令出现**，参数名必须与 `/help` 表一致。

修的是规范不是实现：`/escalate` 收的确实是 `TaskId`，`/humanjoin` 收的确实是 `GroupId`。**规范不是永远对的那一方，能跑的那一方才有资格说话。**

### D133：这条判据的第一版错了两次

- 第一次：`help_rows` 扫整个 `engine.mbt`，parse 分支里的 16 个 `"/help" =>` 字面量也被当成表项，取证的第一次读数本身就是错的。改成先定位「APO 命令表（N）」那一行，只从这行取。
- 第二次：`scan_ph` 连**裸命令**也判，一次跑出 52 条红（「写的是 `/audit 」，help 表是 `/audit [limit]`」）——散文里写「用 `/audit` 看日志」根本没说要带参数。加 `[[ -n "$rest" ]] || continue`。

还有一个取舍：第 4 条原先是逐字比，spec 里 4 处 `<task-id>` / `[task-id]` 全红，而那些只是行文占位符，不是「声明必填」。**拿排版当语义会造 4 条不影响任何读者的红。** 改成表格逐字、散文只比参数名，边界写进脚本头注释。

### 自检

九条（一致 / README 多命令 / README 占位符 / 规范正文参数名 / help 表漂移 / parse 少分支 / FR-002 漏项 / 重建为绿 / 基线缺失），0.8s。第 ⑨ 条与 D130 同族：基线不存在必须红，不能因为「没东西可比」默认通过。

### 边界（三条）

① 不判中文描述文案（「人工插话」改成「人工介入」不算错，风格由人定）；
② 不判历史快照文档（`APO-智能体可信协同框架-开发文档-v1.0.md` 记的是 v1.0 当时的形态，让它跟着实现改会把历史改成现状）；
③ 不判裸命令出现（无法区分「省略了」和「写漏了」）。
### 自检与读数

| 项 | 读数 |
| --- | --- |
| G21 正跑 | `/help` 表 16 条与基线一致 / `parse` 16 条 / README 16 行 / FR-002 16 条 / 散文参数名全对，`RC=0` |
| G21 自检 | **9/9**，0.8s |
| G12 | `RC=0`（新脚本第一版因 `$BASE）` 被 G12 抓红，见 D134 旁证） |
| G20 | `RC=0`（76 节 / `1..76` 连续 / 70 条二级标题） |
| 两遍全量门禁 | 每遍 **33 个 ✓ / 0 个 ✗**、末尾打印「全部质量门禁通过」，`RC=0` |
| 测试 | native / wasm / wasm-gc 264/264，js 292/292 |
| 覆盖率 | 93.3% ≥ 90% |
| G10 GUI | 16/16 |

本轮不改 MoonBit 代码，指纹未动（`165799a2ae18…`），免重打包。

### D134：两遍门禁的第一遍，读数被我自己的两个进程写串了

第一次启动全量门禁时用 `Start-Process -NoNewWindow`，随后我在同一个目录又启动了一次（前一个没确认退出），两个 `quality_gate.sh` 同时跑、写同一个 `_build/gate_t091a.log`。结果：

- G4 打进一行 `✗ 全目标测试命令失败（见 _build/test_all.log）`，而紧随其后的四行都是 `264/264`、`292/292`——**测试全过，命令却报失败**：并发跑 `moon test` 撞了 `_build` 文件锁。
- 更糟的是那行 `✗` 之后脚本**没有停**（`fail` 里是 `exit 1`），说明这份日志是两次运行交叉写进同一个文件的结果——一次运行被截断、另一次接着写。
- 而末尾仍然打印了「全部质量门禁通过」。

也就是说：**这一遍日志同时「有 ✗」和「通过」，两个读数都是真的、也都没用**。按「读数取错方式，等于没有读数」，这份日志整份作废，重跑（单独一个进程、单独一个文件）才得到 `33 ✓ / 0 ✗`。

判据写一条给自己：**同一条门禁不许并行跑第二遍**；启动前先确认上一遍已经退出（PID 不在 + 日志末尾有结论行），否则读到的红可能与产品无关、读到的绿也可能不属于同一遍。

### 边界（三条）

① 不判中文描述文案（「人工插话」改成「人工介入」不算错，风格由人定）。
② 不判历史快照文档（`APO-智能体可信协同框架-开发文档-v1.0.md` 记的是 v1.0 当时的形态，让它跟着实现改会把历史改成现状）。
③ 不判裸命令出现（无法区分「省略了」和「写漏了」）。
### 远端读数（2026-12-22 提交 `231dada` 后）

`ci_status.sh --expect-sha 231dada` 连读三次（间隔 1.7~4 分钟）：`pages-deploy.yml` success、`ui_gate.yml #96` success，`stable_check.yml #103` 全程 queued。退出码 2 = 证据不足：**2/3 有结论且都 success，1 个没跑完，不声称 CI 全绿。**

上一轮 `e475363` 卡住的是同一个 workflow（`stable_check.yml #101`，~13 分钟 queued 到读不动）。两次连续同一个 workflow 卡在 queued，**这不像偶发**——下一轮可以查它是排队策略（并发组塞住）还是仓库里那个 workflow 自己的问题。本轮不做，只登记。

> **事后更正（第七十六轮 T092）**：`#103` 的结论是 **failure，15m 3s**，红在平台侧（6/6 job `Internal server error`）。登记的疑问「是并发组还是 workflow 自己的问题」问错了方向——`stable_check.yml` 全文没有 `concurrency:` 段，也没有任何东西塞住它；它确实跑了，在我想走的那个时间点跑着，16 分钟后以平台侧失败结束。
## 第七十六轮（T092）：排队 15 分钟不是没有结论，是我读得太早

### 起因

上一轮末尾登记了一句话：「两次连续同一个 workflow 卡在 queued，这不像偶发」——并猜了两个方向：并发组塞住，还是 workflow 自己的问题。本轮先去查这两个猜测。

### 取证（D135）

① `.github/workflows/stable_check.yml` 全文**没有 `concurrency:` 段**；jobs 共 6 个（`check` 矩阵 ubuntu/macos/windows + `escape-watch` + `traceability` + `coverage`）。没有任何东西在排队上塞它。

② 用 `ci_status.sh` 同一套页面解析抓最近 25 条 run（`_build/ci_runs.py`，读 `react-app.embeddedData` 的 `workflowRunsRoute.workflowRuns`）：

| run | status | conclusion | 时长 | 提交 | createdAt |
|---|---|---|---|---|---|
| 104 | COMPLETED | **FAILURE** | 16m 15s | `1b895ee` | 14:26:29Z |
| 103 | COMPLETED | **FAILURE** | 15m 3s | `231dada` | 14:16:21Z |
| 102 | COMPLETED | SUCCESS | 1m 41s | `8ce8dd2` | 08:38:57Z |
| 101 | COMPLETED | **FAILURE** | 15m 4s | `e475363` | 08:24:57Z |
| 100 / 99 | COMPLETED | SUCCESS | 2m 18s / 1m 41s | `4c93848` / `eb60d58` | — |

③ `--run 103 --steps` 的归因：`⚠ 平台侧 · 服务端故障（整 run：6/6 个 job 都报 Internal server error）`，退出码 3。本轮 `--expect-sha 1b895ee --wait 120` 复现同一形态（6/6，`escape-rate` / `requirement-trace` / `coverage` / 三个矩阵 job 全 `internal-server-error`，macOS job 另带 `runner-not-acquired`、`capacity`；975s vs 成功中位数 130s = 7.5×）。

**结论不是「workflow 卡住了」，是「我读得太早」**：`#101` / `#103` / `#104` 三个连续 run 都是 failure，每次 15–16 分钟；而我在两个轮次里读到的都是 queued，并就此收工。`--limit` 只读「最近几次」的最新一条，最新一条很可能刚推上去还在排队——**「读得太早然后走」和「没有结论」在输出上长得一模一样**，于是会变成 failure 的 run 被我记成了「证据不足」。

### 修法（四条）

① `ci_status.sh` 新增 `--wait <秒>`：最多等 N 秒、每 30 秒复查一次，直到「要判的那个 run」有结论（`--run` 优先，其次 `--expect-sha` 的 sha 前缀，再次最新一条）；预算用完仍无结论就如实退回退出码 2，不编结论。非数字参数直接拦（退出码 2）。

② pending 输出加两句：每行带「（已 X 分钟）」，末尾一行「提示：排队不是结论。收尾时用 `--wait 900` 等它有结论，或用 `--run N` 事后复查」。

③ 把「取哪个 run」抽成纯函数 `wait_pick(rs, only_run, expect)`——等待循环本身只能真跑验证，但**等错对象等于没等**，这条分支必须有自检钉住。

④ **D136**：负向取证时撞出来的第二个缺陷。`--run 9999 --wait 31` 的等待段正常走完，紧接着主流程读 run 页抛 `[SSL: UNEXPECTED_EOF_WHILE_READING]`，整份判定退回「证据不足」——**一次传输层抖动被读成了「读不到」**。`fetch()` 改成最多 3 次、退避 2s/5s；`400/401/403/404` 是权威答复，不重试直接抛。同一命令复跑，输出从 `URLError` 变成真正的原因：`最近 25 次里没有 #9999（用 --limit 放大窗口）`。

### 自检与读数

`ci_status.sh --selftest` **16/16**（原 7 条 + 「要判哪个 run」5 条 + 时间戳年龄 2 条 + 抖动重试、404 不重试）。三条真跑读数：

| 命令 | 读数 | 退出码 |
|---|---|---|
| `--expect-sha 1b895ee --wait 120` | 「第 1 次复查：要判的 run 都已有结论」——已有结论就不空等，随后判平台侧 server-all | 3 |
| `--run 9999 --workflow stable_check.yml --wait 31` | 第 1 次复查「窗口里没有 #9999」→ 31s 用完 → 如实「仍无结论」，总耗时 39s（不挂死、不超预算） | 2 |
| `--wait abc` | `✗ --wait 需要非负整数秒（如 --wait 900）` | 2 |

### D137：修墙的人只修了一面，另一个使用者被掐掉

`llm_origin_check.ps1 -Fix` 原来的语义是**覆盖**：把 `OLLAMA_ORIGINS` 写成单独一个 `https://proton.localhost`。桌面壳立刻好了——但本机还有第二个使用者：UI 门禁的静态服务 `ui_story_check.ps1 -Bootstrap` 起的页面（`http://127.0.0.1:8790`），US-7「LLM 语义解析」那条断言就是从它这里调 `localhost:11434` 的。**修好一个、掐掉另一个**，而这两个使用者谁也不该为对方让路。

修法：`-Origin` 改成**逗号分隔的并集**，默认 `https://proton.localhost,http://127.0.0.1:8790,http://localhost:8790`；每个来源各问一次真实预检并逐行打印；结论取**最坏的那个**（有一个 blocked 就不能说 allowed，退出码语义 0/3/4 不变）；`-Fix` 与 `-Verify` 都按并集复检。

读数：当前端点三来源全 `allowed`（204/204/204）；负向 `-Origin 'https://proton.localhost,https://evil.example'` → 逐行 `allowed` + `blocked`，结论 `blocked`（403 无 ACAO），退出码 3（**这条是本次改动的核心断言：一个没放行就不许说放行**）；`-Verify` 的临时实例（11435）三来源全放行、对照成立后零残留。

**这条没写进测试用例的理由**：它是环境脚本，判据依赖本机 Ollama 的实质状态；三态语义与负向已由上面两次真跑覆盖。

### 边界（三条）

① `--wait` 只保证**等到**要判的 run 有结论，不保证它是绿的；等到的若是平台侧红，照样退出码 3。
② 平台侧归因依赖 job 页公开的 annotation；若哪天不再公开，只能退到「已知红、不知红在哪」（退出码 2 的口径），不会变成绿。
③ 三次重试都失败时仍然是「读不到」，这是三态里唯一诚实的落点。

### 远端读数

平台侧故障仍在：`#101` / `#103` / `#104` 连续三个失败后，本轮推送的 `595b67e` 又是同一种形态——`stable_check.yml #105` **failure，904s**（成功中位数 130s 的 7.0×），6/6 job 报 `Internal server error`，macOS job 另带 `runner-not-acquired`、`capacity`；`pages-deploy.yml #105` 与 `ui_gate.yml #98` 都是 success。这三条不是本项目代码的红，但也不是绿——**「等平台恢复后用同一提交重跑」才是处置方向**，本轮不声称远端通过。

**这一轮也第一次把 `--wait` 用在自己的收尾上**：推送后 `--expect-sha 595b67e --wait 900` 一直在等，中间读数从「已 0 分钟」走到「已 14 分钟」都是 queued——换成上一轮的我，这里就收工并写成「证据不足」了。`--wait` 等到第 15 分钟拿到真结论（failure / 平台侧 / 904s，退出码 3）。**「排队」这个词后面确实藏着一个 failure，只是要等它说完。**
### 远端读数（补：`6019a6d` 之后第一次拿到真红）

`--expect-sha 6019a6d --wait 900` 前几次读数被网络抖掉（`URLError` / `ConnectionResetError`，重试三次仍失败，如实记「读不到」），恢复后读到：`pages-deploy` / `ui_gate` 正常，`stable_check.yml #106` **failure，10m 41s**。

**这次不是平台侧**：`--run 106 --workflow stable_check.yml --steps` 给出的红点是三个平台的同一个步骤——`check (ubuntu-latest) / (windows-latest) / (macos-latest) · step format diff: 7（failure）`，判定「门禁判定失败」，退出码 1。

对应 CI 里的步骤是：

```
- name: format diff
  run: |
    moon fmt
    git diff --exit-code
```

也就是**远端 `moon fmt` 改动了 7 个文件**，而本机 `moon fmt --check`（pre-commit）是绿的。两边唯一的已知差异是工具链版本：本机 `moon 0.1.20261126`，CI 用 `moonbit-community/setup-moonbit@04293a8…` 且**不传 version**（该 action 的 input 只接受 `latest|nightly|pre-release` 三个通道，钉不了具体版本号）。

**D138（登记，未修）**：「本机 fmt 绿」推不出「远端 fmt 绿」，因为两边的 formatter 版本不受同一处控制；而 CI 的 `format diff` 又是三个平台的**第一道**步骤，它红一次就把后面所有步骤的证据都遮住了。修法方向两条，下一轮二选一：① 本机升级到 CI 的版本再 `moon fmt`，看 diff 是否正好这 7 个文件（这条能自证根因）；② 换一种能钉版本的安装方式。**边界**：现在还不知道那 7 个文件是哪 7 个——CI 日志正文需要登录，拿不到；本轮不猜、不改任何 `.mbt`。
## 第七十七轮（T093）：本机 fmt 绿、远端 fmt 红（D138）

### 起因

上一轮拿到的是**真红**：`stable_check.yml #106` 在 ubuntu/macos/windows 三个平台同时红在**第一步** `format diff`（`moon fmt` 之后 `git diff --exit-code` 不干净，7 个文件），而本机 `moon fmt --check` 是绿的。红在第一步的代价是双份的——既没有形态结论，也把后面所有步骤的证据一起遮住。

### 取证

① 把本机升到官方安装脚本给出的最新 stable：`0.1.20261126` → **`0.1.20261218`**（`moonc v1.0.0-rc3+59b6157b9`）。

② 在**LF 检出**上照 CI 的做法复现：`git -c core.autocrlf=false clone . _build/ci_probe` → `moon fmt` → `git status --porcelain` **零行**。也就是说两个 stable 都不是 CI 当时那一版。

③ 读 CI 用的 action：`moonbit-community/setup-moonbit@04293a8…` 的 `action.yml` 里 `inputs.version` 只认 `latest|nightly|pre-release`，默认 `latest`——**钉不住具体版本号**。于是「本机 fmt 绿」推不出「远端 fmt 绿」，而这条盲区一直存在，只是这几轮之前远端红都被平台侧故障盖住了。

### 修法第一版（错的，被自己推翻：D139）

按「钉版本」做了四处：`moon-toolchain.txt` 当真值源；新增 composite `.github/actions/moonbit`，Windows 走 `MOONBIT_INSTALL_VERSION`、Linux/macOS 走 `unix.sh` 位置参数；三个 workflow 5 处 `uses:` 全换过去；G22 判「版本行 / 无旧 action / 全走 composite / composite 读文件 / 本机版本一致」。自检 6/6、两遍全量门禁各 35 ✓ / 0 ✗，推 `681b6ca`。

**16 秒后就被证伪**：`pages-deploy.yml #108` 与 `ui_gate.yml #101` 都红在 `Install MoonBit toolchain`（`--steps` 归因）。

查产物地址，一个 403 就把整个思路否掉了：

| 地址 | 码 |
| --- | --- |
| `binaries/0.1.20261218/moonbit-linux-x86_64.tar.gz` | **403** |
| `cores/core-0.1.20261218.tar.gz` | **403** |
| `binaries/latest/moonbit-linux-x86_64.tar.gz` | **200** |

官方 CDN **只发通道别名，不发版本号路径**。`unix.sh` 拼的是 `binaries/$version/...`（原文：`moonbit_uri="$CLI_MOONBIT/binaries/$version/moonbit-$target.tar.gz"`），所以 `MOONBIT_INSTALL_VERSION=<ver>` 在 Linux/macOS 上必然 403 失败；Windows 的 PowerShell 脚本会退回通道（因此本机「装上了」，我误以为钉住了）。这也正是 `setup-moonbit` 的 `version` 只给 `latest|nightly|pre-release` 的原因——**钉一个装不出来的版本，只是把「fmt 漂移」换成「装不上」**。

### 修法第二版（定稿：不假装能钉，改成盯漂移）

① `moon-toolchain.txt` 改成记录「本机与 CI 共同验证过的那一版」，注释里写清为什么记、为什么不钉（附 403/200 实测与 `unix.sh` 的拼法）。
② 三个 workflow 回到 `setup-moonbit`（通道 `latest`），**装完紧跟一步** `bash scripts/check_toolchain_pin.sh --ci`：runner 上装出来的版本与文件不一致就红，并打印「升 `moon-toolchain.txt` 这一行 → 跑 `moon fmt` 看 diff（有 diff 说明新版改了排法，一起提交）」。于是上游发新版时，红在一条说得清的比对步上，而不是红在 7 个文件的 `format diff` 里。
③ 删掉 `.github/actions/moonbit`（`git rm -r`）。
④ **G22** 改判据：版本行像 `0.1.YYYYMMDD`；composite 不许复活；装了 `setup-moonbit` 的 workflow 必须紧跟比对步、且比对步行号在安装步之后；本机 `moon version` 等于文件。脚本新增 `--ci` 模式，只判版本这一件事。

### 自检与读数

`check_toolchain_pin.sh --selftest` **6/6**：一致为绿 / 版本行写 `latest` 红 / 装了工具链却没紧跟比对步红 / composite 目录复活红 / 本机 `0.1.20261126` ≠ `0.1.20261218` 红（D138 的正身）/ 没有版本文件红（零输入不算通过）。

三个模式真跑：`bash scripts/check_toolchain_pin.sh` → 绿（`✓ 工具链对齐：moon-toolchain.txt=0.1.20261218 / workflow 装完即比对 / 本机 moon=0.1.20261218`）；`--ci` → 绿；`APO_MOON_VER=0.1.20261220 bash scripts/check_toolchain_pin.sh --ci` → 红，打出两行修法（`moon-toolchain.txt=0.1.20261218 → 0.1.20261220` + `moon fmt` 看 diff），退出码 1。

新版工具链下 `moon fmt --check` 与 `moon check --target native --deny-warn` 都绿，仓库里没有一个 `.mbt` 被改动——**7 个文件的漂移不是「我们代码没格式化」，而是「对面的 formatter 不是这一版」**。

### 边界（四条）

① 这套东西**挡不住漂移本身**，只把漂移从「7 个文件的 fmt 红」换成「一条比对步的红 + 一句怎么改」；要真挡住得能钉版本，而 CDN 不给。
② G22 判的是「谁装哪个版本、装完有没有比对」，判不了「那一版装出来好不好用」。
③ `--ci` 步在真实 runner 上的行为只能由下一次推送证明；本轮修完立刻推，绿了才算这条链闭上。
④ 版本升级仍是手工动作（改一行 → 本机按通道装到最新 → `moon fmt` 看 diff → 全量门禁 → 提交），没有自动跟随上游；也不追求「永远最新」，追的是**两边同一版**。

### 收尾：远端三条绿（`f462367`）

`stable_check.yml #109` success **1m52s**、`ui_gate.yml #102` success 1m49s、`pages-deploy.yml` success（`--expect-sha f462367 --wait 900`，退出码 0）。对照上一版：`#108` 是 5m09s failure、红在安装。1m52s 说明装工具链、`--ci` 比对、`moon fmt`、后面所有步骤都过了——**「7 个文件的 format diff」这条红彻底消失，取而代之的是版本对得上**。

这一轮真正学到的不是「怎么钉版本」（钉不了），而是：**判据的输入不在自己手里时，先把输入摆到明面上**——`--ci` 那一步只做一件事，把「runner 以为自己在跑哪一版」写成一行会红会绿的事实。

## 第七十八轮（T094）：一共几道门禁，四个地方说四个数（D140）

### 起因

清待办时问了一句最朴素的话：**我们一共几道门禁**。四处答案各不相同——`scripts/quality_gate.sh` 真正打印的 `step "G…"` 行 22 道，同脚本头部的「门禁清单」注释块 21 道，`README.md` §5 表格 20 行，`dev-workflow.md` §2 表格 13 行、而 §1 第 4 步的散文写「**十一道**门禁一次跑完（G1–G11）」。没有一道门禁读这四份清单中的任何一份，所以这四个数可以永远各不相同。

这不是排版问题：照着 `dev-workflow.md` 做的人会在 G11 停下来，并**以为自己跑完了**；而 G12、G13、G16 每一轮都在跑。

### 取证（四个数，全部机检）

| 位置 | 数 | 差在哪 |
| --- | --- | --- |
| `quality_gate.sh` 实跑 `step "G…"`（任意缩进） | **22** | 真值 |
| 同文件头部「门禁清单」注释块 | 21 | 缺 **G16**（每轮都在跑，自家目录里没有） |
| `README.md` §5 表格 | 20 | 缺 **G12 / G13**；且 **G22 那一行被插在 G7 与 G8 之间** |
| `dev-workflow.md` §2 表格 | 13 | 只到 G13 附近 |

顺带查出五个形状缺陷：

- **D141**：取样正则的形状。`^step "G` 顶格只能数到 20——G7 长在 `if` 里、G10 长在函数 `ui_gate()` 里，都缩进；`TESTING.md` 的门禁号在**第二列**，同一条顶格正则读成 0（**假绿**，与 D130 同族：数数的方式决定了数出来的东西）。
- **D142**：`--fast` 的 `step "G3 快速测试：moon test native"` 与完整模式的 `G3 四目标静态检查` **撞号**——同一编号两个含义，而真正跑测试那一步在完整模式里叫 G4。
- **D143**：`TESTING.md` §5 第 133 行的空行，把一张表劈成两张，G21 那行被劈进第二张（渲染出来是两个表头）。
- **D144**：G22 的 step 标题与注释仍写着「workflow 全走 composite」，而 composite 上一轮已被 `git rm -r`（D139）。
- **D145**：`quality_gate.sh` 里 `pass "$(grep -m1 '^✓ 工具链版本三处一致' …)"`，而 `check_toolchain_pin.sh` 现在的成功行是 `✓ 工具链对齐：…` → grep 无命中，`pass ""` 打出一个**没有内容的绿勾**。

### 修法

**① 新门禁 G23 `scripts/check_gate_table.sh`**（纯本地，`--selftest` 12 条）。真值取脚本里每个 `step "G<n>"` 行（**任意缩进**）+ 按编号升序去重，然后六件事：

| # | 判什么 | 红时说什么 |
| --- | --- | --- |
| ① | 头部「门禁清单」块 == 真值 | 少了 / 多写了哪个号 |
| ② | 同一编号不许两个 step | 撞号（D142 的正身） |
| ③ | `README.md` §5 表 == 真值，且升序无重复 | 缺行 / 顺序颠倒（两条红因分开） |
| ④ | `dev-workflow.md` §2 表 == 真值且升序 | 同上 |
| ⑤ | §1 散文「N 道门禁」的 N == 真值条数 | 「说 N 道，实跑 M 道」；中文数字判红并说明读不出 |
| ⑥ | `TESTING.md` §5 表 ⊆ 真值 | 写了脚本里没有的号 |

`TESTING.md` §5 只判**子集**不判全量：那一节的自我定位是「本地有、CI 也要有对应」，本来就不必全。空行后跟 `| --- |` 算另起一张表（合法），空行夹在表中间则算「被劈开」判红（D143）。

**② `scripts/quality_gate.sh`**：头部清单补 G16、补 G23、G22 描述去 composite；`--fast` 第三步改名为 `step "快速模式：moon test native（G4 的 native 子集，不占 G 号）"`（D142）；G22 的 grep 改成 `^✓ 工具链对齐`；`pass()` 加**空读数守卫**——任何 `pass ""` 直接 fail，红因写明「多半是 grep 的文案对不上脚本了」（D145）；文件末尾新增 G23 两块调用（先 `--selftest` 再正跑，日志 `_build/gate_gatetable_selftest.log` / `_build/gate_gatetable.log`）。

**③ 四份清单补齐到 23 道**：`README.md` §5 表升序 23 行（补 G12/G13/G23，G22 从第 8 位挪到 G21 之后），表后写明「按编号升序、执行顺序写在括注里、清单由 G23 对表」；`dev-workflow.md` §1 改「**23 道**门禁一次跑完（G1–G23；`--no-coverage` 不跑 G7，G10 环境齐时默认自己跑、`UI_GATE=0` 跳过）」、§2 表 13 → 23 行；`TESTING.md` §5 去掉第 133 行空行、补 G23 行、G22/G23 换回升序。

### 自检与读数

`check_gate_table.sh --selftest` **12/12**（一致不报错 / 头部漏一条 / 头部多一条 / README 少一行 / README 顺序颠倒 / 表格夹空行 / dev-workflow 少一行 / 条数不符 / 中文数字 / TESTING 编号 / **缩进的 step 仍可读** / 零输入）。第 ⑦ 条刻意把样本里的 G7 **缩进两格**——D141 钉在样本形状里，而不是钉在注释里。

正跑 `rc=0`：

```
✓ 脚本头部清单与实跑的 step 一致（23 道）
✓ README §5 表格：23 道，与脚本一致且升序
✓ dev-workflow §2 表格：23 道，与脚本一致且升序
✓ dev-workflow 散文条数与实跑一致（23 道）
✓ TESTING §5 表格：22 道，全部在脚本里（子集，按它自己写明的用途不要求全量）
✓ 门禁清单与脚本一致（23 道；头部 / README / dev-workflow 全量对，TESTING 按子集对）
```

**真形状负向（三条，都在真仓库上做，改坏 → 读数 → 恢复 → 复读）**：

| 实验 | 红因原文 | 退出码 |
| --- | --- | --- |
| 删 `README.md` 的 `| G12 |` 行 | `✗ README §5 表格：少了「G12」——脚本在跑，清单没写` | 1（恢复后 0） |
| `dev-workflow.md` 散文条数改成 22 | `✗ dev-workflow 说「22 道门禁」，脚本里实跑 23 道——照着它做的人会以为剩下的不存在` | 1（恢复后 0） |
| 删头部 `#   / G16` 行 | `✗ 脚本头部清单少了「G16」——它在脚本里会跑，却在自家目录里没有` | 1（恢复后 0） |

全量门禁 `bash scripts/quality_gate.sh`（`UI_GATE=0`）跑通 `rc=0`，末段：

```
▶ G23 门禁清单对照（check_gate_table.sh：头部 / README / dev-workflow / TESTING 与实跑 step 对表）
  ✓ 门禁清单自检 12条
  ✓ 门禁清单与脚本一致（23 道；头部 / README / dev-workflow 全量对，TESTING 按子集对）
  全部质量门禁通过（TESTING.md §3）
```

### 这一轮我自己犯的错（如实登记）

- **把内容当锚点吃掉，又两次**（D123 第 5、6 次）：用一次性脚本重排 `README.md` 表时，`drop={"G22"}` 却忘了把 G22 行放回 → **整行丢失**；改 `TESTING.md` 时 `new_string` 漏带 **G21 行** → 被吃掉。两次都靠紧接着的读写发现并原样补回（G22 那 602 字符是从 `git show HEAD:README.md` 取的原文）。
- **首版 `set_diff` 语义写反**：写成「B − A」，于是头部差集的红因标签把「缺 G16」报成「多写了 G16」。改成「A − B」并同步所有调用点。
- **D146**：说明段里原样抄了旧错话「十一道门禁一次跑完（G1–G11）」，G23 把它当**现行声明**判红。判据读不出「这是引用」。改写为「把条数写成了「十一」（G1–G11）」后转绿——**引旧错话必须把「这是旧错话」写在句子里**，不然下一个读数者（包括门禁）会当成事实。
- **D147**：首版头部判据扫整个头部注释块，而头部说明段里也有「G16」「G23」字样 → **NEG3（删清单行）竟然没红**：删掉清单行，散文里的提及照样让这个号「出现过」。改成只读「`# 门禁清单：` 那一行 + 连续 `#   / ` 续行」后，NEG3 才正确变红。教训与 T091 的第 ① 条同族：**「这个号在文件里出现过」不是「这个号在清单里」**。
- 自检样本第一版用 `sed -i 's|^\(| G7 |.*\)$|…|'`，分隔符冲突报 `unknown option to 's'`，改 awk 插空行。

### 边界（五条）

① G23 判「清单与实跑一一对应、且升序」，**判不了括注里的执行顺序是否还与脚本一致**——括注是给人读的，写错不红。
② 「按编号升序」是这一轮定下的约定：将来谁想让 README 表按执行顺序排，会红；要改约定得同时改判据。
③ `TESTING.md` §5 按子集判，允许它少、也允许它用空行 + `| --- |` 另起表；若该节结构再变，判据要同步。
④ 头部只认 `# 门禁清单：` + 连续 `#   / ` 续行这一块，散文里的提及不算——**换个格式写清单会红**，这是刻意的（格式变了判据也得跟着改，不能悄悄放宽）。
⑤ 散文条数必须写阿拉伯数字：中文数字判红并说明「读不出」，不猜「十一」是 11 还是 1。

### 附带：一处编号写错（D148）

`测试系统落地报告-apo.html` §77 的标题写的是「第七十五轮：排队 15 分钟不是没有结论」，而那一节是 T092 = **第七十六轮**（`quality-log.md` 第七十六轮、`TESTING.md` §6.53）。报告的人工标题没人核过号。本轮顺手改正为第七十六轮——这是**手上看见才改的**，不是新判据；报告标题里的轮次要不要进 G20，未定。

### 收尾：远端三条绿（`510166f`）

推送 `510166f` 后 `scripts/ci_status.sh --expect-sha 510166f --wait 900`：第 1–5 次复查都还在跑（`stable_check` in_progress、`pages-deploy` queued），第 6 次拿到全部结论——

| workflow | run | 结论 | 时长 |
| --- | --- | --- | --- |
| `stable_check.yml` | #111 | success | 1m 58s |
| `ui_gate.yml` | #104 | success | 1m 52s |
| `pages-deploy.yml` | #111 | success | 40s |

三条都对着 `510166f`，退出码 0。G23 正是这一轮新加的那一道，它在真实 runner 上也跑绿了——本机与远端读的是同一份清单。

**顺手归因了一次旧红**：上一次推送 `9bd7396`（T093c 那句「远端已绿」）的 `stable_check.yml #110` 是 **failure 15m03s**。`--run 110 --workflow stable_check.yml --steps` 给出：**平台侧 server-all**，6/6 job 报 `Internal server error`（macOS 另带 `runner-not-acquired` / `capacity`），903s 是同一 workflow 成功 run 中位数 125s 的 7.2×。也就是说 T093c 那次推送**本身是红的，只是红在平台侧**——上一轮写的「远端三条绿」说的是 `f462367`，对得起它自己的读法，但那之后平台又坏过一次。这条记在这里，免得下次翻 `git log` 把「docs-only 提交也红」读成代码回归。

这一轮真正学到的：**清单是断言，不是备注**。四处都在断言「一共有几道门禁」，四处都没人读，于是四个数各说各的——而每轮真正在跑的永远是第五个数（脚本里的 `step` 行）。

## 第七十九轮（T095）：把测试框架接进来——「接上了」不等于「跑过了」

**起因**：用户说「接入 测试框架」，并贴了 `D:\forMoonbit365\MTestFramework\mtest` 上 `moon publish` 的完整输出：`walkzzz-mtest-0.1.91.zip` 打包、解压、在解压目录里再 `moon check` 全过，最后一行 `Server status: 200 OK`。所以这一轮不是「要不要接」，而是**接进来之后，怎么证明它真的在跑**。仓库原有 `moon test`（G4）没动——两者不是替代关系：`moon test` 是编译期快通道，mtest 是一套带注册表、fixture、插件总线、gate 决策的运行时框架。

### 发现协议：mtest 认的不是配置，是一个导出函数

mtest 没有 `moon test --xxx` 那样的开关，也没有配置文件。它的装载方式是约定：**找导出 `pub fn mtest_register(registry: TestRegistry, fixtures: FixtureRegistry)` 的包**，runner 自己把注册表交过去。所以「接入」= 造一个这样的包 + 一个把三件东西（注册表 / fixture 表 / 插件总线）装起来的可执行入口。

五件套落地：

1. `mtest_suite/`：`moon.pkg` 里 `supported_targets = "native"`，import `walkzzz/mtest` + `walkzzz/apo/core/{audit,crypto,task,types}` + `moonbitlang/core/test`；`suite.mbt` 导出 `mtest_register`，注册 **12 个用例**——1 个「十三态都有出边表、两个终态没有出边」、7 条参数化的迁移合法性真值（`from -> to` 逐行配对）、审计 2 条（创世 + 逐条接前哈希校验通过 / 篡改内容被定位到具体那一条）、任务 2 条（根与子任务编号自增且父引用正确 / 非法迁移被拒且合法迁移真的落库）。
2. `cmd/mtest_runner/`：`pkgtype(kind: "executable")` + native。`TestRegistry::new` / `FixtureRegistry::new` / `PluginBus::new` / `RunOptions::new().with_verbose(true)` → `run_with_plugins(...)` → `render_summary(summary, true)` → `@env.exit(summary.gate().exit_code())`。另留一个**空执行探针**开关 `APO_MTEST_EMPTY=1`：跳过注册，跑空表。
3. `scripts/mtest_suite.sh`（**G24**）。
4. `quality_gate.sh` 接线：头部清单加一行，文件末尾加两块（先 `--selftest` 再正跑）。
5. 四份清单升到 **24 道**（README §5 / dev-workflow §1 散文与 §2 表 / TESTING §5 子集 23 道）——接进来就要同时把 G23 的账对上，否则 G23 立刻红。

### 四次编译期教训：照着直觉写会失败

- **包名不能叫 `cmd/mtest`**：黑盒测试会把本包隐式别名成 `@mtest`，与框架的 `@mtest` 撞名，触发 0029 warning；`--deny-warn` 下这是红的。改名 `cmd/mtest_runner`。
- **`fn main` 必须在 `pkgtype(kind: "executable")` 的包里**，否则 4069「Unexpected main function in the non-main package」。
- **`supported_targets = "native"` 不写**，wasm-gc / js 两个目标也会去编整条 mtest 依赖链（`mizchi/webdriver`、`hongweifei/lua`），白白拖慢 G3。
- **`@test.assert_true` 不存在**：`moonbitlang/core/test` 只有 `assert_eq` / `assert_not_eq` / `assert_raise` / `expect_error` / `fail`。于是自写 `check(cond, msg)` 走 `assert_eq`。另外三条同类坑：`fn { }` 匿名闭包在这个版本**直接解析失败**，用例体一律写成具名函数再按名字传；`add_parametrized` 的 axes 是**笛卡尔积** `Array[(轴名, Array[值])]`，要「逐行配对」得用 `add_parametrized(name, Array[String], (String) -> Unit raise)`；`@env.get_env_var` 回 `String?`，只能与 `None` 比，不能与 `""` 比。

### G24 的判据：数出来的数字，不是「跑起来了」

`judge()` 六条红因：读不到 `total` / runner 非 0 / `total ≤ 0`（**零用例不是绿**）/ `total ≠ 基线 12` / `failed ≠ 0` / `passed ≠ total`。正跑另外三条实事：日志里 `^\[PASSED\]` 行数必须等于 12；最后再跑一次 `APO_MTEST_EMPTY=1`，mtest 的 `summary.gate()` 必须 BLOCK，即退出码非 0。`--selftest` 六条：一致 / 零用例 / 有失败 / 跳过混绿 / 空读数 / 基线不符。

读数：`moon run cmd/mtest_runner --target native` → `12 run, 0 failed`、`total=12 passed=12 failed=0`；`APO_MTEST_EMPTY=1` → `0 run, 0 failed` 且 `EMPTY_RC=1`；三目标 `moon check --deny-warn` 全 0 错 0 警。

### 真形状负向：判据能判假

把真值表里 `("COMPLETED->ABORTED", …, false)` 改成 `true`（即把一个「应判非法」写成「应判合法」），再跑：退出码 **1**，日志出现 `FAILED default::迁移合法性[COMPLETED->ABORTED]` 与 `FAILED: COMPLETED -> ABORTED 应合法，却被判非法`。恢复原文件后 `BACK_RC=0`，12 用例回到全过。这说明 G24 不是「只要 runner 能启动就绿」。

### 本轮登记的缺陷：D149 ——「接上了」是假绿

三种病都能让整条链**全绿**：① 注册表是空的（0 个用例）；② 用例名过滤写错（一个都没跑）；③ runner 只 `println` 不 `exit`（退出码永远 0）。三者共同点：**编译通过、进程正常结束、日志有字**。所以判据必须是「数出来的数字对得上基线」，而不是「跑起来了」。这也是 G24 为什么要先数 `total`、再数 `[PASSED]` 行数、最后单跑一次空执行——空表必须是红的。D149 已写进 `README.md` 的 G24 行与 `mtest_suite.sh` 头部注释。

### 本轮我自己撞的墙：全量门禁第一遍红在 G1

第一遍 `quality_gate.sh` 退出码 1，失败点不在 G24，而在 **G1**：新写的三个 `.mbt` 没 `moon fmt`。`moon fmt` 之后 `moon fmt --check` 绿，重跑全量 rc=0。教训不是「忘了 fmt」，而是**新包落地第一件事是 fmt，再进 gate**；G1 抓到了，说明这道门禁对它自己的职责是尽责的。而 `rc=0` 也不等于没伤到东西——下面那条 D150 就是在绿勾底下发现的。顺带发现 `moon fmt` 把 `core/engine/execution.mbt`、`shell/ui/view.mbt` 的 mtime 也重写了，但 `git diff` 为空、只有 LF/CRLF 提示，`git update-index --refresh` 后 status 干净——**不是内容改动，别把它当成本轮改了两个引擎文件**。

### D150：新包一落地，覆盖率从 93.3% 掉到 87.5%

门禁跑绿（`rc=0`）不等于这一轮没伤到东西。**G7 在 run2 打出 `! 覆盖率 87.5% 低于告警线 90%（基线 93.9%）`**——它按设计只告警，所以整轮仍 `rc=0`，勾是绿的。查 `_build/coverage-summary.txt`：`mtest_suite\suite.mbt: 0/152`、`cmd\mtest_runner\main.mbt: 0/14`，正好 166 行。根因很直白：**覆盖率是在 `moon test` 下采集的，而 mtest 的用例体由 `cmd/mtest_runner` 执行**——两条执行通道，一条被计、一条不计，于是新包的代码在覆盖率眼里是「从未执行」。这也是本案与 D149 的对称面：D149 说「跑起来了不算跑过」，D150 说「**跑过了也可能不计**」。

修法：加 `mtest_suite/suite_wbtest.mbt`（2 个白盒用例，在 `moon test` 里跑）——注册一次（顺带覆盖 `register_*` 与 `add_parametrized` 的映射闭包），再把 12 个用例体逐个直接调用；另加一条专打「未知状态名 / 未知迁移名必须被拒绝」的用例，`status_of` 与 `transition_expect` 的拒绝分支原本一次都不会执行。读数：`mtest_suite\suite.mbt: 149/152`（剩 3 行是 `@test.fail` 的不可达分支），`moon test` 从 264 涨到 **266** 全过，覆盖率回到 **93.1%**（2489/2674，≥ 告警线 90%）。

还差的 0.2 个点全在 `cmd\mtest_runner\main.mbt: 0/14`：那是可执行入口，最后一句就是 `@env.exit`，在 `moon test` 里跑它会把测试进程直接杀掉。**这 14 行属于「结构上不可被 moon test 覆盖」，不是漏测**——写在这里，免得下次看到 93.1% 又去找「哪段代码没测」。

### 边界（四条）

① G24 判得了「12 个用例都跑过且都过」，判不了「这 12 个用例是否覆盖了该覆盖的东西」——覆盖率仍归 G7。② `BASE_CASES=12` 是脚本里的常量，增删用例必须同步改它，否则红；这是刻意的：**让「加用例」这件事必须被看见一次**。③ mtest 与 `moon test` 两条通道并行，G4 不因 G24 变强也不变弱；两边的用例内容有重叠（迁移真值表两边都有），重叠是刻意的——一边是编译期快通道，一边是装配通道。④ G24 **不进 CI**（要 native 编译 webdriver / lua 这条依赖链，CI 里性价比低），远端仍只跑原有三条 workflow。

### 未决（三条，都没动）

① G24 要不要进 CI：现在 `TESTING.md` §5 的 CI 列写的是「不进 CI」，要改得同时改该节与 workflow。② 7 条参数化用例现在落在 mtest 的 `default` suite（输出 `default::迁移合法性[...]`），要不要归到 `state-machine` suite，未定。③ **D106**（`AUDIT_PERSIST` 该接线还是该删）仍是「需人拍板」，本轮没碰。

## 第八十轮（T096）：开工第一件事是「有没有人找我们」

**起因**：用户加了一条流程——「如果开发的项目，首先检查自身项目是否收到 issues+pr，如果有，则自动进入解决流程，然后修复后自动回复」。这条要求与 csiv-runtime 的口径一致：它把 `upstream watch`（上游前进没有）与 `inbox list`（别人报了什么）一起定为**每一轮的第一步**，并且 `inbox reply` 的回复**必须带 `fixedIn` 与验证命令**，缺一项直接拒——「不修就别回『已修』」。

**取证：这条流程原先根本不存在。** 仓库里没有任何脚本读过 issue/PR，`dev-workflow.md §1` 的第一步是「改代码」。于是三件事都能悄悄发生：新 issue 挂着没人分诊、修好了一句话都不回、以及最隐蔽的一种——**「0 条」与「没看过」在文档里长得一样**。实测 `gh issue list -R walkzzz/apo.mbt` 与 `gh pr list` 都是 0 条，可这份「0」在提交之前没有任何机器在读它：谁都可以说「收件箱是空的」，没人能证明自己看过。这正是 D140（清单没人读）的同族，登记为 **D151**。

还有一层更细的坑：`csiv inbox list --json` 在零条时把 `evidence.asOf` 写成**空字符串**——它自己也没法用「采集时间」证明「我看过」。所以本仓库的快照必须自带 `collectedAt`（我们自己的采集时间），否则「没有」与「没看」依旧分不开。

**修法三段，各有一个可判的落点**：新建 `scripts/inbox_check.sh`（**G25**）。

1. **收到没有**：`--refresh` 跑 `csiv inbox list --repo walkzzz/apo.mbt --json` 与 `csiv inbox triage --json`，写快照 `spec/apo-orchestrator/inbox-snapshot.json`（`repo` / `collectedAt` / `count` / `items[]`）。**读不到就不写快照**——那意味着下一道判据会红，而不是绿。
2. **进不进入解决流程**：每条必须有出口，取值取自 csiv triage 的 `route`（`fix-on-branch` / `review-then-merge` / `review-with-owner` / `ask-owner` / `clarify`）。没有出口 = 悬着 = 红。
3. **修完回不回**：已关的条目必须同时有 `fixedIn` 与 `verify`，且 `verify` 必须是一条能贴进终端的命令（`bash scripts/…` / `moon …` / `python -m …` 开头）。`--reply <编号> --fixed-in <版本> --verify "<命令>"` 走 `csiv inbox reply` 出草稿，`--submit` 才真发。

**G25 的判据七条**（`judge()` 一个实现，自检与正跑走同一条代码路径）：快照存在且是 JSON / `repo` 对得上 / `collectedAt` 可解析且不超过 7 天 / `count` 与条数一致 / 每条 `exit` 合法 / 已关的 `fixedIn+verify` 齐全 / `verify` 是可执行命令。零条 + 新鲜时间戳 = **绿**（收件箱空不是没看）；缺快照 = **红**（没看不是没有）。

**读数**：`--selftest` **9/9**（零条绿 / 缺快照红 / 过期红 / 无出口红 / 已关缺 fixedIn 红 / verify 不是命令红 / count 不符红 / 盯错仓库红 / 齐全绿）；正跑 `rc=0`（`✓ 收件箱 0 条，每条都有出口；已关的都有 fixedIn+verify`）；真形状负向：把快照改成一条没人接的 `i-99`（`exit` 空）→ `✗ i-99 没有出口（exit=「」）—— 收件箱里悬着一条没人接的`，`NEG_RC=1`，恢复后 `BACK_RC=0`。快照落盘：`collectedAt=2026-12-30T11:01:56+08:00`、`count=0`。

**四份清单升到 25 道**（README §5 / dev-workflow §1 散文与 §2 表 / TESTING §5 子集 24 道），`check_gate_table.sh` 判绿；`dev-workflow §1` 的固定顺序前面加了第 **0** 步：「先看收件箱」，并把顺序图改成 `先看收件箱 → 改代码 → …`。

**同一轮把「出站」也交了一次**（用户要求「重新把缺口提交」）：`csiv upstream report --upstream walkzzz/MTestFramework --findings _build/findings_mtest.json --submit` 交了两条**真事实**缺口——**MT-001** 参数化用例无法归属到 suite（`CaseMeta` 有 `with_suite`，`Param` 的全部 `with_*` 里没有；`add_parametrized` / `add_parametrized_meta` 都不收 `CaseMeta`，于是 7 条迁移真值只能落在 `default` suite），**MT-002** 承载 runner 的包不能叫 `mtest`（黑盒隐式别名 `@mtest` 与框架同名，`--deny-warn` 下编译红）。两条都落到 `walkzzz/MTestFramework#6` 与 `#7`，账本 `.csiv/upstream/ledger.jsonl` 带 `number` 与 `issue` 字段。

**提交前撞了两次，都记在这里当反面教材**：① `--repo` 是给 `watch/sync` 用的，`report/audit` 认的是 `--upstream`；拿 `--repo` 传仓库名，账本会写成 `repo=upstream`（第一批两条就是这么错的，已按 `repo+id` 去重重写）。② `walkzzz/mtest` 是**包名**不是 GitHub 仓库名——`gh` 报 `Could not resolve to a Repository`；真正的仓库是 `walkzzz/MTestFramework`（`mtest` 是该仓库里的子目录）。**包名 ≠ 仓库名，这一步错一次就够。**

**边界（四条）**：① G25 **不联网**，只判快照——拉数据是开工第一步的 `--refresh`，所以 CI 里不进这条（`TESTING.md §5` 的 CI 列写「不进 CI」）；② 判不了「这条 issue 说得对不对」，只判「有没有出口、修了有没有带证据的回复」；③ 判不了「回复发没发出去」——草稿与已发在 csiv 账本里是两种状态，发要显式 `--submit`；④ 7 天过期是刻意的：陈快照等于没看，宁可红。

**未决**：① 零条时 csiv 的 `asOf` 为空，我们用自带的 `collectedAt` 兜底；要不要给 csiv 提这条（作为第三条缺口）未定；② G25 是否进 CI 未定；③ **D106**（`AUDIT_PERSIST` 该接线还是该删）仍待人拍板。

### 远端：两次提交、六条绿（`3361124` / `4eac006`）

- `3361124`（T095，接入 mtest）：`stable_check.yml #113` success 1m55s、`ui_gate.yml #106` success 1m55s、`pages-deploy.yml #113` success 57s。
- `4eac006`（T096，收件箱闭环）：`stable_check.yml #114` success 1m53s、`ui_gate.yml #107` success 1m53s、`pages-deploy.yml #114` success 49s。

`ci_status.sh --expect-sha <sha> --wait 900` 两次退出码都是 0（G24、G25 标了「不进 CI」，所以远端仍是原来那三条；本机与远端跑的不是同一批门禁，这一点写在 `TESTING.md §5` 的 CI 列里）。

## 第八十一轮（T097）：上游与出站账本——红在动手之前

**起因**：用户说「继续」。按 csiv-runtime 的「每一轮三步」跑开工第一步，`csiv upstream watch` 直接给 **INSUFFICIENT**：`assets/upstream.json 空着，等于没人看`。查文件——**这个文件根本不存在**。T096 只做了两本账里的入站那本（`.csiv/upstream` 的账本倒是有的，出站交过两条），「我依赖的上游前进了没有」从来没人核。

**实测四个事实**：上游本地 `D:\forMoonbit365\MTestFramework`（模块在子目录 `mtest/`）的 `moon.mod` 是 **0.1.94**、head `abc92b3`、`ahead: 2 / behind: 0`、tag 本地 `v0.1.94` / 远端 `v0.1.93`；而 `moon add walkzzz/mtest@0.1.94` 报 `has no version 0.1.94`——**0.1.94 还没发到 mooncakes**，所以 apo.mbt 能钉的只能是已发布的 **0.1.91**。也就是说：上游往前走了两步，我们的依赖没动，而这件事在文档里一个字都没有。

**登记两个缺陷**：**D152**——两本账只读了一本。空配置被读成「全部最新」：`assets/upstream.json` 空着时 csiv 记 INSUFFICIENT，可如果有人只看「没报落后」就当成绿，那就是 **「没人看」冒充「没问题」**（D140 / D151 同族）。**D153**——两个读数陷阱，照抄就会「永远红」或「永远绿」：① `csiv upstream audit --json` 的 open 行 `repro` **恒为空**（真实复现只在账本与正文里），若判据读它，开着的缺口永远「缺 repro」；② 上游仓库根没有 `moon.mod`（模块在 `mtest/` 子目录），只按根读 version 会读成空串，版本对齐永远判不出东西。

**修法**：新建 `scripts/upstream_check.sh`（**G26**），仍然是「`--refresh` 供数 / `judge()` 判 / `--selftest` 证判据能判假」三段。

1. **供数**：`--refresh` 跑 `csiv upstream watch --json` + `csiv upstream audit --json`（两个命令都会在人话后面才印 JSON，所以从第一个 `{` 起 `raw_decode` 抽），再读上游 `moon.mod` 的 `version` 与 apo.mbt 自己的依赖声明比对，写快照 `spec/apo-orchestrator/upstream-snapshot.json`（`watch[]` / `deps[]` / `openItems[]` / `closedItems[]` / `collectedAt`）。`assets/upstream.json` 是唯一配置：`repos[]`（`name` / `module` / `slug` / `path` / `ref`）+ `drift[]`（`why` / `waitFor`）。
2. **判**：快照在且是 JSON / `project == walkzzz/apo.mbt` / `collectedAt` ≤ 7 天 / `assets/upstream.json` 非空 / 声明的每个上游都有读数且 `head` 非空 / **`behind == 0`**（落后就红，**红在动手之前**）/ 依赖 `pinned != upstreamVersion` 时必须登记 `drift.why`（≥8 字）+ `drift.waitFor` / 开着的出站条目必须有 `against` + `repro` / 已关的必须有 `fixedIn`。
3. **自证**：`--selftest` **10/10**（一致绿 / 缺快照红 / 过期红 / 配置空红 / 落后 2 个提交红 / 声明了没读数红 / 漂移没登记红 / 漂移登记了绿 / 开着缺 repro 红 / 已关缺 fixedIn 红）。

**读数**：`--selftest` **10/10**；正跑 `rc=0`（`✓ 上游 1 个都最新（behind=0），2 条开着的缺口都带 against+repro，0 条已关`）；真形状负向：把快照里 `mtest` 的 `behind` 改 2 → `✗ 上游「mtest」落后 2 个提交 —— 红在动手之前：先 sync 再干活`，`NEG_RC=1`，恢复后 `BACK_RC=0`。快照落盘 `collectedAt=2026-12-30T13:17:08+08:00`（本地 0.1.94 / 上游 ahead 2 / 依赖钉 0.1.91 / 漂移已登记）。

**接地气的两个坑（都写进脚本注释）**：① `upstream_version(path, module)` 按「根 → 模块名同名子目录 → …」多路径探，探不到就返回空——**空会让判据红，不会让它绿**；② `ledger_fields()` 从 `.csiv/upstream/ledger.jsonl` 读 `repro`/`against`，同一条在账本里有「草稿」与「已发」两条，**已发那条常常缺 repro**，所以合并时只让非空值覆盖；仍缺就 `repro_from_body()` 去正文的「### 复现命令」代码块里取。

**接线**：`quality_gate.sh` 头部 +1 行、末尾 +2 块（先 `--selftest` 再正跑，**门禁不联网**——拉数据是开工第一步的 `--refresh`）；四份清单升 **26 道**（README §5 / dev-workflow §1 散文与 §2 表 / TESTING §5 子集 25 道），`check_gate_table.sh` 判绿；`dev-workflow §1` 第 **0** 步扩成「先看两本账（入站 T096 / 上游与出站 T097）」。

**边界（四条）**：① 判得了「上游有没有前进、漂移有没有解释、交出去的缺口还开着没」，判不了「上游那条 issue 会被怎么处理」；② **不会自动回上游**——回「已修」要有上游的新版本与 `fixedIn`，走的是 `csiv upstream` 的关单口径，本轮只把「还开着 + 有复现」这件事固化下来；③ `behind == 0` 只是「读得到且没落后」，**读不到本地工作树会记不可测并判红**，不是绿；④ 7 天过期是刻意的：陈快照等于没看。

**未决**：① G24/G25/G26 是否进 CI（现均写「不进」）；② 7 条参数化用例是否从 `default` suite 归到 `state-machine`（即 MT-001 的动机）；③ **D106**（`AUDIT_PERSIST` 该接线还是该删）仍需人拍板；④ 要不要把「csiv 零条时 `asOf` 为空」当作第三条缺口交出去。

### 门禁与远端：两遍全绿，三条 success（`195c9a8`）

全量门禁跑了两遍：第一遍跑到末尾打印 `全部质量门禁通过（TESTING.md §3）`，第二遍单独截到 **`rc=0`**；两遍日志里没有一条 `✗`（分离进程下第一遍的退出码没截到，所以这里不写它，只写看到的）。G26 在两遍里都是 `✓ 上游账本判据自检 10/10条` + `✓ 上游 1 个都最新（behind=0），2 条开着的缺口都带 against+repro，0 条已关`。

推送 `195c9a8` 后 `ci_status.sh --expect-sha 195c9a8 --wait 900` 读到：`stable_check.yml #116` success **6m 11s**、`ui_gate.yml #109` success **1m 59s**、`pages-deploy.yml #116` success **39s**，三条 success、退出码 0。`stable_check` 这一条从 2m24s 涨到 6m11s（冷缓存），没有失败——**变慢不是变红**。

### 出站第三条：MT-003 → `walkzzz/MTestFramework#15`

本轮撞出来的第二个读数陷阱（D153 的第二条）本身也是一条**上游缺口**，所以照 csiv 三步的第 3 步交出去：`csiv upstream report --upstream walkzzz/MTestFramework --findings _build/findings_mtest2.json --submit`。

**MT-003**：仓库根没有 `moon.mod`——模块在 `mtest/` 子目录，下游按「仓库根 > `moon.mod` > `version`」取元数据会拿到空串。空串在判据里既可能是「没前进」也可能是「没看过」，两种读法都错；本仓库的 G26 首版就是这么红在 `依赖「mtest」没比出钉的版本/上游版本（钉的=0.1.91 上游='')`，改成「根 → 模块名同名子目录」多路径探测后才比出 `0.1.91 vs 0.1.94`。复现：`test -f moon.mod || echo "根上没有 moon.mod（模块在 mtest/ 子目录）"`。落点 **#15**，账本按 `repo+id` 记账（草稿与已发两条合并，已发那条带 `issue`）。

读数：`upstream_check.sh --refresh` → `上游 1 个 / 依赖 1 条 / 开着 3 条 / 已关 0 条`；`judge` `rc=0`（`✓ 上游 1 个都最新（behind=0），3 条开着的缺口都带 against+repro，0 条已关`）。

三次提交的远端读数（都是 `ci_status.sh --expect-sha <sha> --wait 900`，退出码均为 0）：

| 提交 | stable_check | ui_gate | pages-deploy |
|---|---|---|---|
| `195c9a8`（T097 G26 本体） | #116 success 6m 11s | #109 success 1m 59s | #116 success 39s |
| `5772f1e`（T097b 读数回写） | #117 success 11m 5s | #110 success 1m 45s | #117 success 42s |
| `fc5cd89`（T097c 出站 MT-003） | #118 success 2m 17s | #111 success 1m 51s | #118 success 46s |

`stable_check` 那条 11m 5s 是冷缓存 + 排队，下一次同类改动回 2m 17s——**波动看时长没有意义，只看到底 success 还是 failure**。

## 第八十二轮（T098）：覆盖率只告警，所以掉了也没人管——棘轮 G27

**起因**：用户「全权交给你」，本轮自己选题。翻 G7 的实现时看到两行：`COV_ENFORCE` 默认 `0`，低于告警线只 `printf` 一行黄字，而且那行字里**连基线都是写死的**——`（基线 93.9%，见 quality-log.md）`。也就是说：这个仓库对「覆盖率」这件事有一个数字、有一个门禁、有一个基线，可它们三者只有一个是文件（不，一个都不是）。

**登记 D154：「判据打印了，但没人必须读」。** 两处证据，处在一起：本机 G7 只告警（`COV_ENFORCE=1` 才阻断），告警线 90% 与基线 93.9% 是 printf 文案里的常量；CI 的 `stable_check` 覆盖率步骤也一样——`::warning::覆盖率 … js 口径`，线是 85%，同样不红。于是 T095 那次 93.3% → 87.5% 的全量门禁 `rc=0` 就有了完整解释：**不是没人测，是测了之后没有人必须读**。D150 说「跑过了也可能不计」，D154 说「计了也可能没人看」。

**修法**：新建 `scripts/coverage_ratchet.sh`（**G27**），把「一个数字」变成「一条棘轮」（口径与 csiv 的文档棘轮同源）。

1. **数字住在文件里**：基线 `assets/coverage-baseline.json`（`pct` / `covered` / `all` / `tolerance` / `reason` / `measuredAt`）。理由 ≥8 字，缺了就红——说不清为什么钉在这个数，那叫快照，不叫基线。
2. **只许升**：当期 `< 基线 − tolerance`（默认 0.3 点）→ 红，点名掉了几个点。**涨过 `+ tolerance` 也红**：涨了必须 `--update --reason` 重钉，否则基线会腐烂成一个低值，下一次掉回去就没人发现。
3. **没数据也是红**：基线缺失/坏 JSON、摘要缺失、`Total` 行读不出、分母为 0 —— 全红。「没钉基线」不是「没退化」，「没看」不是「没问题」。
4. **`--update` 不许降**：今值低于旧基线时直接拒绝（自检第 11 条钉住这条，防止「掉下来顺手重钉一次就绿了」）。

**读数**：`--selftest` **11/11**（一致绿 / 掉 0.5 点红 / 掉 0.2 点容差内绿 / 缺基线红 / 基线没理由红 / 缺摘要红 / 读不出 Total 红 / 涨 1 点没重钉红 / 涨了并已重钉绿 / 分母为 0 红 / `--update` 不许降）；正跑 `rc=0`（`✓ 覆盖率 93.08%（2489/2674）在基线 93.08% 的 ±0.3 点内`）；真形状负向：把摘要 `Total: 2489/2674` 改成 `2400/2674` → `✗ 覆盖率 89.75%（2400/2674）比基线 93.08% 掉了 3.33 点（容差 0.3）—— 掉了就得说，不许只打黄字`，`NEG_RC=1`，恢复后 `BACK_RC=0`。基线已落盘（`measuredAt=2026-12-30`、`pct=93.08`）。

**接线**：`quality_gate.sh` 头部 +1 行；G7 那行黄字改成指向 `assets/coverage-baseline.json`（别再把基线写进 printf）；G27 放在 `if [ "$NO_COV" -eq 0 ]` 块里、紧跟 G7（不跑覆盖率就不判棘轮，`--no-coverage` 与 `--fast` 语义不变）。四份清单升 **27 道**，`check_gate_table.sh` 判绿。

**一条刻意的边界（写进 TESTING §5 的 CI 列）**：G27 **不进 CI**。CI 的覆盖率是 **js 口径**（基线 86.9%、线 85%、同样只 `::warning::`），本机是 **native 口径 + `moon coverage report`**；两个数字不是同一件事，把其中一个的基线拿去判另一个就是「同一地址两个含义」（D142 的教训）。

**边界（四条）**：① 只判**总量比例**，判不了「哪几行没被测到」——那是 G7 的 caret 清单与人的事；② 不跑测试，只读 G7 的摘要（所以它便宜，也因此必须排在 G7 之后）；③ `tolerance=0.3` 是抗抖动带宽，不是宽容度：同一份代码两次采集会有零点几点的浮动，带宽设 0 会把门禁变成掷骰子；④ `--update` 只许抬——「降着重钉」这条路被自检第 11 条堵住。

**未决**：① 是否把 `tolerance` 收到 0.1（要先用连续几轮的实测抖动说话）；② CI 那条 js 口径的告警要不要同样做成棘轮（`stable_check.yml` 里现在是 `::warning::`），这一轮没动它，因为它是另一套口径、另一份基线。

### 门禁与远端（T098）

全量门禁 `scripts/quality_gate.sh` **两遍 `rc=0`**（`_build/gate_t098_run1.log` / `_build/gate_t098_run2.log`，两遍都跑到 G26 收尾并打印「全部质量门禁通过」）。G27 在两遍里的读数一致：

```
▶ G27 覆盖率棘轮（coverage_ratchet.sh：数字只许升，掉超过容差即红，涨了要重钉基线）
  ✓ 覆盖率棘轮判据自检 11/11条
  ✓ 覆盖率 93.08%（2489/2674）在基线 93.08% 的 ±0.3 点内
```

G7 的黄字也已改口，指向文件而不是常量（`✓ 覆盖率 93.1% ≥ 告警线 90%` + 提示「真正的判据是 G27 的棘轮基线 assets/coverage-baseline.json」）。`check_gate_table.sh` 的 G23 判绿：脚本头部 27 道 / README 27 道 / dev-workflow §2 27 道 / 散文 27 道 / TESTING 子集 26 道。

远端读数（`ci_status.sh --expect-sha 9830e5a --wait 900`，退出码 0）：

| 提交 | stable_check | ui_gate | pages-deploy |
|---|---|---|---|
| `9830e5a`（T098 G27 本体） | #120 success 2m 1s | #113 success 1m 55s | #120 success 41s |
| `f4bb1a0`（T098b 两遍门禁与远端读数回写） | #121 success 6m 12s | #114 success 1m 47s | #121 success 36s |
| `75f869d`（T098c 本轮第三次读数回写） | #122 success 2m 13s | #115 success 1m 55s | #122 success 56s |
| `2a3a1ba`（T098d 本轮第四次读数回写） | #123 success 10m 54s | #116 success 1m 46s | #123 success 40s |

**这一轮值得记一笔的是「两遍都绿」这件事本身**：G27 是新增门禁，第一遍绿只说明它跟当场那个数字对得上；第二遍绿才说明它不是「跑一次就漂」的东西——棘轮最怕的失败模式是「读数随采集抖动」，所以 `tolerance=0.3` 这个带宽必须有第二遍来背书。

`f4bb1a0` 那条 `stable_check` 又是 6m 12s（排队 4 分钟才开跑），和 T097 的 11m 5s 同类：**排队时长进不了结论，只有 success/failure 进结论**（D135）。两次提交三次 workflow 全绿，退出码均 0。

`75f869d`（2m 13s / 1m 55s / 56s）。五次提交、十五个 workflow，全部 success，退出码均 0。`stable_check` 的 10m 54s 又是排队：排队不是结论（D135），只看 success/failure。

## 第八十三轮（T099）：同一个常量抄了两份，两份都烂了——G28

**起因**：T098 给自己立了个规矩——覆盖率不许只打黄字。可那条规矩只装在本机：CI 的 coverage job 里，步名写着「js 口径基线 86.9%」，注释写着「实测 2404/2766 = 86.9%」，代码里只有一个 85% 的告警线加 `COV_ENFORCE: "0"`。翻 `stable_check #124` 的日志：真实读数是 `Total: 2501/2897` = **86.33%**。分母从 2766 长到 2897，步名那句 86.9% 已经烂了 0.57 点，**没人发现，因为它不参与判决**。

**登记 D155：「同一个常量抄了两份，两份都烂了」。** D154 说的是「计了也可能没人看」，D155 更具体：同一个读数在三个地方各写一遍（步名、注释、告警线），三份都会随时间腐烂，而且腐烂**是无声的**——读数不参与判决，就没人会去看它对不对。这一族（D140/D150/D151/D152/D154）到此有了第五个变体：**读数的份数本身就是缺陷**。

**修法**：不新写判据，把 T098 那把尺子搬过去。

1. **第二份基线**：`assets/coverage-baseline-js.json`（`pct=86.33`、`covered=2501`、`all=2897`、`tolerance=0.3`、理由写清「取自 `stable_check #124` 的 Total 行」）。两份基线互不引用：一份是 native、一份是 js，`TESTING.md` §5 的口径表里都改成「从文件来」。
2. **CI 换成同一把尺子**：`stable_check.yml` 的 `coverage threshold (js 口径基线 86.9%)` 整段删掉，换成 `coverage ratchet (js 口径，与 G27 同一判据)`：`COV_SUMMARY: coverage-summary.txt`、`COV_BASELINE: assets/coverage-baseline-js.json`、`run: bash scripts/coverage_ratchet.sh`。掉超 0.3 点红、涨超 0.3 点也红（涨了要 `--update --reason` 重钉）。`COV_ENFORCE` 这个「可关的告警」开关一并退场。
3. **G28 = `scripts/check_coverage_consistency.sh`**（判定「读数只有一个出处」）：两份基线各自自洽（理由 ≥8 字 / `pct` ∈ (0,100] / `tolerance` ≥0 / `pct` 与 `covered/all` 差 ≤0.06 点）；CI 的 coverage job 真在跑 G27（`COV_BASELINE` 指 js 基线、`COV_SUMMARY` 指本 job 摘要）；`COV_ENFORCE` 不许复活；job 的 `name:`/`run:` 里没有硬编码百分比（注释行不算）；README 里的 `A/B` 读数必须等于某份基线；**同一把尺子在 CI 形状上能判假**（`2501/2897` → 0，`2400/2897` → 1）。

**读数**：`--selftest` **9/9**（一致绿 / 缺 js 基线红 / 没理由红 / `pct` 与分子分母对不上红 / 接线指错基线红 / 步名写死百分比红 / `COV_ENFORCE` 复活红 / README 贴旧读数红 / 删掉旧读数转绿）；正跑 `rc=0`，七行全绿（native 93.08%（2489/2674）、js 86.33%（2501/2897）、接线在、无硬编码、README 只抄基线、CI 形状判绿、掉 101 行即红）。真形状负向：往 README 加一行「覆盖率 native 93.9%（2469/2657）」→ `✗ README 里的覆盖率读数不是基线里的数：L441 的 2469/2657`，`NEG_RC=1`，删掉恢复 `BACK_RC=0`。

**一个跨平台的坑**：G28 要在 fixture 上调用 G27，最初写 `subprocess.run(["bash", 脚本])`。Windows 上 python 找到的 `bash` 是 **WSL 那一个**，它看不见 `D:\…` 这一侧的路径，于是「同一把尺子」以 `No such file or directory` 的方式**假红**。改成把 G27 脚本里那段 python（`<<'PY' … PY`）取出来、用当前解释器直接执行——跨平台，且判据仍只有一份实现（抄一遍规则，就又是一个 D155）。

**接线**：G28 放在 `quality_gate.sh` 里 G27 之后、`NO_COV` 块**之外**（`--no-coverage` 也要判接线：覆盖率不跑不等于读数可以没有出处）。四份清单升 **28 道**，`check_gate_table.sh` 判绿。顺手把 §5 里三处会腐烂的读数改掉：`93.9%（1956/2084）`→ 指文件、`93.1%（2469/2657）`/`86.9%（2404/2766）`→ 基线里的 `93.08%（2489/2674）`/`86.33%（2501/2897）`。

**边界（四条）**：① 不联网、不跑测试：判得了「接线在不在」，判不了「这次 CI 的读数是不是真的」——那由 CI 自己那一跑背书；② 只认 `coverage:` 这个 job 段，别的 job 里的百分比是 G17 的疆域；③ 禁的是**硬编码百分比**，`${PCT}%` 这种从摘要算出来的照打；④ 同一把尺子不等于同一个数字：两套口径仍然禁止互相引用（D142）。

**未决**：① G24–G28 是否都进 CI（G28 现在守的是「CI 侧的接线」，自己还只在本地跑；把它加进 CI 等于让 CI 自己检查自己，风险是接线被误删时 CI 才红——正好是它想防的）；② 两份基线的 `tolerance` 是否都收到 0.1（要连续几轮的实测抖动说话）；③ D106（`AUDIT_PERSIST`）仍悬。

### 门禁与远端（T099）

全量门禁 `scripts/quality_gate.sh` 两遍 `rc=0`（`_build/gate_t099_run1.log` / `_build/gate_t099_run2.log`），G28 两遍读数一致：

```
▶ G28 覆盖率读数一致（check_coverage_consistency.sh：两份基线自洽 / CI 跑同一把尺子 / README 只抄基线）
  ✓ 覆盖率读数判据自检 9/9条
  ✓ 覆盖率读数一致（native/js 两份基线自洽、CI 跑同一把尺子、README 只抄基线；判据在同一形状上能判假）
```

`check_gate_table.sh` 判绿：脚本头部 28 道 / README 28 道 / dev-workflow §2 28 道 / 散文 28 道 / TESTING 子集 27 道。

**这一轮最硬的证据不在本地，在 CI 的日志里**——`88f6b44` 那一跑的 coverage job 打出：

```
coverage  coverage ratchet (js 口径，与 G27 同一判据)
  COV_SUMMARY: coverage-summary.txt
  COV_BASELINE: assets/coverage-baseline-js.json
  ✓ 覆盖率 86.33%（2501/2897）在基线 86.33% 的 ±0.3 点内
```

三件事同时被证：① 同一把尺子**真的在 CI 上跑起来**（不是本地自说自话）；② 那份基线钉得准（凑巧等于 CI 自己的读数，误差 0 点）；③ 从此 CI 的覆盖率**掉下来是红的**，不再是 `::warning::`。

远端读数（`ci_status.sh --expect-sha 88f6b44 --wait 900`，退出码 0）：

| 提交 | stable_check | ui_gate | pages-deploy |
|---|---|---|---|
| `88f6b44`（T099 G28 本体） | #125 success 2m 5s | #118 success 1m 58s | #125 success 38s |

### 第八十四轮（T100）：门禁只在本地跑，等于没有人必须跑（D156）

**触发**：T099 刚把 CI 的覆盖率接上同一把尺子，顺手把 `stable_check.yml` 的 job 与 `quality_gate.sh` 的 28 条 `step "G…"` 行对了一遍表——**CI 上只有 11 道**（G1/G2/G3/G4/G6/G8/G9/G12/G13/G22/G27），另 17 道只在本地。而 TESTING §5 里那几行的 CI 列，此前写的理由是「判据是形状，本机与 CI 读同一份仓库，进 CI 也不冲突，只是多一步无用功」。

**这句话里省掉的主语才是问题：谁来跑这一步。** G23 一直在核「28 道是否都写在四份清单里」——它核的是**本地那一次** `quality_gate.sh`。清单齐不齐、编号连不连续、散文条数对不对，全都能绿，而 CI 上那 17 道一道都没跑过。「门禁存在」与「门禁会被执行」之间隔着一个人：**我**。我会忘；忘了不会有任何人红。登记 **D156**——D154（计了也未必有人读）、D155（同一个数抄了两份）的第三次同形：判据本身没问题，缺的是**执行位置的必然性**。

1. **先记账**：`assets/ci-gates.json`，29 条 `{id, ci, needle, why}`。`ci` = 在不在 CI 上跑；`needle` = 若进 CI 会在 workflow 正文里出现的那串字；`why`（≥8 字）= 凭什么。结论：**19 道进 CI / 10 道只在本机**，每条不进的都写了代价（G5 发布态全量、G7 native 覆盖率、G10 GUI 故事、G11 分发形态、G14 桌面壳真启动、G15 远端归因自检、G18 Lean、G24 mtest、G25 收件箱、G26 上游账本）。
2. **新门禁 G29 = `scripts/check_ci_gates.sh`**：账的 id 集合与 `quality_gate.sh` 里每个 `step "G…"` 行（**吃任意缩进**：G7 在 `if` 里、G10 在函数里）完全一致；每条 `ci` 是布尔、`needle` 非空、`why` ≥8 字；`ci: true` 的 needle 必须在 `stable_check.yml` 里找得到；`ci: false` 的 needle **不许**出现（防「偷偷搬进 CI 而账没改」）；账自己也进 CI（不然它就成了「只在本地盯着 CI 的人」）。
3. **真搬**：`stable_check.yml` 新增 `doc-gates` job（ubuntu-latest，一步一道门禁，step 名就是 G 号），跑 **G16/G17/G19/G20/G21/G23/G28/G29** 八道——全都不碰 native、不碰 CEF、不联 `gh`、不联网，只读仓库文件。job 级 `env: PYTHONUTF8: "1"`（这几道打印中文，runner 的 locale 若是 `C`，python 的 stdout 会退化成 ASCII）。

**读数**：`--selftest` **8/8**（一致为绿 / 账里漏一道红 / `ci` 写成字符串红 / 理由太短红 / 说进 CI 却没接上红 / 偷偷进 CI 而账没改红 / workflow 少一步红 / 补回即绿）；正跑 `rc=0`：`✓ 账说得对：CI 上跑 19 道（…）` / `✓ 本地独有 10 道（…），每条都写了为什么`。

**两条反向用例才是重点**：① 把某条 needle 改成 `no-such-gate-command`（说进 CI，workflow 里找不到）→ 红，防「嘴上说接了」；② 把某条 `ci` 改成 `false`（它其实就在 workflow 里）→ 红，防「手上接了、账上还说没接」。两种漂移都会让下一个人做错决定。

**真踩到的边界**：G7 的 needle 最初写 `moon coverage report -f summary`，而 coverage job 里就有这串（js 口径那条）——G29 立刻以「偷偷进了 CI」判红。改成 `moon coverage report -f caret`（native 未覆盖清单命令，CI 上没有）才成立：needle 必须挑**只属于那道门禁**的那串字。

**边界（四条）**：① 判得了「说的与做的对不对」，判不了「needle 挑得准不准」（所以每条 why 写明对应哪一步，供人复核）；② 不联网、不跑 CI：CI 上到底绿不绿，只有 CI 自己那一跑算数；③ 比集合不比顺序（G7/G10/G27 物理插在 `if`/函数里）；④ 账是**唯一**记录运行地的地方：改「谁在 CI 上跑」必须改账 + 改 workflow 两处，G29 拦得住只改一处的。

**未决**：① G24（要真编译）与 G25/G26（要 `gh`+网络 / 本地上游工作树）是否也搬进 CI；② 两份覆盖率基线的 `tolerance` 是否都收到 0.1；③ D106（`AUDIT_PERSIST`）仍悬，改动面波及 Lean 13 态与 33 条定理、`check_proof.sh` 12 条自检 fixture、`mtest_suite` 的 `BASE_CASES`。

**远端（`611e295`，`ci_status.sh --expect-sha 611e295 --wait 900` 退出码 0）**：`pages-deploy #127` success 48s / `stable_check #127` success **6m 16s**（比上一轮的 2m 17s 多出的正是新 job）/ `ui_gate #120` success 1m 59s。`doc-gates` job 自己是 **success，9 秒**（10:10:00 → 10:10:09），日志里八道门禁一行一道全绿，末两行就是 G29 的读数（`CI 上跑 19 道` / `本地独有 10 道，每条都写了为什么`）——**账在 CI 上自己对上了**。

**而这一跑同时交出了下一轮的题目**：doc-gates 里 G19 打印的是「✓ 全仓没有第三张状态文案表（**0 条**中文映射）」——本机是 26 条。把它读成「干净」就等于把一张破网当成好网（成为第八十五轮 / D157）。

### 第八十五轮（T101）：网破了不能读成没鱼（D157）

**这一条不是选题选出来的，是 T100 的 CI 日志自己交出来的。** 第八十四轮把八道只读门禁搬进 `stable_check.yml` 的 `doc-gates` job，`#127` 那一跑的日志里躺着：

```
✓ 全仓没有第三张状态文案表（0 条中文映射，全在这两个函数里）
```

**0 条**。本机同一道 G19 打印 `26 条中文映射`（13×2）。同仓库、同脚本、同判据，本机 26、ubuntu 0，**两边都绿**。登记 **D157**——D156 的直接后代：把门禁搬进 CI 的第一步就是让它在一台不是我的机器上说真话，而它说的第一句假话是「这里什么都没有」。

**机理**：第三张表扫描用的是 `grep -rnE ... "[^"]*[一-龥]" ... 2>/dev/null || true`。`[一-龥]` 是**字符区间**，语义依赖 collation：glibc 的 UTF-8 locale 下报 `Invalid range end`（MSYS grep 恰好不报）。`2>/dev/null` 吞错误、`|| true` 吃退出码 → 输出空 → 命中 0 → `audit_third` 认为「没有未登记的命中」→ 绿。**扫描器崩了，判据读成「干净」**。

1. 区间换 `[^ -~]`（非可打印 ASCII）+ `LC_ALL=C` 固定字节语义：collation 依赖被拿掉。
2. stderr 收进 `$HITS_ERR`，grep 退出码 >1 判红（1=真没命中，>1=扫描出错）：**「扫不到」与「扫到零」必须能区分**。
3. **命中下限 `MIN_HITS=26`**（两张表 13+13）：这两张表必须出现在扫描结果里，否则是网点不全，不是没有鱼。判据抽成 `audit_floor()`，常态与自检判同一份实现。

**读数**：正跑 `rc=0`（两套表各 13 条 / 差异与登记表一致 / 全仓 26 条中文映射）；`--selftest` **8/8**（原 6 条 + ⑦零命中→红、⑧26 条→绿）。端到端负向：`_build/neg19/x.mbt` 塞 `WAIT_HUMAN => "等待人工"` 后跑同一份脚本 → `未登记的第三处文案：_build/neg19/x.mbt:2:  WAIT_HUMAN => "等待人工"` + `✗ 出现未登记的第三处状态文案出口`，`NEGRC=1`；英文映射 `WAIT_HUMAN => "WAIT_HUMAN"` 不误伤。

**边界三条**：① 下限 26 只在「状态数减少」时才需要跟着改，那时前两条（各 13 条）会先红；② 它判「扫描跑起来了、命中数够」，判不了命中是否全在登记函数里（`audit_third` 的区间判定管）；③ `LC_ALL=C` 下是字节语义，任何非 ASCII 首字节都算命中——这条判据只管「有没有第三张表」，不区分中文与别的非 ASCII。

### 门禁与远端（T101）

全量门禁 `scripts/quality_gate.sh` 两遍 `rc=0`（`_build/gate_t101_run1.log` / `_build/gate_t101_run2.log`），G19 两遍读数一致：

```
▶ G19 状态文案对照（check_status_wording.sh：13 态 × 命令层/界面 + 第三张表扫描）
  ✓ 文案对照自检 8/8 条（…/零命中 → 红（网破了 ≠ 没有鱼）/26 条命中 → 绿（两张表本身就是 26 条））
  ✓ 差异与登记表一致（已登记 5 条，没有未登记的分叉）；全仓没有第三张状态文案表（26 条中文映射，全在这两个函数里）
```

`check_gate_table.sh` 判绿（29 道），`check_doc_structure.sh` 判绿（79 个二级标题 / 80 个轮次 / 报告 1..86）。

**远端（`99b5ac2`，退出码 0）**：`pages-deploy #128` success 39s / `stable_check #128` success 10m 59s（排队占大头，D135）/ `ui_gate #121` success 1m 44s。`doc-gates` job success，9 秒，日志里 G19 打的是 **`✓ 全仓没有第三张状态文案表（26 条中文映射，全在这两个函数里）`——ubuntu 上终于也数到 26 条**。同一份脚本、同一份仓库：修之前 ubuntu 报 0、本机报 26，两边都绿；修之后两边都 26、都绿。**这就是 D157 关掉的样子**。

### 第八十六轮（T102）：账写错了，而判据照的是同一面镜子（D158）

**起因**：上一轮收尾时我说「账上只写了为什么不进，没写什么时候该进」。这一轮去补那句话，顺手核对 G25/G26 的理由「要 gh + 网络」——核对出两处错。

1. **`--refresh` 要网络，判据不要。** G25/G26 的判据只读快照文件（+ `assets/upstream.json`），一行网络都不碰。联网、要 `gh`、还要那个**只装在我这台机器上**的 `csiv_runtime`（仓库里根本没有这个包）的，是 `--refresh`。把「我取不到数」写成「判据不能进 CI」，这个借口永远成立——因为下周也还是取不到。
2. **G10/G11 一直跑在 CI 上。** `ui_story_check.ps1` 在 `ui_gate.yml` 的 windows-latest 里，`check_distribution.sh` 在它的 distribution job 里。而我的账把它们记成「只在本机」。原因是 G29 只照一面镜子：`wf_text = read("stable_check.yml")`——它照的地方确实没有这两道，于是它判绿。G10 的 needle 甚至写的是 `check_gui`，**这串字在仓库里不存在**：上一轮是凭印象写的。

登记 **D158：「账写错了，而判据照的是同一面镜子」**。D156「没人必须跑」→ D157「网破了读成没鱼」→ D158「账写错了没人能发现」：**判据与账来自同一个视角时，账的错永远不可见。**

1. **判据改镜子**：G29 读 `.github/workflows/` 下**每一份** `.yml`（`workflow_texts()`），needle 在任一出现即算「进 CI」；自检沙箱改成拷整个目录。
2. **让账在判据面前现形**：先只改判据、跑一遍——G29 立刻红了两条（`G11：说不进 CI，但 workflow 里已有 check_distribution.sh`、`这些门禁只说了为什么不进，没说什么条件下该进`）。**先改判据再改账**；反过来就只是把错抄一遍。
3. **逐条更正账**：G10/G11/G25/G26 → `ci: true`，needle 换成它们在 workflow 里真正出现的那串字；`ci: false` 只剩 6 道（G5/G7/G14/G15/G18/G24），每条补 `when`（什么条件下该进，≥8 字、不许照抄 `why`），G29 判它。
4. **搬家**：`doc-gates` 新增 `G25 inbox snapshot` / `G26 upstream ledger` 两步——跑判据、不联网。CI 上 19 道 → **23 道**，本机独有 10 道 → **6 道**。

**读数**：`--selftest` **10/10**（+⑨缺 `when` 红、+⑩`when` 抄 `why` 红）；正跑 `rc=0`（`CI 上跑 23 道` / `本地独有 6 道，每条都写了为什么、也写了什么条件下该搬进 CI`）；G25 `✓ 收件箱 0 条…`、G26 `✓ 上游 1 个都最新（behind=0），3 条开着的缺口都带 against+repro`。

**一个新后果**：快照有 7 天保质期。判据进 CI 之后，**过期那天 CI 会红，而 CI 自己修不了它**——得有人在本机 `--refresh` 一次并提交。这不是抖动，是闹钟：G25 的 `why` 里已写明「有人必须去 `--refresh` 一次」。

**边界三条**：① 判「说的与做的对不对」，判不了 needle 挑得准不准（G10 就是挑错的那个，所以每条 why 都写明对应哪一步）；② `when` 只判长度与不许抄 `why`，判不了那个条件值不值得等；③ 7 天保质期是 G25/G26 判据的一部分，不是 G29 的疆域。

### 门禁与远端（T102）

- 快门禁逐个判绿：G20（`--update` 后 6 文件 / 79 个二级标题 / 轮次序列 81 项 / 报告 1..87 连续）、G23、G29（正跑 `rc=0`：CI 上 23 道、本地独有 6 道且每条都写了 `why` + `when`；`--selftest` 10/10）、G19（26 条中文映射，`MIN_HITS` 未触发）、G16、G21、G17、G28。
- 全量 `scripts/quality_gate.sh` 跑两遍，都 `rc=0`、49 个 `✓`、0 个 `✗`（`_build/gate_t102_run1.log` / `gate_t102_run2.log`）。
- 本机与 CI 的门禁分布本轮改写：CI 上由 19 道变 23 道（新增 G10、G11、G25、G26），本地独有由 10 道变 6 道（G5、G7、G14、G15、G18、G24），每道都补了「什么条件下该搬进 CI」。
- 已知新后果：G25/G26 快照 7 天保质期，进 CI 后过期那天会红且 CI 自修不了，须本机 `--refresh` 后提交；这是闹钟不是抖动。

### 远端读数（T102）

- 首读（`bda170e`）：`stable_check.yml #130` 判定平台侧故障——7/7 个 job 全报 `Internal server error`（其中 macos 还带 `runner-not-acquired` / `capacity`），`ci_status.sh` 退出码 3、归因 `server-all`，不构成门禁结论。同一提交 `ui_gate.yml #123` 与 `pages-deploy.yml #130` 当时已是 success。
- 处置：`gh run rerun 52748507918 --failed` 重跑同一提交，不新增提交。重跑后 `stable_check.yml #130` success 6m34s、`ui_gate.yml #123` success 1m50s、`pages-deploy.yml #130` success 37s，`ci_status.sh --expect-sha bda170e --wait 1500` 退出码 0。
- `doc-gates` job（163270681419，success）实测：新增的 `G25 inbox snapshot` 与 `G26 upstream ledger` 两步在 CI 上跑起来了——`✓ 收件箱 0 条，每条都有出口；已关的都有 fixedIn+verify`、`✓ 上游 1 个都最新（behind=0），3 条开着的缺口都带 against+repro，0 条已关`；G29 在 CI 上读出 `CI 上跑 23 道（…G10、G11、… G25、G26…）` 与 `本地独有 6 道（G5、G7、G14、G15、G18、G24），每条都写了为什么、也写了什么条件下该搬进 CI`——本机与 CI 首次读出同一个分布。

### 第八十七轮（T103）：归因读的证据，读不出第二遍（D159）

**题目是上一轮自己交出来的**：收尾时留了一句「`ci_status.sh` 把『runner 没领走』读成 `internal-server-error`，方向对但处置不同」。这一轮去查它怎么读的，先撞上一条更硬的事实——**它读的那份证据，一小时后重读就对不上了**。

`4a39416` 的 `stable_check.yml` #131 首读原文：`平台侧 · 服务端故障（整 run：7/7 个 job 都报 Internal server error）`，处置「等平台恢复后用同一提交重跑」，7 行明细里每个 job 都标 `internal-server-error`。

现场（`gh api …/runs/52753622322/attempts/1/jobs`）：**6 个 job success**（17/17/13/14/5/6 步），只有 `check (macos-latest)` 是 `cancelled` 且 **`steps=0`**（12:50:46→13:05:48，整 15 分钟排队），注解是 `The job was not acquired by Runner of type hosted even after multiple attempts` + `Due to capacity constraints…`。一小时后重读同一个 URL：run 页只剩 5 个 job id、5 个 job 页 0 条注解、连 job 名都配不到。

**三件事叠起来才是病**：① 判据读 HTML 页面，页面随 attempt 重跑而变（不可复现、不可审计）；② `classify_infra` 的 `covered >= total` 只数「带注解的 job 有几个」，不查「是不是每个都带 Internal server error」；③ 处置反了——真相是「机器没派下来」，该重跑（重跑 6m11s 即绿），输出却让人去等平台。

**修法**：
1. 新增 `assets/ci-runs/stable-131-attempt1.json`（`gh api attempts/1/jobs` + `check-runs/<id>/annotations` 录制，7 个 job + `expect.kind`）。
2. 新增 `classify_records(recs)`，页面那条路也改成「先读成记录再交给它」——判据只有一份。
3. 新增归因 `not-acquired`（`steps=0` + `cancelled`），处置「用同一提交重跑这个 job」；它**不依赖注解**（#131 一小时后注解就没了）。
4. `server-all` 收紧：`covered >= total` **且每个 job 都带 Internal server error**。
5. 新增 `--replay <json>`：只判录制、断网、不碰 gh、不需要 origin；与 `expect.kind` 不符即退 1。
6. `--selftest` 16 → **23 条**（含「若干杂注解凑不出 server-all」= 本轮误读的原形）。
7. **G15 搬家**：`when` 兑现（分类器改为对录制判）→ `ci:false → true`，needle `ci_status.sh --replay assets/ci-runs/stable-131-attempt1.json`；`doc-gates` 加一步 `G15 remote attribution`。CI 上 **23 → 24 道**，本机独有 **6 → 5 道**（G5、G7、G14、G18、G24）。

**读数**：`--selftest` 23/23；`--replay` 退 0（`归因：not-acquired … runner 没派下来（1/7 个 job 一个 step 都没跑就被取消，其中 1 个带平台注解）`）；负向把 `expect.kind` 改成 `server-all` → 立刻 `✗ … 分类器与现场对不上（退出码 1）`；G29 正跑 `rc=0`：`CI 上跑 24 道（… G15 …）` / `本地独有 5 道（G5、G7、G14、G18、G24）`。

**边界三条**：① 录制只钉住这一次现场，钉不住没录过的形状（构造用例仍在：23 条里 17 条是构造的）；② `not-acquired` 判「0 步 + cancelled」，判不了「为什么没派下来」；③ 录制会腐烂——改 `expect` 或改 `classify_records` 任一边，回放都会红，这是刻意的。

**补记：真实 #132 上的第一次跑，把明细行也照出来了。**提交 `1baa047` 推上去后 `stable_check.yml` #132 又是同一个形状（macos 排队 15 分钟没被领走），新分类器给出的判定正是想要的：`⚠ stable_check.yml #132（1baa047）：平台侧 · runner 没派下来（1/7 个 job 一个 step 都没跑就被取消，其中 1 个带平台注解）`，处置 `用同一提交重跑这个 job`。**但它下面 7 行明细仍然把每个 job 都印成 `internal-server-error`——包括 6 个跑成功的。**这说明页面上连 success 的 job 都会被贴上这句文案（也正是上一轮「7/7 都报错」的来源）。判据对了、明细还在拆台，等于把错话再印一遍。于是加第 8 条修法：判成 `not-acquired` 时明细**只列「一个 step 都没跑」的那几个 job**；并补一条自检（「整 run 都带服务端注解、但其中一个 0 步 → 仍判没派下来」= #132 实况），总数 22 → **23**。

### 门禁与远端（T103）

- 快门禁逐个判绿：G23、G29（正跑 `rc=0`：`CI 上跑 24 道（… G15 …）` / `本地独有 5 道（G5、G7、G14、G18、G24）`）、G20（`--update` 后 6 文件 / 80 个二级标题 / 轮次序列 82 项 / 报告 1..88 连续）、G19、G16、G17、G21、G28；G15 自身两条都绿（`--replay` 退 0 / `--selftest` 23/23）。
- 全量 `scripts/quality_gate.sh` 跑四遍（前两遍在明细行修法之前，后两遍在之后），都 `rc=0`、49 个 `✓`、0 个 `✗`（`_build/gate_t103_run{1,2,3,4}.log`）；`run3` / `run4` 的 G15 行是 `✓ 远端归因分类器自检 全部通过（23 条）`；`_build/gate_ci_classify.log` 里先是回放（`run #131（4a39416）attempt 1：7 个 job`，`check (macos-latest)：cancelled，steps=0`），再是 `自检：全部通过`。
- 门禁分布本轮再变一次：CI 上 23 → **24 道**（G15 进 `doc-gates`），本机独有 6 → **5 道**（G5、G7、G14、G18、G24）。

### 远端读数（T103）

- `1baa047`（第一次推）：`stable_check.yml #132` **failure，15m 3s**——macos 又是排队 15 分钟没被领走，新分类器判 `平台侧 · runner 没派下来（1/7 个 job 一个 step 都没跑就被取消，其中 1 个带平台注解）`、处置 `用同一提交重跑这个 job`（这正是本轮要的：同一次红，上一轮给的是「等平台恢复」）。同一提交 `ui_gate.yml #125` success 1m50s、`pages-deploy.yml #132` success 42s。**它就是上面那条「明细行仍在拆台」的现场**。
- `f0bbb66`（明细行修法之后）：`stable_check.yml #133` **success 11m13s**、`ui_gate.yml #126` success 1m51s、`pages-deploy.yml #133` success 42s；`ci_status.sh --expect-sha f0bbb66 --wait 1500` 退出码 0。
- `doc-gates` 实测（`#133` 的 job 日志）里，新增的 G15 那一步真的在 CI 上跑了：`▶ 归因回放（录制判据，不读页面）：assets/ci-runs/stable-131-attempt1.json` / `check (macos-latest)：cancelled，steps=0，平台注解 runner-not-acquired、capacity` / `归因：not-acquired` / `✓ 与录制的期望一致（not-acquired）`；G29 在 CI 上读出 `CI 上跑 24 道（… G15 …）` 与 `本地独有 5 道（G5、G7、G14、G18、G24），每条都写了为什么、也写了什么条件下该搬进 CI`——本机与 CI 同一分布。
