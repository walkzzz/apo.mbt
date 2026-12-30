# APO 测试系统规范（Testing System Standard）

> 本文件是 `walkzzz/apo` 项目的**质量规范真值源**，由《测试系统理论》四层模型落地而来。
> `dev-workflow.md` 系从 image.mbt 复制的遗留文档，其脚本/包/命令均不适用于本仓库，
> 已由本文件取代（见 §7 迁移说明）。

## 0. 理论对齐

测试系统 = `⟨O, R, M, G, F, θ⟩`：被测对象、规则、度量、门禁、反馈、阈值策略。

| 层 | 本项目落点 | 本文位置 |
| --- | --- | --- |
| L1 规范层（Standard） | 分层测试规范、准入准出、阈值定义 | §1–§3 |
| L2 观测层（Measure） | 测试数 / 通过率 / 覆盖率 / 警告数 | §4 |
| L3 决策层（Gate） | `scripts/quality_gate.sh`（机器可复跑） | §5 |
| L4 进化层（Feedback） | 缺陷 → 回归用例 → 门禁 闭环、RCA | §6 |

双环：内环（分钟级，`quality_gate.sh`）保证「做得对」；外环（迭代级，spec/tasks + 本文）保证「做对的事」。

## 1. 测试分层与职责

MoonBit「目录=包」，测试内嵌于生产包，无独立测试包。

| 层 | 命名 | 位置 | 职责 | 数量约束 |
| --- | --- | --- | --- | --- |
| 黑盒契约 | `*_test.mbt` | 各包目录 | 经 `pub` API 验证行为、状态机、往返、降级 | 主体（当前 180+ 例） |
| 白盒内部 | `*_wbtest.mbt` | 各包目录 | 包内私有逻辑、不变量、构造器边界 | 少量、精准 |
| 快照 | `debug_inspect` + 快照 | 需要时 | 结构化输出（如事件流） | 谨慎，稳定结果用 `assert_eq` |

分层经济定律（L2）：底层多而快、顶层少而精。核心 `core/*` 四目标可测；`shell/*`、`cmd/*` 为 js 专属壳，仅 js 目标验证。

**新增功能必须同包附带测试**：没有测试的 `pub fn` 视为未完成。

## 2. 准入标准（Entry Criteria）

- 需求可测试：spec 中有对应 FR / SC 条目。
- 设计边界清晰：错误族、`Result`/`raise` 语义、状态迁移已定义。
- 依赖已钉版本（`moon.mod`），`moon update` 可完成。

## 3. 准出标准（Exit Criteria）— 阈值 θ

| 门禁项 | 阈值 | 依据 |
| --- | --- | --- |
| `moon check --target native --deny-warn` | 0 error / 0 warning | 警告即失败，拦截坏味道 |
| 四目标 check（native/js/wasm/wasm-gc） | 全绿 | FR-028 目标中立 |
| `moon test --target all` | 失败数 = 0 | 测试反馈闭环 |
| `moon test --target all --release` | 失败数 = 0 | 发布态一致 |
| `moon fmt` 后 `git diff` | 无差异 | 格式单一真值 |
| `moon info` 后 `.mbti` diff | 已审阅且符合预期 | 公共接口变更可见 |
| 覆盖率 | 基线由文件判别：`assets/coverage-baseline.json`（native）与 `assets/coverage-baseline-js.json`（CI/js）各一条 | 判据由 G27 棘轮执行（掉超过容差即红），黄字的 90% 告警线只是观测（见 §4.1） |

覆盖率是「必要不充分」（L3）：高覆盖不等于无 Bug，低覆盖必然高风险。基线数字化后采用**渐进收紧**（L4 门禁适配定律）：默认告警不阻断，确认稳定后以 `COV_ENFORCE=1` 切换为阻断。当前基线**写在文件里**（`assets/coverage-baseline.json`，T099 起 CI 那份是 `assets/coverage-baseline-js.json`），由 G27 棘轮带 ±0.3 点容差判；90% 那条告警线只剩观测意义——它只打黄字，不阻断。采集前须清理 `_build/moonbit_coverage_*.txt`（陈旧 trace 的 counter 长度与新代码不符会导致假失败）。

## 4. 观测：状态向量 S(t)

每轮迭代记录以下分量（写入 `spec/apo-orchestrator/quality-log.md`）：

```
S(t) = ( 测试总数, 通过率 p, 变更覆盖率 cΔ, 缺陷密度 d, 逃逸率 e, MTTR τ, 警告数 w )
```

- **测试总数 / 通过率**：`moon test --target all` 输出汇总。
- **覆盖率 c**：`moon test --enable-coverage` + `moon coverage report -f summary` 得全量比值。基线**只从文件读**（`assets/coverage-baseline.json`），由 G27 棘轮判（掉超过 0.3 点即红）；告警线 90%（可用 `COV_WARN_THRESHOLD` 调整）只作观测。采集前清旧 trace；优先关注改动热点，避免被历史低覆盖拖累；源码标注「不可达」的防御兜底不追数字。
- **缺陷逃逸率 e**：上线后暴露缺陷 / 全部缺陷（衡量测试系统有效性的核心）。回写通道见 `quality-log.md`「逃逸缺陷回写通道」——发现即登记、归因到层、补强才闭环、迭代回算。当前 `e = 0`。外环监控由 `scripts/escape_watch.sh` 自动判读回写表（ID 形如 `E-001`），默认 ≥3 条才告警、非阻断；`ESCAPE_ENFORCE=1` 可切为阻断。已接入 CI `escape-watch` job。
- **警告数 w**：`moon check --deny-warn` 的拦截量，目标恒为 0；四目标均须为零（空占位包勿留未用 import）。

领先指标（p/cΔ/w）用于日常拦截；滞后指标（d/e/τ）用于周期性校准。禁止单一 KPI 驱动（Goodhart 定律）。

### 4.1 需求—实现—用例三点对齐（`trace_matrix.sh`）

覆盖率只回答「代码有没有被执行」，回答不了「这条 FR/SC 有没有人守着」。因此把 `spec.md` 的 38 条编号当锚点，核对三点：

```
规范编号 → 代码锚点（core/shell/cmd/scripts/.github，排除测试）→ 用例锚点（*_test.mbt / *_wbtest.mbt）
```

判定四态：`closed`（两侧都有）、`untested`（有实现无用例）、`orphaned`（有用例无实现）、`missing`（都没有），外加第五态 `closed(verifier)`（见「证据形态三」）。白名单机制仍在（`SPEC_PENDING`，必须显式写原因，不静默通过），但 **T045 起已清空**：FR-027 / SC-009 改走验证器形态。`--enforce` 下 missing / orphaned / untested 任一非零即阻断。

**解释边界（重要）**：脚本只能证明「锚点存在」，证明不了「锚点写得对」。把编号粘到不相干文件同样能骗过它——机器守的是「有没有人认领这条需求」，认领得对不对靠代码评审。这条边界写在此处，是为了避免把门禁读数当成质量本身。

### 4.2 Edge Cases 覆盖矩阵（`check_edge_matrix.sh`，T030）

`spec.md` 的 Edge Cases 是「必须处理完的异常清单」，但它管不住自己：新增一条 Edge 没人写用例，或用例改名，都不会有人发现。这一节把清单变成**可机器核对的矩阵**——行数须与 spec 条目数一致，且每个被引用的用例名必须真实存在。

<!-- EDGE-MATRIX:BEGIN -->
| # | Edge（spec.md） | 用例 | 层 |
| --- | --- | --- | --- |
| 1 | 空注册表提交任务 → 提示注册，不进入编排 | `execute_task_text_empty_registry_shows_boundary_prompt` | engine 集成 |
| 2 | 边界拒绝 → 根任务收终态 ABORTED + `TASK_REJECT`，不留 INIT 孤儿 | `execute_task_text_capability_gap_and_ready` | engine 集成 |
| 3 | LLM 能力标签优先取自已注册能力，命中不了回退规则并如实声明 | `llm_vocab_miss_falls_back_to_rule_breakdown` | engine 集成 |
| 4 | 同一 Agent ID 重复注册 → 拒绝，表不变化 | `duplicate_registration_rejected` | registry 单元 |
| 5 | 研讨组全员离线 → 升级链路而非挂死 | `all_offline_discussion_escalates_instead_of_hanging` | 人工命令集成 |
| 6 | 执行中卸载 Agent → 按失败/上报处理，不悬空引用 | `all_offline_discussion_escalates_instead_of_hanging` | 人工命令集成（同一用例覆盖「执行中卸载全员后复执」） |
| 7 | 审计记录增长 → 分页查询 | `audit_chain_pages_recent_records_in_time_order` | audit 单元 |
| 8 | LLM 非法结构化输出 → 降级，不留半解析态 | `adapter_rejects_non_json_content_end_to_end` | 适配器端到端 |
| 9 | 页面执行中关闭 → 重开恢复，未完成任务标记可重试中断态 | `interrupted_task_marked_retryable_after_restore` | 持久化集成 |
| 10 | 重放攻击（同 seq）→ 拒绝并告警审计 | `wb_human_op_replay_rejected_on_production_path` | 准入白盒（生产路径） |
<!-- EDGE-MATRIX:END -->

校验命令：`bash scripts/check_edge_matrix.sh --enforce`（已接入 `quality_gate.sh` G9）。
## 5. 门禁：quality_gate.sh

```bash
bash scripts/quality_gate.sh
```

脚本按「先快后慢」编排：`fmt` → `check native --deny-warn` → 四目标 check → `test all` → `test all --release` → `coverage analyze` → 三方对齐（G8/G9：FR/SC 锚点 + Edge 矩阵）→ 分发形态（G11）→ GUI 验收（G10，按需）。任一环失败即停（fail-fast），符合内联反馈延迟定律（L1：越早发现越便宜）。

**G10 GUI 验收门禁（T041 / T042）**：**默认 `auto`**——`dist/` 在、有 `pwsh`、静态服务已在 8790 或本机有 python、调试端口已在 9240 或本机有 Edge，四条齐就自己跑；`UI_GATE=0` 显式关闭（那一轮不计入下面的 streak），`UI_GATE=1` 强制尝试。`--ui-only` 只跑这一道（改 UI 断言时不必等前九道，一次约 4 分钟）。它自己起缺的服务——`ui_story_check.ps1 -Bootstrap` 探 8790 / 9240，缺静态服务就用 python 起 `http.server`、缺浏览器就起无头 Edge，pid 落 `_build\ui-gate.pids.json`；跑完**无论成败**都补一次 `-Teardown`，不让自启进程留到下一轮被「复用」成假环境。默认只告警、`UI_GATE_ENFORCE=1` 才阻断（L4：先告警再阻断）。另有一条硬规则：把「跳过」和「通过」分开算——本地模型没起时 US-1 / US-7 这 2 条断言记 `Skipped`（离线实跑计数：通过 14 / 16，跳过 2，失败 0，台账 `llm:false`），门禁打印 `! UI 断言跑绿但证据不完整`（T043 起 US-4 三条断言不再依赖模型，缺口下也照样先挂起问人，见下）。
**摘白条件是数字，不是承诺**：每次跑完追加一行到 `_build/ui-gate-ledger.jsonl`（`ts / mode / via / commit / total / pass / skip / fail / llm`）。`via` 由门禁注入 `APO_UI_VIA=gate`，人手单跑记 `manual`；「连续 N 轮门禁全绿」只数 `via=gate` 的记录，且**按提交取最优**：同一提交只要有一次「零失败零跳过」，该提交就算绿（重跑不重复加分）；模型离线那种诚实记录（`skip=2`）自己不算绿，但也不再把同提交的绿记录株连断链（T044 修 D36）。达到 3 个提交即满足 FR-027 / SC-009 的摘白条件，`trace_matrix.sh` 里那两条白名单才该被删。手动跑得再好也不计入——证据要看出处。
**证据形态三：显式验证器（T045，`scripts/check_distribution.sh`）**：有些需求的验收注定不是单元测试——没有哪个 `*_test.mbt` 能证明「Pages 打开能跑」或「桌面 exe 能起窗口」。这类编号可以在 `trace_matrix.sh` 的 `VERIFIERS` 里声明一个验证器，但必须同时满足四条：① 脚本存在且非空；② 脚本内出现该编号锚点；③ 脚本被 `quality_gate.sh` **真正调用**（进门槛，不是搁货架）；④ 脚本在本文件里被登记为证据形态。四条缺一即回到 `⚠ untested`。当前登记：`FR-027` / `SC-009` → `scripts/check_distribution.sh`，由 **G11** 执行；它把判据分两档——必检（Pages 产物完整性、`proton.project.json` 三段、`cmd/main` 入口、CDP 验收脚本）与条件检（`desktop-dist/apo/apo.exe` 在则校验体积、不在则如实跳过），所以「通过」的含义是「可判定的全成立、不可判定的被点出」，不是「全部验过了」。**高风险审批点先于能力匹配（T043）**：任务文本含「高风险」时，`is_high_risk` 在编排边界判定**之后**、但在「缺口即中止」的处置**之前**生效——注册表为空或能力缺口时不再收终态 `ABORTED`，而是沿上报链走到 `WAIT_HUMAN`（不挂方案），把缺口当成审批时要一并告知的事实。`/approve` 之后**重新编排**：期间补齐了能力就照常执行到完成，仍缺则 `ABORTED` 并写明「已批准，但能力缺口仍未解除：…」（`HUMAN_RESOLVED → ABORTED`，合法迁移）。对应用例：`high_risk_gap_holds_then_approve_rejudges` / `high_risk_gap_approve_after_ready_executes` / `high_risk_empty_registry_holds_for_human`（引擎包，无模型、无网络）。

CI 对应 `.github/workflows/stable_check.yml`（三平台 × 四目标 + 覆盖率 + 逃逸监控）。本地脚本与 CI 命令保持同源，避免「本地绿、CI 红」：

| 门禁项 | 本地 `quality_gate.sh` | CI `stable_check.yml` |
| --- | --- | --- |
| 格式（fmt 无差异） | G1 `--check` | `moon fmt` + `git diff --exit-code` |
| 四目标 check `--deny-warn` | G2/G3 | check job 四行命令 |
| `moon info` 接口 | G6 | `moon info` + `git diff --exit-code` |
| 四目标 test / release | G4/G5 | `bash scripts/ci_test_targets.sh`（T048/T049：四目标 check + js/wasm/wasm-gc 的 debug/release；**native 自 T049 起也在**，Linux job 跑 `--targets js,wasm,wasm-gc,native`） |
| 覆盖率摘要 + 阈值 90% | G7 | coverage job `report summary` + threshold 步骤 |
| 三点对齐（FR/SC 锚点） | G8 `trace_matrix.sh --enforce` | `traceability` job |
| Edge Cases 覆盖矩阵 | G9 `check_edge_matrix.sh --enforce` | `traceability` job（edge-case matrix 步骤） |
| 分发形态（FR-027 / SC-009） | G11 `check_distribution.sh` | `ui_gate.yml` 的 `distribution` job（ubuntu，先 `build_web.sh` 再 `DIST_ARTIFACT_EXPECT=absent`） |
| 桌面壳契约（T054） | G13 `check_desktop_contract.sh` | `stable_check.yml` 的 `desktop shell contract` 步骤（三平台，纯 grep） |
| 桌面壳真实启动（T059/T060/T061/T065） | G14 `check_desktop_runtime.sh`（起产物 → 等 CDP → 只读探针 → 可选 `--deep` 真跑一次编排 → 杀进程树；检查产物是否落后于源码；deep 前先问 Ollama 放不放行本页起源；deep 末尾跑 `-TimeoutProbe` 验「预取超时之后不再进同步通道」，产物旧判红、模型比 500ms 快如实报缺席） | **不进 CI**：`desktop-dist/apo/apo.exe` 在 CI 上永远不存在，本条如实缺席（`EVIDENCE: cond=expected-absent`） |
| GUI 验收（16 条故事断言） | G10 `ui_story_check.ps1 -Bootstrap -All -MaxSkip 2`（默认 auto，`UI_GATE=0` 关） | `ui_gate.yml` 的 `ui-stories` job（windows-latest，自带 Edge，`-MaxSkip 2`） |
| 逃逸率外环 | `scripts/escape_watch.sh` | `escape-watch` job |
| 远端归因分类器（T064/T092/T103） | G15 `ci_status.sh --replay assets/ci-runs/stable-131-attempt1.json`（对**录制**的 run 判，断网）+ `--selftest` 23 条（四类归因 / 真红优先 / 「要判哪个 run」5 条 / 时间戳年龄 2 条 / 抖动重试 / 404 不重试） | **进 CI**（T103 起在 `doc-gates` 里跑 `--replay`：判据读的是录制文件，CI 与本机是同一份证据；此前「不进」的理由是「会受 Actions 当时状态影响」，那条理由只对读页面成立） |
| 同步 LLM 调用记账（T067） | G16 `check_sync_llm_paths.sh`（纯本地静态扫描：每处 `match self.llm {` 之后 6 行内必须有行首赋值 `self.sync_llm_calls = …`；扫不到任何调用点也判红） | **进 CI**（T100 起 `doc-gates` job：判据只读源码形状，零外部依赖；原先写「留着单跑即可」，而单跑的真问题是**本机可以忘**，见 §6.61） |
| 文档读数与代码常量（T073） | G17 `check_doc_constants.sh`（读 `engine.mbt` 的 `/help` 文案与两个常量、读 README 的复述，三者对齐；`--selftest` 三条：一致 / 心跳漂移 / 命令数漂移） | **进 CI**（T100 起 `doc-gates` job：读源码 + README，零外部依赖；原先算作「多一步无用功」，实测这一步 3 秒，而本机忘跑的代价是文档与常量悄悄分叉） |
| 文档结构（T086/T088/T089/T090） | G20 `check_doc_structure.sh`（6 份登记文档的二级标题清单与基线 `doc-structure.tsv` 逐条对齐 + 报告 HTML 19 类成对标签开闭相等 + `<section>` 数 == `<h2>` 数 + `TESTING.md` 的 `### 6.N` 严格递增/无重复/**跳号区间与基线一致** + `quality-log.md` 的**轮次首次出现顺序**严格递增且与基线序列一致 + 报告 `<span class="n">N</span>` 小节编号 **1..N 连续**；`--selftest` 十五条：一致 / 删节 / 改名 / 插节 / 少 `</div>` / `<p class=…>` 计数 / 补回为绿 / 编号重复 / 编号倒序 / 跳号区间变化 / 跳号登记后为绿 / 删一轮标题 / 轮次倒序 / 报告小节顺序颠倒 / 报告漏编号） | **进 CI**（T100 起 `doc-gates` job：读 6 份文档 + 基线与根目录那份报告 HTML，全在仓库里；原先担心「读报告 HTML 在 CI 上没意义」，而报告本来就在库里，它判的正是那份 HTML 的配平） |
| 命令表四方对照（T091） | G21 `check_command_table.sh`（真值取 `engine.mbt` 的 `/help` 文案，对照 parse 分支集合 / README §3 表格逐字 / `spec.md` FR-002 清单；另判 `/help` 自称条数、以及散文里带占位符的命令参数名；基线 `command-table.tsv`；`--selftest` 九条：一致 / README 多命令 / README 占位符 / 规范正文参数名 / help 表漂移 / parse 少分支 / FR-002 漏项 / 重建为绿 / 基线缺失） | **进 CI**（T100 起 `doc-gates` job：读 `engine.mbt` + 三个文档 + 基线，零外部依赖） |
| 工具链版本（T093） | G22 `check_toolchain_pin.sh`（本机模式：`moon-toolchain.txt` 的版本行必须像 `0.1.YYYYMMDD`；composite `.github/actions/moonbit` 不许复活（CDN 不给版本号路径，D139）；装了 `setup-moonbit` 的 workflow 必须**紧跟**一步 `check_toolchain_pin.sh --ci` 且顺序在安装之后；本机 `moon version` 与文件一致；`--selftest` 六条：一致 / latest / 装了不比对 / composite 复活 / 本机版本不符 / 缺文件） | **CI 里以 `--ci` 跑同一脚本**（runner 装完立刻自证「装出来的版本就是文件里那版」；不符就红并打印升级两步，漂移从此红在比对步而不是红在 7 个文件的 `format diff`） |
| 门禁清单四方对照（T094） | G23 `check_gate_table.sh`（真值取 `quality_gate.sh` 里每个 `step "G…"` 行，**吃任意缩进**——G7 在 `if` 里、G10 在函数里，顶格正则只能数到 20 道；对照头部注释清单 / `README.md` §5 表（全量 + 升序 + 无重复）/ `dev-workflow.md` §2 表（全量 + 散文条数）/ 本节 §5 表（子集，按它自己写明的用途）；另判「一张表被空行劈成两张」；`--selftest` 十二条：一致 / 头部漏一条 / 头部多一条 / README 少一行 / README 顺序颠倒 / 表格夹空行 / dev-workflow 少一行 / 条数不符 / 中文数字 / TESTING 编号 / 缩进仍可读 / 零输入） | **进 CI**（T100 起 `doc-gates` job：读 `quality_gate.sh` + 三份清单，零外部依赖；它守的「清单与实跑对表」只有 CI 上也跑过，才轮到「没人能绕」） |
| mtest 验收套件（T095） | G24 `mtest_suite.sh`（`moon run cmd/mtest_runner --target native` 真编译真跑；判 `total` == 基线 12、`failed=0`、`passed==total`、日志里 `[PASSED]` 行数与计数一致；再跑空执行探针 `APO_MTEST_EMPTY=1`，必须被 `summary.gate()` BLOCK 即退出码非 0；`--selftest` 六条：一致 / 零用例 / 有失败 / 跳过混绿 / 空读数 / 基线不符） | **不进 CI**（要 native 编译 mtest 的依赖链；与 `moon test` 并行，手工跑，见 §6.56） |
| 收件箱闭环（T096） | G25 `inbox_check.sh`（判快照 `spec/apo-orchestrator/inbox-snapshot.json`；`--refresh` 走 `csiv inbox list` + `csiv inbox triage` 拉 gh，`--reply` 走 `csiv inbox reply` 出草稿/`--submit` 真发；判据七条：快照在且 7 天内、仓库名对得上、`count` 与条数一致、每条有出口、已关的有 `fixedIn`+`verify`、`verify` 是可执行命令；`--selftest` 9 条） | **进 CI**（T102 起 `doc-gates` job 跑判据；要 gh + `csiv` 的只是 `--refresh`，仍留本机。快照 7 天过期后 CI 会红——那是闹钟，不是抖动，见 §6.63） |
| 上游与出站账本（T097） | G26 `upstream_check.sh`（判 `spec/apo-orchestrator/upstream-snapshot.json` 与 `assets/upstream.json`；`--refresh` 走 `csiv upstream watch` + `csiv upstream audit` + 读上游 `moon.mod` 的 version 对齐依赖；判九条：快照 7 天内、配置非空、声明的上游都有读数、`behind=0`、`head` 读得到、版本漂移必须登记 `drift.why`+`drift.waitFor`、开着的带 `against`+`repro`、已关的带 `fixedIn`；`--selftest` 10 条） | **进 CI**（T102 起 `doc-gates` job 跑判据；watch/audit 要网络与本地上游工作树，仍留本机，见 §6.63） |
| 覆盖率棘轮（T098） | G27 `coverage_ratchet.sh`（判 `assets/coverage-baseline.json` 与 `_build/coverage-summary.txt`；判据：基线存在且有理由、摘要可解析、当期 ≥ 基线 −0.3 点、当期 ≤ 基线 +0.3 点（涨了要重钉）；`--update --reason` 只许抬高；`--selftest` 11 条） | **进 CI**（T099 起：CI 的 coverage job 用**同一把尺子、第二份基线** `assets/coverage-baseline-js.json`；两套口径仍然不许互相引用，见 §6.60） |
| 覆盖率读数一致（T099） | G28 `check_coverage_consistency.sh`（判：两份基线各自自洽（pct 与 covered/all 对不上、没理由、负容差都红）；CI 的 coverage job 真的在跑 G27 那把尺子（`COV_BASELINE`→js 基线、`COV_SUMMARY`→本 job 摘要）且 `COV_ENFORCE` 没复活；job 的 name/run 里没有硬编码百分比；README 里的 `A/B` 必须等于基线里的数；`--selftest` 9 条） | **进 CI**（T099 起守 CI 的形状，T100 起本道也进 `doc-gates` job：不联网、不跑测试，只读文件 + 拿 G27 在 fixture 上复算一次） |
| 门禁运行账（T100/T102） | G29 `check_ci_gates.sh`（读 `assets/ci-gates.json` 的 29 条 + `quality_gate.sh` 里每个 `step "G…"` 行 + **`.github/workflows/` 下每一份** workflow；判：账的 id 集合与实跑一致、每条 `ci` 是布尔且有 `needle`、`why` ≥8 字、`ci:false` 的还要有 `when`（≥8 字且不许照抄 `why`）、`ci:true` 的 needle 在任一份 workflow 里找得到、`ci:false` 的 needle 不许出现；`--selftest` 10 条：一致 / 漏一道 / `ci` 写成人话 / 理由太短 / 说进 CI 却没接上 / 偷偷进 CI 而账没改 / workflow 少一步 / 补回即绿 / 缺 `when` / `when` 抄 `why`） | **进 CI**（T100 起 `doc-gates` job：它守的就是「哪几道在 CI 上跑」，自己不进 CI 又成了「只在本地盯着 CI 的人」；T102 把镜子从一面改成全部，`when` 让「不进」有一个可被推翻的条件） |

**这张表只登记「本地有、CI 也要有对应」的项**。G18（需本机 Lean，CI 无 Lean）不在表里——不是漏登。

**T100 之后这条线的结论变了**：G16/G17/G19/G20/G21/G23/G28/G29 全部搬进了 `stable_check.yml` 的 `doc-gates` job。原先它们被写成「判据是形状，进 CI 也不冲突，只是多一步无用功」——这句话里省掉的主语正是问题所在：**谁来跑这一步**。判据不联网、不占编译，跑一次三秒；可它只在本地，就意味着本机可以忘了跑，而忘了不会有任何人红。「**不进 CI」因此不是一次遗忘，却常常是一次误判**：判据便宜、只读仓库、结果确定性高，那么它就该在有人必须跑的地方（D156）。现在账在 `assets/ci-gates.json`：24 道进 CI、5 道仍只在本机（T103 后；T100 是 19/10、T102 是 23/6），每条都写了为什么——而这份账本身由 G29 对表（说不进 CI 的那几道，needle 不许出现在 workflow 里）。

覆盖率摘要在 CI 中紧邻采集步骤输出，阈值解析逻辑与 G7 一致（默认告警、`COV_ENFORCE=1` 阻断）。

**CI 侧的验收 job（T046，`.github/workflows/ui_gate.yml`）**：G10/G11 此前只在本地跑，于是「验收在中国这台机器上是绿的」——换个人就无从复核。现在两道都上了 CI，各自的选择都有理由：

- **G11 跑 ubuntu**：它是纯文本/文件判据 + bash，没有 GUI 依赖，跑在便宜的那台上。跑之前必须先 `bash scripts/build_web.sh`——`dist/` 是构建产物、不入库，不构建只会红在准备不足而不是交付形态。
- **G10 跑 windows-latest，而不是 ubuntu + playwright**：`ui_story_check.ps1` 用 `System.Net.WebSockets` 直连 CDP，唯一外部依赖是「支持 `--remote-debugging-port` 的 Chromium」和 `Start-Process -WindowStyle`；windows-latest 自带 Edge，本机与 CI 跑同一份脚本、同一族浏览器。换 playwright 等于在 CI 上验另一套实现，绿了也不能说明本地那条路是通的。

两条**环境缺席**都必须写成「预期」而不是「静默跳过」，这是本轮的主线：

| 缺席项 | 表达式 | 判据 |
| --- | --- | --- |
| 桌面打包产物（`desktop-dist/apo/apo.exe`） | `DIST_ARTIFACT_EXPECT=absent` → 打印 `EVIDENCE: cond=expected-absent` | CI 步骤 grep 该行，只接受 `verified` / `expected-absent`；出现 `cond=skipped` 即失败 |
| 本地模型（`localhost:11434`） | `-MaxSkip 2` + `APO_LLM_FORCE_OFFLINE=1` | 跳过数 > 预算即 `exit 4`；CI 上 US-7 的 2 条跳过是既定事实，第 3 条就说明别的东西没验 |

`check_distribution.sh` 的三态（`any` 默认 / `absent` / `present`）与 `DIST_EXE_PATH` 覆盖不是为了配置灵活，而是为了**让「缺席」这条分支可被测**：否则「没产物时仍然通过」这件事永远只能靠读代码相信。取证见 §6.8。

**远端状态核查（T047，`scripts/ci_status.sh`）**：本地门禁回答「这台机器上成立吗」，不回答「远端跑成什么样」。`gh` 失效后这件事长期空白，现在用一条零凭据的命令补上——公共仓库的 Actions 页面内嵌运行结论，job 页面还带步骤级结论：

```bash
bash scripts/ci_status.sh --steps            # 每个 workflow 最近 3 次结论 + 最新一次的失败步骤
bash scripts/ci_status.sh --expect-sha 214b4fa   # 某个提交在远端是什么结论
bash scripts/ci_status.sh --require-green    # 供流水线用：任一 workflow 非 success 即 exit 1
```

退出码三档，不要合并：`0` 全绿；`1` 有非绿；`2` 读不到（网络 / 私有仓库 / 页面结构变了）。**「读不到」既不是绿也不是红**——把它算成 1 会让人以为发现了红，算成 0 就是假绿。它不进门禁：门禁依赖外网的话，断网就等于门禁失灵。


## 6. 反馈闭环：缺陷 → 回归用例 → 门禁

每个缺陷必须走完五步（L7 闭环增值定律）：

1. **记录**：写入 `quality-log.md`，含环境、复现步骤、期望/实际、根因分类。
2. **分级**：阻断 / 严重 / 一般 / 建议，按「影响度 × 概率」排序（风险优先）。
3. **修复**：修实现或修测试，须写明理由——**禁止改测试让它「假绿」**。
4. **回归**：修复必须附带/修正一条测试，使该缺陷永久进入回归集。
5. **复盘**：根因归类（规范漂移 / 断言错误 / 编码误用 / 语义错配），沉淀为门禁或规范条款。

### 6.1 已闭环缺陷（2026-12-07，6 例）

| # | 症状 | 根因分类 | 修复 | 回归 |
| --- | --- | --- | --- | --- |
| 1–4 | `config_test` 4 例查找「任务完成」失败 | 断言错误 | `MsgRole::System` → `Orchestrator`（与实现和其他测试一致） | 4 条黑盒用例 |
| 5 | `old_shape_snapshot` g-8 断言失败 | 编码误用 | 测试旧快照 `human_seq` 用 `Json::string("0")`（Int64 编码为字符串） | 1 条黑盒用例 |
| 6 | 研讨收敛「僵局」断言失败 | 语义错配 | 2 成员每轮记 1 反对、轮末归零，达不到阈值 3 → 基线走 `RoundLimitExceeded`；改断言为真实稳定信号 + 补「未完成」断言 | 1 条黑盒用例 |

附带门禁修复：清理 18 处 `--deny-warn` 警告（未使用包/变量、废弃 API、`member` 保留字），对两处「故意返回 Result 作为判定数据」加 `#warnings("-result_error_return")` 局部豁免并注明理由。

### 6.2 评估报告闭环缺陷（2026-12-07，第五轮）

| # | 症状 | 根因分类 | 修复 | 回归 |
| --- | --- | --- | --- | --- |
| D1 | 吊销凭证后同一 agent 可重注册，注册表在线 / 生命周期 Revoked 状态矛盾（SC-006 绕过） | 安全契约缺失 | 新增 `identity_revoked(identity_code)` 按身份查历史吊销；`cmd_register` 前置拒绝 | `d1_lifecycle_wbtest.mbt` |
| D2-1 | `check_nested_depth` 只在单测调用，生产执行路径不校验嵌套深度 | 契约未接线 | 接入 `Engine::execute_plan` 唯一入口 | `wb_execute_plan_enforces_nested_depth_in_production_path` |

### 6.3 第六轮闭环缺陷（2026-12-14）

| # | 症状 | 根因分类 | 修复 | 回归 |
| --- | --- | --- | --- | --- |
| D2-2 | `validate_message`（防重放）只在单测调用：签名正确、seq 重复的人工指令可再执行一次 | 契约未接线 | 新增消息准入链 `admit_message`，人工通道接入验签 + 会话随机数 + seq 水位 + 时间戳新鲜度 | `wb_human_op_replay_rejected_on_production_path` / `..._stale_timestamp_...` / `..._cross_session_nonce_...` |
| D2-3 | `enforce_suite_policy`（L3/L4 禁止降级）无生产调用点；高风险人工操作仍用 LEGACY 签名 | 契约未接线 | 人工通道改用 HYBRID_1（策略合规），准入链首段执行套件策略判定 | `wb_admission_rejects_legacy_suite_for_high_risk` / `wb_suite_mapping_and_risk_labels` |
| D2-4 | `verify_allowed`（冻结/吊销即拒）只在单测调用：冻结凭证的 Agent 仍会被调度执行 | 契约未接线 | 执行入口 `execute_plan` 增调度准入（递归覆盖子计划），冻结即在调度层拒绝并逐级上报 | `wb_frozen_credential_agent_not_schedulable` / `wb_nested_subplan_credential_blocked` / `wb_frozen_credential_sender_blocked_at_admission` |
| D7 | 凭证生命周期从不落盘：刷新页面后冻结/吊销状态归零，SC-006 仅存活于进程内 | 观测缺失（持久化盲区） | `CredentialLifecycle::snapshot/restore/status_of` + 注册表快照新增 `credentials`（Optional，旧快照兼容） | `wb_credential_state_survives_restore` / `wb_legacy_snapshot_without_credentials_still_schedulable` |
| D5 | `/audit 1.9` 截断为 1、`/audit 1e20` 溢出后照跑（参数守卫只判符号不判类型） | 规范—实现偏差 | `parse_limit` 改逐字符严格整数解析（含 Int32 上限） | `usage_guard_audit_rejects_non_integer_limit` |

**D7 的发现方式**：它不是读代码读出来的，而是接 `verify_allowed` 时被回归用例逼出来的——准入链一上线，`interrupted_task_marked_retryable_after_restore` 立刻变红，因为恢复后的引擎没有凭证档案。这就是「接线的价值」：契约一旦进入真实路径，路径上的存量缺陷会被立刻照亮。

**仍未接线**：`enforce_audit_suite` 目前没有真实判定点（归档套件在 `Engine::new` 静态创建，套件标识无处输入），需要等审计套件协商/导入路径出现后再接；`D6` 降级链「不中断但不交付」属规范空白，需先补 SC-008 定义。

### 6.4 第七轮：三点对齐审计（2026-12-14）

| # | 症状 | 根因分类 | 处理 | 证据 |
| --- | --- | --- | --- | --- |
| T-1 | 38 条 FR/SC 中 20 条无法从代码或用例定位（首跑：closed 16 / untested 8 / orphaned 3 / missing 9） | 可追溯性缺失（非实现缺失） | 新增 `trace_matrix.sh` 体检 + 锚点回补 24 处；US-9 四条显式白名单 | `_build/trace-matrix.txt`，closed=34 / pending=4 |
| T-2 | `MsgType` 注释标注「十种（FR-018）」，FR-018 实为公共报文字段 | 标注错位 | 改为 FR-019（消息类型）；报文结构继续锚 FR-018 | `types.mbt` |
| T-3 | `enforce_audit_suite` 无真实判定点（最后一个 D2 契约） | 契约未接线 | 判定点落在「从存储恢复审计链」：快照套件声明必须 ARCHIVE，否则拒绝恢复并告警；旧快照无字段按 ARCHIVE 兼容 | `wb_audit_snapshot_with_non_archive_suite_rejected` |

**结论**：missing 的 9 条里没有一条是「需求没做」，全部是锚点缺失——这本身就是一个观察：团队做了功能、写了用例，但没有把「谁守哪条需求」写下来，于是覆盖率再高也无法回答「这 38 条要求是否都有人管」。

**取证纪律**：评估报告基于 18:41 冻结快照，其「凭证号必然复用 / CI 从未跑 / 6 处 warning」三条已被当前仓库证伪（凭证按 agent_id+now_ms 派生、CI 已接通、warning 清零）。每条结论均用当前代码/探针复核后才采纳，不照搬旧证据。

**D2 剩余三处**（`validate_message` / `enforce_suite_policy` / `verify_allowed`）已于第六轮接线（见 §6.3）；`enforce_audit_suite` 已在第七轮接线（见 §6.4 T-3）。

### 6.5 第八轮：示例 Agent 落地带出的观测缺陷（2026-12-14）

| # | 症状 | 根因分类 | 处理 | 证据 |
| --- | --- | --- | --- | --- |
| D8 | 研讨持续异议时，`/approve` 提示里显示 `walkzzz/apo/core/types.CollabError.RoundLimitExceeded`：系统上报了，但上报内容对人无意义 | 观测层失效（L2）：错误文案取 `Error.to_string()`，把枚举路径当消息；且被旧用例固化为「告警包含 RoundLimitExceeded」 | 把 `session.speak` 的失败收敛为带类型的 `Result[Unit, CollabError]`，按变体翻译成「达到轮次上限 N 未收敛」/「发言失败：…」；旧用例断言改为「包含达到轮次上限 且 不含 CollabError」 | `demo_conflict_mode_escalates_when_discussion_does_not_converge`、`llm_convergence_false_keeps_baseline_deadlock` |

**D8 的意义**：这是「用例把缺陷写成标准」的典型样本。断言写成「提示里包含 `RoundLimitExceeded`」，测试是绿的、门禁是绿的，但用户看到的是一串类型路径。三点对齐门禁能守住「这条需求有人认领」，守不住「认领的方式对人友好」——后者只能靠断言口径（断言用户可见结论，而不是内部符号名）。

### 6.6 第九轮：本地模型接入的兼容性缺陷（2026-12-14）

| # | 症状 | 根因分类 | 处理 | 证据 |
| --- | --- | --- | --- | --- |
| D9 | 接本机 Ollama（qwen3:8b）时接口返回 200、token 正常增长，但 `message.content` 恒为空：全部输出落在 `message.reasoning`，适配器判「content 非合法 JSON」，用户看不出是「模型还在思考」 | 兼容性缺陷（协议层假设：content 必有答案） | ① 本地适配器请求体加 `reasoning_effort:"none"`（远程 OpenAI 不加，非推理模型会拒绝该参数）；② 空 content 按是否带 `reasoning` 分两种可执行文案 | `ollama_adapter_disables_thinking_reasoning_effort`、`empty_content_from_thinking_model_reports_actionable_cause` |

**D9 的取证方式**：不是读文档得出的，是在本机跑出来的——同一提示两次实测（17.3s / 18.2s）都是 `content=""` + `finish_reason=length` + `reasoning` 长文；随后对照 `think:false`（7.9s）与 `reasoning_effort:"none"`（3.9s）均能拿到「你好」，选后者因为它是 OpenAI 兼容层字段，可随请求体走同一条通道。

**为什么单独写探测脚本**：`scripts/ollama_probe.sh` 刻意复制 `chat_json` 的真实字段集（含 `response_format`、`reasoning_effort`），并断言 content 非空。若脚本只发最简请求体，会得到 200 并误判「可用」——**探测必须复用生产请求，否则测的是另一条路径**。该脚本依赖本机服务与模型，不进 CI、不进质量门禁。

### 6.7 第十一轮：装配入口后浏览器推翻的两处假绿（2026-12-14）

| # | 症状 | 根因分类 | 处理 | 证据 |
| --- | --- | --- | --- | --- |
| D11 | 浏览器里提交任务，网络面板显示 `POST /v1/chat/completions 200`，但受理提示永远是「LLM 不可用，已自动降级：规则降级适配器」——功能全在、LLM 能力全丢 | FFI 返回值契约缺陷（`(Bool, String)` 元组在 JS 宿主解构为 `undefined`，被当 `false`） | extern 改单字符串协议 `"1\n"+响应体` / `"0\n"+原因`，失败原因原样进 `LlmError::Unreachable`；控制台保留失败原因便于取证 | 控制台 `响应=undefined` → 修复后提示变为「LLM 解析：本地 Ollama（qwen3:8b）」 |
| D10 | LLM 真生效后，模型自造能力标签（方案设计/技术分析/文档编写），注册表里是「撰写技术方案/撰写评审文档」，边界判「暂无在线 Agent」，任务被拒 | 语义契约缺陷（模型词汇表 ≠ 注册表词汇表） | ① `LlmAdapter::parse_task_with_vocab`：把注册表能力词表写进提示词，要求逐项从中选择；② 仍越界时规则分解兜底重试，命中即执行并如实声明回退 | `wb_parse_task_with_vocab_injects_registry_vocabulary`、`llm_vocab_miss_falls_back_to_rule_breakdown`、`llm_vocab_hit_runs_without_fallback_note` |
| D6 | 边界拒绝（空注册表/能力缺口）后根任务停在 INIT，任务树里持续堆积"无状态任务" | 规范空白 + 实现遗漏（SC-008 未定义拒绝是否收终态） | 先补 spec.md Edge（拒绝须收 ABORTED 并记 `TASK_REJECT`），再在拒绝路径迁移状态 + 发 `TaskStatusChanged`/`AuditAppended` | `/task task-21` 实测「[已中止]」；2 例回归断言改为 3 事件形态 |

**这两处为什么门禁拦不住**：D11 在类型层完全合法（MoonBit 声明元组、JS 返回数组），失败被"悲观默认值"吃掉了，`moon check` 与单测都看不到 JS 桥接；D10 更不属于任何单层——适配器返回的是合法 JSON、编排层收到的也是合法能力标签，错的是**两套词汇表之间没有约定**。两者都只在"真实浏览器 + 真实模型 + 真实注册表"三件同时在场的环境里显形，这正是 T026 装配入口的价值：它把分散正确的模块拼成一个**可能整体错误**的系统。

**取证顺序（避免假绿的做法）**：先看 UI 文案（发现"已自动降级"）→ 再看网络（200，排除网络）→ 打开控制台日志（拿到 `undefined`）→ 改协议重编重跑（提示变「LLM 解析」）→ 发现"能力缺口" → 复现一次裸 curl/页面 fetch（模型确实返回自造标签）→ 才动代码。全程没有靠猜测改实现。

### 6.8 第二十八轮：把「验收只在这台机器上」这件事本身当缺陷（2026-12-15）

这一轮的触发点不是产品坏了，而是**证据的生产地太窄**：G10/G11 都只在本地跑，任何人拿到仓库都复现不出「38 条 FR/SC 全闭环」这句话。

| # | 症状 | 根因分类 | 处理 | 证据 |
| --- | --- | --- | --- | --- |
| D38 | `quality_gate.sh` 在 G11 之后孤零零留着一句 `# G10 单独成函数…`——它原本属于 G10 函数块，上一轮删重复块时被留在原地，读代码的人会以为 G11 是「能单独调用的 G10」 | 编辑残渣（D37 修复时的删除边界错位） | 删掉悬空注释；顺带清掉 `tasks.md` 里 T045/T046 段落尾部误入的两个孤立 `'` | `bash -n` 通过；门禁输出里 G11 段不再夹带 G10 的说明 |
| D39 | G10 离线时打印「通过 14 / 16（跳过 2）」后仍 `exit 0`；跳过 2 条与跳过 5 条的门禁结果完全一样，只有一行会被日志淹没的 warn | 观测口径缺陷（把「诚实跳过」当成了终点，没给跳过定上限） | 新增 `-MaxSkip`（默认 `-1` 不限制=人工探索；门禁与 CI 传 `2`），超支 `exit 4`；`Show-Results` 记下本次计数供判定 | `APO_LLM_FORCE_OFFLINE=1 -All -MaxSkip 1` → `通过 14 / 16` + `✗ 跳过 2 条 > 预算 1 条` + `exit=4`；同命令 `-MaxSkip 2` → `跳过预算 2 条，实际 2 条——未超支` + `exit=0`（`_build/ui-skipbudget-1.log` / `-2.log`） |
| D40 | G11 的「条件检缺席」与本机「条件检已校验」在输出上只差一个 `-`/`✓`，CI 无法据此判定「缺席是否被预期」 | 证据可判定性不足（人读得懂，机器读不出） | 加 `DIST_ARTIFACT_EXPECT`（`any`/`absent`/`present`）与固定输出 `EVIDENCE: cond=verified\|expected-absent\|skipped`；CI 步骤断言只接受前两者 | 五态实测：`verified` / `expected-absent` / `skipped` / `present+缺席→exit 1` / 非法值 `→exit 1` |

**为什么 D39 值得单列**：它和 D36 是同一类病的两面。D36 是「诚实记录被指标误伤」，D39 是「诚实记录被指标放行」——前者的错是断链，后者的错是**没有上限的宽容**。跳过本身不是错，能跳多少条却没个数才是。

### 6.9 第二十九轮：远端从来没有绿过（2026-12-15）

去问「远端跑成什么样」，得到的不是一个失败的步骤，而是一条长期的空白：

| # | 症状 | 根因分类 | 处理 | 证据 |
| --- | --- | --- | --- | --- |
| D41 | `pages-deploy`、`stable_check`、`ui_gate` 三个 workflow **从第 1 次运行起全红**（8/8、8/8、1/1），项目侧连续二十四轮本机全绿、无人知情；报告里的「38 条全闭环」被读成「远端也过了」 | 观测缺失（不是实现缺陷）：本地门禁全绿 → 默认远端一致；`gh` token 失效后没有任何替代核对手段，于是「没法核」被当成「应该没问题」 | 新增 `scripts/ci_status.sh`：零凭据读公开的 Actions 页面，结论落到**步骤级**，退出码分 `0/1/2` 三档；把「远端状态」列进每轮质量日志的状态向量 | `_build/ci-status.log`、`_build/ci-status-steps.log` |
| D42 | 刚推送的那次运行还在 `queued`，`state` 里只有 `status`、没有 `conclusion`，脚本按 `state["conclusion"]` 取值直接 `KeyError` + traceback，退出码变成 1 | 契约假设过强：把「运行结束」当成了必然（与 D40 同类——机器读不出的形态被当成了正常形态） | 改 `state.get("conclusion", "")`；进行中显式显示为 `…` 并仍计入「非 success」 | 修复后复跑：`stable_check.yml … #9 queued`，仍 `exit 1`（进行中不等于绿），不再崩 |

失败步骤（第 8 次运行，提交 `214b4fa`）：

| workflow | job | 失败步骤 |
| --- | --- | --- |
| pages-deploy | build js bundle | step 4 `Build web bundle (single source with local)` |
| stable_check | check（ubuntu / macos / windows 三个） | `moon test (four targets)` |
| stable_check | coverage | `moon test --enable-coverage` |
| ui_gate | distribution + ui-stories | step 4 `build web bundle`（两平台同时） |

**共同的形状**：`moon check` 过、`moon test` 与 `moon build` 挂，三个平台一致——像工具链/构建前提的问题，不像平台依赖。头号嫌疑是 CI 用 `setup-moonbit@latest`（比本地的 `0.1.20261126` 新约三周）。但**这是嫌疑不是结论**：原因文本要登录才读得到（`/commit/<sha>/checks/<job>/logs/<n>` 对未登录返回 404），已请求用户接管 `gh auth login`，用户选择跳过，因此 T048 把它留到下一轮。

**为什么这条比一个功能缺陷更严重**：功能缺陷最多少一个能力，观测缺失会让**所有**结论失去前提。远端红了 8 次没人知道，说明「门禁全绿」这句话此前一直有一个没写出来的定语——「在我这台机器上」。

### 6.10 第三十轮：红在依赖图太长，不在代码不对（2026-12-15）

上一轮只到步骤名。这一轮不去要日志，而是**在本机把 runner 重造一遍**：WSL Ubuntu 24.04 + 同一条官方 install 脚本（得到 `moon 0.1.20261207`，比本地新，正好是 `latest` 的样子）+ 干净 clone（无 `.mooncakes`、无 CEF）。凡是能在这个环境重复出来的红，就不必等 CI 日志。

| # | 症状 | 根因分类 | 处理 | 证据 |
| --- | --- | --- | --- | --- |
| D43 | 干净检出上 `moon build` **0.004–0.006 秒**就失败：`Failed to resolve the module dependency graph`，四条依赖全部 `module was not found in the registry`；对应 `pages-deploy` 的 build 步骤与 `ui_gate` 两个 job 的 build 步骤 | 隐含前提：`build_web.sh` 假设 `.mooncakes/` 已预热。本机一直有（2125 文件/24MB），runner 永远没有。且 `moon check`/`moon test` **只吃本地 registry 缓存**，`moon build` 连缓存都没有——所以「check 过、build 挂」不是两个问题 | `build_web.sh` 补前置：缺 `.mooncakes` 时先 `moon update`，失败时明说「runner 到 registry 不通」，不让 0.006 s 的解析错冒充构建错 | `_build/probe-nodeps.err` |
| D44 | `moon test --target all` 三平台全红：`include/capi/cef_browser_capi.h: No such file or directory`（来自 `moonbit-community/proton` 的 C FFI）；`moon test --enable-coverage` 同因（默认 native） | 依赖图太长：`desktop/app/moon.pkg` 是全模块**唯一** import proton 的包，其 native 后端要 CEF；`--target all` 会连带编译它。所以本机四目标全绿、runner 全红，差的是一个 CEF，不是一行代码 | 新增 `scripts/ci_test_targets.sh`：基线四目标 check + js/wasm/wasm-gc 的 debug/release + **native 按包限定**（包列表由 `moon.pkg` 的 `supported_targets` 推导，排除 `desktop/app` 与 4 个 js-only 包） | 干净检出 8 段全过，js 257/257、其余 245/245，1m01s |
| D45 | 包名写错时 `moon test` 只打 `Warning: package ... not found`，报 `Total tests: 0`，**退出码 0** | 判据缺失：把「没跑到」当成了「跑过了」——本项目最老的坑，这次在脚本自己身上出现 | `ci_test_targets.sh` 解析 `Total tests:` 并断言 >0、且不低于下限；0 条按失败处理 | 修脚本过程中实测踩到 |

**逐目标基线（干净检出，无 CEF）**：

| 命令 | 结果 |
| --- | --- |
| `moon check --target all` | ✓ 239 tasks（check 不编 C） |
| `moon test --target js` | ✓ 257/257 |
| `moon test --target wasm` / `wasm-gc` | ✓ 245/245 / 245/245 |
| `moon test --target native` | ✗ CEF 头文件缺失 |
| `moon test --target native -p core/engine` | ✓ 80/80（**按包限定即可绕开**） |

**为什么不用「CI 只跑 js」这条更省事的路**：那会让 native 目标在 CI 上彻底消失，245 条用例变成 257→257 的假象。按包限定不缩用例——`desktop/app` 目前 **0 条用例**，排除它减的只是「能不能编」，不是「测了多少」。

**诚实边界**：① `desktop/app` 的 native 编译在 runner 上仍不被覆盖（需要 CEF 头文件），只由本地 G4 与 G11 的桌面产物覆盖；② `moon update` 需要访问 `https://mooncakes.io`，本轮验证时该站出现过 133 s 超时，冷缓存 + 真联网只在本轮早前成功过一次（13.5 s），断网期间用拷入本机 `.mooncakes` 模拟已解析状态；③ 本轮没看到远端变绿，修复效果要等推送后的新 run。

**同轮补记（打通无凭据 annotation 通道后拿到的另外三条）**：日志正文对未登录 404，但 job 页的 `<job-annotations>` **公开可读**。给测试脚本加 `::error::` / `::notice::` 与 `$GITHUB_STEP_SUMMARY` 双写，再配 `_build/probe_ann.py`，就能在不登录的情况下拿到失败原文。

| # | 症状（CI 原文） | 根因分类 | 处理 |
| --- | --- | --- | --- |
| D46 | `Package gtk+-3.0 was not found in the pkg-config search path` / `Package 'x11' not found` / `Failed to run prebuild script for module moonbit-community/proton` | **prebuild 属于模块层，不看 `-p`**：只要目标含 native，proton 的 `build.mbtx` 就会跑，要 GUI 开发库。所以「按包排除 `desktop/app` 就够」是错的。本机 WSL 能跑 native，只是因为那里恰好装了 gtk+-3.0 与 x11 | CI 的 `auto` 模式不跑 native（四目标 check + js/wasm/wasm-gc 的 debug/release）；native 全量归本地 G4，按包限定留 `--local-native`；脚本结尾把「未跑 native」打印成判定的一部分 |
| D47 | macOS job 无 annotation，包列表为空 → 脚本按设计 `exit 1` | BSD 的 `find` **不认 `-not`**，同一行在 GNU find 上正常 | 改用 `git ls-files '*/moon.pkg' 'moon.pkg'`：跨平台一致，天然不含 `.mooncakes/.repos/_build` |
| D48 | `moon coverage analyze` → `Process completed with exit code 255`；`覆盖率 86.9% 低于告警线 90%` | `analyze` 只认 native trace（js 下 `error: no coverage runtime data`），`--target js` 不是合法参数；js 口径分母 2766（多 4 个 js-only 包）→ 86.9%，与 native 的 93.1%（2657）不是一个口径 | CI 删掉 analyze 步骤（未覆盖清单只由本机 G7 出，用 `::notice::` 声明）；告警线改 **85**（js 口径基线 86.9%） |

**两个覆盖率口径必须分开读**：

| 口径 | 命令 | 基线 | 告警线 | 归属 |
| --- | --- | --- | --- | --- |
| native | `moon test --enable-coverage`（默认）+ `moon coverage analyze` | `assets/coverage-baseline.json`（93.08% = 2489/2674） | 90%（只观测） | 本机 G7 + G27 棘轮；**只有它能出未覆盖行清单** |
| js | `moon test --enable-coverage --target js` | `assets/coverage-baseline-js.json`（86.33% = 2501/2897） | 无（硬线已由棘轮取代） | CI coverage job，跑的是**同一把尺子** |

两者分母不同（js 多 4 个 js-only 包，其代码大量是浏览器/DOM 胶水），**禁止互相引用**：拿 90% 去卡 js 会永久告警，拿 js 那份基线去说本机「退步」同样是误读。T099 之前这里各写着一个会腐烂的读数（`93.1%（2469/2657）` / `86.9%（2404/2766）`），而真实值早已是 `93.08%（2489/2674）` / `86.33%（2501/2897）`——现在两边的数都只从基线文件来，G28 判它们自洽。

**远端演进**：`ui_gate` 连续五次 success（#11 `894dd6b` 首次，1m52s）；三平台 `moon test (CI-safe targets)` 全过（#13 `643230d`）；coverage 按 D48 修正（#14 `ade29c9`）。**唯一未解**：`pages-deploy` 的 `Deploy` 步骤要仓库 Settings → Pages 把 Source 设为「GitHub Actions」，属用户侧设置，脚本与凭据都改不了。

**再补一条（D49，改进程暴露的问题）**：#15 起 macOS 又红，但只报 `Process completed with exit code 1`。原因是 `annotate_error` 用 `tr '\n' '\001'` + `sed 's/\001/%0A/g'` 把多行压成一行，而 **BSD sed 不认八进制转义**——macOS 上任何真实失败都会在「报错误」这一步再挂一次，把原因吞掉（GNU sed 认识 `\001`，所以只有 macOS 中招）。修法是 `tr` + `awk`（`ORS` 拼 `%0A`）+ `ERR` trap 兜底；**修完仍只报通用退出码**，于是 step 改成 `bash -x` 留 trace、失败时把 `tail -10` 逐行打成 `::error::`。

| # | 症状 | 根因分类 | 处理 | 状态 |
| --- | --- | --- | --- | --- |
| D49 | macOS job 的 `moon test` 步骤 exit 1，annotation 里没有我们自己的 `::error::` | 上报通道在 BSD sed 上二次失败，把真实原因吃掉 | 转义改 `tr`+`awk`；加 `ERR` trap；step 用 `bash -x` 留 trace 并逐行转 annotation | 通道已修；**macOS 的具体失败原因仍未拿到**（该失败不经过带注解的路径），等带 trace 的新 run |

这条值得单独记，因为它不是产品缺陷，而是**取证工具自身的缺陷**：一个会吞掉错误的错误上报器，比没有上报器更危险——它让人以为「已经查过了」。

### 6.11 第三十一轮：测试全过了，脚本还是退出 1（2026-12-15）

macOS 的 `moon test` 一直 exit 1，annotation 里只有通用退出码。加了 `bash -x` 留 trace 之后（#19）终于看到：**第一次 js 测试 257/257 全过**（`[ 257 -lt 250 ]`、`[ 0 -gt 0 ]` 全为假），随后脚本静默退出，既没走 `fail()`，也没触发 `ERR` trap。

| # | 症状 | 根因分类 | 处理 | 验证 |
| --- | --- | --- | --- | --- |
| D51 | macOS 上第一次测试通过后脚本静默 exit 1，不出任何注解 | ~~**`set -e` 的隐式退出**~~ → **已撤回**，真因是 D55（见 6.12）：bash 3.2 把紧跟 `$var` 的多字节字符首字节并进变量名，`set -u` 下 unbound 退出 | 去掉 `-e`（保留 `-u` 与 `pipefail`）；`run_tests` 显式取 `out`/`rc`；`total`/`failed` 用 `case` 断言纯数字；主流程显式 `exit 0`（改动无害，保留，但**它不解释现象**） | 负向：下限改 9999 → `::error::` 单行、`rc=1`、summary 落盘；正向：12 段全过 `rc=0`。**注意：这些验证成立，但去掉 `-e` 后 macOS 现象照旧，故它不是根因** |

中途有一个必须记下来的误判：trace 里出现 `+ Total tests: 257, passed: 257, failed: 0.`，看着像「字符串被当命令执行」。本机 `bash -x` 复跑同一脚本后确认，那是 `out=$(...)` **赋值内容的末行**（bash 打印多行赋值时续行没有 `+` 前缀，annotation 单行化后更看不出来）。**先验证再下结论，省掉了一整轮错误修复。**

**平台侧与门禁必须分开读**（#18 / #20 的教训）：

| 现象（原文） | 归类 | 为什么不能当门禁 |
| --- | --- | --- |
| `Internal server error. Correlation ID: 46ca28a0-…`（同一 run 的 5 个 job 共用） | 平台侧故障 | 它出现在 job 层，不经任何 `run:` 步骤，改代码无用 |
| `The job was not acquired by Runner of type hosted` | 平台侧容量 | 官方同页明写 macOS arm64 会排队；机器没给到 ≠ 断言失败 |
| 同一时刻 `ui_gate` success | 交叉证据 | 说明不是全局故障，而是特定 job 拿不到机器 |

把它读成红，会让人去改本来没坏的代码；读成绿，门禁就失去意义。所以它要**单独归类并说清楚**——这件事不能只写在文档里，判定工具自己得会分：

| 退出码 | 含义 | 判定依据 |
| --- | --- | --- |
| 0 | 全部 success | — |
| 1 | **门禁失败** | 至少一个 job 有 step 级失败 |
| 2 | 证据不足 | 页面读不到，或「不是 success 且归因也读不到」 |
| 3 | **红在平台侧** | 没有任何 step 级失败，且至少一个 job 的公开 annotation 命中平台文案 |

**退出码 3 还要再分三种（T064，否则「平台侧」这三个字会把处置带偏）**：

| kind | 判据 | 处置方向 | 真实样本 |
| --- | --- | --- | --- |
| `server-all` | 带注解的 job 数 **≥ run 的 job 总数**，且有 `internal-server-error` | 等平台恢复后用**同一提交**重跑；与 runner 标签、矩阵无关 | #39 / #40 / #55 / #56，四次都是 6/6 |
| `capacity` | 只有部分 job 带 `capacity` / `runner-not-acquired` | 换标签或把该 job 降级为非阻塞（T051 ①②） | 尚无真实样本，只有自检 fixture |
| `server-part` | 部分 job 报 `internal-server-error`、无容量注解 | 重跑那些 job；反复复现再查机器 | 尚无真实样本 |

这里推翻了 T051 的一个长期假设：**这个仓库至今没有一次真正的 runner 容量不足**。#21 / #39 / #40 / #55 / #56 全是 6/6 个 job 一起 `Internal server error`——`check (ubuntu-latest)`、`check (windows-latest)`、`escape-watch`、`traceability`、`coverage` 全挂，只有 `check (macos-latest)` 顺带带一个 `capacity` 注解。把那种形态读成「macOS arm64 拿不到机器」，下一步就是换 `macos-15-intel` 或降级 macOS job，而这两件事都治不了它。

**归因必须打出 job 名（D73）**：在那之前输出里只有 `job 153496344952` 这样的数字 id，而「挂在哪台机器上」正是区分 `server-all` 与 `capacity` 的唯一线索——读不出来，判据就没法被任何人复核。job 名不在 job 页（它的 `<title>` 只有提交信息），要从 **run 页的 job 卡片**里配：`data-job-id="…"` 后跟指向 `/job/<数字>` 的 `<a>`，矩阵 job 的名字则藏在 step 链接的 `<strong>check (ubuntu-latest)</strong>` 里，所以两路正则都要抓（只抓一路时实测非矩阵 3 个能配到、矩阵 3 个配不到）。

`#21` 是第一个真实样本：`stable_check` 的 6 个 job 全是 `internal-server-error`（其中一个还带 `runner-not-acquired` 与 `capacity`）→ 归平台；`pages-deploy` 的 `job 152653214987 · step Deploy: 2（failure）`→ 门禁红；判定「1 个门禁失败（退出码 1）」。同一份证据，过去只能说「2 个红」，现在能说清哪个是平台的、哪个是我们的。

顺带修了两个同源毛病：`except` 原本只列了 `URLError`/`HTTPError`，实测被 RST 时抛 `ConnectionResetError` 会打 traceback（把「读不到 → 退出码 2」的设计丢掉），现在兜住所有异常；「归因读不到」原本被算成门禁红，等于**把不可读判成红**，现在单列 `unknown` 走退出码 2。

**再补两条（#23–#25，机器终于给到之后的第二个死法）**：

| # | 症状 | 根因 | 处理 |
| --- | --- | --- | --- |
| D52 | 脚本调了 `fail()`，远端只见 workflow 自己那行 rc 诊断，失败正文消失 | `annotate_error` 的 `${msg:0:3000}` 是**字节切片**：moon 输出含中文，切成非法 UTF-8 后 **GitHub 静默丢弃整条 annotation**（bash 5 上输出短于 3000 字节，所以 Linux/Windows 从没暴露） | 去掉 bash 层截断；取样改为「失败用例行（前 6）+ 末 8 行」 |
| D53 | #24 的 trace 停在 `+ failed=0`：257 条刚全过，下一条 `if` 的 trace 都没出现，进程就没了 | 不是判定退出（会走 `fail()`）、不是超时（1m42s），更像**进程被杀** | 每段完成打 `::notice::ok …`，把「最后完成的是哪一段」变成公开事实 |

**D52 与 D49 同源**：一次是上报通道自己出错，一次是上报通道把消息弄成非法编码；两次都表现为「脚本报了错，远端什么都没看见」。**取证链路本身必须被取证**——它的失败会伪装成「没有问题」。

`#23` 的 174 行日志同时证明脚本不再静默退出在「赋值之后」，而是走到 `run_tests` 内部并解析出 257 条。当时把它记成「D51 修复起效」，后来（6.12）确认：这段变化只说明退出点换了位置，D51 与 D53 都不是根因，真正的断点是 `$total（` 与 `$TARGETS；`。

**第三十三轮：把「某处死了」改成「这一段死了」**

D53 需要的答案是「最后完成的是哪一段」，而它可以由结构直接给出，不必先读日志：

- `scripts/ci_step_wrapper.sh`（新增）：把「`bash -x` 落盘 + 失败翻译成证据 + 成功打 `::notice::step 结束 …`」抽成一层，三段共用一份，避免三份分叉。失败分支新增 **trace 末尾最后 3 条 `+` 行**——#24 的 trace 停在 `+ failed=0`，说明下一条语句还没开始，打出最后几条 `+` 行就能从「某处」缩到「这一条之后」。
- `ci_test_targets.sh`：新增 `--targets <list>` 与 `--no-check`，参数解析改成 while 循环，未知目标解析阶段 `exit 2`。
- `stable_check.yml`：Darwin 拆成 `moon test (js)` 与 `moon test (wasm / wasm-gc)` 两个 step（均 `--no-check`，check 由 workflow 里独立 step 负责）；ubuntu/windows 保持一次跑完。

**负向取证**：假脚本「打两行 → `sleep 1` → `kill -TERM $$`」复现「进程被收走、判定没跑」，annotation 为 `::notice::step 结束 … rc=143` + `::error::…退出码 143` + `::error::trace 末尾 + kill -TERM 843`——**「最后一条命令」成了可读证据**。

**D54（负向取证顺带发现）**：`LANG` 未设时 bash 把 `echo 中文` 的 trace 打成 `$'\230\230…'` 八进制转义。不让判定出错（仍是合法 ASCII），但在「只剩 trace 可看」时等于把唯一证据变成天书。处置：wrapper 仅在 `LANG`/`LC_ALL` 都未设时兜底 `LANG=C.UTF-8`。

**自己引入又自己修掉的回归**：check 段一度改成遍历 `$TARGETS`，`--targets js` 下**native 的静态检查被静默丢掉**——而 native check 是「不跑 native 测试」时唯一还留在 CI 里的 native 信号。本机日志 `✓ check 通过（js wasm wasm-gc）` 抓到了它。现固定四目标，不随 `--targets` 收缩。

**6.12 D55：macOS 的「静默消失」是 bash 3.2 读串了变量名**

`#29` 的注解带出了决定性一行：

```
scripts/ci_test_targets.sh: line 308: TARGETS: unbound variable
```

line 308 是 `step "测试（$TARGETS；…）"`。**bash 3.2 在 `$var` 紧跟多字节字符时，会把多字节字符的首字节并进变量名**，`set -u` 下报 unbound variable 并立刻退出（rc=1，不经过任何判定，ERR trap 也不触发）。只在 macOS 暴露，因为那是 bash 3.2.57；Linux/Windows/本机都是 bash 5。

这个缺陷一次解释掉整串现象：#19 的 `$total（`（js 257/257 全过之后那一句 echo）、#24 的 trace 停在 `+ failed=0`（同一句的下一条）、#28 的 check 之后 2 秒退出、#29 的 308 行。

**前两次归因都要撤回**：D51（`set -e`）与 D53（进程被杀）。判据很简单——修复之后现象没变，就不是根因。D51 的改动（去掉 `-e`）无害可以留，但它不解释任何事。

**修复**：`scripts/**.sh` 里 28 处 `$var` / `$1` / `$*` 紧跟非 ASCII 字符处全部改为 `${var}`。其中 `scripts/proton/package.sh` 的一处只有递归扫描才发现——只 glob `scripts/*.sh` 会漏。

**门禁 G12（`scripts/check_multibyte_var.sh`）**：静态扫描「多字节字符紧邻变量展开」。这道检查的意义在于：该缺陷在 bash 5 上**永远绿**，本地跑一万遍也发现不了，只能靠静态检查代劳。正负向都验过（干净 0 处 / 造一个坏文件 exit 1）。

G12 自己也在同一轮踩了坑：`#30` 里它在 macOS 上 `exit 1` 却零输出——正是它要防的「静默退出」发生在自己身上。处置：捕获 python 的 stdout+stderr 一起打印、异常走 traceback，并把该 step 限定在 Linux（脚本是同一份，跑一遍就够）。当时记为「已知未解」，原因在 6.13 查明。

**验绿**：`#31`（`e42a199`）与 `#32`（`d191dbb`）连续两次整体 SUCCESS。`#32` 的 macOS job 上，`moon test (js)` 与 `moon test (wasm / wasm-gc)` 分别 `rc=0 耗时=16s` 与 `rc=0 耗时=18s`，用例数 257×2 / 245×2 / 245×2，环境 `Darwin 25.6.0 arm64；bash 3.2.57`。对照 `#29` 同机「1 秒内退出 + `TARGETS: unbound variable`」，即为判决性证据。

**6.13 D56：门禁自己在 macOS 静默退出，因为 `python` 是 2.7**

去掉 G12 step 的 `runner.os == 'Linux'` 让三平台都跑之后，`#34` 红了。macOS job 的注解原文里有：

```
multibyte-var guard (bash 3.2 hazard)  return codecs.charmap_encode(input,self.errors,encoding_table)[0]
```

`codecs.charmap_encode` 是 **Python 2** 的 ascii 编码器。**GitHub 的 macOS runner 上 `python` 是 Python 2.7**，stdout 编码为 ASCII，脚本里任何一个中文 `print` 都会抛 `UnicodeEncodeError` 并以 1 退出。本机与 Linux 的 `python` 是 3，stdout 是 UTF-8，所以从来不会出现。

| 层 | 事实 |
| --- | --- |
| 直接原因 | Python 2.7 + ASCII stdout，打印中文抛 `UnicodeEncodeError` → exit 1 |
| 为什么刺眼 | 一道**防「静默退出」**的门禁，自己静默退出了 1；#30 那次「exit 1 却零输出」也是它 |
| 通用教训 | **`python` 与 `python3` 在 macOS 上是两件不同的事**，写跨平台脚本时不能只判「有没有 python」 |

**修复**：`check_multibyte_var.sh` 只接受 `python3`；遇到 `python` 时用 `python -c 'import sys; sys.stdout.write(str(sys.version_info[0]))'` 验版本是 3 才用（这一行本身不能用 `print`，否则同样的崩法）；两者都没有则打印三条理由 + `::notice::G12 跳过` 并 `exit 0`——**明确跳过，不是静默失败**。workflow 该 step 恢复 `runner.os == 'Linux'`，注释写明三条理由。

**为什么不是「三平台都跑更保险」**：这道检查看的是一份静态文本，三个平台读的是同一份文件；铺到三平台得到的不是更多信息，而是更多失败面。能跑的地方跑、跑不了的地方说清为什么，比「哪里都跑」更接近有效。

**验绿**：`#35`（`fbd83ec`）整体 SUCCESS，6 个 job 全绿——Windows 四目标 check + js 257 / wasm 245 / wasm-gc 245（debug 与 release 各一遍）；macOS `moon test (js) rc=0 耗时=13s`、`moon test (wasm / wasm-gc) rc=0 耗时=14s`；Ubuntu coverage 走 notice。这是连续第三次整体绿（`#31`、`#32`、`#35`），中间只夹了一次由自己加的检查引起的红。

**6.14 T049：native 第一次进 CI——把「这台机器能跑」变成「哪台机器都能跑」**

过去三轮对「CI 跑不了 native」的处理都是**绕**：`-p` 按包限定、auto 模式不跑 native、把「未跑 native」打印成判定的一部分。都对，但都只是把问题标注清楚。这一轮换了角度：**不是让 native 穿过 proton，而是让 proton 不在这条路上**。

| 实验 | 结果 |
| --- | --- |
| 往 `desktop/app/main.mbt` 注入语法错，跑主模块 `moon check --target native` | 报 `desktop/app/main.mbt:34` → 它在编译面里 |
| 新建 `desktop/moon.mod` 后重复上一步 | `Finished. moon: no work to do` → **模块边界是硬的** |

**做法**：桌面壳拆成 `walkzzz/apo-desktop`（`desktop/moon.mod`），主模块 `moon.mod` 去掉 proton，依赖只剩 `mooncry` / `moonrand` / `rabbita`。

**判据（比「我这台能跑」硬）**：干净 clone 里 `rm -rf .mooncakes _build` 后跑 `moon check --target native --deny-warn`，46 个任务完成，`.mooncakes/moonbit-community/` 下只有 `rabbita`，`grep -c proton` 为 **0**。不是「这次碰巧不需要」，而是**依赖图里根本没有它**。

> 本想用 WSL 做「拆分前红 / 拆分后绿」的对照，但 WSL 恰好装过 gtk 与 x11 的 pkg-config，拆分前也是绿的——**这个对照不成立**，于是改用依赖图判据。这件事本身复现了 README 里的老话：这台机器能跑，不等于 runner 能跑。

**收益**：CI 的 Linux job 从「js / wasm / wasm-gc」变成四目标全量。`#37`（`f00dc6b`）整体 SUCCESS，Linux job `153239491041` 的 notice：

```
moon test (four targets, incl. native)
  ▶ 测试（js wasm wasm-gc native；不编桌面壳，不需要 CEF / gtk）
  ok --target js（257 条）/ wasm（245 条）/ wasm-gc（245 条）/ native（245 条）
```

**顺带修掉一个空洞**：G11 声称检「native 入口」，实际检的是 `cmd/main/main.mbt`——那是 **Web** 入口（`supported_targets = "js"`）。拆模块后这个错位更刺眼。现改为检四件事：`desktop/moon.mod` 存在且模块名正确、它声明了 proton、**主模块 `moon.mod` 没有 proton**、`desktop/app/main.mbt` 有 `async fn main`；Web 入口另立一条。负向验过：往主模块加回 proton → `✗ … 这会让 CI 的 native 目标重新要求 CEF / gtk`，rc=1。

**边界**：① native 只进 Linux job；Windows 的 native 要 MSVC（未验过），macOS 沿用 §6.12 的两段拆分保可读性——**不为表面一致把 native 塞进另外两个 job**；② 桌面壳自己的编译仍在 CI 之外（要 CEF），`desktop/app` 目前 0 条用例，**「CI 四目标全绿」不等于「桌面壳验过了」**；③ 新增 `desktop/.mooncakes` 缓存目录（已 gitignore），首次构建在 `desktop/` 下 `moon update`。

**6.15 T054：桌面壳的四条决策，现在有门禁了**

T049 把桌面壳拆成独立模块之后，暴露了一个更难看的空白：`desktop/app` 要 CEF，**进不了 CI 的四目标**，于是它在全仓库里长期是「0 条用例 + 0 条门禁」。而它里面至少有四条决策，删掉不会报错、编译照样过、包照样打，但会让某个承诺失效：

| 决策 | 删掉/改错的后果 |
| --- | --- |
| `single_instance(enabled=true)` | Proton 只在应用自己拥有单实例路由时，才把浏览器数据目录指到 `<UserData>/browser`。删掉它，多实例运行时拿到临时 profile，表现为「刷新能恢复、重开进程就清空」——**SC-007 残** |
| `@proton.asset(...)` 而非 `@proton.file(...)` | `file://` 源的 IndexedDB 受限，同样伤 SC-007 |
| 资源路径 `"dist/index.html"` | dev 下资源根是工程根、打包后在 `Resources/dist/`，两处必须是同一相对路径；写错则打包后白屏 |
| `debug(enabled=false)` | 打包应用带着调试口上线 |

`scripts/check_desktop_contract.sh`（G13）把四条都变成 grep 判据，另加入口形态（`async fn main`、`run_or_abort()`）与模块声明（`supported_targets`、`pkgtype`、`preferred_target`）的交叉确认。纯文本，不需要 CEF，三平台都能跑。

**两种负向取证都做了**：

- `--selftest`：脚本自己造一份坏样本（去掉 single_instance、把 asset 换成 file、把 debug 打开、把 dist 路径写错），断言每条检查都会红，然后删除样本；
- 真实修改：真的从 `desktop/app/main.mbt` 删掉 `single_instance(enabled=true)`，跑完整门禁 → `✗ 桌面壳契约不成立`，GATE rc=1；恢复后 rc=0。

**边界（写在脚本头部，也写在这里）**：G13 证明的是**契约写在代码里**，不证明窗口开得起来、页面真的加载、IndexedDB 真的能恢复。后者归本机 G4、G10 与 `scripts/proton/desktop_smoke.ps1`。**一条 grep 换不来一次真实启动，这里不假装能换。**

**6.16 T055：`queued` 不是红**

推完 T054 后跑 `ci_status.sh`，它把刚刚排队、还没被 runner 接手的 `#39` 判成了「门禁判定失败」（退出码 1）。`Queued` 不是 `failure`——那个 run 的 `conclusion` 键根本不存在，旧逻辑只有 `latest["concl"] != "success"` 一条判断，于是**「没有结论」被当成了「结论是红」**。

这与 T031 的「读不到判成红」是同一族错误，形状完全一样：**把「没有信息」当成「信息」**。

| 状态 | 归类 | 退出码 |
| --- | --- | --- |
| `queued` / `in_progress` / `waiting` / `pending` / `requested` | 「尚未跑完」，单独一节打印并进 `unknown` | 2（证据不足） |
| 其它非 success，有 step 级失败 | 门禁红 | 1 |
| 其它非 success，无 step 级失败但命中平台文案 | 平台侧 | 3 |

**过程中自己踩了两个坑**，都属于「列表定义位置」：`unknown` / `pending` 在主循环之后才初始化 → 循环里 append 时 `NameError`，脚本自己崩了（退出码反而变成 1）；修完第一处后赋值语句重复两遍 → 列表被重置，循环里收集的 `pending` 全丢。**`bash -n` 通过、逻辑却不成立——语法检查证明不了行为。**

**证明方式**：拿当时真实的 `queued` 状态复跑，输出从「✗ 门禁判定失败 / rc=1」变成「… 尚未跑完 / rc=2」。同一份远端状态，两种读法。

**边界**：① 这次修的是**读法**，`#39` 本身的结论当时并不知道（仍在排队，macOS arm64 容量的警告又出现了）——「不知道」就说不知道；② 退出码 2 现在有两个来源（读不到 / 未跑完），输出里分节打印以示区别，但只看退出码无法区分，这是刻意的：凡「没有结论」都不该被当成红或绿；③ `pages-deploy.yml` 的 `#39` 是 `success 34s`，`Deploy` 不再红——那是仓库 Settings → Pages 被改成「GitHub Actions」的结果，不是这一轮改的。

**6.17 T056：只认「最新一次」，等于没有历史**

`#39` 后来有了结论：排 **15m4s** 后被判 `failure`，6 个 job **全部**带同一条 `Internal server error. Correlation ID: 01552663-a929-4577-be20-7b5f5cbed7b7`，其中一个 macOS job 另带 `was not acquired by Runner of type hosted` 与 `Due to capacity constraints`。抽查 job `153266167533` 的全部 step：

```
step 1: Set up job                   -> success
step 2: Run actions/checkout@v4      -> success
step 3: escape rate watch            -> success
step 6: Post Run actions/checkout@v4 -> success
step 7: Complete job                 -> success
```

**从 `Set up job` 到 `Complete job` 没有一条 `run:` 失败。** 这个红不在本仓库任何一行上。

但当时判不出来：判定只认 latest，而 `#40`（`2368ada`）一推上去并排队，latest 立刻变成一个 `queued` 的 run。**「`#39` 到底算红还是平台侧」这件事只能靠翻网页**——判定器自己看不见它。这与 T031、T055 仍是一族，只是「没有信息」这次是我自己造成的：窗口开在「最新」，历史就永远在窗口外。

| 用法 | 行为 |
| --- | --- |
| `--run <N>` | 只判指定那一个 run；窗口里没有它 → 「读不到」，退出码 2，**不悄悄退回最新一次** |
| `--run` 未配 `--workflow` | 直接拦下，退出码 2 |
| 不给 `--run` | 与之前完全一致 |

第三条是这一轮真正学到的：**run 号是每个 workflow 各自的一条序列**。`stable_check` 的 `#39` 与 `ui_gate` 的 `#39` 毫不相干。第一次试 `--run 39 --limit 3` 时，`ui_gate` 最近 25 次里没有 39 号，被记成「读不到」，整体退回退出码 2——**一个纯粹的用法错误，长得跟网络故障一模一样**。这类错误不该靠人眼分辨，应该在入口断掉。

同一份 `#39` 数据，三种读法：

```
--run 39（不配 workflow）                     → rc=2「必须配 --workflow」
--run 39 --workflow stable_check.yml --steps  → rc=3「平台侧，不是门禁判定」
```

而 T055 修好之前，同一份数据得到的是 rc=1「门禁判定失败」。

**这个开关当天就用上了，给出本轮最有说服力的一组对照**：

| run | 提交 | 内容 | 结论 | 时长 |
| --- | --- | --- | --- | --- |
| `#39` | `356c850` | T054 | `failure`；`--run 39` 复盘判 **rc=3 平台侧** | 15m4s |
| `#40` | `2368ada` | T055 | `failure`；`--run 40` 复盘判 **rc=3 平台侧** | 15m3s |
| `#41` | `be27f83` | T056（本轮） | **`success`，rc=0** | **2m8s** |
| `#42` | `d444991` | 文档回写 | **`success`，rc=0** | 6m11s |
| `#43` | `6e9e439` | 边界更正 | **`success`，rc=0** | 1m28s |

`#39` 与 `#40` 时长几乎相同（15m4s / 15m3s），真正跑起来的几次是 2m8s 与 1m28s。把 15 分钟读成「测试慢」会去优化不慢的东西，读成「代码坏了」会去改没坏的代码。

**边界**：① `--run` 只能在窗口内找（默认 25 次），更早的 run 仍需放大 `--limit`；② 它判的是**归因**，不改变「红在平台侧也不算绿」——`#40` 按 3 处理，`#41` 的 `success 2m8s` 才是那个绿；③ `#39`/`#40` 为何都要 15 分钟才被平台判死仍无答案，`Correlation ID` 只对 GitHub 支持有意义；④ 本机 G1–G13 全过（G10 当时为 14/16、跳过 2 项；真因见 T058——探测超时 3s 贴边，不是模型不在线）。

**6.18 T057：一条看起来成立的规律，被一条 5 分 44 秒的真红推翻**

先尝试把「15 分钟到底花在哪」取证：job 页的 `started`/`completed` 是 JS 渲染，静态 HTML 里只有一个 `createdAt`；run 页没有 `embeddedData`。**取证不了，这条继续标为不知道。**

能读的是时长。把 run 时长与同一 workflow 成功 run 的中位数并列：

| run | 时长 | 相对中位数（94s） | 归因 |
| --- | --- | --- | --- |
| `#34` / `#30` / `#29` | 1m1s / 1m3s / 1m6s | 0.6–0.7× | 门禁失败 rc=1（真红） |
| `#23` | **5m44s** | **3.7×** | **门禁失败 rc=1（真红）** |
| `#27` / `#39` / `#40` | 15m19s / 15m4s / 15m3s | 9.6–9.8× | 平台侧 rc=3 |

前四行与后三行看起来泾渭分明，「阈值取 5 分钟」几乎就要写进文档。**`#23` 拦住了它**：5m44s、3.7 倍，却是真正的门禁红。只要它在，任何「按时间判红」的写法都是错的——**两簇分离是这 25 个样本的巧合，不是机制**。

所以倍数只作旁证打印，且输出里明写「旁证，不作判据」；判据仍是 step 级失败与 job 层注解。代码注释里直接记下 `#23`。

**边界**：① 「那 15 分钟花在哪」仍不知道，只能说 step 全绿 + 注解在 job 层 + 时长离群三者合起来指向平台，没有一条直接测到等待本身；② 中位数只统计窗口内该 workflow 的 `success` run，跨 workflow 不通用；③ `#23` 的具体失败点本轮未重读（那是 T052 查过的 D55 现场）；④ 本机 G1–G13 全过（G10 当时为 14/16、跳过 2 项；真因见 T058——探测超时 3s 贴边，不是模型不在线）。

**6.19 T058：`ollama list` 列得出 9 个模型，门禁却说「本地模型未启动」**

`ollama list` 能列 9 个模型（`qwen3:8b` 也在），而 `ollama list` 只有服务在线才列得出来；可 G10 已连续十几轮打印「本地模型未启动」，把 US-1 / US-7 记成跳过。

探测原是一行 `Invoke-WebRequest ... -TimeoutSec 3`。实测该端点：

| 阈值 | 结果 | 用时 |
| --- | --- | --- |
| 10s ×4 次 | 全部 200 | 2041 / 2052 / 2041 / 2061 ms |
| 2s | 超时 | 2028ms |
| 1s | 超时 | 1005ms |

**稳定 2.04–2.06 秒，阈值 3 秒只剩不到一秒余量**；G10 还要同时起 python 与无头 Edge，超支是常事。于是「探测超时」被写成「本地模型未启动」，十几轮里每次都在让人启动一个本来就在跑的服务。

这是同一族错误的第四次：T031「读不到」判红、T055「没跑完」判红、T056「看不见」当不存在，这次是**「没问到」说成「它没有」**。

| 项 | 修前 | 修后 |
| --- | --- | --- |
| 超时 / 重试 | 3s / 无 | 10s / 3 次，间隔 500ms |
| 状态 | 布尔 | 三态 `online` / `probe_failed` / `forced_offline` |
| 措辞 | 「未启动」 | `probe_failed` 时「探测失败（…）——这是「没问到」，不是「没启动」」 |
| 可测性 | 只能停 Ollama | `APO_LLM_PROBE_URL` 指到没人听的端口即可复现 |

**正向**：同一台机器、同一套断言，只改阈值 → `在线`，**通过 16 / 16，跳过 0**，`跳过预算 2 条，实际 0 条`。**负向**（`APO_LLM_PROBE_URL=http://localhost:9/api/tags`）→ `探测失败（第 3 次失败：HttpRequestException（4110ms））`，14/16、跳过 2、理由写「不能判定为「未启动」」、`rc=0`——探测失败既没被吞成通过，也没被判成红。

**边界**：① 2041–2061ms 是这台机器的读数，10 秒是五倍余量而非普适真理；② `APO_LLM_PROBE_URL` 能给探查造失败，也能被用来凑一个 16/16——刻意的后门，代价写明；③ 本机 G1–G13 全过，G10 为 **16/16**。

**6.20 T059：全仓库唯一能证明「窗口真能开」的脚本，从没被跑过**

先确认这一轮要补的不是旧账：`FR-027` / `SC-009` 的摘白早已由 T045 的「显式验证器」形态闭环，`trace_matrix.sh` 当前 `closed=38（含验证器 2）untested=0 pending=0`、白名单为空。

真正的洞在别处。G13 的脚本头写着「一条 grep 换不来一次真实启动」，把这件事交给 `scripts/proton/desktop_smoke.ps1`；G11 的判据只是「该脚本存在且含 `remote-debugging-port`」。两句合起来即：**全仓库唯一能证明「窗口真能开、首屏真能读、IndexedDB 真能恢复」的脚本，没有任何门禁驱动它**——它要求人先手动启动应用，于是「它还能跑」只是记忆。

这也解释了 `desktop/app` 长期「0 条用例」的另一半含义：不是没人写，是**验收形态注定不是单元测试**（32 行全是 Proton API 调用），证据只能来自「真的跑一次」。

新增 G14 `scripts/check_desktop_runtime.sh`：起（产物 + `--remote-debugging-port=9223` + LNA 开关）→ 等（CDP 就绪，40s 上限）→ 探（`desktop_smoke.ps1 -Probe`，只读、不需要 Ollama）→ 收（`trap` + `taskkill //T //F` 杀进程树）。端口已有人听时**复用而不启动也不杀**——`single_instance` 下新起的第二个实例会把参数交给第一个然后自己消失。

**取证**：负向 `--selftest` 两条（产物缺失 → `expected-absent`；端口 1 上探针返回非零）；常态 `EVIDENCE: cond=verified`，首屏 `APO 编排台 | 任务 0 | 消息 3`、持久层 `注册表 2 项｜任务 3 条｜审计链 21 条`，跑完进程数归零。

**G12 当场抓住了写这个脚本的人**：首次全量门禁红在 G12，6 处 `$var（` 全是本轮新写的；改 `${var}` 后归零。它防的那个缺陷（bash 3.2 把中文首字节并进变量名）在这台 Windows 上永远复现不了。

**边界**：① 不证明「提交任务能跑出编排」（要 Ollama，仍属人工验收）；② 不重新打包，发现不了「改了源码忘了重打包」；③ 无产物时 `EVIDENCE: cond=expected-absent` 如实缺席、不当通过，因此不进 CI；④ 本机 G1–G14 全过，G10 为 16/16。

**6.21 T060：「LLM：已接入」这句话，在本机从来没真过**

一句话概括：上一轮我在边界里写了「发现不了改了源码忘了重打包」，为了给这句边界找证据去跑 `desktop_smoke.ps1 -Task`，结果连错三次，最后落到一个真产品缺陷上。

| 编号 | 现象 | 根因 |
|---|---|---|
| D57 | G14 报 verified，而它验的 exe 是 12/14 打的、`dist/main.js` 是 12/16 的 | 产物是快照；门禁不比较时间，绿的是历史 |
| D58 | 真跑完 `任务已受理` + `任务完成：task-5` 的编排被判 `exit 3` 能力缺口 | 终态判据用**整页 innerText**，上一轮的缺口消息还在消息流里 |
| D59 | 第一次修法（整页最后一行当锚点）→ 240s 报「本轮没有任何新增消息」 | 整页顺序是 头部→消息流→输入区→**侧栏**，锚点落在侧栏，本轮消息全被切掉 |
| D60 | 桌面壳每一次 LLM 请求都失败，启动提示却写「LLM：已接入本地 Ollama」 | `enable_llm` 返回真只代表**配置可用**；真实原因是 Ollama 的起源白名单不放行 `https://proton.localhost`，预检 403 |
| D61 | 改了 LLM 文案后，全量门禁末尾仍打印「全部质量门禁通过」，而 G10 是 `通过 15 / 16` | G10 默认不阻断（`UI_GATE_ENFORCE=0`），`US-7` 断言还在匹配旧措辞「已接入本地 Ollama」 |

**D60 的取证**：无 Origin 头的 GET 是 405（服务活着）；页面内 `fetch` 是 `TypeError: Failed to fetch`；`OPTIONS Origin=https://proton.localhost` → **403，无任何 `Access-Control-*` 头**；`OPTIONS Origin=http://localhost:3000` → **204 + 全套 CORS 头**；页面探针 `__apoNetProbe=2, __apoNetWatch=true, retries=2`。

**结论：探针没撒谎，它判「不可达」是对的；撒谎的是「已接入」。** 而 `probe_network` 的注释原本写着「403/405 也算可达」——那是给服务层 403 写的，撞上预检层 403 时正好说反。

**四条修法**：① G14 比较 mtime（`find dist shell desktop/app core -newer exe`），产物落后即判红并打印第一个更新的文件；② `desktop_smoke.ps1` 的终态只看本轮新增消息，按 `.apo-line` 条数基线切片；③ 启动文案改「已配置；可达性在首次请求时判定」；④ 新增 `UiMsg::LlmDowngrade`，把失败原因、端点、页面起源一起上屏（回调参数此前叫 `_reason`，拿到就丢）。

**取证**：`--selftest` 三条负向 + 一条反向对照全过；真实文件上调快 `shell/ui/ui.mbt` 的 mtime 验红 `EVIDENCE: cond=stale-artifact rc=1`（已恢复）；`--deep` → `EVIDENCE: cond=verified+deep`、`编排闭环：桌面端完成一次任务编排`，并如实打印「LLM 未参与本轮」。

**边界**：① LLM 仍不通——放行起源是 Ollama 侧环境配置（`OLLAMA_ORIGINS`），应用侧改不了；开 `--disable-web-security` 能通但等于关掉浏览器安全，不做；② deep 会真往持久层落一条任务（`DESKTOP_DEEP=0` 可退回只读探针）；③ 切片依赖 `.apo-line` 这个 class，改类名会静默退化成「本轮没有消息」然后超时——这是新的耦合点，写在这里；④ 本轮没有新单元测试，三处缺陷都在「脚本怎么看页面」与「装配层怎么说人话」，取证靠实跑输出而不是断言。

**D61 的教训单独说一句**：`US-7` 断言改为认三档措辞后，单跑 `--ui-only` 复核回 16/16。**读门禁日志要读到 G10 那一行**（`Select-String 'G10|通过 1'`），末尾的「全部通过」不覆盖它。


**6.22 T061：白名单确实是那堵墙，但墙后面还有一道门**

一句话概括：上一条边界写着「应用侧改不了」，我没验过。验完发现那句是对的，但**拆掉这堵墙以后 LLM 依然被判「未参与」**——因为门禁的判据把同时成立的两种事压成了一句。

| 编号 | 现象 | 根因 |
|---|---|---|
| D62 | `--deep` 报「LLM 未参与本轮」，而同一份日志里写着「LLM 解析：本地 Ollama（qwen3:8b）」 | 判据是「出现降级告警 = 没参与」，把**一条失败 + 一条成功**的混合事实压成一句。与 D58/D59 同族 |
| D63 | 修完 D62，sh 侧与 `quality_gate.sh` 仍各 grep 自己的词，三处结论会互相矛盾 | 判据被复制成三份，改一处不改其余 |
| D64 | 用户级 `setx OLLAMA_ORIGINS` 成功后，从托盘重启 Ollama **仍是 blocked** | `setx` 写注册表用户变量，对**已登录会话无效**：explorer 环境是登录时快照，它拉起的 Ollama 读不到 |
| D65 | `-Fix` 结论打完了，终端 3 分钟不返回，看着像卡死 | `Start-Process` 起的 serve 继承调用方 stdout/stderr 句柄，serve 不退出 → 调用方等不到 EOF。`cmd /c start /b` 同样挂；改用 WMI `Win32_Process::Create` 后 14s 返回 |

**取证（墙只有一处）**：主实例 11434 + `Origin: https://proton.localhost` → OPTIONS **403 无 ACAO**；临时实例 11435（`OLLAMA_ORIGINS` 放行）→ **204 + ACAO**；页面内 `fetch` 11434 → `TypeError: Failed to fetch`，11435 → `status=200`（27ms）；页面内真 POST（qwen3:0.6b）→ `status=200`，22588ms，`content=通路畅通.`。同一台机器、同一请求，只差一个环境变量。

**修法**：① 新建 `scripts/proton/llm_origin_check.ps1`（三态 allowed/blocked/unreachable → 0/3/4；`-Verify` 自起临时实例做对照后零残留；`-Fix` 一条命令修好）；② 接进 G14 深验段，blocked 时打印修复命令；③ `desktop_smoke.ps1` 三态判据，**先认成功证据**（抓到 `LLM 解析：` 就报已参与并打印来源），失败只作附注；④ sh 与 `quality_gate.sh` 只搬运 smoke 的结论词，不再自己判；⑤ G14 selftest 加到四条负向（新增「连不上 ≠ 不放行」）。

**取证**：`--selftest` 四条负向 + 两条对照全过；`-Fix` rc=0、14s、复检 `allowed`；`--deep` → `EVIDENCE: cond=verified+deep`、`✓ LLM 参与本轮解析：本地 Ollama（qwen3:8b）`；全量门禁 rc=0、G10 16/16、`✓ 桌面壳真实启动 + 一次编排（LLM 真参与：本地 Ollama（qwen3:8b））`。

**边界**：① 这不是「LLM 全面可用」——只证明「通路打开时任务会交给模型且采用其解析结果」，模型质量、超时策略、失败请求要不要重试都没做；② 「参与」与「降级」可以同轮并存，门禁报的是「参与了，但有一条失败」，不是「这次全对」；③ `-Fix` 会重启 Ollama（中断在跑的推理），只在显式 `-Fix` 时动，`-Verify` 永远只碰临时端口；④ `setx` 那条路没证成可用，所以文档推荐 `-Fix`；⑤ 改过用户环境变量 `OLLAMA_ORIGINS`，撤销见 quality-log 第四十五轮边界⑤。


**6.23 T062：「慢」被报成了「坏」**

一句话概括：上一条边界说「参与和降级可以同轮并存」，这一轮去查那条降级到底降的是什么——它降的根本不是「坏」，只是「没等够」。

**先量地基**（`ollama ps` 的 `PROCESSOR` 列是关键）：

```
qwen3:0.6b   1.1 GB   100% GPU              冷启动 13.9s
qwen3:8b     6.0 GB   31%/69% CPU/GPU       冷启动 187s
```

8B 的 6.0GB 装不进这台机器的显存，31% 溢出到 CPU。而默认模型就是 `qwen3:8b`，预取超时是 **12 秒**。

| 编号 | 现象 | 根因 |
|---|---|---|
| D66 | 冷启动时先报「LLM 请求失败，本条任务按规则解析」，随后同一任务又显示「（LLM 解析：本地 Ollama（qwen3:8b））」 | 预取超时 12s 被当成「不可用」上报，而超时后引擎本就会用同步通道再试一次且成功。**把「慢」报成「坏」，人就去查网络和 CORS** |
| D67 | 改完文案，smoke 仍打印「同轮另有请求失败后降级」 | 判据 grep「降级」二字，而新文案写着「不是降级」——**关键词判据把否定句也算命中** |
| D68 | 第一次改完，慢提示压根没出现，页面照旧「LLM 请求失败」 | `abort()` 让 promise 先 reject，`catch` 拿到 `AbortError` 走 `String(e)`；「预取超时」只有守卫定时器才产生，永远慢一步 |

**修法**：① 预取超时 12s → 30s（只为覆盖全 GPU 小模型的 13.9s；8B 给多长都不该等，等着界面就是死的）；② 超时 → 新增 `UiMsg::LlmSlow`，以**系统角色**（不是告警色）上屏「没有在 30 秒内返回，改走同步通道继续等（**不是降级**）」+ 真因 + 下一步（换 `qwen3:0.6b` / `ollama run <模型>` 预热）；③ 只有 HTTP 4xx/5xx 与网络错才走降级文案；④ smoke 判据改认降级文案的专属句 `本条任务按规则解析`；⑤ js 侧加 `timedOut` 标志把 reason 归一。

**取证**（`ollama stop qwen3:8b` 制造真冷启动）：

```
bash scripts/check_desktop_runtime.sh --deep      # rc=0
  ✓ LLM 参与本轮解析：本地 Ollama（qwen3:8b）
  EVIDENCE: cond=verified+deep

# 同一轮页面消息
[系统]本地模型没有在 30 秒内返回，本条任务改走同步通道继续等（不是降级）。
[主编排]任务已受理：撰写技术方案（任务 task-44，拓扑 |>，参与 doc-agent,model-agent）（LLM 解析：本地 Ollama（qwen3:8b））
```

两行放一起才是这轮要证的：**先说「慢」，结果照样来自模型**——不是「先说坏了，然后偷偷好了」。

**新增 3 条用例**（`shell/app/llm_notice_wbtest.mbt`，本包首例）：慢提示必须含「不是降级」、**不得**含 `OLLAMA_ORIGINS`/`Failed to fetch`（那是「坏」的排查方向）、必须带模型名与等待秒数；降级提示必须指白名单且不复用「不是降级」。

**边界**：① 8B 依然慢（187s，28%/72% CPU/GPU），没改默认模型——那是产品决策不是缺陷修法，但提示会告诉你怎么办；② 30s 是实测保守值，不是自适应，换台更慢的机器小模型也可能超；③ **同步通道仍无超时**，8B 冷启动时界面冻结约三分钟——这是 `HttpTransport::post_json` 同步契约的代价，根治要等引擎支持异步适配器；④ 三条用例只覆盖措辞，不覆盖「超时真的发生」，超时行为靠 deep 实跑。


**6.24 T063：把「冻结三分钟」换成「看得见的三分钟」**

一句话概括：上一条边界③说「同步通道没有超时，8B 冷启动界面冻结三分钟」，这一轮把它消掉——不是给同步通道加超时（同步 XHR 按规范不吃 `timeout`），而是**别让它进去**。

| 编号 | 现象 | 根因 |
|---|---|---|
| D69 | 8B 冷启动界面冻结约 187 秒，点任何东西都没反应 | 预取超时 30s 后转同步 XHR 硬等，同步通道无超时可用 |
| D70 | 等待拉到 240s 后，变成「点完三分钟没有任何反馈」——和卡死没区别 | 长等待没有进度就没有语义，用户会以为点漏了、点第二遍 |
| D71 | 进度每 15s 一条，240s 会堆 16 条，把真正的编排消息挤出屏幕 | 追加式写消息流 |

**修法**：① 预取超时 30s → **240s**（覆盖实测 187s），把「等」留在异步阶段；② `fetch_post_json_async` 加 `on_tick(elapsed_sec)` 每 15 秒报一次，新 `UiMsg::LlmWaiting` 以系统角色上屏「仍在等…已等 N 秒（界面可用，可以继续操作）」；③ `replace_last_waiting` **只替换自己写的上一条**（按「仍在等 」前缀认，不按位置），别人的消息不动；④ 三档文案：<30s 正在加载到显存 / <90s 仍在生成 / ≥90s 指 `ollama ps` 的 PROCESSOR 列；⑤ `--deep` 默认超时 240s → 420s（「等 187s 才成功」现在是正常路径）。

**取证**（`ollama stop qwen3:8b` 制造真冷启动）：

```
bash scripts/check_desktop_runtime.sh --deep      # rc=0
  ✓ LLM 参与本轮解析：本地 Ollama（qwen3:8b）
  EVIDENCE: cond=verified+deep

# 同一轮页面消息：只留一条进度，后面直接是结果
[系统]仍在等 本地 Ollama（qwen3:8b）：已等 150 秒（界面可用，可以继续操作）。
[主编排]任务已受理：撰写技术方案（任务 task-50，拓扑 |>，参与 doc-agent,model-agent）（LLM 解析：本地 Ollama（qwen3:8b））
```

15/30/…/150 一共十条进度只留最后一条，说明替换真的在工作；且本轮**没有**「同轮混合」也没有「不是降级」结论——它全程没进同步通道，**那 150 秒界面是活的**。

**新增 7 条用例**（js 260→267）：`shell/app/llm_notice_wbtest.mbt` +4（进度带秒数与「界面可用」、不得含「降级」「失败」、三档真的变化、进度与结论不互相冒充）；`shell/ui/waiting_wbtest.mbt` +4（首条追加、次条替换不新增、别人的消息不动、夹在中间不越界）。

**边界**：① 只是把等待挪到能动的地方，**没把等待消掉**——8B 冷启动仍 187 秒；② 超过 240s 仍会转同步并冻结，那时 `LlmSlow` 会如实说「没有在 240 秒内返回」；③ 进度是每 15 秒，不是实时，也没有加载百分比（非流式接口提供不了）；④ `on_tick` 只在真机验证过，CI 不跑桌面壳，这条链路的自动化覆盖仍是零。

**6.25 T064：「平台侧」一句话掩盖了两种相反的处置**

一句话概括：`#55`/`#56` 连续两次 15m3s 的红，第一次被读成「macOS arm64 又拿不到机器了」，第二次把 job 名打出来才发现——**6 个 job 全都挂了，包括 4 个 ubuntu**。那不是容量，是平台服务端故障。

| 编号 | 现象 | 根因 |
|---|---|---|
| D72 | 退出码 3 只有一句「平台侧（runner 未分配 / 服务端错误）」，把「整 run 全挂」与「一台机器没给到」混成一句 | 判定只看「有没有 step 失败 + 有没有平台注解」，没看**带注解的 job 占 run 的多少** |
| D73 | 归因输出里 6 行全是 `job 153496344952` 这样的数字 id | job 名不在 job 页（`<title>` 只有提交信息）；从没去 run 页的卡片里配过 |

**为什么这两个错必须分开**（处置方向正好相反）：

| kind | 判据 | 处置 |
| --- | --- | --- |
| `server-all` | 带注解 job 数 ≥ run 的 job 总数，且有 `internal-server-error` | 等平台恢复，**同一提交重跑**；换标签/降级矩阵无用 |
| `capacity` | 只有部分 job 带 `capacity` / `runner-not-acquired` | 换标签或把该 job 降级（T051 ①②） |
| `server-part` | 部分 job 报 `internal-server-error`、无容量注解 | 重跑那些 job |

**这件事顺带推翻了 T051 的前提**：把 `#21`/`#39`/`#40`/`#55`/`#56` 五个样本逐个重判，**五次都是 `server-all`（6/6）**，其中 `check (macos-latest)` 只是恰好带了一个 `capacity` 注解。也就是说这个仓库至今**没有一次真正的 runner 容量不足**——T051 剩下的两个方向（换 `macos-15-intel` / 降级 macOS job）一直没有真实依据。

**取证**（真实数据，不是 fixture）：

```
$ bash scripts/ci_status.sh --run 56 --workflow stable_check.yml --steps
  ⚠ stable_check.yml #56（0694d78）：平台侧 · 服务端故障（整 run：6/6 个 job 都报 Internal server error）
      处置方向：等平台恢复后用同一提交重跑；与 runner 标签、矩阵无关
      escape-rate (outer loop)：internal-server-error
      requirement-trace (three-point alignment)：internal-server-error
      coverage：internal-server-error
      check (macos-latest)：internal-server-error、runner-not-acquired、capacity
      check (windows-latest)：internal-server-error
      check (ubuntu-latest)：internal-server-error

$ bash scripts/ci_status.sh --run 40 --workflow stable_check.yml --steps   # 同一个形态
$ bash scripts/ci_status.sh --run 39 --workflow stable_check.yml --steps   # 同一个形态
```

**自检 6 条（G15，纯本地不联网）**：整 run 全挂（#56 实况）→ `server-all`；整 run 全挂且其中一个还带 `capacity`（#56 的真身）→ 仍 `server-all`；只有一个 job 没拿到机器 → `capacity`；局部服务端错误 → `server-part`；容量与服务端错误并存但没全挂 → `capacity`；有 step 级失败 → 真红优先，不进平台侧分支。**第 2 条和第 6 条是反例**，它们错了不会报错，只会把人带向错的修法。

**边界**：① `capacity` 与 `server-part` 目前**没有真实样本**，只有自检 fixture——判据成立但未被现实验证过，等到真出现时要回来核对；② 只判「这一次 run 的形态」，不解释平台为什么坏（`Correlation ID` 只对 GitHub 支持有意义）；③ 归因读的是公开 HTML，GitHub 改版会让 job 名那一级正则失效——失效时退回 job id，**不会因此把红判成绿**（`server-all` 仍靠注解计数，不靠名字）；④ `#23`/`#27`/`#21` 已滑出默认 25 次窗口，`--run` 找不到时如实走退出码 2，不会假装看过。

**6.26 T065：超时之后不要再进那扇会冻住人的门**

一句话概括：T063 把「冻结三分钟」换成「看得见的三分钟」，但边界还留着一条——**超过 240s 仍会转同步通道并冻结**。这一轮消掉它：不是让同步通道学会超时（同步 XHR 按规范忽略 `xhr.timeout`，写了也不生效），而是**超时之后根本不进去**。

| 编号 | 现象 | 根因 |
|---|---|---|
| D74 | 预取超时后装配层发 `TaskReady`，引擎用同步 XHR 再问一遍，187 秒全砸在主线程 | 超时的语义是「这条别再等」，实现却是「换条路再等一遍」 |
| D75 | 负向版量到 `4846ms` 主线程被占住，探针却报「本轮验不到」`rc=3` | 判据顺序写反：先判「抓到超时专属文案没有」，没抓到就落进缺席分支——**硬读数被软文案否决** |
| D76 | 恢复代码、重新打包、复测仍报 `3541ms`，与预期相反，查了很久引擎 | 打包时 `apo.exe` 还在跑 → `rename` 旧目录 `Access is denied`（rc=1）；错误行被 `Select-Object -Last 2` 挤掉、`$LASTEXITCODE` 被后一条命令覆盖 → **跑的是上一版产物** |
| D77 | 给打包加「进程占用就先报错」的保护，首次实现静默失效 | git-bash 把 `tasklist /FI` 的 `/FI` 当路径转成 `C:/Program Files/Git/FI` |
| D78 | `skip` 文案写「1500ms 内」而探针实际用 500ms | 文案与实现各改各的 |

**修法（七处）**：

1. `Engine` 新增 `mut skip_sync_llm_for` + `pub fn Engine::skip_sync_llm_for(self, task_text)`。
2. `run_task_text` 的 `_ =>` 分支前置判断：命中就 `rule_breakdown` + 「（LLM 在限时内没有返回，本条任务按规则解析）」，`used_llm=false`，**根本不调 `self.llm`**。
3. 装配层超时分支先标记再发 `TaskReady`；文案改「本条任务按规则解析（**不是降级**）」+ 不再承诺同步等待 + 「再提交一次通常几秒内有结果」。
4. 新增 `?llm_timeout=<ms>`（`@js.query_int`，与 `?hb=`、`?demo=` 同族）：只改数字不改判定，把 240 秒的可取证时间压缩成几十秒。
5. `desktop_smoke.ps1 -TimeoutProbe`：CDP 注入 `?llm_timeout=500` → 提交 → 每 300ms 新建连接测 `Runtime.evaluate` 往返；**先判 `worst -ge 3000`，再判文案**；三态 0/1/3。
6. `Assert-FreshArtifact`：跑探针前比 `apo.exe` 与 `shell/app|js|ui` 的 mtime，旧了 `exit 4`（D76 的补强）。
7. `package.sh --release` 占用前置检查（`tasklist | grep -qi '^apo\.exe'` → `exit 5`）；`check_desktop_runtime.sh` 增「超时路径」段与 `exit 4` 判红分支。

**取证（三态 + 两个前置失败态都走到了）**：

```
$ pwsh -File scripts/proton/desktop_smoke.ps1 -Port 9223 -Task 撰写技术方案 -TimeoutProbe
  采样 3 次，最慢往返 14ms；本轮出现超时专属句：是
  本轮新增：[主编排]任务已受理：撰写技术方案（任务 task-95，…）（LLM 在限时内没有返回，本条任务按规则解析）
结论：超时之后没有进同步通道（主线程全程毫秒级响应），本条按规则解析
TIMEOUT_PROBE: ok worst=14ms samples=3                                  # rc=0

# 负向：注释掉 skip_sync_llm_for 调用 + HTTP keep_alive:0 卸载模型
  采样 27 次，最慢往返 3528ms；本轮出现超时专属句：否
结论：超时之后主线程被占住了 3528ms——同步通道还在参与                  # rc=1

# 缺席：模型比 500ms 快
结论：500ms 内没有出现超时专属句……本轮验不到，如实报缺席                 # rc=3

# 产物旧：apo.exe 的 mtime 改到 2020 年
结论：desktop-dist\apo\apo.exe 比 shell\app\app.mbt 旧——先重新打包        # rc=4

# 占用：起壳后再打包
✗ 有 apo.exe 正在运行：先关掉再打包（package 需要 rename desktop-dist/apo）  # rc=5
```

**全量门禁 rc=0**：native/wasm/wasm-gc **247**、js **270**、覆盖率 **93.1%**、G10 **16/16**、G14 deep `✓ 超时路径：超时之后没有进同步通道…` + `TIMEOUT_PROBE: ok worst=15ms samples=3`、G15 6 条。

**边界**：① 只切断「超时之后」这条路；`SyncTransport` 仍在（预取失败 / 未预取时还是同步 XHR），真正异步化要引擎侧支持。② `skip_sync_llm_for` 按 `task_text` 精确匹配、不是按任务 id——同文本并发任务会互相影响（语料里没有，未实证）。③ 探针是**测量**：模型比 500ms 快就 `rc=3` 缺席（G14 里因此可能 skip）；为不产生副作用，探针不自己去卸载模型，冷启动由人制造。④ 3000ms 是经验阈值（正常 13–15ms vs 冻结 3528–4846ms，差两个量级），不是从规范推的。⑤ 仅覆盖 Windows 桌面壳；CI 不跑桌面壳，这条链路在 CI 上仍**零自动化覆盖**。

**6.27 T066：让「不该发生」变成读数，而不是承诺**

一句话概括：T065 把「超时之后进同步通道」这条路堵上了，但边界①还写着——`SyncTransport` 本身还在（预取失败、未预取时仍用同步 XHR）。这一轮收窄它，并且换掉了 T065 的判据维度。

| 编号 | 现象 | 根因 |
|---|---|---|
| D79 | 预取确定失败（HTTP 4xx/5xx、网络错）后，引擎仍用同步通道重问一遍 | 「失败就交给引擎」等于「失败就进主线程」——把降级当成一句文案，没当成一次路径选择 |
| D80 | T065 的判据只有「往返耗时 > 3000ms」一条 | 500ms 窗口里的同步调用可能**很快**返回（连不上就是连不上）；用「有没有卡」推断「有没有进」，快失败时必然漏判 |

**D80 是这一轮的收获：判据选错了维度**。界面被冻住是「同步通道被用」的一个后果，不是它的定义；用一个后果反推原因，只在「原因一定造成后果」时成立。

**修法**：

1. `Engine` 加 `mut sync_llm_calls : Int` + `pub fn Engine::sync_llm_calls(self)`；计数放在**调用 `self.llm` 之前**。
2. 预取失败分支也调 `skip_sync_llm_for(text)`——与超时同一条处置，界面路径上不再有任何一处进同步通道。
3. 装配层在 `TaskReady` 里比前后计数，增加了就 `@js.prefetch_stat("sync")`（页面 sessionStorage 的 `apoPrefetchStat`）。
4. `-TimeoutProbe` 增 `Get-SyncCount`：提交前记基线、结束后取**差值**，差 > 0 就 `rc=1`，并把 `sync=N` 写进 `TIMEOUT_PROBE: ok` 行。

**取证**：

```
# 正向：新产物 + keep_alive:0 卸载模型
  采样 3 次，最慢往返 7ms；本轮出现超时专属句：是；同步通道 0 次
TIMEOUT_PROBE: ok worst=7ms samples=3 sync=0                              # rc=0

# 负向：注释掉超时分支的 skip_sync_llm_for → 重新打包 → 卸载模型
  采样 19 次，最慢往返 6152ms；本轮出现超时专属句：否；同步通道 1 次
结论：超时之后主线程被占住了 6152ms——同步通道还在参与                  # rc=1
```

负向同时给出两种读数（卡 6152ms + 计数 1），正向是 7ms + 0。**两者独立成立、方向一致**，比 T065 只靠耗时更结实。

**新增 2 条用例**（native 82 → 84，`core/engine/prefetch_test.mbt`）：`sync_llm_calls_stays_zero_when_prefetched_or_skipped`、`sync_llm_calls_counts_the_unprefetched_path`（反例——没有它，这个计数可能是个永远为 0 的装饰）。

**全量门禁 rc=0**：native/wasm/wasm-gc **249**、js **272**、覆盖率 **93.1%**、G10 **16/16**、G14 deep `TIMEOUT_PROBE: ok worst=7ms samples=3 sync=0`。

**边界**：① 界面路径上不用同步通道了，但 `SyncTransport` 仍在——非界面入口（删除后重建、协同轮次里的收敛判断）仍可能走到引擎同步解析，**没有逐条排查**。② `sync_llm_calls` 是引擎级累计计数，不区分任务、不记耗时：它只回答「有没有进去」。③ 探针依赖页面 sessionStorage，用户清了它就视为 0。④ 预取失败不再重试，一次抖动就按规则解析（有意取舍：宁可快而诚实）；将来若做异步重试，这条处置要同步改。⑤ 仅覆盖 Windows 桌面壳。



**6.28 T067：计数器漏了一个出口，等于给了它一道后门**

一句话概括：T066 的边界①说「非界面入口没逐条排查」。排查结果是引擎里**两处**同步 LLM 调用，而 T066 的计数只记了一处——任务解析记了，协同收敛判断（`execute_discussion` 里的 `llm_converged`）没记。

| 编号 | 现象 | 根因 |
|---|---|---|
| D81 | `sync_llm_calls` 只记提交任务那条路，于是「界面路径 sync=0」只证明了任务解析没进同步通道 | 读数漏一个出口，等于给「不该发生」开后门：门禁越绿，越没人去查那条没被记的路 |
| D82 | 为这件事新写的静态门禁，用 `grep -q sync_llm_calls` 判「有没有记账」；把记账行**注释掉**照样通过 | 关键词判据把「被注释掉的代码」也算命中（D67 老病复发）；判据要认**有效语句**，不认「出现过这个词」 |

**修法**：`execution.mbt` 先记账再调用；新增 `scripts/check_sync_llm_paths.sh` 挂成 **G16**——扫 `core/engine/*.mbt`（跳过 `*_test/_wbtest`），每个 `match self.llm {` 之后 6 行内必须出现行首赋值 `self.sync_llm_calls = …`；`total = 0` 判红（「扫不到」不是「没问题」）；`--selftest` 三条（记账通过 / 未记账被抓 / 无调用点报 0）。

判据挂在**必然出现的形状**上而不是函数名：新增调用点的人不会记得改门禁，但他一定会写 `match self.llm`。

**取证**：

```
$ bash scripts/check_sync_llm_paths.sh
✓ 引擎里 2 处同步 LLM 调用全部记账（读数不漏出口）                    # rc=0

# 负向：把 execution.mbt 的记账行注释掉
UNACCOUNTED core/engine/execution.mbt:467
✗ 1/2 处同步 LLM 调用没有记进 sync_llm_calls                          # rc=1
```

第一版判据在同一个负向里**放行**了。这条负向是本轮最重要的产物：没有它，G16 会是一道永远绿的假门禁。

**边界**：① 第二处记账只有**静态门禁**保证写法正确，没有运行时用例证明它在真实讨论轮次里真的 `+1`（构造要注册多 Agent 并跑到轮次上限，成本高于本轮收益）。② G16 是**形状判据**：把 `match self.llm` 改写成 `if self.llm is Some(...)` 就会扫不到（`total` 变化会暴露，但需要人看读数）；语义判据要 AST，这个仓库没有工具链支撑。③ 6 行窗口是经验值，写法更啰嗦时会误报，那时改窗口而不是删门禁。④ `sync_llm_calls` 仍是引擎级累计计数：不区分任务、不记耗时、不记「哪一处加的」。

**6.29 T068：抑制只顶了一次，冻结就从解析挪到了讨论**

一句话概括：上一轮的边界①（第二处记账没有运行时用例）补上了，补的过程撞到更实的缺口——**抑制是一次性的，而执行链不止一步**。

| 编号 | 现象 | 根因 |
|---|---|---|
| D84 | 超时后解析按规则走了、文案也写了「按规则解析（不是降级）」，界面却在研讨轮次里**又冻一次** | `skip_sync_llm_for` 在 `run_task_text` 读到就当场清空；规则解析下「评审/研讨/校验」照样给 `CrossCheck`，研讨组照建，轮次中间的 `llm_converged` 又是一次同步 XHR |
| D85 | 一条用例里同时验「有抑制 → 0」和「无抑制 → ≥1」，负向只红一次，看不出是哪半坏了 | 一个行为要一条用例：两条负向各自指向一行代码（记账行 / `if` 条件）才能一眼分清 |

**修法**：`Engine` 新增 `mut llm_suppressed_for : String`（执行期间的生效状态），与 `skip_sync_llm_for`（装配层下达的待消费指令）分工明确；`run_task_text` 变薄壳——`run_task_text_inner(text)` 跑完主体后清空标记（主体有受理/高风险挂起/边界拒绝多个返回点，逐个清理必漏）；`execute_discussion` 的收敛判断先看标记，非空就退回会话自身收敛规则（保守基线，SC-008 语义不变）。

**取证**：

```
$ moon test core/engine --target native
Total tests: 86, passed: 86, failed: 0.

# 负向一：注释 execution.mbt 的记账行
("sync_llm_calls_counts_discussion_convergence") failed  prefetch_test.mbt:226   # rc=2

# 负向二：研讨侧抑制条件改成 if false
("skip_sync_llm_also_suppresses_discussion_verdict") failed  `1 != 0`  :260     # rc=2
```

负向二那句 `1 != 0` 就是 D84 的完整形状：**一次**多余的同步调用，正好发生在该被抑制的时候。

**边界**：① 抑制期间研讨只能靠会话启发式判收敛（两轮以上且末轮无「异议」），语义一致但超时路径的轮次可能比正常路径多或少一轮。② 标记按任务文本匹配（与 `skip_sync_llm_for` 同口径），安全性来自引擎单线程 + 一条任务跑完才收尾，是**时序**保证、不是类型保证。③ `-TimeoutProbe` 仍只覆盖「单 Agent 任务解析」，**研讨路径没有桌面壳级探针**，本轮证据到「引擎层计数为 0」，没到「界面上真的没卡」。④ 抑制不跨任务：立刻重提同一条任务会重新尝试 LLM（有意如此）。

**6.30 T069：把「研讨不冻」也变成界面级读数**

一句话概括：上一轮的边界③说「研讨路径没有桌面壳级探针」，而上一轮修掉的缺陷正好长在这条没被覆盖的路上。这一轮把探针补上，并让「有没有真的进研讨」成为判据的一部分。

| 编号 | 现象 | 根因 |
|---|---|---|
| D86 | 探针第二次跑撞 `DuplicateRegistration`，页面报「以下能力暂无在线 Agent，请注册对应能力的 Agent」——而 `/list` 里明明有这两个 Agent 和能力 | 恢复回来的 Agent 心跳过期被判离线（对的），但文案把「没这个能力」和「有这个能力但不在线」写成一句，用户照提示去注册必然再撞 Duplicate；同一条缺席也污染了探针的语义 |
| D87 | `-CollabProbe` 第一次跑根本没进探针，`exit 0` 走了只读分支 | 新开关加进「按输入分派」的脚本，**分支顺序本身就是判据**：先判「有没有活要干」，再判「干哪一条」 |
| D88 | 负向打包 rc=1，但输出被 `Select-Object -Last 2` 裁成两行无关信息（D76 同一类病复发） | 错误行在中间；`Tee-Object` 落盘再筛才稳 |

**做法**：`desktop_smoke.ps1 -CollabProbe` —— 注入 `?llm_timeout=500` → unload/register 两个「评审方案」Agent → 提交「评审方案」→ 每 300ms 量 CDP 往返 + 读增量文本（抑制文案 / 研讨痕迹 / 任务完成）→ 判据顺序 `worst>=3000` 红 → 无抑制文案缺席 → **没进研讨缺席** → 「LLM 解析：」红 → `sync` 差 > 0 红。`check_desktop_runtime.sh --deep` 接入该段，`EVIDENCE` 增第三条。

**取证**：

```
# 正向
COLLAB_PROBE: ok worst=4ms samples=3 sync=0 collab=yes done=1
研讨痕迹：[主编排]协同组已建立：g-4（成员 a-1,a-2，策略 自动发言）

# 负向（execute_discussion 的抑制改 if false，重打包）
最慢往返 4194ms；进过研讨：是；同步通道 1 次
结论：研讨阶段主线程被占住了 4194ms——协同轮次仍在走同步通道     # rc=1
```

负向同时给出两种读数，且「进过研讨：是」——这次的红不能用「压根没进研讨」辩解。

**边界**：① 探针会 unload/register 两个 Agent 并落一条任务（deep 本来就是写操作），**注册表里会固定多出两个评审员 Agent**；② 验的是「抑制生效后研讨不冻」，不是「LLM 收敛判断正常工作时的性能」；③ 规则适配器关键词改了，探针会退化成缺席而不是假绿（这就是 `sawCollab` 的用处）；④ D86 那条文案缺陷只登记未修；⑤ 仍只覆盖 Windows 桌面壳，CI 零覆盖。

**6.31 T070：把「没这个能力」和「有这个能力但不在线」拆开（修 D86）**

一句话概括：上一轮登记的 D86 这轮修完。触发场景是真实复现的——重启壳后注册表恢复 4 项、`/status` 报「在线 2｜离线 2」，提交「评审方案」时页面报「请注册对应能力的 Agent」，而那些 Agent 就在 `/list` 里。

| 编号 | 现象 | 根因 |
|---|---|---|
| D86（修） | 页面让用户「注册对应能力的 Agent」，用户照做必然撞 `DuplicateRegistration` | 一句文案盖了两种状态：**没有这个能力**（去注册）与 **有这个能力但不在线**（看状态、接回来）。两种修法相反 |
| D89（观察） | 想验「确实没这个能力」的旧文案，提交「翻译文档」却被受理并跑出三个任务 | 能力匹配是「任一标签相交」，示例团队标签很宽；所以**能力缺口提示在真实使用里几乎只在「已注册但离线」时出现**——这正是那句话的错最常被踩到的位置 |

**修法**：`registry` 加 `find_offline_by_capability`（不改组队口径，只给文案提供事实）；`orchestration` 加 `boundary_message_with_offline`（`offline` 为空原样返回旧文案，不回归）；`engine` 加私有 `boundary_text`——判定放在引擎，因为**只有引擎拿得到注册表**。

**取证**：

```
$ moon test core/engine --target native
Total tests: 87, passed: 87, failed: 0.

# 负向：boundary_text 的离线名单换成 []
("capability_gap_says_registered_but_offline") failed  engine_test.mbt:378    # rc=2

# 界面层（重启壳，在线 2/离线 2，提交「评审方案」）
[主编排]能力「评审方案」已有 2 个 Agent 注册但都不在线（a-1、a-2）——心跳超时即判离线，
不代表能力缺失；先 /list 看状态，要重新接入请先 /unload 再 /register（直接 /register 会撞重复注册）
```

**边界**：① 文案写死了「心跳超时即判离线」的因果；若将来做「恢复时自动上线」，要改的是判定而不是文案。② `find_offline_by_capability` 只认 `Offline`、不认 `Revoked`（吊销是主动处置，不该出现在「接回来」的提示里），这条区分只在注释里、没钉用例。③ `missing` 里任一能力与某离线 Agent 任一标签相交就算「离线侧有人」，N 的口径是「具备其中任一能力」。④ 这条路径仍无桌面壳级自动化（造「注册但离线」状态的成本与 `-CollabProbe` 相当），用人工复现 + 引擎用例代替。

**6.32 T071：两个方向被证据否掉，只补了一句该说的话**

一句话概括：上一轮结尾建议「下一轮做恢复时自动上线，把文案里的因果前提消掉」。这一轮先做它，被规范否掉；换第二个方案，被第十八轮已有的裁决否掉。最后只剩一件真事：重复注册的告警一直是 `error_text` 的裸输出。

| 方向 | 证据 | 结论 |
|---|---|---|
| 恢复时自动上线 | `registry.restore` 明确「在线状态/最后心跳原样保留，恢复后与持久层 0 差异」；`heartbeat_test.mbt` 已有「注册 → 阈值 0 → 判离线 + 告警 + 审计」的正式用例 | 「心跳 = 在线」是 US-2 AC2 的规范行为，不是缺陷。**不做** |
| 幂等重注册 = 重挂 | 代码写完后 `offline_agent_is_not_revived_by_duplicate_register` 立刻红；回查发现第十八轮 D19 已裁决「复活入口在 registry 层，引擎层没有也不该有」 | 改的是规范、不是缺陷。**回退** |
| 补重复注册的文案 | `[告警]注册失败：a-1——重复注册：a-1` 既不说「这次注册什么也没改变」，也不说「想回来走哪条路」 | 只补话，不动一个字节的语义 |

**修法**：`cmd_register` 的 `Err` 分支追加 `duplicate_register_hint(e)`，只在 `DuplicateRegistration` 时返回「（该 id 已在注册表里；重复注册不会刷新状态、也不会复活离线条目——要重新接入请换一条链路：先 /unload 再 /register）」，其余错误返回空串。

**取证**：

```
$ moon test core/engine --target native
Total tests: 89, passed: 89, failed: 0.
$ moon test --target native
Total tests: 254, passed: 254, failed: 0.

# 负向一：提示文案改成 ""
("duplicate_register_hint_names_the_way_back") failed  dup_register_test.mbt:30      # rc=2
# 负向二：去掉 is 判断，让所有失败都挂这句话
("duplicate_register_hint_only_attaches_to_duplicates") failed  dup_register_wbtest.mbt:14  # rc=2
```

负向二第一版写错了：黑盒拿 `/register`（不带参数）去造「非重复失败」，它走的是用法告警、**根本不进 `cmd_register` 的 `Err` 分支**，去掉 `is` 判断也照样全绿——一条永远不会红的用例。改成白盒直连私有 fn 才对得上判据。

**边界**：① 文案把「先 /unload 再 /register」写成唯一回来路径；若将来真做「恢复时自动上线」，这句要一起改。② 白盒用例守的是「只有重复才挂话」，守不住「这句话是否让人看得懂」。③ 本轮无界面级取证——改的是告警文案，引擎用例已能完整读到那句话，壳里再跑一遍只多一层确认。④ 两次方向被否意味着本轮没有产出功能，产出的是一条结论和一句把既有裁决带到用户眼前的话。

**6.33 T072：结算一条永远不会发生的状态**

一句话概括：上一轮边界里有一条「`find_offline_by_capability` 只认 `Offline` 不认 `Revoked`，没钉用例」。这轮去钉它，取证先把这条边界推翻了——**`Revoked` 在运行时到不了**。

| 读数 | 结论 |
|---|---|
| `revoke_and_sync` | `revoke(credential)` + `registry.unregister(agent_id)`（幂等 `try/catch`）：吊销 = 吊销凭证 + 把表项移出注册表 |
| `Registry` 里所有 `online` 写入点 | `mark_online` → `Online`；`mark_offline` / `sweep_offline` → `Offline`。**没有一处写 `Revoked`** |
| 全仓 `OnlineStatus::Revoked` | 除 `types_test` 的 roundtrip 外为零 |

T070 那句边界要更正为：不是没钉用例，是**钉不出来**。但 `/status` 当时写的是 `if Online { online } else { offline }`——「非在线 ⇒ 离线」今天等价，`Revoked` 一旦可达就给出相反建议（离线 = 接回来；吊销 = 不能再接）。

**修法**：`cmd_status` 三态显式 `match`；「吊销」单列且**只在 `revoked > 0` 时出现**；「离线 N，」片段保持连续，既有断言与 grep 口径不变。

**D91**：`OnlineStatus::Revoked` 是不可达状态（plan.md 要求的三态，运行时只有两态）。删变体 = 改规范；让吊销置 `Revoked` 而不移除表项 = 改 D1 语义。**有意悬置**，只把不可达写成用例与文档。
**D92**：用例第一版断言「暂无在线 Agent」，实际文案是「注册表为空」——吊销后走 `RegistryEmpty`，掉线才走 `NeedRegistration`。这条差异正是「吊销 ≠ 掉线」的证据。

**取证**：

```
$ moon test core/engine --target native
Total tests: 92, passed: 92, failed: 0.
$ moon test --target all
257 [wasm] / 257 [wasm-gc] / 280 [js] / 257 [native]，失败 0

# 负向一：Revoked 并回 offline（顺带删掉 unused_mut 的计数变量）
("status_counts_revoked_separately_from_offline") failed  status_revoked_wbtest.mbt:46          # rc=2
# 负向二：吊销栏恒输出
("status_hides_revoked_column_when_zero") failed  status_revoked_wbtest.mbt:56                 # rc=2
("revoke_removes_entry_so_status_never_reports_revoked") failed  status_revoked_wbtest.mbt:76   # rc=2
```

负向一第一次没跑成：并入 `offline` 后 `let mut revoked` 成了 `unused_mut`，`--deny-warn` 直接编译红——**编译器比我更早发现那个计数没人用**；把变量一并删掉才得到真正的「旧写法」。

**边界**：① 造 `Revoked` 条目靠白盒改 `engine.registry.entries`，是**测试专用通道、不是产品能力**；用例守「如果它可达」而非「它现在可达」。② `/status` 是给人看的字符串，脚本若 grep「离线 N」依赖「｜离线 N，」片段连续，本轮保持连续但这条约束没门禁守。③ 没把 `Revoked` 变成可达、也没删它——有意悬置。④ 无界面级取证：「吊销 1」这一栏在界面上造不出来。

**6.34 T073：把「我们说过的话」变成一道门禁（G17）**

一句话概括：前几轮一直在做「把说过的话变成可核对的读数」，但有一类话一直没人守——**文档里复述的数字**。改了常量忘了改 README，G1–G16 全都还是绿的。

| 说法 | 出现在 | 唯一代码真值 |
|---|---|---|
| 「命令表（16 条斜杠命令）」 | README §3 | `/help` 文案的 `APO 命令表（16）：` |
| 「默认 60 秒」 | README §6 | `DEFAULT_HEARTBEAT_TIMEOUT_MS = 60_000L` |
| 「达到轮次上限 10 未收敛」 | README 示例 | `DEFAULT_MAX_ROUNDS = 10` |

**做法**：`scripts/check_doc_constants.sh` → **G17**。不做全文数字扫描（会把「阈值压到 4s 实测」这类一次性读数当成契约），只核对有唯一真值的三组；先验 `/help` 文案自洽（自称 N 条 = 实际列出 N 条），再与 README 比。文档没写某项则跳过。

**D93（本轮最有价值的发现）**：命令数第一版扫**整个 engine.mbt**，得到 16——正好等于真值，但那 16 个来自别的行；`/help` 那行的分隔符是 `" | /exit"`（带空格），旧正则根本匹配不上。**凑巧对上的读数比错的读数更危险**：它不会红，也不会让人发现判据是错的。`--selftest` 用两命令的最小样例跑出「自称 2 条、实际 1 条」，才把它抓出来。
**D94**：新脚本第一次进全量门禁，是 **G12** 先红的（`$doc_rounds（` 多字节紧邻展开）。我写过这条门禁和它的说明，还是在新脚本里犯了同一个错——G12 的价值在于它抓得住写门禁的人。

**取证**：

```
$ bash scripts/check_doc_constants.sh
  ✓ 命令表自洽：/help 自称 16 条，实际列出 16 条
  ✓ 默认心跳：代码 60s = README 60s
  ✓ 轮次上限：代码 10 = README 10
  ✓ 命令表条数：代码 16 = README 16

# 负向一：README「默认 60 秒」→「默认 45 秒」
  ✗ 默认心跳漂移：代码 60s ≠ README 45s（README.md）        # rc=1
# 负向二：代码常量 60_000L → 90_000L（改常量、忘改文档）
  ✗ 默认心跳漂移：代码 90s ≠ README 60s（README.md）        # rc=1

$ bash scripts/check_doc_constants.sh --selftest
  ✓ 一致时不报错 / ✓ 心跳不一致会红 / ✓ 命令数不一致会红
```

两个负向分别从文档侧和代码侧打：**门禁要能在任何一侧漂移时红**。负向二模拟的正是这道门禁存在的理由。

**边界**：① 只核对三个数字（被复述最多、真值唯一的），不是「所有该核对的」——`MAX_PLAN_DEPTH` 等没有稳定句式，硬加只会误报。② 判据是正则 + 句式约定：把「默认 60 秒」改写成「默认一分钟」会被当成「没复述」而跳过——**守得住格式，守不住语义**。③ 不进 CI（同 G16，本机与 CI 读同一份仓库）。④ 它守「文档与代码一致」，不守「文档说得对」。

**6.35 T074：「卸载」只卸了半个身子**

一句话概括：这轮不是从边界来的，是一个问句——`/unload` 到底卸载了什么？答案是：只卸了注册表，没卸执行体。

| 读数 | 结论 |
|---|---|
| `cmd_unload` | 只做 `self.registry.unregister(agent_id)`；`self.runners`（`set_runner` 写入的行为注入表）没被碰过 |
| `sweep_heartbeats_at` 跳过判据 | `!self.runners.contains(agent_id.text())`——有 runner 的条目不参与心跳判定 |

**两条后果，先红后修**：

```
("unload_drops_injected_runner_so_re_register_is_clean") failed  :36   `true` is not false
   → 卸载后重新接入同 id，交付物里出现上一个实例的执行体输出「STALE-RUNNER：旧执行体」
("unloaded_agent_does_not_keep_skipping_heartbeat") failed  :52   `0 != 1`
   → 同一序列后 sweep(now+120s) 标记 0 条：这条 Agent 永不判离线
```

同一件事的两面：**同一个 id 的命运取决于它的历史，而不取决于它当下的配置**。

**修法**：`cmd_unload` 成功分支加 `self.runners.remove(agent_id.text())`。修后 engine 94/94、四目标 259/259（js 282）。

**D95**：卸载半个身子，从 T017 起就在——**没被任何门禁发现，因为它不改变任何一条既有断言**：既有用例里 `/unload` 与 `set_runner` 从未同时出现。这是「用例覆盖面」与「状态空间」之间那道永久的缝。
**D96**：`set_runner` 是覆盖式写入、不检查 Agent 是否在注册表里，「先注入后注册」仍能造出归属不明的 runner。**登记不修**：拒绝注入会牵动装配层的初始化顺序，且没有用户可见差别。

**边界**：① 修后「重新接入 = 干净实例」成为规范；将来的 runners 持久化要一起改。② 无界面级取证：界面上没有「给同一 id 先注入再卸载」的入口（demo 团队自带注入、`/register` 无注入），只有单元层能表达。③ 心跳跳过判据本身没变，只是不再被卸载路径污染——恢复出来的 Agent 一律走虚拟执行、一律受心跳管，这条不对称仍在。④ `/unload` 仍不吊销凭证（旧凭证 Active），这是 D1 定下的分工，本轮没动。

**6.36 T075：`/status` 不知道有人在等它**

一句话概括：我在这台机器前坐下第一件事敲的是 `/status`，而这一行读数回答不了「现在有没有事等着我」。

`/status` 原本报 `Agent N 个（在线…｜离线…）｜任务 N 个｜时钟 N`。任务数是**总量**，不是**待办量**：十二个状态里只有 `WAIT_HUMAN` 是「不看不知道、看了必须动手、不处理就一直停在原地」的，而它在读数里和「没事」长得一模一样。

**先读，再改**（临时 `println`，读完即删）：

```
DBG1=系统状态：Agent 2 个（在线 2｜离线 0，心跳阈值 60s）｜任务 3 个｜时钟 0
DBG2=系统状态：Agent 2 个（在线 2｜离线 0，心跳阈值 60s）｜任务 2 个｜待人工 1｜时钟 0
```

DBG1 还纠正了一个我自己的错判：一次提交跑出的是 **3** 个任务节点（父 + 两级子都在 `tasks` 表里）。第一版用例照「任务 1 个」写，红在 `:33`——**断言里的数字是猜的，不是读出来的**；改法是不锁具体数量，只认「｜任务 」栏位存在（数量属拓扑，栏位属契约）。

**修法**：`cmd_status` 现算 `WAIT_HUMAN` 计数，`> 0` 才出「｜待人工 N」，插在「任务 N 个」之后、「｜时钟」之前——与上一轮「吊销」栏同一条原则：恒为 0 的一栏只让读数变长，不变准。

**负向两向都带电**：

```
① 栏位拆掉 → ("status_reports_waiting_human_and_clears_after_approve") failed  :50  `false` is not true
② 条件放宽成 >= 0 → ("status_has_no_waiting_column_when_nothing_waits") failed  :34  `true` is not false
                    同一条用例  :56  `true` is not false（批准之后也没消失）
```

只做一向（只验「有等待时出现」）时，把条件写成恒真也能过。修后 engine 96/96、四目标 261/261（js 284）、覆盖率 93.3%、G10 16/16、G14 deep 双探针 12ms/4ms 均 sync=0、G16 2 处记账、G17 三读数一致。

**D97**：这一栏是「拉」的，不是「推」的——进入 `WAIT_HUMAN` 那一刻没有任何东西主动发声，界面不跳、提示不响。加一栏解决「看了能知道」，没解决「不看也能知道」。往前一步要先回答「谁在盯」（引擎没有后台时钟，推进全由命令驱动），属架构级改动。
**D98**：报的是个数不是是谁，`待人工 3` 之后仍要逐条 `/task`。本轮不列：`/status` 是一行读数，塞进不定长列表就变成第二个 `/task`。
**D99**：`ABORTED` 也是「事在等人」，但**故意的**不在这一栏里——主动 `/abort` 不该进（人自己停的），`restore` 被动标掉该进（要人 `/retry`），而两者是同一个状态变体、引擎不记「谁让它中止的」。宁缺勿误，修它要先给 `TaskNode` 加「中止来源」，属规范变更。

**边界**：① 无界面级取证：界面造 `WAIT_HUMAN` 需给 Agent 注入恒失败执行体，壳的两种入口（demo 团队自带注入、`/register` 无注入）都造不出——与 T074 同一道坎；G10/G14 验的是界面没被这一行改坏，不是新栏在界面上的长相。② 准确性依赖每个节点 `status` 是权威值，若有路径改状态却不同步 `tasks` 表，读数会漂，这一点没有门禁守。③ `/status` 的「在线 N｜离线 N，」片段连续性仍无门禁守（T072 边界②遗留），新增的 `waiting_note` 只是位置上稳定。

**6.37 T076：横幅是记忆，不是事实**

一句话概括：红条 `awaiting` 是事件流的记忆，不是引擎的状态——敲任何命令都会把它摸掉，刷新之后彻底没有。

界面取证（旧产物 + CDP）：

```
① 提交「高风险：撰写技术方案三」→ banner=⚠ 等待人工裁决：任务 task-201 …
② 只敲一条无关命令 /list        → banner=<none>   而 task-201 仍在等（/status「待人工 1」）
③ 刷新页面                      → banner=<none>；/status 无「待人工」；
                                  恢复摘要「…1 条标记为可重试中断态」
```

②的根因在界面层（`awaiting` 由 `WAIT_HUMAN` 事件置位、`Submit` 清空），③的根因在恢复层（FR-025 不重建组，未完成一概标 `ABORTED`）。

**修法三层**：引擎给唯一真值出口 `Engine::waiting_human_ids()`（`/status` 改用它）；界面新增 `UiMsg::AwaitingSynced(String?)`，装配层在首屏与每轮命令后灌入引擎现状，`Submit` 不再清横幅；恢复摘要补一句「含 N 条原本在等你裁决」。

**改造后读数**：提交 → 横幅在；`/list`、`/status` 后仍在（`/status` 行内含「｜待人工 1」）；`/approve` 后消失（事实变了）；刷新后横幅仍无，但恢复摘要说明「含 1 条原本在等你裁决：刷新不会替你批准，/task 查看后 /retry 重跑」。

**负向三条**：空列表守卫拆掉 → `awaiting_note_is_none_when_nothing_waits` 越界红；`AwaitingSynced` 不生效 → `:213` 与 `:230` 双红；恢复摘要 `waiting_note` 恒空 → `persist_test.mbt:157` 红。

修后 engine 99/99、四目标 264/264（js 292）、覆盖率 93.3%。G10 首轮 14/16（本地模型未在线，2 条按规则跳过、不算红），起 Ollama 后重跑 16/16；G14 deep 双探针 7ms/5ms 均 `sync=0`。

**D100**：刷新把「等你裁决」改写成「等你重跑」。横幅消失是对的（那一刻确实没人等），但性质变了。没修成「保留等待态」：`/approve` 复执要协同组，FR-025 明确不重建组，保留 `WAIT_HUMAN` 会造出「批准了却跑不动」的死路，要修属规范变更。
**D101**：横幅文案变短（派生只有「任务 X 等待人工裁决」，不再复述整段原因）——一行读数不该复述原因，但横幅不再自带「为什么」。
**D102**：`AwaitingSynced` 与 `EngineEventReceived` 同批发出，同步执行下无碍；异步化后会变成真实竞态。

**边界**：① 只在 Windows 桌面壳（CEF）取证，Pages 版未单独验；② 刷新后不能保留等待态；③ 用「高风险」路径造 `WAIT_HUMAN`（不需失败执行体），真实失败上报在同一会话内一致、恢复后同样转中断。

### 6.12 断口登记：6.12–6.37 不存在，且 6.11 吞了三十轮（D127，2026-12-22 补记）

查「小节编号是否连号」时发现的：`### 6.N` 的序列是 **1…11，然后直接 38**。

第一反应是「26 节被人删了」，查下去不是。**6.11 这一节里装着第三十二轮到第六十轮的全部内容**——中间只有一个 `**第三十三轮：…**` 这样的加粗小标题，其余连小标题都没有。也就是说：

- **6.12–6.37 从来没有存在过**，不是被删；
- 编号在第三十一轮之后**停了三十轮**（内容还在，只是不再编号）；
- 第六十一轮（T077）恢复编号时，按印象续写成 `6.38`，而不是 `6.12`。

**不补造那 26 个编号。** 那三十轮的真实记录在 `quality-log.md`，把 6.11 拆成三十节只会造出一堆「编号正确、内容搬过一次」的空壳，而且会把 6.11 里已有的证据链打断。这一节的存在本身是记录：**编号断在这里，原因是当时没编号，不是有人删了东西。**

**这条断口带来一个新判据（G20，T088）**：`### 6.N` 必须**严格递增、无重复**——这能抓住「某一节被吃掉导致后面错位」和「同一编号写两次」；跳号**不判红**，但每次跑门禁都会把跳号区间打印出来（现在是 `13–37`）。可判的判，不可判的成为读数——这比假装连号更接近事实。

### 6.38 T077 · 形式化证明：证模型，不证二进制，公理必须显式（G18）

**要解决的问题**：`proof/` 里的 Lean 证明一旦存在，最容易被读成「整个系统已被形式化验证」。而它证的是**模型**——模型是 `core/task/task.mbt` 那张十三态表的抄本。抄本会漂：改了一边、另一边一动不动，`lake build` 依旧全绿，「已证明」就成了假话。所以证明与对表必须同时在，且对表要能被门禁跑。

**工程**：`proof/` 独立 Lake 工程，`leanprover/lean4:v4.36.0`，**不引 mathlib**（只要 core，克隆下来就能编，1–2 秒）。32 条定理，零 `sorry`。

```
Apo/Status.lean          十三态 + next（legal_transitions 逐条抄本）/ canTransition / isTerminal
Apo/StatusTheorems.lean  终态无出边 / 不可迁移 / 非终态必有出边 / 终态恰好两个 /
                         离 WAIT_HUMAN 仅两条路 / COMPLETED 唯一出口 / COMPLETED 不能中止 /
                         十三态全可达 / 无边指回 INIT
Apo/Digest.lean          Body / digest（公理 A1）/ digest_injective（公理 A2）
Apo/Audit.lean           Record / ChainOk（verify 的模型）/ 三条篡改定理
Apo/Axioms.lean          A1 A2 A3 集中一页
```

**三条篡改定理**（依赖 A2）：

| 定理 | 内容 |
| --- | --- |
| `tamper_body_detected` | 改 body 不重算 hash → 链不良构（必被发现） |
| `rehash_breaks_next` | 改 body 且重算本环 hash → 下一环 prev 对不上（断在下一环） |
| `chain_link_is_forced` | 良构链里下一环 prev 必等于本环 hash（关系不可只改一头） |

**公理边界（本轮最值钱的产出）**：A2 = SHA-256 碰撞自由，至今无人证明。若它被攻破，`tamper_body_detected` 依然是定理，但保证的内容从「篡改会被发现」变成「能找到碰撞的人可以让篡改不被发现」。**证明不失效，解读要变**。A3 = 模型与实现一致，不是 Lean 里的 `axiom`，而是 `proof/README.md` 的人工对照表——MoonBit 与 Lean 之间没有语义桥，任何「自动对齐」都是把翻译层的问题往后推一格。

**门禁 G18**（`scripts/check_proof.sh`，接进 `quality_gate.sh` 末位）：

```
bash scripts/check_proof.sh             # 出边集合对表 + lake build
bash scripts/check_proof.sh --selftest  # 5 条自检
bash scripts/check_proof.sh --strict    # 没有 lake 也算失败（CI 用）
```

对表**比集合，不比条数**：第一版数「每态几条出边」，`WORKING => [CONVERGED,…]` 改成 `[AGGREGATE,…]` 条数不变、语义全变，门禁会绿（D105）。现在输出 `STATE:T1,T2` 逐行 diff，自检第五条专守「同数异向」。

```
$ bash scripts/check_proof.sh
  ✓ 13 态出边逐条一致（含指向，不只是条数）
  ✓ 模型侧定理 32 条
  ✓ lake build 通过（lake，proof/ 一次编完）
✓ 模型与代码对表一致（13 态 / 32 条定理）
```

自检 5/5：一致不报错 / 代码侧多一条出边红 / 模型侧多一条红 / 模型侧少一态红 / 同数异向红。

**负向取证（要求红在目标定理自己的行号上）**：第一版只看 rc，三条都红在语法崩——那只能证明文件被改坏，证明不了定理在盯东西。收紧后：

```
N1 next COMPLETED 加 ABORTED   → StatusTheorems.lean:48 与 :50 双红（区间 44-53）
N2 公理 digest_injective 改名  → Audit.lean:60 Unknown identifier（区间 50-65）
N3 ChainOk 的 hash 项换恒真    → Audit.lean:44（区间 43-49）
恢复 rc=0，PRECISE_ALL=True
```

N2 最有意义：它证明篡改定理**真的依赖**那条公理，不是空转。

**D103（形式化反过来修了代码文档）**：`core/task/task.mbt:12` 原注释「任意活跃态可 → ABORTED」比表宽——COMPLETED 不是终态也不能中止。写 `completed_cannot_abort` 时撞上，注释已收紧，并指向该定理。**D104**：`is_terminal` 在 MoonBit 侧位于 `commands_query.mbt`，离类型定义远；G18 只守 `legal_transitions`，`is_terminal` 的集合一致性靠人。**D105**：已修（见上）。

**边界**：
① 证的是模型，不是 MoonBit 二进制；一致性 = A3 = 人的责任。
② **签名、重放、时间窗、并发全部未建模**。`AuditRecord.signature` 与套件校验一个字没写。
③ `Reachable` 是「存在路径」，不是「调度器会走」；证明规则自洽，证明不了规则被执行。
④ 本机有 Lean，**CI 没有**：G18 在 CI 打 `SKIP lake build` 不红（`--strict` 才强制）。**CI 绿 ≠ 证明编过了。**

### 6.39 T078 · 模型自己对表，撞出一个真实缺口（D106/D107/D108）

**起因**是 D104：上一轮 G18 只守 `legal_transitions`，`is_terminal` 的集合一致性靠人。补这组对表时撞出三份互相打架的证据：

```
① commands_query.mbt:68  is_terminal = {COMPLETED, ABORTED, AUDIT_PERSIST}   三个
② proof/Apo/Status.lean   isTerminal  = {ABORTED, AUDIT_PERSIST}             两个（上一轮抄错）
③ 全仓 advance_push( 的实参  没有任何一处是 AUDIT_PERSIST
```

**D106**：`is_terminal` 管「还能不能变」，`legal_transitions` 管「允许往哪走」——两个谓词共用一个名字「终态」。合起来的事实是：**`AUDIT_PERSIST` 是设计里存在、实现里没接线的状态**。

**为什么不改行为**：把 COMPLETED 移出 `is_terminal`，`persist.mbt:273` 的 `!is_terminal(node)` 会把刷新后的已完成任务标成 ABORTED（灾难）；删掉 `COMPLETED → AUDIT_PERSIST` 要改 FR-013 十三态（规范变更）。所以本轮只做三件事：

1. 模型对齐实现：`isTerminal` 三态；另引入 `isSink`（表意义上的无出边）把两个概念分开（D108）。
2. 矛盾显式成定理，一枚会自爆的提醒：

```lean
theorem completed_is_terminal_but_has_exit :
    isTerminal COMPLETED = true ∧ next COMPLETED = [AUDIT_PERSIST] := ⟨rfl, rfl⟩
```

3. G18 加两组检查：**终态集合对表** + **死状态扫描**（表里有、`advance_push` 没人写）。

```
$ bash scripts/check_proof.sh
  ✓ 13 态出边逐条一致（含指向，不只是条数）
  ✓ 终态集合一致：ABORTED AUDIT_PERSIST COMPLETED
  ✓ 死状态扫描：AUDIT_PERSIST 从未被写入（已登记，见 D106）
  ✓ 模型侧定理 33 条
  ✓ lake build 通过（lake，proof/ 一次编完）
✓ 模型与代码对表一致（13 态 / 33 条定理）
```

**D107：定理全绿、结论全错，是形式化最丢人的失败方式。** 上一轮 `isTerminal` 抄成两态，`terminal_iff` 就一直「证明」一个实现里不成立的结论。A3（模型≡实现）挡不住这个——它本来就说靠人。所以能机器化的部分必须机器化：现在自检第 6/7 条分别守模型侧与代码侧的终态漂移。

**负向 4/4**（新增 N4，模拟「有人修好一半」）：

```
N4 把 COMPLETED 移出终态 → StatusTheorems.lean:38（completed_is_terminal_but_has_exit）红
N1/N2/N3 与上一轮同位置
```

**G18 自检 8/8**：一致 / 代码侧多边 / 模型侧多边 / 模型侧少一态 / 同数异向 / 模型侧终态漂 / 代码侧终态漂 / 新死状态。

**边界**：① 死状态扫描只认 `advance_push(` 的实参（覆盖引擎 40 处推进），绕过它直接 `transition` 会漏；② 「AUDIT_PERSIST 从未被写入」是当前代码事实，不是设计意图——该接还是该删要规范回答（D106 挂着）；③ 模型≡实现仍是 A3，本轮只是把可机器化的三个角落搬进门禁。

#### 附：全量门禁第一遍红在 G14（D109）

第一遍全量 **rc=1**，红在 G14 只读探针：`TypeError: Cannot read properties of null (reading 'innerText')`。本轮没改任何 UI 代码——「红的理由与本轮改动无关」是第一个信号。同一份产物单独重跑 deep → rc=0。

这是竞态：CDP `/json/list` 已列出 page（CEF 建帧），但 DOM 还没提交，`document.body` 为 null。

**D109：会偶发红的门禁比没有门禁更坏**——它训练人「红了就重跑」，下一次真红也会被当偶发吞掉。

修法：`desktop_smoke.ps1` 新增 `Wait-DomReady`，首屏前轮询 `document.body ? readyState + childElementCount : "null"`，等 body 出现且离开 `loading`（15 s 上限，200 ms 一次）；**等不到照样抛错判红**，真白屏不放过。

负向取证：把该闸默认超时临时改 0 → G14 rc=1，错误精确落在闸自己的 `desktop_smoke.ps1:150`；恢复后哈希一致（`RESTORED=True`），再跑 deep rc=0。**能证的**：闸会红；**不能证的**：复现了那次竞态（一次性，未复现）——所以只能说「加闸后连跑两次都绿」，不能说「竞态已消除」。

**顺带查出的更坏形状**：只读分支原本没有「首屏为空就判红」的判据，只数 `身份码` 行。那次竞态若读到**空串**而不是抛错，探针会**绿**。本条只登记，未加判据（要同时定义「什么算正常首屏」，放下一个增量）。

**D110（门禁文案与读数不符）**：G18 自检从 5 条加到 8 条，`quality_gate.sh` 的 pass 文案仍写着那 5 项名字——「8 条全绿」的同时对外宣称 5 项。这正是 G17/G18 各自要治的病，门禁自己犯了。修法：条目名改成从本轮日志里取（`grep '^  ✓' … | sed … | paste -sd'/'`），以后加检查项不必改这句；读数现在是「8 条（一致时不报错/代码侧多一条出边/…/新出现的死状态）」。**边界**：动态文案只保证「条数与名字」与实测一致，不保证「每条真在验它名字所说的东西」——名字仍靠人写。

### 6.40 T079 · 白屏会被读成「0 个 Agent」（D111）

**起因**：T078 的 D109 顺带查出只读探针不判首屏是否成立。上一轮只登记，理由是「要同时定义什么算正常首屏」。这一轮定义并接线。

**先取证**：把桌面壳导航到 `about:blank`，用 **HEAD 版**探针跑（`git show HEAD:` 导出）：

```
[2/4] 首屏：
[3/4] 已注册 Agent：0 个
[4/4] 只读探针结束（未提交任务）      rc=0
```

**D111：一个合法的读数会让假绿隐身。**「0 个 Agent」是正常读数（新 profile 即如此），所以白屏与空配置结论完全一致。判据必须先于读数。

**判据（窄，不数内容）**：非空 → 顶栏「APO 编排台」→ 顶栏「任务 N」→ 顶栏「消息 N」→ 四分区标题齐全（Agent 列表 / 任务树 · 状态 / 协同组 / 审计日志）。**故意不判** Agent 个数、任务条数、审计条数——那是被测状态。

**修后同一场景**：`[3/4] 首屏判据不成立：首屏为空…` → `rc=1`，且不再输出任何读数。

**自检**：`desktop_smoke.ps1 -Selftest` 六条（正样本取自真实首屏骨架；负向五项：空串 / 纯空白 / 只剩标题 / 缺分区 / 未渲染源码），实测 `SELFTEST: firstscreen 6/6`。接进 G14 常态段，位置在**产物检查之前**（CI 上产物不在位也要能验判据）；产物缺席分支的 `exit 0` 改成 `exit "$STATUS"`。

**边界**：① 形状判据不证明内容正确；② 端到端负向只验「全空」，「半渲染」仅纯文本自检覆盖；③ 五条负向是我构造的样本，证明的是「判据会红」，不是「这些形状真发生过」。

### 6.41 T080 · 判据在自检里会红，不等于它在真壳上会红（D112/D113）

**起因**：T079 自留的边界②「半渲染只有纯文本自检覆盖」。自检喂构造字符串，真壳里文本由渲染器产出——中间隔着渲染路径。

**先看清结构**：CDP 抓首屏骨架，四个分区是并列的 `section.apo-panel`（各带 `h3` 标题），所以「删掉一块」是局部可控操作，不是把整页拆掉。

**注入取证**（`bash scripts/check_desktop_runtime.sh --inject`）：

```
✓ 「审计日志」已从页面移除（剩余 3 个分区）
✓ 删掉分区后探针判红，且原因指向具体分区
    [3/4] 首屏判据不成立：缺分区（匹配 /审计日志/）
✓ 重启后首屏恢复（判据通过）
EVIDENCE: cond=verified+inject
```

**D112**：三条同时成立才算证据——探针红、原因指向那个分区、重启后恢复。只看 rc，「删坏整页」和「精确认出缺哪块」是同一件事（那是**范围外的红**）。

**工具自己的 bug 最像结论**：第二版注入用 here-string 拼接，`(ConvertTo-Json $Title)` 不执行，`want` 恒不相等，而 eval 合法成功 → 报「`PANEL_NOT_FOUND`（现有分区：…|审计日志）」。工具的错误被读成被测对象的错误。

**负向三条**：`--inject --deep` 互斥 rc=1；端口已有实例时**拒绝**（`EVIDENCE: cond=port-busy`，不破坏别人环境）；注入段结束前必重启复核。

**D113**：`New-CdpSocket` 里 `ConnectAsync(...).GetResult()` 的 `VoidTaskResult` 没吞掉，跟着 `return @{...}` 进管道，`$conn` 实际是两项——`$conn.Socket` 仍能取值是靠 PowerShell 成员枚举，是运气不是接口。已加 `[void]`。

**边界**：① 只验「删一个分区」；② `.apo-panel` + `h3` 是判据/自检/注入共用假设，UI 换结构会报「找不到分区」（工具与界面不一致，非产品缺陷）；③ `--inject` **不进** `quality_gate.sh`，按需跑。

### 6.42 T081 · 同一个状态两个出口叫两个名字（D114）+ 新门禁 G19

**起因**：上一轮挂着的 D106（`AUDIT_PERSIST` 该接线还是该删）需要文案论据，翻出**两套状态文案表**——命令层 `core/engine/commands_query.mbt:9 status_text` 与界面 `shell/ui/ui.mbt:251 task_status_text`，13 态对下来差 5 条（`INIT` 初始化/待接收、`CREATE_GROUP` 建组中/组队中、`ESCALATE_TO_TOP` 逐级上报/上报主编排、`HUMAN_RESOLVED` 人工已决/人工已裁决、`AUDIT_PERSIST` 审计存证/审计落盘）。

**判断**：不要求两套逐字一致——文本出口要短要齐，界面 chip 要像人话。门禁的职责不是替产品定字眼，而是**让分叉被记账**。

**新门禁 G19** `scripts/check_status_wording.sh`：解析两处函数体（anchor 行 → 第一个行首 `}`）→ 双边差 → 与 `spec/apo-orchestrator/status-wording.tsv` 对照；新差异红，登记腐烂也红。

```
$ bash scripts/check_status_wording.sh --selftest
  ✓ 一致时不报错
  ✓ 未登记的差异会红
  ✓ 差异已登记时不报错
  ✓ 登记表腐烂（差异已消失）会红
SELFTEST: wording 4/4

$ bash scripts/check_status_wording.sh
  ✓ 两套文案表各 13 条（命令层 13 / 界面 13）
  ✓ 差异与登记表一致（已登记 5 条，没有未登记的分叉）
```

**端到端负向**（真仓库，不是自检构造串）：把 `ui.mbt` 的 `ABORTED => "已中止"` 临时改 `"已取消"` → `✗ ABORTED 已中止 已取消` rc=1；恢复后文件哈希一致。

**D114**：同一概念两个名字 = 概念自己没收敛。它与 D106（`AUDIT_PERSIST` 从未被写入）、G18 的死状态读数指同一件事：这一态是规范里的意向，不是实现里的功能。

**边界**：① 只覆盖这两个函数，第三个出口（JSON/日志/CLI）不自动纳入；② 只比文本不比语义；③ 那 5 条差异仍需产品拍板，G19 只保证「不会悄悄多一条」。

**门禁**：G19 接进 `quality_gate.sh`（自检 + 正跑两段，pass 文案从日志动态取——D110 的教训）。

**远端（06aab93）**：`stable_check #84` success 1m49s、`ui_gate #77` success 1m48s、`pages-deploy` 三次读不到（记证据不足）。复查把悬账结清：`#81`（8f9c6f3）与 `#82`（4a99c85）都是 **6/6 job 全报 Internal server error**、903s/906s（成功中位数 108s），平台侧整 run 故障，退 3，不构成门禁结论。

**远端（401085c）三绿**：`stable_check #85` success 6m15s、`pages-deploy #85` success 40s、`ui_gate #78` success 1m48s，判定 3 个 workflow 均为 success（退出码 0）。订正：`pages-deploy` 对 06aab93 当时是**读不到**，后来读到 `#84 success 1m8s`。

**D115**（当轮修）：读 job 页失败时，旧代码把「结论已是 failure、只是归因读不到」塞进 `unknown`（那是给「还在排队没结论」的容器），最终说成「不能判红也不能判绿」——**已知红被写成了没有结论**。改成独立容器 `attribution_unknown` + 文案函数 `attribution_verdict()`（「红是结论不是猜测，缺的只是红在哪一步」），自检加第 7 条断言这句话含「结论为 failure」且不含「不能判红也不能判绿」，7/7 通过。诚实标注：这次**没有**把 #82 判成红——修完再读是平台侧 6/6；救回的是口径，不是判据。

### 6.43 T082 · 把「将来可能有第三张表」变成「现在拦住第三张表」（D116）

**起因**：T081 自留的边界①——「将来出现第三个出口（JSON/日志/`--json`），G19 不会自动纳入」。取证发现这个「将来」已经在了，只是没人数过。

**取证**（判据是「构造子到字符串的映射」，不是搜中文词——后者会命中消息与注释）：

```
13 core/engine/commands_query.mbt
13 core/engine/zz_debug_test.mbt      ← 第三处
13 shell/ui/ui.mbt
```

第三处是 `core/engine/zz_debug_test.mbt:65 status_debug`，baseline 自带，13 个分支输出**英文构造子名**。所以准确形状是：有第三张映射表，但它不写文案。

**判据因此写成**：全仓不许出现「构造子 => **含中文**的字符串」，除非落在那两个登记函数的行区间内。英文映射不拦——`status_debug` 的 match 无 `_` 分支，新增第 14 态会让它**编译失败**，它是穷尽性守卫。

**实现**：`range_of`（anchor → 首个行首 `}`，现算行区间，不硬编码）+ `third_hits`（grep `=> "…[一-龥]"`）+ `audit_third`（`path:start:end` 区间判定；解析不出行号也算违规，不静默跳过）。

**自检 6/6**（新增两条，喂的是 grep 输出形状 `path:line:text`）：

```
✓ 第三张表落在登记函数区间内 → 不报
✓ 第三张表落在区间外 → 红
SELFTEST: wording 6/6
```

**端到端负向**：往 `shell/ui/view.mbt` 追加 `INIT => "初始化中"` → `✗ 未登记的第三处文案：shell/ui/view.mbt:81:    INIT => "初始化中"`，rc=1；`git checkout` 恢复后干净。

**正跑**：`✓ 全仓没有第三张状态文案表（26 条中文映射，全在这两个函数里）`——26=13×2，`status_debug` 的英文 13 条没被数进来，符合判据。

**D116**：把「将来会有的问题」写成边界，就等于把它留给了将来。写边界①时想的是「JSON 导出还没做」，实际一 grep 第三出口早在仓库里。**边界保护的是写它的人，不是读它的人。**

**门禁（三遍）**：第一遍 rc=1 红在 G14 `EVIDENCE: cond=stale-artifact`——`view.mbt` 被负向实验追加过又 `git checkout` 恢复，内容回 HEAD 但 mtime 变新，mtime 判据因此判「产物落后于源码」。**D117**：方向是对的（宁可要求重打包，也不让旧产物冒充当前代码），代价是负向实验后必须重打包一次；本轮已重打包并复跑。第二遍 rc=0 但**pass 文案仍写 4 项**（自检已 6 条）——D110 重犯，修法与 G18 一致：条目名从日志 `grep '^  ✓' | sed | paste -sd'/'` 动态取。第三遍 rc=0，文案正确列出 6 个条目名，覆盖率 93.3%。

**远端（74376a4）三绿**：`stable_check #87` success 2m2s、`pages-deploy #87` success 38s、`ui_gate #80` success 1m45s，退出码 0。

**边界**：① 只抓 `构造子 => "…"` 字面量，`if/else` 或用变量拼的文案抓不到；② `[一-龥]` 依赖 UTF-8 locale，失效表现是命中变少，所以命中数（26）被打印出来；③ 扫 `core/ shell/ desktop/` 全部 `*.mbt` 含测试文件（在测试里复制一张表同样危险；`zz_debug_test.mbt` 合法是因为写英文，不是因为叫 test）。

### 6.44 T083 · 把 mtime 换掉：代理指标错的是方向，调不准（D118）

**起因**：T082 记的 D117——G14 用 mtime 判「产物落后于源码」，于是「改一行 → 验 → `git checkout` 改回来」会让它误判 `stale-artifact`。上一轮记成「判据保守性」，本轮改口：**代价被量出来了**——每次负向实验都要重打包（2 分钟）再跑全量门禁（13 分钟），而收益用内容指纹可以无损拿到。一个判据如果每次正常实验都要额外付费，人就会开始绕开它。

**mtime 错在方向，不在精度**：

| 发生了什么 | mtime | 应判 |
| --- | --- | --- |
| 改了内容、没重打包 | 新 | 陈旧 |
| 只碰了文件（保存/checkout/touch） | 新 | **不陈旧** |
| 重打包了 | 新 | 不陈旧 |

前两行 mtime 同一个读数，正确答案相反。调阈值修不了——它没有「内容」这个维度。

**修法**：`scripts/proton/source_fingerprint.sh`（一份算法，打包与门禁共用）：`dist shell desktop/app core` 下 `*.mbt`/`*.js` 按路径排序，每行「文件 hash + 相对路径」再总体 sha256（路径进哈希，否则「内容换位」会被算成没变）。`package.sh --release` 末尾写 `desktop-dist/apo/build-fingerprint.txt`；G14 在启动壳之前比对：

```
- 产物没有指纹（老产物），退回 mtime 判断：没有源码比产物新     ← 回退必须说出来
✓ 产物指纹与当前源码一致（4398d968184b…，87 个源文件；mtime 不参与判定）
✗ 产物落后于源码：产物 4398d968184b… / 源码 3743a82dec56…（cond=stale-artifact）
```

**负向（D117 修复的直接证明）**：给 `view.mbt` 追加一行注释、不重打包 → 红且**壳都没起**（stale 段在启动前），`NEG_RC=1`；`git checkout` 改回（mtime 仍新）→ `✓ 指纹一致`，`BACK_RC=0`。**同一场景上轮红、这轮绿，产物内容一个字没变。**

**自检 4→6 条**（`--selftest` 共 8 条 ok）：⑤ 先写指纹再 `touch` 同一文件 → 不判陈旧（对准 D117 发生条件）；⑥ 改内容 → 判不一致（证明指纹不是恒真）。

**D118**：mtime 在 T060 是对的（抓到过「exe 是 12/14、main.js 是 12/16」的真陈旧）；但当「碰文件」成为常见动作，它就系统性产生假红。判据要跟着**工作方式**变，不是跟着精度调。

**门禁**：两遍都 rc=0；G14 摘要带 `；产物指纹 4398d968184b…（内容判据，不用 mtime）`——判据换了只在明细里可见，读摘要的人会以为还在用 mtime。覆盖率 93.3%，本轮不改 MoonBit 代码。

**远端（645333e）三绿**：`stable_check #89` success 1m52s、`pages-deploy #89` success 42s、`ui_gate #82` success 1m40s。

**边界**：① 只覆盖 `*.mbt`/`*.js`，字体图标样式表不在内（原本也不在 mtime 范围）；② 产物目录被替换或手动拷 exe 时无指纹 → 走 mtime 回退，回退不减配；③ 指纹在 `.gitignore` 内，不进仓库、不影响 CI；④ CI 上产物缺席（`cond=expected-absent`），这条判据在 CI 不生效。

### 6.45 T084 · 登记表只守一个方向，等于没守（D119 / D120 / D121）

**起因**：`AUDIT_PERSIST` 悬了两轮（T078 撞出「从未被写入」、T079 记成「未接线 or 该删」，都写「等规范拍板」）。本轮先查它是什么，不先改代码：

| 查的地方 | 事实 |
| --- | --- |
| `spec.md` | 13 态清单里有它；**没有任何 FR 说它何时进入、进入后做什么** |
| `core/engine/persist.mbt:127` | 审计链**确实落盘**（`port.save(NS_AUDIT, …)` + `restore`），作为 persist 的伴随动作完成 |
| `proof/Apo/Axioms.lean:47` | 只有 `model_status_count = 13`；**没有「它不可达」的定理** |

结论：它不是「未接线的功能」，也不是「该删的状态」，是**规范里的一个空洞**——规范没定义的事，实现不接线是对的。于是问题改写为：**谁有权把它关掉**。

**D119（G18 死状态白名单只判单向）**：往 `core/engine/execution.mbt` 追加一句 `advance_push(…, AUDIT_PERSIST)`：

```
改前：✓ 死状态扫描：每个状态都有写入点      WIRE_RC=0     ← 一行代码把 D106 关掉了
改后：✗ 登记的死状态已经被写入：AUDIT_PERSIST  WIRE_RC=1
      代码可能没错，错在账：D106 的结论（接线还是删状态）要重写，别让一行 advance_push 替规范拍板。
恢复：✓ 模型与代码对表一致（13 态 / 33 条定理）  BACK_RC=0
```

修法：新增反向判定 `revived`（登记了但实际不在 dead 里 → 红）。这是 T081 给 G19 定过的后半句规矩（登记了但差异消失 → 也红），G18 自己那张同类登记表没照做。

**D120（自检五条负向用例共享一个红因）**：给 G18 加第十条时先写「前提自证」（无死状态的树必须绿），它立刻失败——旧自检第④条用 `>>` 把那行补到了 `isTerminal` 之后，`next` 里从此缺一条出边：

```
✗ 模型侧解析到 3 条状态出边（应为 4）
✗ 状态出边不一致（< 代码 / > 模型）：  < AUDIT_PERSIST:
```

于是 ⑤⑥⑦⑧ 四条的红**全来自「模型比代码少一条出边」**，与各自要测的规则无关；四个 ✓ 读起来像四条证据，其实只有一条。修法不是把 `>>` 挪对位置（下次还会写错），是 `reset_tree()` 让每条用例从同一处基线出发，并给⑧补对照组⑨、给⑩补前提。自检 8 → **10 条**：

```
  ✓ 一致时不报错 / 代码侧多一条出边会红 / 模型侧多一条出边会红 / 模型侧少一个状态会红
  ✓ 同数异向会红 / 模型侧终态集合漂移会红 / 代码侧终态集合漂移会红 / 新出现的死状态会红
  ✓ 补回写入后（无死状态）为绿     ← ⑨ 八的对照组
  ✓ 登记的死状态复活会红           ← ⑩ 白名单的对照组
SELFTEST=0
```

**D121（内容指纹对行尾敏感）**：本轮第一次跑全量门禁就红在 G14——`产物 4398d968… / 源码 14add10d…`。源码语义没变（改一行再 `git checkout` 回来），查下去是 `core.autocrlf=true`：`git checkout` 把工作区写成 CRLF（21513 字节 / 653 个 CR），HEAD 是纯 LF（18473 字节），`git diff` 认为没变、编译器认为没变、只有指纹认为变了。三者里后两者才是这道门禁要回答的问题，所以错的是指纹——它多算了一个与答案无关的维度。修法：算 hash 前 `tr -d '\r'`，**只归一 CR，其余任何字节都算变**。实测同一棵树两形态同指纹：

```
CRLF=165799a2ae18… / LF=165799a2ae18… / 产物记录=165799a2ae18…
```

G14 自检 6 → **7 条**（新增⑦「行尾由 LF 变 CRLF → 不判陈旧」）。注意指纹算法本身变了，旧产物记的是旧算法的数，因此本轮必须重打包一次——**判据升级要重建基线**，得显式说出来。

**门禁**：两遍 rc=0（第一遍红在 D121，修后两遍全绿）；G10 16/16（第一遍 14/16，两条因本地模型探测失败跳过，起 Ollama 后转真通过）；G14 深验 LLM 真参与（`qwen3:8b`）、指纹 `165799a2ae18…`；G18 自检 10 条 / 正跑 5 条 ok；覆盖率 93.3%。

**远端（623a500）三绿**：`stable_check #91` success 1m46s、`pages-deploy #91` success 38s、`ui_gate #84` success 1m45s。

### 6.46 T085 · 规范从来没参与过对表（D122）

**起因**：上一轮查 `AUDIT_PERSIST` 时顺手发现「不只它，十三态全都只有名字」。FR-013 写的是「MUST 覆盖十三态及**全部合法迁移**（含 … 分支）」——这句话声称覆盖一个集合，而那个集合从来没被列出来过，只给了一个分支当例子。

**取证**：`spec.md` 没有过渡表、`plan.md` 没有（都只有名字清单）；表只在 `core/task/task.mbt` 的 `legal_transitions` 与 `proof/Apo/Status.lean` 的 `next` 里——**这两份是同一份东西的源与抄本**。G18 从 T077 起守的就是这两者一致：改一条边，两边一起改，两边一起绿，规范一动不动也说得过去。

**修法**：`spec.md` 在 FR-028 后新增「FR-013 附：状态过渡表」，13 行穷举；`check_proof.sh` 新增 `spec_counts()`（锚 `^#### FR-013 附`、按 `|` 分列、右侧抓反引号构造子），与 `moonbit_counts` 逐条比。三方成环：**spec ←→ 代码 ←→ Lean**。

```
  ✓ 13 态出边逐条一致（含指向，不只是条数）                  ← 代码 ←→ Lean（T077 起）
  ✓ 规范过渡表与代码逐条一致（13 态，spec.md ←→ task.mbt）   ← 本轮新增
```

**必须写在明面上的代价**：这张表是**从既有实现追认来的，不是从需求推导来的**。追认会把「实现已经这样了」写成「需求本来如此」，所以本轮只穷举、一条边都没改。

**追认立刻给出的两件事**（在代码里读不出来，排成表就一眼可见）：① `COMPLETED` 有出边、`ABORTED` 没有，所以 `task.mbt` 注释那句「任意活跃态可 → ABORTED」对 `COMPLETED` 不成立；② `COMPLETED → AUDIT_PERSIST` 是全表唯一一条通向「规范无定义状态」的边（D106）——它现在显形在规范里，不再只埋在 `advance_push` 的调用点。

**D122（自检样本形状 ≠ 真实形状）**：第一版解析器「遇到第一个非表格行就结束」。自检 12 条全绿，正跑却 `✗ spec 侧解析到 0 条`——真实那张表上方有三段说明文字，锚与表之间第一个非空非表格行就把它关掉了；自检的临时表里锚下紧跟就是表。与 D120 同族（那次是五条负向用例共享一个红因）。修法：结束条件由结构定（遇到下一个 `#` 标题），不由内容形状定。可复用判据：**解析器的结束条件该由文档骨架定，不该由排版习惯定。**

**负向**（真仓库，把 `WORKING` 的 `CONVERGED` 改成 `AGGREGATE`，条数不变、指向变了）：

```
✗ 规范过渡表与代码不一致（< spec / > 代码）
    < WORKING:ABORTED,AGGREGATE,CONFLICT_ESCALATE
    > WORKING:ABORTED,CONFLICT_ESCALATE,CONVERGED
NEG_RC=1        恢复后 ✓ 一致  BACK_RC=0
```

只报一行差异——13 条里错一条时说「不一致」不够，得说清哪一条。自检 10 → **12 条**（⑪ spec 多一条边、⑫ spec 少一态）。

**边界**：① 只对「过渡表」这一件事，「MUST 覆盖全部合法迁移」的其余部分仍靠人读；② 追认性质未变，若产品认为某条边不该存在，红的会是代码；③ 表被改成列表或锚点改名会让解析到 0 条，`sp_n -ne EXPECT` 会先红，不会静默比空集；④ 本轮不改 MoonBit 代码。

### 6.47 T086 · 「只用标题当锚点」这个动作没有护栏（D123 / D124）

**起因**：上一轮把 D123 写成「门禁覆盖不到，只能靠人」。这一轮不服这句话——「覆盖不到」是一个待办，不是结论。

**取证（D123 的形状）**：三次事故是同一个动作——用一行标题当 `Edit` 的 `old_string`，`new_string` 里却没把它带回去：

| 次数 | 被吃掉的 | 变成什么 |
| --- | --- | --- |
| 1 | `## 7. 规范漂移迁移说明` | 正文还在，§7 变成挂在 6.45 后面的无主段落 |
| 2 | `## 逃逸缺陷回写通道（L4 外环）` | 同上 |
| 3 | `### 边界` 下的第 ① 条 | 标题与 ② 粘成 `### 边界；② 追认性质未变…` |

三次都是**当场发现、当场修回**，而「当场发现」靠的是恰好又写到附近。文件语法正确、渲染正常、其它门禁全绿——这类缺陷没有任何一层会拦。

**修法**：新门禁 G20 `scripts/check_doc_structure.sh`，只问结构、不问内容：

```
✓ 二级标题清单与基线逐条一致（67 条，6 个文件）
✓ 报告 HTML 标签配平（19 类标签开闭相等）
✓ 报告小节数 == 标题数（72 节）
```

- 标题清单存 `spec/apo-orchestrator/doc-structure.tsv`，按文件分段、按出现顺序。删一节 → 第 N 个标题对不上；改名 → 同位置文本不同；中间插一节 → 后面全部错位。三种都报「基线 / 实际」两行原文。
- 「一节一个 `<h2>`」比「标签配平」更严：它能抓出「段尾被截断、整节丢了半截」。

**D124（本轮最值钱，而且它揭穿的是我自己）**：报告配平我手工打印了三十多轮，每轮都报 `p=459/474`，每轮都写「差 15 为既有基线」。这一轮把它写进脚本才去查那 15 是哪来的：

```
<p>        459
<p class=   15   ← 这 15 个从来没被数过
</p>       474   459 + 15 = 474
```

**差额 15 全部来自 `<p class="callout">`**——我的正则用精确的 `<p>`，漏掉了带 class 的开标签。也就是说：一个从未被解释的读数，被「基线」这个词合法化了三十多轮。改成正则 `<p[ >]` 之后，19 类标签**全部差 0**。

与 D118/D121 同族（判据对不准它要回答的问题），但这次更难看：那不是判据选错了代理，是**数数数错了，然后用「基线」两个字把错数固定成了正常**。

自检 7 条，其中第 ⑥ 条是 D124 的对照组，且**直接断言计数**而不是脚本退出码（① 已经在断言退出码，两条只断言同一件事就等于只有一条，D120）：

```
✓ 一致不报错 / 删节 / 改名 / 插节 / 少 </div> / <p class=…> 计 1/1 / 补回为绿
```

**端到端负向**（真仓库）：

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

负面读数正好复述了 D123 的原始症状——「标题被吃、正文还在」在门禁里长这样。

**边界（四条，这段决定了它敢声称什么）**：

① **它挡「无声消失」，不挡「有声变更」。** 每加一节都要 `--update` 重新登记，于是人会习惯性跑 `--update`；习惯性 update 之后，「有人偷偷删了一节」仍会被挡（删除没人会去 update），但「一轮内加了又删」这种往返它看不见。

② 只查二级标题。第 3 次事故吃的是三级标题下的条目，`### 边界` 那行本身没丢——所以那次它的红来自「HTML 配平」而不是标题。三级及以下标题要查，得先决定「哪些三级标题算结构」，本轮不做。

③ 只数标签个数，不验证嵌套。`<div><p></div></p>` 这种顺序错误它看不出来。

④ 开标签要求 `<tag` 后紧跟空格或 `>`，所以 `<p` 后直接换行的写法逃逸。本仓没有这种写法——这是**现状描述**，不是保证。

**第 4 次，在新门禁被写出来的同一天**：写上面这一节时，我又拿 `## 7. 规范漂移迁移说明` 当 `old_string`，`new_string` 里没把它带回去。这次不用等到下一次导航——G20 立刻红：

```
✗ TESTING.md：二级标题少了 1 条（基线 9 → 实际 8）——标题是不是被吃掉了？
✗ TESTING.md：第 8 个二级标题对不上
      基线：## 7. 规范漂移迁移说明
      实际：## 8. 成熟度与演进
RC=1
```

**这是本轮唯一一条不是构造出来的负向读数**：它没有实验设计、没有「我先改坏再改回来」，就是手又一次滑了，而护栏把它接住了。四次全在同一个动作上，结论只能是那句——**这不是手滑，是这个动作没有护栏；护栏装上之后，它第一次滑就被抓住了。**

### 6.48 T087 · CDP 就绪 ≠ 页面就绪（D126）

**怎么发现的**：本轮第二遍全量门禁红在 G14，而**第一遍是绿的**——同一份产物、同一份源码、指纹一致：

```
✗ 只读探针返回 1
    [1/4] 已连上页面： — https://proton.localhost/index.html
    [2/4] 首屏：正在加载 APO 编排台…
    [3/4] 首屏判据不成立：缺顶栏计数「任务 N」
```

单跑立刻绿（`[2/4] 首屏：APO 编排台 | 任务 0 | 消息 3`）。所以不是回归，是**竞态**。

**根因**：`check_desktop_runtime.sh` 等到「CDP 端口通」就跑探针，而 CDP 端口通的是 DevTools 协议，比「应用把 DOM 挂完」早得多；探针里的 `Wait-DomReady` 等的是 `document.readyState` 不为 `loading`——**应用自己的占位符「正在加载 APO 编排台…」已经满足这两条**。于是判据（D111 的 `Test-FirstScreen`）没错，错的是**去问它的时机**。

**修法**：判据一个字没改，改的是「什么时候去问」——不成立就再等 250ms 再看，直到成立或超时（`-FirstScreenWaitSec`，默认 12s）。超时仍不成立才红，且文案带上等待时长：

```
[3/4] 首屏判据不成立：缺分区（匹配 /审计日志/）（等了 12.2s / 上限 12s）
```

那句「等了 12.2s / 上限 12s」是关键：**「等不到」与「判据不成立」原本会读成同一件事**，现在能分开。

**正向**：`-Probe` 绿，且正常启动时**不打印**「首屏在 Xs 时成立」——说明第一次就读到了，等待没白等。

**负向（关键，证明等待不会把真红等绿）**：`--inject` 删掉「审计日志」分区后跑同一个探针 → 等满 **12.2s** 仍红，且原因精确指向那个分区；随后重启壳恢复。**如果只是「多等一会」，这条会变成绿——它没有。**

**边界**：① 12s 是实测上限（冷启动 1–3s 出首屏），不是理论保证；机器更慢时仍可能红，那时该调大参数而不是把判据放宽。② 等待只在「判据不成立」时发生——判据本身仍是一条硬判据，没有变成「差不多就行」。③ 一次等 3s 与每次都等 3s 是两件不同的事（竞态 vs 启动慢），本条只保证前者不被误判成红，后者只在日志里留读数、不报警——启动慢要不要变成门禁，本轮不决定。

### 6.49 T088 · 小节编号断了 26 格，从来没人数过（D127）

**怎么发现的**：D123 的第 3 次事故吃的是三级标题下的条目，而 G20 只查二级标题——那个角落仍在视野外。所以想加一条「小节编号必须连号」。先取证：

```
### 6.N 序列：1 2 3 4 5 6 7 8 9 10 11 38 39 40 41 42 43 44 45 46 47 48
```

**6.11 之后直接是 6.38**，中间 26 格不存在。

第一反应是「26 节被人删了」。查下去不是：**6.11 那一节里装着第三十二轮到第六十轮的全部内容**——中间只有一个 `**第三十三轮：…**` 这样的加粗小标题，其余连小标题都没有。真相是：

- 编号在第三十一轮之后**停了三十轮**（内容还在，只是不再编号）；
- 第六十一轮（T077）恢复编号时，按印象续写成 `6.38`，而不是 `6.12`。

**不补造那 26 个编号。** 那三十轮的真实记录在 `quality-log.md`；把 6.11 拆成三十节只会造出一堆「编号正确、内容搬过一次」的空壳，还会打断 6.11 里已有的证据链。所以新增 `### 6.12 断口登记`：**编号断在这里，原因是当时没编号，不是有人删了东西。**

**判据怎么设计，比判据本身更值得记**：

- 第一版只查「严格递增 + 无重复」。它能抓重复和倒序，但**删掉一整节时序列仍然严格递增**——6.47 没了，6.46 后面直接 6.48，一路递增，只是跳号区间多了一格。这条判据对「删节」是瞎的，而删节正是 D123 的第 1、2 类事故。
- 加上「跳号区间与基线一致」之后才闭合：跳号**本身**不判红（它是历史事实，硬要求连号只会逼人去补造编号），但**跳号区间变了必须红**——区间变了就等于「有一节被加或被删」。

```
✓ TESTING.md 小节编号严格递增（23 节）；跳号区间：13-37（跳号不判红，但区间要与基线一致）
✓ 跳号区间与基线一致（13-37）
```

**负向（删掉 6.47 整节的标题行）**：

```
✓ TESTING.md 小节编号严格递增（22 节）；跳号区间：13-37 47-47
✗ TESTING.md 的跳号区间变了：基线「13-37」/ 实际「13-37 47-47」——有一节被加或被删
NEG=1        恢复后 ✓ 一致（23 节，13-37）  BACK=0
```

注意第一行仍然写着「✓ 严格递增」——**只靠递增判据的话，这次删除会被判成绿**。这条负向就是「第一版判据不够」的证据。

**自检 7 → 11 条**（⑧ 编号重复 / ⑨ 编号倒序 / ⑩ 跳号区间变化 / ⑪ 跳号登记后为绿）。⑪ 是 ⑩ 的对照组，也是 D127 的核心：**跳号是事实，不是错误**。

**又踩了一次 D122**：自检样本里 `--update` 写在「加 `### 6.N`」之前，于是基线登记的是「没有小节」的空区间，正跑读到的却是 6.1/6.2/6.3——基线登记与真实形状不同构。修法是把 `--update` 挪到加完小节之后。同一句话上一轮刚记在 TESTING 里，这一轮又撞上。

**顺带修掉一个判据自身的坑**：判断「基线里有没有登记跳号区间」原本用「值是否为空」，于是「登记为空」（= 没有跳号）与「未登记」分不开，一个正确的仓库会永远红。改成用 `grep -q '^# @TESTING.md-gaps'` 判**键在不在**。**「空值」是一个合法的登记，不能拿它当「未登记」。**

**边界**：① 只查 `TESTING.md` 的 `### 6.N`（`quality-log.md` 的轮次标题格式前后不统一，不纳入）；② 编号是「严格递增」而不是「连续」，连号是期望不是契约；③ 跳号区间进基线后，每加一节若要「填补旧跳号」也必须 `--update`——这是有意的：填洞是一次结构变更，该被看见。

### 6.50 T089 · 轮次台账，以及一个在统计失败时会打印「通过」的判据（D128 / D129 / D130）

**起因**：上一轮（§6.49）的边界①明写「`quality-log.md` 的轮次标题格式前后不统一，本轮不做」。那就是这一轮的活。

**取证**：68 个标题含「第 N 轮」，按出现顺序取出轮次号：

```
2 3 4 … 三十一 三十三 三十四 三十七 … 七十一
```

缺 1、32、35、36。逐个查清：

| 缺的 | 事实 | 判定 |
| --- | --- | --- |
| 1 | 第一轮那节的标题是 `### 2026-12-07 — T023 收口 / 测试系统落地`，没写「第一轮」 | 格式差异，不是缺内容 |
| 32 | 内容在，以 `**第三十二轮续（#23–#25）…**` 的加粗行挂在第三十一轮节里 | 与 TESTING 的 6.11 吞三十轮同族 |
| 35、36 | 标题写的是 `（第三十五~三十六轮）`——`第三十五` 后面紧跟 `~` 不是「轮」，`三十六轮` 前面没有「第」 | 显式合并，两天都没匹配上 |

四条都是**已登记的事实**，不是错误。所以判据不要求「每轮都有标题」——那会逼人给 32 轮补一个空壳标题，正是 D127 明令不做的事。

**判据**：只判「顺序」，不判「次数」。

- 去掉同一轮次的连续重复后，序列必须严格递增（倒序/回退 = 标题被移动或复制）；
- 整个序列与基线 `# @quality-log-rounds` 逐项一致（删一轮标题、合并两轮、改写轮次号 → 台账变了）。

不判「重复」的理由很实际：`### 门禁读数（第七十一轮）` 这类小节标题重复轮次名完全合法。若按「重复即红」判，这份文档从第一轮起就在违例——**一条判据如果第一天就得关掉，它等于不存在。**

读数：

```
✓ quality-log.md 轮次序号严格递增（67 个轮次标题，最大第 71 轮）；标题层未出现：1 32 35 36
✓ 轮次序列与基线一致（67 项）
```

**D129：门禁慢到没人愿意跑，等于没有门禁。**

给第四节/第八节加完判据，顺手计时才发现：**G20 一次正跑 18 秒**。慢在两处，都是老代码：

| 位置 | 原写法 | 代价 |
| --- | --- | --- |
| 二级标题逐条比对 | `while` + 每行两次 `sed -n` | 68 行 = 136 个进程 |
| 报告 HTML 配平 | 19 标签 × 2 次 `grep` + `wc` + `tr` | 76 个进程 × 390KB |

改法：比对改成一次 `cmp`（相同就零额外进程），只在红时跑一次 `diff` 找首个差异；配平改成**一次 `grep -oE` 把 19 类标签全部抠出来** → `sort | uniq -c` → 一次 awk 排版。

```
正跑 18.3s → 4.4s；自检 13 条 由「超 120 秒被挂起」→ 73 秒
```

中途还试错过一版「一次 awk 扫描 + 每行 38 次 `match`」——反而 8 秒，因为 `match` 是逐位置回溯。**性能不能靠感觉，得计时。**

**D130：统计一挂，判据就打绿灯。**

重写配平段时，awk 里写成了 `close[t]++`。`close` 是 awk 的**内置函数名**，整个 awk 语法错误、什么都不输出。而那一行带着 `|| true`，于是：

```
tsv 空 → while 一次都不进 → html_bad 停在 0 → 打印「✓ 报告 HTML 标签配平」
                                    → sec=h2=0 → 打印「✓ 报告小节数 == 标题数（0 节）」
```

**报告段三条判据全部假绿**，而且「0 节 == 0 标题」看起来完全自洽。是「73 节」这个读数让我起疑的，不是任何红。

修法不是「小心点」，是加一条前置守卫：

```bash
n_tags=$(echo $TAGS | wc -w | tr -d ' ')
n_rows=$(wc -l < "$tmpd/tags.tsv" ...)
if [[ "$n_rows" -ne "$n_tags" ]]; then
  bad "报告标签统计只拿到 ${n_rows}/${n_tags} 类——统计本身挂了，此时「配平」不成立"
fi
```

并且「配平通过」的条件从 `html_bad == 0` 改成 `html_bad == 0 && n_rows == n_tags`。

> **零输入不能算通过。** 这与 D127 的「空值 ≠ 未登记」、G15 的「读不到 ≠ 红」是同一族：**判据的输入没到齐时，唯一正确的输出是「不知道」，绝不能是「通过」。**

**自检 11 → 13 条**（⑫ 删一轮标题会红、⑬ 轮次倒序会红）。两条断言的红因不同：⑫ 断言「轮次序列变了」，⑬ 断言「轮次序号没有递增」——若都只断言「红了」，它们就是同一个检查（D120）。

**边界（三条）**：① 只认标题行里的轮次名，正文提到「第三十二轮」不算；② 第 1、32、35、36 轮没有独立标题，这是登记的事实，判据只保证「不会被悄悄改变」，不保证「将来会补齐」；③ 自检 73 秒仍偏慢（13 条各跑一次全量正跑），要再快就得把正跑拆成可单测的函数——本轮不做。

### 6.51 T090 · 编号是手写的，所以顺序会错（D131）

第七十二轮把质量日志的轮次台账做成了门禁。收尾时顺手用同一条思路去看报告 HTML，问了一句以前从没问过的话：**74 个小节的编号是手工写的，那编号对不对？**

一行取证：

```bash
grep -oE '<span class="n">[0-9]+</span>' 测试系统落地报告-apo.html | grep -oE '[0-9]+' | tr '\n' ' '
```

读数是 `1 2 … 20 21 23 22 24 25 … 74`——**§23 被插在 §22 前面**。

看内容就更清楚：§22 是「心跳：时钟不走，超时永远不成立」，§23 是「定时器接上去，心跳才从『碰巧被扫到』变成『自己会报』」，而 §23 的第一句是「上一轮把心跳做成了判定，但扫描挂在交互节奏上」——**它指的就是 §22**。读者会先读到结论，再读到它的前因。这是插 §23 时插错了行：当时只确认了「插进去了」和「标签配平」，没回头读一遍顺序。

而当时 G20 的三条报告判据全是绿的：19 类标签开闭相等、`<section>` 数 == `<h2>` 数、每个 `<h2>` 都在。**三条判据没有一条会问「顺序」。** 这和 D128 是同一个形状：判据覆盖了「有没有」，没覆盖「是不是这个」。

**修法分两步。**

1. 按行把两块物理位置换回来（§23 块 → §22 块之后），行数不变（3646），序列变 `1..74`。
2. 新判据：报告里的 `<span class="n">N</span>` 必须 **1..N 连续且严格递增**，三条红因各自独立——读到 0 个编号（判据失效或写法变了）、编号个数 != `<h2>` 个数（有标题没编号）、第 N 个不是前一个加 1（插错位置或改了号）。

判据取「连续」而不是「递增」：这份报告的编号是 1..N 的流水号，少一个号就说明有一节被删或编号被改；而 `TESTING.md` 的 `### 6.N` 是跨主题编号、跳号是历史事实（§6.12），两者的正确判据本来就不同，同一句话不能套两份文档。

**自检 13 → 15 条。** 样本从「单节 `<h2>1</h2>`」改成两节带编号——单节样本验不出顺序，这是 D122（样本形状必须与真实同构）第三次派上用场。

- ⑭ 把两节顺序对调 → 红，断言「报告小节编号不连续」（2 → 1）。
- ⑮ 抠掉第二节的 `<span class="n">2</span>`（标题留着）→ 红，断言「有标题没编号」。

⑮ 的第一版写错了，值得记一笔：我用 `grep -v '<span class="n">2</span>'` 删，把**整行 `<h2>` 一起删了**，于是先红的是「`<section>` 2 个 / `<h2>` 1 个」，⑮ 打印出「红了，但原因不是编号缺失」——判据没错，是我构造的负向样本撞到了另一条判据（D120：两条用例必须红因不同，否则等于一条）。改成 `sed` 只抠 span、保留标题，红因才落到该落的地方。

**真实形状的负向**（在真仓库上做，不是样本）：把报告里两个编号 `22`/`23` 对调 → `✗ 报告小节编号不连续：第 22 个是 23，前一个是 21——有一节被插错位置或编号被改`，`RC=1`；还原后 `RC=0`。

**读数**：正跑 `RC=0`（判据刚落地时 74 节 / `1..74`；写完本节后 75 节 / `1..75` 连续、19 类标签配平、69 项轮次、70 条二级标题）；自检 **15/15**（85.8s，比上轮 73s 慢 12.8s——两条用例各多跑一次全量正跑）；G12 `RC=0`；两遍全量门禁 `A=0` / `B=0`（264/264 ×4 目标、js 292/292、覆盖率 93.3%、G10 16/16）。

**边界三条**：① 它只保证「编号连续、和阅读顺序一致」，不保证「内容顺序合理」——一节该写在前还是后是叙事判断，门禁判不了；② 编号仍然靠人写：新插一节忘写 `<span class="n">` 会被「个数 != `<h2>` 数」接住，写成重复号会被「连续」接住，但「两节内容同时对调、编号也一起对调」是合法的，这条不管；③ 报告是单文件、单人流，判据不处理并发插入。

### 6.52 T091 · 16 条命令写着四遍，从来没有人对过（D132 / D133）

清待办的时候问了一句很朴素的话：**这 16 条斜杠命令，一共有几个地方在写？** 答案是四处，而且各自演进：

| 处 | 文件 | 它决定什么 |
| --- | --- | --- |
| ① | `core/engine/engine.mbt` 的 `/help` 文案 | 人打 `/help` 时看到的原文 |
| ② | 同一个文件的 `parse` 分支 | 哪条命令真的能被认出来 |
| ③ | `README.md` §3 表格 | 新人照着敲的那份 |
| ④ | `spec/apo-orchestrator/spec.md` 的 FR-002 清单 + 正文示例 | 需求真值 |

**取证是真漂了（D132）**：规范正文第 68 行写着 `/escalate <group-id>`、`/humanjoin <session-id>`，实现是 `/escalate <task-id>`、`/humanjoin [group-id]`。前一个把「升级哪个任务」写成了「升级哪个组」，后一个把「往哪个协同组插话」写成了「哪个会话」——照着文档敲，人会敲到别人身上。三处都不影响编译、不影响测试、不影响任何既有门禁，只影响照着文档敲命令的人。

**新门禁 G21 `scripts/check_command_table.sh`**，真值取 `/help` 文案，四条判据：

1. `/help` 表 == 基线 `spec/apo-orchestrator/command-table.tsv`，且文案自称的「命令表（16）」必须真的是 16 条；
2. `parse` 分支集合 == `/help` 表集合（有命令能打出来却敲不出来，或反之）；
3. README §3 表格与 `/help` 表**逐行逐字**一致（命令、占位符、顺序）；
4. `spec.md` 的 FR-002 清单 == `/help` 表集合；且两份活文档里**任何带占位符的命令出现**，参数名必须与 `/help` 表一致。

**D133：这条判据的第一版是错的，而且错了两次。**

- 第一次：`help_rows` 扫整个 `engine.mbt`。parse 分支里那 16 个 `"/help" =>` 字面量也是命令，于是「表项」里混进了 32 条东西——取证的第一次读数就是错的。修法：先 `grep -n 'APO 命令表（N）'` 定位到那一行，只从这一行里取。
- 第二次：`scan_ph` 把**裸命令**（`/audit` 后面直接跟中文）也判了。一次跑出 52 条红，全是「写的是 `/audit 」，help 表是 `/audit [limit]`」——散文里写「用 `/audit` 看日志」根本没说要带参数。修法：`[[ -n "$rest" ]] || continue`。

**还有一个取舍要写下来**：第 4 条原本是逐字比（`<task-id>` 与 `[task-id]` 也算不同）。跑出来 spec 里有 4 处 `<task-id>` / `/collab <task-id>` / `/group <group-id>` ——这些都是「用户执行 `/task <task-id>` 看任务树」这种行文，尖括号只是占位符写法，不是「声明必填」。**拿排版当语义会造出 4 条不影响任何读者的红。** 所以改成：表格里逐字比（第 3 条），散文里只比**参数名**（第 4 条）。这条边界也写进了脚本头注释。

**修的是规范，不是实现**：`/escalate` 收的确实是 `TaskId`（`commands_human.mbt` 里按 task 找状态），`/humanjoin` 收的确实是 `GroupId`（`SessionId` 类型存在，但那是审计里人工会话的编号，不是 `humanjoin` 的入参）。所以把 spec 那两处改成实现的样子，并把「加入会话插话」写成「加入协同组插话」——**规范不是永远对的那一方，能跑的那一方才有资格说话。**

**自检九条**（一致 / README 多命令 / README 占位符 / 规范正文参数名 / help 表漂移 / parse 少分支 / FR-002 漏项 / 重建为绿 / 基线缺失），0.8 秒。第 ⑨ 条是 D130 的同族：**基线文件不存在时必须红**，不能因为「没东西可比」就默认通过。

**修完的正跑**：`/help` 表 16 条与基线一致、parse 16 条、README 16 行、FR-002 16 条、散文参数名全对，`RC=0`。

**顺带一条：新脚本第一次跑 G12 就红了。** `bad "没有命令表基线（$BASE）——…"` 里 `$BASE` 后面紧跟全角括号，G12（`check_multibyte_var.sh`）判它「多字节字符紧邻变量展开」，在 macOS 的 bash 3.2 下会把变量名读串。这条门禁是好几轮之前为这个坑加的，这次抓住的是**写门禁的人**——`$BASE` → `${BASE}` 才绿。旧判据抓新判据的作者，这是它存在的意义。

### 6.53 T092 · 排队 15 分钟不是没有结论，是我读得太早（D135 / D136）

**起因**是上一轮自己登记的一句话：「同一 workflow 连续两次卡在 queued，不像偶发」——并猜是并发组塞住，或 workflow 自己的问题。查完发现两个猜测都不成立：`stable_check.yml` 全文**没有 `concurrency:` 段**，6 个 job 也没被谁塞住。

**取证抓到的是另一种东西。** 抓最近 25 条 run 的真值：`#104`（`1b895ee`）FAILURE 16m15s、`#103`（`231dada`）FAILURE 15m3s、`#102`（`8ce8dd2`）SUCCESS 1m41s、`#101`（`e475363`）FAILURE 15m4s、`#100/#99` SUCCESS。三个连续 run 全是 failure，每次 15–16 分钟；归因都是**平台侧 server-all**（6/6 job 报 `Internal server error`，`--run 103 --steps` 退出码 3）。而我在两个轮次里读到的都是 `queued`，并就此收工。`--limit` 只读「最近几次」的最新一条，最新一条很可能刚推上去还在排队——**「读得太早然后走」和「没有结论」在输出上长得一模一样**，于是一个 15 分钟后会变成 failure 的 run 被记成了「证据不足」。这不是判据的问题，是**取证的时间窗太短**。

**修法四条**：① `ci_status.sh` 加 `--wait <秒>`（最多等 N 秒、每 30 秒复查，直到要判的那个 run 有结论；预算用完仍如实退回退出码 2，不编结论；非数字参数退出码 2）；② pending 输出加「（已 X 分钟）」与「排队不是结论，收尾用 `--wait 900`」；③ 把「取哪个 run」抽成纯函数 `wait_pick()`，让自检能钉住「等错对象等于没等」；④ **D136**：负向取证撞出第二个缺陷——`--run 9999 --wait 31` 的等待段正常走完后，主流程读 run 页抛 `[SSL: UNEXPECTED_EOF_WHILE_READING]`，整份判定退回「证据不足」，**一次传输层抖动被读成了「读不到」**。`fetch()` 改为最多 3 次、退避 2s/5s，`400/401/403/404` 权威答复不重试。复跑同一条命令，输出从 `URLError` 变成真原因：`最近 25 次里没有 #9999（用 --limit 放大窗口）`。

**自检 16/16**（原 7 条 + 「要判哪个 run」5 条 + 时间戳年龄 2 条 + 抖动重试与 404 不重试）。三条真跑读数：`--expect-sha 1b895ee --wait 120` 第 1 次复查即「都有结论」（不空等）→ 判平台侧，退出码 3；`--run 9999 --wait 31` 39 秒走完（不挂死、不超预算），如实「仍无结论」，退出码 2；`--wait abc` 被拦，退出码 2。

**边界**：`--wait` 只保证**等到**结论，不保证是绿的；平台侧归因依赖 job 页公开 annotation，若不再公开只能退到「已知红、不知红在哪」；三次重试都失败仍是「读不到」，不会变成绿。

**这一轮的收尾就是第一次用它**：推送 `595b67e` 后 `--expect-sha 595b67e --wait 900` 从「已 0 分钟」等到「已 14 分钟」全程 queued（换成上一轮就收工记「证据不足」了），第 15 分钟拿到真结论——`stable_check.yml #105` failure、904s、6/6 `Internal server error`、平台侧 server-all，退出码 3；`pages-deploy #105` 与 `ui_gate #98` 均 success。

**D137（同轮撞出来的第三个缺陷）**：`llm_origin_check.ps1 -Fix` 是**覆盖**语义，只写一个 `https://proton.localhost`。桌面壳好了，但 UI 门禁的静态服务 `http://127.0.0.1:8790` 被掐掉——两个使用者谁也不该为对方让路。改成逗号分隔的并集（桌面壳 + `127.0.0.1:8790` + `localhost:8790`），逐来源真跑预检、**结论取最坏的那个**；负向 `-Origin '...,https://evil.example'` 必须判 `blocked`（403 无 ACAO，退出码 3），`-Verify` 临时实例三来源全放行后零残留。

**D138（登记，未修）**：补记提交 `6019a6d` 的远端是**真红**，不是平台侧——`stable_check.yml #106` failure 10m41s，三个平台的同一个步骤 `format diff: 7`：远端 `moon fmt` 改动了 7 个文件，而本机 `moon fmt --check` 是绿的。CI 用 `setup-moonbit` 不传 version（该 action 只认 `latest|nightly|pre-release`），本机 `moon 0.1.20261126`——**「本机 fmt 绿」推不出「远端 fmt 绿」**。下一轮要么本机升级到同一版本再 fmt（可自证根因），要么换能钉版本的安装方式；那 7 个文件本轮拿不到（日志正文需登录），不猜。

### 6.54 T093 · 本机 fmt 绿，远端 fmt 红（D138）

**起因**是上一轮的真红：`stable_check.yml #106` 在 ubuntu/macos/windows 三个平台同时红在**第一步** `format diff`（`moon fmt` 之后 `git diff --exit-code` 不干净，7 个文件），而本机 `moon fmt --check` 是绿的。红在第一步的代价是双份的：既没有形态结论，也把后面所有步骤的证据一起遮住。

**取证一（对上一轮的说法验真）**：把本机升到安装脚本给出的最新 stable（`0.1.20261218`，原 `0.1.20261126`）后，在**LF 检出**上照 CI 的做法跑 `moon fmt; git status --porcelain` —— **零 diff**。两个 stable 版本都对不上 CI 当时那一版，而 CI 用的 `moonbit-community/setup-moonbit@04293a8…` 的 `version` 输入只接受 `latest|nightly|pre-release` 三个通道（`action.yml` 的默认值就是 `latest`），**钉不住具体版本**。于是「本机 fmt 绿」推不出「远端 fmt 绿」——不是判据问题，是**判据的输入不受同一处控制**。

**取证二（推翻自己的第一个修法，D139）**：先按「钉版本」做了一版——`moon-toolchain.txt` 当版本真值源，新增 composite `.github/actions/moonbit` 用官方安装脚本装指定版本，三个 workflow 5 处 `uses:` 全换过去，推 `681b6ca`。16 秒后就看明白了：`pages-deploy.yml #108` 与 `ui_gate.yml #101` 都红在 `Install MoonBit toolchain`。查产物地址（`curl -s -o /dev/null -w '%{http_code}'`）：`binaries/0.1.20261218/moonbit-linux-x86_64.tar.gz` **403**、`cores/core-0.1.20261218.tar.gz` **403**、`binaries/latest/moonbit-linux-x86_64.tar.gz` **200**——官方 CDN 只发通道别名，不发版本号路径。`unix.sh` 拼的是 `binaries/$version/…`，所以 `MOONBIT_INSTALL_VERSION=<ver>` 装不出指定版本（Windows 脚本退回通道因此本机「装上了」，Linux/macOS 直接失败），这也正是那个 action 只给三个通道的原因。硬钉一个装不出来的版本，只是把「fmt 漂移」换成「装不上」。

**修法（定稿：不假装能钉，改成盯漂移）**：① `moon-toolchain.txt` 改为记录「本机与 CI 共同验证过的那一版」，注释写清为什么记、为什么不钉（附 403/200 实测）；② 三个 workflow 回到 `setup-moonbit`（通道 `latest`），**装完紧跟一步** `bash scripts/check_toolchain_pin.sh --ci`：runner 上装出来的版本与文件不一致就红，并打印「升这一行 → 跑 `moon fmt` 看 diff」——上游发新版时红在一条说得清的比对步上，不再红成 7 个文件的 `format diff`；③ 删掉 composite `.github/actions/moonbit`；④ **G22** 改判据：文件在且版本行像 `0.1.YYYYMMDD` / composite 不许复活 / 装了 `setup-moonbit` 的 workflow 必须紧跟比对步且顺序在安装之后 / 本机 `moon version` 等于文件。

**读数**：G22 自检 **6/6**（一致为绿 / 版本行写 `latest` 红 / 装了工具链却不比对红 / composite 目录复活红 / 本机 `0.1.20261126` ≠ `0.1.20261218` 红（D138 的正身）/ 缺文件红）。三个模式真跑：`bash scripts/check_toolchain_pin.sh` 绿（`✓ 工具链对齐：moon-toolchain.txt=0.1.20261218 / workflow 装完即比对 / 本机 moon=0.1.20261218`）；`--ci` 绿；`APO_MOON_VER=0.1.20261220 --ci` 红并打出两行修法，退出码 1。

**边界**：① 这套东西**挡不住漂移本身**，只把漂移从「7 个文件的 fmt 红」换成「一条比对步的红 + 一句怎么改」；② 判不了「那一版好不好用」；③ `--ci` 步在真实 runner 上的行为只能由下一次推送证明——本轮修完立刻推，绿了才算这条链闭上；④ 升级仍是手工（改一行 → 本机按通道装到最新 → `moon fmt` 看 diff → 全量门禁 → 提交），不自动跟随上游。

**收尾（下一次推送就把这条链闭上）**：`f462367` 推上去 5 分钟后读到三条绿——`stable_check.yml #109` success **1m52s**、`ui_gate.yml #102` success 1m49s、`pages-deploy.yml` success。1m52s 这个数字本身就是证据：装工具链 + `--ci` 比对 + `moon fmt` 全过，`format diff` 不再有 7 个文件；而上一版 composite 的 `#108` 是 5m09s failure（红在安装）。同一个仓库、同一份 `moon-toolchain.txt`，红从「装不上」变成「装上了且版本对得上」，这一轮的修法到此为止。

### 6.55 T094 · 一共几道门禁，四个地方说四个数（D140）

**起因**是最朴素的一句话：我们一共几道门禁。四处答案各不相同——`scripts/quality_gate.sh` 真正打印的 `step "G…"` 行 **22** 道；同脚本头部「门禁清单」注释块 **21** 道；`README.md` §5 表格 **20** 行；`dev-workflow.md` §2 表格 **13** 行，而 §1 第 4 步的散文写着「**十一道**门禁一次跑完（G1–G11）」。**没有一道门禁读这四份清单里的任何一份**，所以四个数可以永远不相同——而照着 `dev-workflow.md` 做的人会在 G11 停下来，并以为自己跑完了。

**没数对不是笔误，是一串形状缺陷。** D141：取样正则 `^step "G` 顶格只能数到 20——G7 长在 `if` 里、G10 长在函数 `ui_gate()` 里，都缩进；`TESTING.md` 的门禁号在**第二列**，同一条顶格正则读成 0（假绿，与 D130 同族）。D142：`--fast` 的 `step "G3 快速测试：moon test native"` 与完整模式的 `G3 四目标静态检查` **撞号**，同一编号两个含义，而真正跑测试那一步叫 G4。D143：`TESTING.md` §5 第 133 行的空行把一张表劈成两张，G21 那行被劈进第二张。D144：G22 的 step 标题与注释仍写「workflow 全走 composite」，而 composite 上一轮已被 `git rm -r`。D145：`pass "$(grep -m1 '^✓ 工具链版本三处一致' …)"`，脚本现在的成功行是 `✓ 工具链对齐：…`，grep 无命中 → `pass ""` **打出一个没有内容的绿勾**。最后这条最值得记住：勾是有的，内容是空的。

**修法是给清单派一个读者。** 真值只有一个：脚本里每个 `step "G<n>"` 行（任意缩进），按编号升序去重。新门禁 **G23** `scripts/check_gate_table.sh` 拿它去对六件事——头部清单块 == 真值 / 同一编号不许两个 step / `README.md` §5 表 == 真值且升序无重复 / `dev-workflow.md` §2 表 == 真值且升序 / §1 散文「N 道门禁」的 N == 真值条数（中文数字判红并说明读不出）/ `TESTING.md` §5 表 ⊆ 真值。最后一条只判子集：那一节的自我定位是「本地有、CI 也要有对应」，本来就不必全。空行后跟 `| --- |` 算另起一张表（合法），空行夹在表中间则判「被劈开」（D143）。

**配套改动**：`quality_gate.sh` 头部清单补 G16、补 G23、G22 描述去 composite；`--fast` 第三步改名为 `step "快速模式：moon test native（G4 的 native 子集，不占 G 号）"`；G22 的 grep 改 `^✓ 工具链对齐`；`pass()` 加**空读数守卫**（任何 `pass ""` 直接 fail，红因写明「多半是 grep 的文案对不上脚本了」）；文件末尾新增 G23 两块调用（先 `--selftest` 再正跑）。四份清单补齐到 **23 道**，含新门禁自己。

**读数**：自检 **12/12**，其中第 ⑦ 条刻意把样本里的 G7 **缩进两格**——D141 钉在样本形状里，而不是钉在注释里；第 ⑫ 条零输入必须红（D130 同族）。正跑 `rc=0`：`✓ 脚本头部清单与实跑的 step 一致（23 道）` / `✓ README §5 表格：23 道，与脚本一致且升序` / `✓ dev-workflow §2 表格：23 道，与脚本一致且升序` / `✓ dev-workflow 散文条数与实跑一致（23 道）` / `✓ TESTING §5 表格：22 道，全部在脚本里（子集…）`。真形状负向三条：删 README 的 G12 行 → `✗ README §5 表格：少了「G12」——脚本在跑，清单没写`；散文条数改 22 → `✗ dev-workflow 说「22 道门禁」，脚本里实跑 23 道——照着它做的人会以为剩下的不存在`；删头部 `#   / G16` 行 → `✗ 脚本头部清单少了「G16」——它在脚本里会跑，却在自家目录里没有`。三条都是 `RC=1`、恢复后 `RC=0`。全量门禁（`UI_GATE=0`）`rc=0`。

**这一轮我自己错了三次，都在这份文档的邻域里**：① 重排 `README.md` 表时 `drop={"G22"}` 却忘了把 G22 行放回 → 整行丢失（从 `git show HEAD:README.md` 取回 602 字符原文）；改 `TESTING.md` 时 `new_string` 漏带 G21 行 → 被吃掉后补回——**D123 第 5、6 次**，用内容当锚点。② 首版 `set_diff` 语义写成「B − A」，红因标签把「缺 G16」报成「多写了 G16」，改成「A − B」。③ **D147**：首版头部判据扫整个头部注释块，而头部说明段里也有「G16」「G23」字样 → **删清单行的负向竟然没红**：散文里的提及照样让这个号「出现过」。改成只读「`# 门禁清单：` 那一行 + 连续 `#   / ` 续行」才正确变红。教训与 T091 第 ① 条同族——**「这个号在文件里出现过」不是「这个号在清单里」**。另有 **D146**：说明段里原样抄了旧错话「十一道门禁一次跑完（G1–G11）」，G23 把它当现行声明判红（判据读不出「这是引用」）；改写为「把条数写成了「十一」（G1–G11）」后转绿——**引旧错话必须把「这是旧错话」写在句子里**。

**边界（五条）**：① 判「清单与实跑一一对应、且升序」，**判不了括注里的执行顺序是否还与脚本一致**；② 「按编号升序」是这一轮定下的约定，将来谁想让 README 表按执行顺序排会红，改约定得同时改判据；③ `TESTING.md` §5 按子集判，该节结构再变判据要同步；④ 头部只认 `# 门禁清单：` + 连续 `#   / ` 续行这一块，散文提及不算——**换个格式写清单会红**，这是刻意的；⑤ 条数必须写阿拉伯数字，中文数字判红并说明读不出，不猜「十一」是 11 还是 1。

**附带 D148**：`测试系统落地报告-apo.html` §77 的标题原写「第七十五轮」，而那一节是 T092 = **第七十六轮**。报告的人工标题没人核号，本轮顺手改正——手上看见才改的，没有新增判据。

**远端（`510166f`）**：`stable_check.yml #111` success 1m58s、`ui_gate.yml #104` success 1m52s、`pages-deploy.yml #111` success 40s（`--expect-sha 510166f --wait 900`，退出码 0）——G23 在真实 runner 上也是绿的，本机与远端读的是同一份清单。

**顺手归因了一次旧红**：`9bd7396`（T093c）的 `stable_check.yml #110` failure 15m03s 是**平台侧 server-all**（6/6 job 报 `Internal server error`，macOS 另带 `runner-not-acquired`，903s = 成功中位数的 7.2×），不是门禁结论。**docs-only 提交也会红在平台上，别把那条读成代码回归。**

### 6.56 T095 · 把 mtest 接进来：「接上了」不是「跑过了」（D149）

**起因**：`walkzzz/mtest` 0.1.91 已在 `D:\forMoonbit365\MTestFramework\mtest` 发布成功（`moon publish` 的 zip 校验全过、`Server status: 200 OK`）。要把它接进这个仓库。仓库里已有的 `moon test`（G4）不动——两者不是替代关系：`moon test` 是编译期快通道，mtest 是一套带注册表、fixture、插件总线与 gate 决策的运行时框架。

**mtest 的装载方式是约定，不是配置。** 它没有 `moon test` 那样的开关，也没有配置文件；它找的是**导出 `pub fn mtest_register(registry: TestRegistry, fixtures: FixtureRegistry)` 的包**，由 runner 把注册表交过去。所以「接入」= 一个这样的包 + 一个装配入口。

**落地**：`mtest_suite/`（`supported_targets = "native"`，import mtest + `core/{audit,crypto,task,types}` + `moonbitlang/core/test`）注册 **12 个用例**——十三态出边表 1 条、迁移真值 7 条参数化、审计 2 条、任务 2 条；`cmd/mtest_runner/`（`pkgtype(kind: "executable")` + native）负责装配并 `@env.exit(summary.gate().exit_code())`，另留 `APO_MTEST_EMPTY=1` 空执行探针；新门禁 **G24** `scripts/mtest_suite.sh` 负责判它真跑过。

**四次编译期教训**（都是「照着直觉写会失败」）：包**不能叫 `cmd/mtest`**——黑盒测试把本包隐式别名成 `@mtest`，与框架的 `@mtest` 撞名触发 0029 warning，在 `--deny-warn` 下是红的，改名 `cmd/mtest_runner`；`fn main` 必须在 `pkgtype(kind: "executable")` 的包里，否则 4069；`supported_targets = "native"` 不写，wasm-gc / js 会去编整条 webdriver/lua 依赖链；`@test.assert_true` **不存在**（`core/test` 只有 `assert_eq` / `assert_not_eq` / `assert_raise` / `expect_error` / `fail`），于是自写 `check(cond, msg)` 走 `assert_eq`——同族还有三处：`fn { }` 匿名闭包这个版本解析失败（用例体一律写成具名函数），`add_parametrized` 的 axes 是**笛卡尔积**（要逐行配对待用 `add_parametrized(name, Array[String], (String) -> Unit raise)`），`@env.get_env_var` 回 `String?`（只能与 `None` 比）。

**G24 判什么**：`judge()` 六条红因——读不到 `total` / runner 非 0 / `total ≤ 0`（**零用例不是绿**）/ `total ≠ 基线 12` / `failed ≠ 0` / `passed ≠ total`；正跑另加三条实事——日志 `^\[PASSED\]` 行数必须等于 12、最后再跑一次 `APO_MTEST_EMPTY=1` 必须被 `summary.gate()` BLOCK（退出码非 0）、以及三目标 `check --deny-warn` 不许有新警；`--selftest` 六条：一致 / 零用例 / 有失败 / 跳过混绿 / 空读数 / 基线不符。

**D149（本轮登记）：「接上了」是假绿。** 三种病都能让整条链全绿：注册表是空的（0 个用例）、用例名过滤写错（一个都没跑）、runner 只 `println` 不 `exit`（退出码永远 0）。三者共同点：**编译通过、进程正常结束、日志有字**。所以判据必须是「数出来的数字对得上基线」，而不是「跑起来了」——这也是 G24 为什么先数 `total`、再数 `[PASSED]` 行数、最后单跑一次空执行。D149 已写进 `README.md` 的 G24 行与 `mtest_suite.sh` 头部注释。

**读数**：`moon run cmd/mtest_runner --target native` → `12 run, 0 failed`（`total=12 passed=12 failed=0`）；`APO_MTEST_EMPTY=1` → `0 run, 0 failed` 且 `EMPTY_RC=1`；G24 自检 **6/6**、正跑三 ✓；四份清单升 **24 道**、G23 判绿（TESTING §5 子集 23 道）。全量门禁**第一遍红在 G1**——三个新 `.mbt` 没 `moon fmt`，`moon fmt` 后重跑 rc=0：**新包落地第一件事是 fmt，再进 gate**。

**真形状负向**：把真值表 `("COMPLETED->ABORTED", …, false)` 改 `true` → 退出码 1，日志点名 `FAILED default::迁移合法性[COMPLETED->ABORTED]` 与「应合法，却被判非法」；恢复后 rc=0、12 用例回全过。**判据能判假。**

**D150（同一轮发现）：新包一落地，覆盖率从 93.3% 掉到 87.5%。** 门禁 `rc=0` 不等于没伤到东西——G7 打出 `! 覆盖率 87.5% 低于告警线 90%`，按设计只告警，所以勾还是绿的。`coverage-summary.txt` 里 `mtest_suite\suite.mbt: 0/152`、`cmd\mtest_runner\main.mbt: 0/14`，正好 166 行：**覆盖率在 `moon test` 下采集，mtest 的用例体却在 `cmd/mtest_runner` 里执行**——两条通道，一条被计、一条不计。修法是 `mtest_suite/suite_wbtest.mbt`：注册一次 + 把 12 个用例体逐个直接调用 + 一条专打「未知状态名 / 未知迁移名必须被拒绝」的用例（那两个拒绝分支原本永不执行）。读数：`suite.mbt: 149/152`、`moon test` **266** 全过、覆盖率 **93.1%**（2489/2674）。剩下 0.2 个点在 `cmd/mtest_runner/main.mbt: 0/14`——可执行入口最后一句是 `@env.exit`，在 `moon test` 里跑会杀掉测试进程，**结构上不可覆盖，不是漏测**。D149 与 D150 是一对：D149 说「跑起来了不算跑过」，D150 说「跑过了也可能不计」。

**边界**：① 判得了「12 个用例都跑过且都过」，判不了覆盖是否够（归 G7）；② `BASE_CASES=12` 是常量，增删用例必须同步改，刻意让「加用例」被看见一次；③ 与 `moon test` 并行两条通道，G4 不变强也不变弱，用例重叠是刻意的；④ G24 **不进 CI**（native 编译 webdriver/lua 性价比低），远端仍只跑原有三条 workflow。

### 6.57 T096 · 开工第一件事是「有没有人找我们」（D151）

**流程要求**：开发一个项目，首先检查自身仓库收到的 issue 与 PR；有则自动进入解决流程，修复后自动回复。这与 csiv-runtime 的「每一轮三步」同源：`upstream watch` + `inbox list` 是开工第一步，`inbox reply` 的回复必须带 `fixedIn` 与验证命令，缺一项直接拒。

**取证**：仓库原先**没有任何脚本读过 issue/PR**，`dev-workflow.md §1` 的第一步是「改代码」。于是三件事都能悄悄发生——新 issue 没人分诊、修好了一句不回、以及最隐蔽的一种：**「0 条」与「没看过」长得一样**。实测 `gh issue list -R walkzzz/apo.mbt` 与 `gh pr list` 都是 0 条，但这份「0」在提交之前没有任何机器在读。登记 **D151**（与 D140 同族：没人读的清单等于没有）。更细一层：`csiv inbox list --json` 在零条时把 `evidence.asOf` 写成**空字符串**——连它自己也没法用采集时间证明「我看过」，所以本仓库的快照必须自带 `collectedAt`。

**修法**：`scripts/inbox_check.sh`（**G25**）三段，各有一个可判落点。

| 段 | 做什么 | 判据 |
| --- | --- | --- |
| 收到没有 | `--refresh` 跑 `csiv inbox list` + `csiv inbox triage`，写 `spec/apo-orchestrator/inbox-snapshot.json` | 快照在、`repo` 对得上、`collectedAt` ≤ 7 天、`count` 与条数一致；**读不到就不写快照**（让下一道判据红，而不是绿） |
| 进不进入解决流程 | 每条给一个出口，取值取 triage 的 `route` | `exit` ∈ `fix-on-branch`/`review-then-merge`/`review-with-owner`/`ask-owner`/`clarify`；没有就是「悬着」 |
| 修完回不回 | `--reply <编号> --fixed-in <版本> --verify "<命令>"` 走 `csiv inbox reply` | 已关的必须 `fixedIn`+`verify` 齐全，且 `verify` 是可执行命令（`bash scripts/`、`moon `、`python -m ` 等前缀） |

**读数**：`--selftest` **9/9**（零条绿 / 缺快照红 / 过期红 / 无出口红 / 已关缺 `fixedIn` 红 / `verify` 不是命令红 / `count` 不符红 / 盯错仓库红 / 齐全绿）；正跑 `rc=0`；真形状负向：快照塞一条 `i-99` 且 `exit` 空 → `✗ i-99 没有出口（exit=「」）—— 收件箱里悬着一条没人接的`，`NEG_RC=1`，恢复后 `BACK_RC=0`。快照 `collectedAt=2026-12-30T11:01:56+08:00`、`count=0`。四份清单升 **25 道**、G23 判绿。

**出站也交了一次**（同轮，用户要求「重新把缺口提交」）：`csiv upstream report --upstream walkzzz/MTestFramework --submit` 交了两条真事实缺口——**MT-001** 参数化用例无法归属到 suite（`Param` 没有 `with_suite`，两个参数化注册接口也不收 `CaseMeta`）→ `walkzzz/MTestFramework#6`；**MT-002** 承载 runner 的包不能叫 `mtest`（黑盒隐式别名撞框架同名）→ `#7`。**踩过两次**：`--repo` 是给 `watch/sync` 的，`report/audit` 认 `--upstream`（用错把账本写成 `repo=upstream`，已按 `repo+id` 重写）；`walkzzz/mtest` 是**包名**不是仓库名，`gh` 报 `Could not resolve to a Repository`，真仓库是 `walkzzz/MTestFramework`。

**边界**：① G25 **不联网**，只判快照——拉数据是开工第一步的 `--refresh`，所以不进 CI；② 判不了 issue 内容对错，只判「有没有出口、修了有没有带证据的回复」；③ 判不了回复发没发出去（草稿/已发在 csiv 账本是两种状态）；④ 7 天过期是刻意的，陈快照等于没看。

### 6.58 T097 · 上游与出站账本：红在动手之前（D152 / D153）

**起因**：按 csiv-runtime 的「每一轮三步」跑开工第一步，`csiv upstream watch` 给 **INSUFFICIENT**——`assets/upstream.json 空着，等于没人看`，而这个文件**根本不存在**。§6.57 只做了两本账里的入站那本；「我依赖的上游前进了没有、我交出去的缺口还开着吗」从来没人核。

**实测**：上游仓库 `D:\forMoonbit365\MTestFramework` 的模块在子目录 `mtest/`，`moon.mod` 是 **0.1.94**、head `abc92b3`、`ahead 2 / behind 0`、tag 本地 `v0.1.94` / 远端 `v0.1.93`；`moon add walkzzz/mtest@0.1.94` 报 `has no version 0.1.94`（未发 mooncakes），所以依赖只能钉 **0.1.91**。**上游前进两步、依赖没动、文档一个字没写** → **D152**（空配置被读成「全部最新」= 「没人看」冒充「没问题」，D140/D151 同族）。另有 **D153** 两个读数陷阱：`audit --json` 的 open 行 `repro` **恒为空**；上游 `moon.mod` 在子目录，按仓库根读 `version` 读成空串——照抄就会「永远红」或「永远绿」。

**修法**：`scripts/upstream_check.sh`（**G26**）三段。

| 段 | 做什么 | 判据 |
| --- | --- | --- |
| 供数 `--refresh` | 跑 `csiv upstream watch --json` + `csiv upstream audit --json`（JSON 前夹人话，从第一个 `{` 起 `raw_decode`），读上游 `moon.mod` 的 `version` 与依赖声明比对，写 `spec/apo-orchestrator/upstream-snapshot.json` | 读不到就不写（让判据红）；配置 `assets/upstream.json`：`repos[]` = `{name,module,slug,path,ref}`、`drift[]` = `{module,why,waitFor}` |
| 判 `judge()` | 十类红因 | 快照缺失/非 JSON、`project` 不符、`collectedAt` > 7 天、配置空、声明的上游没读数、`behind ≠ 0`、`head` 空、版本漂移未登记（`why` ≥8 字 + `waitFor`）、开着的缺 `against`/`repro`、已关的缺 `fixedIn` |
| 自证 `--selftest` | 10 条同路径样本 | 一致绿 / 缺快照红 / 过期红 / 配置空红 / 落后 2 个提交红 / 声明了没读数红 / 漂移没登记红 / 漂移登记了绿 / 开着缺 repro 红 / 已关缺 fixedIn 红 |

**读数**：`--selftest` **10/10**；正跑 `rc=0`（`✓ 上游 1 个都最新（behind=0），2 条开着的缺口都带 against+repro，0 条已关`）；真形状负向：快照里 `behind` 改 2 → `✗ 上游「mtest」落后 2 个提交 —— 红在动手之前：先 sync 再干活`，`NEG_RC=1`，恢复 `BACK_RC=0`。四份清单升 **26 道**、G23 判绿；`dev-workflow §1` 第 **0** 步扩成「先看两本账」。

**两个坑**：① `upstream_version()` 多路径探测（仓库根 → 模块名同名子目录），探不到返回空——**空判红，不判绿**；② `repro` 不在 `audit --json` 里，要从 `.csiv/upstream/ledger.jsonl` 合并（同一条有「草稿」「已发」两条账，已发那条常缺 `repro`，只让非空值覆盖），仍缺则从正文 `### 复现命令` 代码块取。

**边界**：① 判不了「上游会怎么处理那条 issue」；② **不自动回上游**——回「已修」需要上游新版本与 `fixedIn`，走 csiv 的关单口径；③ `behind=0` 只表示「读得到且没落后」，读不到本地工作树会记不可测并判红；④ 7 天过期是刻意的，陈快照等于没看。


### 6.59 T098 · 覆盖率只告警，所以掉了也没人管（D154）

**起因**：G7 一直测覆盖率、一直打印它，却只告警——`COV_ENFORCE` 默认 `0`，低于 90% 打一行黄字；更糟的是那行黄字里**基线 93.9% 也是写死在 printf 里的常量**。CI 的 `stable_check` 覆盖率步骤同样只 `::warning::`（js 口径、线 85%）。于是 T095 那次 93.3% → 87.5% 的全量门禁照样 `rc=0`。登记 **D154：「判据打印了，但没人必须读」**——D150 说「跑过了也可能不计」，D154 说「计了也可能没人看」。

**修法**：`scripts/coverage_ratchet.sh`（**G27**），把「一个数字」变成「一条棘轮」。

| 判据 | 红/绿 |
| --- | --- |
| 基线 `assets/coverage-baseline.json` 存在且可解析 | 缺失/坏 JSON → 红（没钉基线不是没退化） |
| 基线带理由（≥8 字） | 缺理由 → 红（说不清为什么钉在这个数） |
| 摘要可读、`Total: A/B` 可解析、`B > 0` | 缺失/读不出/分母 0 → 红（没看不是没问题） |
| 当期 ≥ 基线 − `tolerance`（0.3 点） | 掉了 → 红，点名掉了几个点 |
| 当期 ≤ 基线 + `tolerance` | 涨了没重钉 → 红（基线会腐烂成低值） |
| `--update --reason` 只许抬高 | 想降着重钉 → 拒绝（自检第 11 条钉住） |

**读数**：`--selftest` **11/11**；正跑 `rc=0`（`✓ 覆盖率 93.08%（2489/2674）在基线 93.08% 的 ±0.3 点内`）；真形状负向：摘要改 `2400/2674` → `✗ 覆盖率 89.75%（2400/2674）比基线 93.08% 掉了 3.33 点（容差 0.3）—— 掉了就得说，不许只打黄字`，`NEG_RC=1`，恢复 `BACK_RC=0`。四份清单升 **27 道**、G23 判绿；G7 的黄字改成指向基线文件。

**边界**：① 只判总量比例，判不了「哪几行没测到」（G7 的 caret 清单管）；② 不跑测试，只读 G7 的摘要，所以必须排在 G7 之后；③ `tolerance=0.3` 是抗抖动带宽，设 0 会把门禁变成掷骰子；④ **不进 CI**——CI 的覆盖率是 js 口径（基线 86.9%）、本机是 native 口径，两套数字不许混用（D142 的教训）。


### 6.60 T099 · 同一个常量抄了两份，两份都烂了（D155）

**起因**：T098 给本机的覆盖率装了棘轮（G27）。可 CI 里那段覆盖率还站着老样子——`stable_check.yml` 的 coverage job 里，步名写着「js 口径基线 86.9%」，注释写着「实测 2404/2766 = 86.9%」，代码里只有一个 `85%` 的告警线加 `COV_ENFORCE: "0"`。去翻 `stable_check #124` 的日志：**真实读数是 `Total: 2501/2897` = 86.33%**。分母从 2766 长到 2897，步名那句 86.9% 已经烂了 0.57 点——**没人发现，因为它只打黄字**。

登记 **D155：「同一个常量抄了两份，两份都烂了」**。D154 说「计了也可能没人看」，D155 说得更具体：同一个读数在三个地方各写一遍（步名、注释、告警线），三份都会随时间腐烂，而且**腐烂是无声的**——因为它不参与判决。

**修法**：不新写判据，而是把 G27 那把尺子搬过去。

| 判据 | 红/绿 |
| --- | --- |
| 两份基线各自自洽：`assets/coverage-baseline.json`（native）与 `assets/coverage-baseline-js.json`（js）都有理由（≥8 字）、`pct` 在 (0,100]、`tolerance` ≥0、且 `pct` 与 `covered/all` 差 ≤0.06 点 | 任一不成立 → 红（一个文件里两个数，就是下一个 D155） |
| CI 的 coverage job 真的在跑 G27：`COV_BASELINE` → js 基线、`COV_SUMMARY` → 本 job 的 `coverage-summary.txt` | 指错基线/没调用 → 红（又变回只打黄字） |
| `COV_ENFORCE` 不许在 coverage job 里复活 | 复活 → 红（覆盖率在 CI 不该再是「可关的告警」） |
| coverage job 的 `name:` / `run:` 里没有硬编码百分比（注释行不算） | 写死 → 红（基线数字只许活在基线文件里） |
| README 里出现的 `A/B` 覆盖率读数等于某份基线 | 不等 → 红（正面页抄数字=抄一份会腐烂的账） |
| **同一把尺子在 CI 形状上能判假**：js 基线 + `Total: 2501/2897` → 0；`2400/2897` → 1 | 后者为 0 → 红（判不了假就不叫判据） |

**读数**：`--selftest` **9/9**；正跑 `rc=0`（7 行全绿：native 93.08%（2489/2674）、js 86.33%（2501/2897）、接线在、无硬编码、README 只抄基线、CI 形状判绿、掉 101 行即红）；真形状负向：往 README 加一行「覆盖率 native 93.9%（2469/2657）」→ `✗ README 里的覆盖率读数不是基线里的数：L441 的 2469/2657`，`NEG_RC=1`，删掉恢复 `BACK_RC=0`。

**一个跨平台的坑（记下来，别再踩）**：G28 要在 fixture 上调用 G27，最初写的是 `subprocess.run(["bash", 脚本])`。在 Windows 上 python 找到的 `bash` 是 **WSL 那一个**，它看不见 `D:\…` 这一侧的路径，于是「同一把尺子」以 `No such file or directory` 的方式**假红**。改成**把 G27 脚本里那段 python（`<<'PY' … PY`）取出来，用当前解释器直接执行**：既跨平台，又保证判据只有一份实现——不是把规则抄一遍（抄一遍就又是一个 D155）。

**边界四条**：① 不联网、不跑测试：只读文件 + 在 fixture 上复算一次，判得了「接线在不在」，判不了「这次 CI 的读数是不是真的」（那由 CI 自己那一跑背书）；② 只认 `coverage:` 这个 job 段，别的 job 里的百分比不归它管（那是 G17 的疆域）；③ 禁的是**硬编码百分比**，`${PCT}%` 这种从摘要算出来的照打；④ 两套口径仍然**禁止互相引用**——同一把尺子不等于同一个数字。


### 6.61 T100 · 门禁只在本地跑，等于没有人必须跑（D156）

**起因**：T099 收尾时 `stable_check.yml` 里有 coverage / traceability / escape-watch / check 四个 job。数了一下才发现：`quality_gate.sh` 里 28 道门禁，**CI 上只跑 11 道**（G1/G2/G3/G4/G6/G8/G9/G12/G13/G22/G27），另 17 道只在本地。而 TESTING §5 里那几行的 CI 列，此前写的理由是「判据是形状，本机与 CI 读同一份仓库，进 CI 也不冲突，只是多一步无用功」。

这句话省掉的主语才是问题：**谁来跑这一步**。G23 一直在核「28 道是否都写在四份清单里」——它核的是**本地那一次 `quality_gate.sh`**。清单齐不齐、编号连不连续、散文条数对不对，全都可以是绿的，而 CI 上那 17 道一道都没跑过。于是「门禁存在」与「门禁会被执行」之间隔着一个人：**我**。我会忘。忘了不会有任何人红。

登记 **D156：「只在本地跑，等于没有人必须跑」**。这是 D154（计了也未必有人读）、D155（同一个数抄了两份）的第三次同形：判据本身没问题，**缺的是执行位置的必然性**。

**修法两步：先记账，再搬。**

① 账落盘 `assets/ci-gates.json`：29 条，每条 `{id, ci, needle, why}`。`ci` 是在不在 CI 上跑，`needle` 是「若进 CI 会在 workflow 正文里出现的那串字」，`why`（≥8 字）是为什么。最终 **19 道进 CI / 10 道只在本机**。

② 新门禁 **G29 `scripts/check_ci_gates.sh`**，把账钉在两头：

| 判据 | 红/绿 |
| --- | --- |
| 账的 id 集合与 `quality_gate.sh` 里每个 `step "G…"` 行（**吃任意缩进**，G7 在 `if` 里、G10 在函数里）完全一致 | 缺一道 / 多一道 / 重复 → 红（空账不是「都进 CI 了」，是「没人在看」） |
| 每条 `ci` 是布尔、`needle` 非空 | 写成「是/否」这种话 → 红（判不了人话） |
| 每条 `why` ≥8 字 | 太短 → 红（说不出为什么，就不是账，是名单） |
| `ci: true` 的 `needle` 必须出现在 `stable_check.yml` 正文里 | 找不到 → 红（**说进 CI 却没接上**） |
| `ci: false` 的 `needle` 不许出现在 workflow 里 | 出现 → 红（**偷偷搬进 CI 而账没改**） |
| 账自己也进 CI（G29 的 `ci: true`） | 不进 → 它就成了「只在本地盯着 CI 的人」 |

③ 真搬：`stable_check.yml` 新增 **`doc-gates`** job（ubuntu-latest，一步一道门禁，step 名就是 G 号），跑 **G16 / G17 / G19 / G20 / G21 / G23 / G28 / G29** 八道——它们全都不碰 native、不碰 CEF、不联 `gh`、不联网，只读仓库里的文件，单跑三秒级。job 级 `env: PYTHONUTF8: "1"`：这几道会打印中文，runner 的 locale 若是 `C`，python 的 stdout 会退化成 ASCII。

**留下的 10 道只在本机，每条都写了为什么**：G5（发布态 `moon test --release` 全量，CI 只跑 debug）、G7（native 覆盖率采集 `/ G7`，CI 只有 js 口径，两套不许混用）、G10（GUI 故事要真浏览器 + 本地模型）、G11（分发形态要先 `build_web.sh` 产出、且已在 `ui_gate.yml`）、G14（桌面壳要真产物真启动）、G15（读远端 CI 的分类器自检，不该依赖 Actions 当时的状态）、G18（Lean 模型与 22 处证明自检要 elan/lake + Mathlib 缓存）、G24（mtest 套件要 native 编译整条依赖链）、G25（收件箱要 `gh` + 网络）、G26（上游账本要网络与本地上游工作树）。这十道不是「忘了」，是**代价明确的不做**——账上写着代价。

**读数**：G29 `--selftest` **8/8**（一致为绿 / 账里漏一道红 / `ci` 写成字符串红 / 理由太短红 / 说进 CI 却没接上红 / 偷偷进 CI 而账没改红 / workflow 少一步红 / 补回即绿）；正跑 `rc=0`，两行：`✓ 账说得对：CI 上跑 19 道（G1、G2、G3、G4、G6、G8、G9、G12、G13、G16、G17、G19、G20、G21、G22、G23、G27、G28、G29）` / `✓ 本地独有 10 道（G5、G7、G10、G11、G14、G15、G18、G24、G25、G26），每条都写了为什么`。

**自检里那两条反向用例才是重点**：一是把账里某条 `needle` 改成 `no-such-gate-command`（说进 CI，workflow 里却找不到）→ 红；二是把某条 `ci` 改成 `false`（它其实就在 workflow 里）→ 红。前者防「嘴上说接了」，后者防「手上接了、账上还说没接」——**两种漂移都会让下一个人做错决定**。

**一个真踩到的边界**：G7 的 `needle` 最初写的是 `moon coverage report -f summary`，而 coverage job 里就有这串（它是 js 口径那条）——G29 立刻以「偷偷进了 CI」判红。改成 `moon coverage report -f caret`（native 的未覆盖清单命令，CI 上没有）才成立。这也说明 `needle` 必须挑**只属于那道门禁**的那串字，挑宽了会误绿、误红。

**边界四条**：① 它判「说了什么就做了什么」，判不了「needle 挑得准不准」——所以每条 `why` 都写明对应 workflow 里的哪一步，供人复核；② 不联网、不跑 CI：**CI 上到底绿不绿，只有 CI 自己那一跑算数**，G29 只保证「该跑的都接上了」；③ 比集合不比顺序：G7/G10/G27 缩进在 `if` 或函数里，物理插入位置本就是为了「插在哪儿方便」；④ 账是**唯一**记录运行地的地方——要改「谁在 CI 上跑」，改账 + 改 workflow，两处必须一起动，G29 会拦住只动一处的。


### 6.62 T101 · 网破了不能读成没鱼（D157）

**这一条不是我想出来的，是 T100 的 CI 日志自己交出来的。** T100 把八道只读门禁搬进 `doc-gates` job 之后，`stable_check #127` 的 doc-gates 日志里出现了这么一行：

```
✓ 全仓没有第三张状态文案表（0 条中文映射，全在这两个函数里）
```

**0 条。** 本机跑同一道 G19，打印的是 `26 条中文映射`（= 13 × 2，两张表各 13 行）。同一份仓库、同一份脚本、同一份判据，本机 26、ubuntu 0——而**两边都是绿的**。

登记 **D157：「网破了不能读成没鱼」**。这是 D156 的直接后代：把门禁搬进 CI 的第一步，就是让它在一台不是我的机器上说真话；而它说的第一句假话是「这里什么都没有」。

**机理**：G19 的第三张表扫描写的是

```
grep -rnE --include='*.mbt' "... => "[^"]*[一-龥]"" core shell desktop 2>/dev/null || true
```

`[一-龥]` 是一个**字符区间**，区间语义依赖 collation。glibc 的 UTF-8 locale 下这个区间会直接报 `Invalid range end`（Git Bash 的 MSYS grep 恰好不报，所以我本机一直没露馅）。而 `2>/dev/null` 把错误吞掉、`|| true` 把退出码吃掉，于是：

- grep 报错退出 2 → 被 `|| true` 抹成 0；
- 输出为空 → `wc -l` 得 0；
- `audit_third` 收到空清单 → 「没有未登记的命中」→ **绿**。

**修法三条，都沉淀进 `check_status_wording.sh`**：

| 修法 | 为什么 |
| --- | --- |
| 区间换成 `[^ -~]`（非可打印 ASCII），并 `LC_ALL=C` 固定为字节语义 | 区间的 collation 依赖被彻底拿掉：只要右侧有非 ASCII 字节就算文案，glibc/MSYS/BSD grep 都一样 |
| stderr 收进 `$HITS_ERR`，grep 退出码 >1 判红（1=真没命中，>1=扫描本身出错） | 「扫不到」与「扫到零」必须能区分——这正是 D157 的全部内容 |
| **命中下限 `MIN_HITS=26`**（两张表 13+13），命中数不足判红 | 判据自己的主语：这两张表必须在扫描结果里出现，否则是网点不全，不是没有鱼 |

**读数**：正跑 `rc=0`，三行（`两套文案表各 13 条` / `差异与登记表一致（已登记 5 条）` / `全仓没有第三张状态文案表（26 条中文映射）`）。

**端到端负向**（不是只测函数）：在 `_build/neg19/x.mbt` 里塞一行 `WAIT_HUMAN => "等待人工"`，把扫描目录临时加进去跑同一份脚本 →

```
    未登记的第三处文案：_build/neg19/x.mbt:2:  WAIT_HUMAN => "等待人工"
  ✗ 出现未登记的第三处状态文案出口（见下）
NEGRC=1
```

顺手验了「英文映射不该被误伤」：`WAIT_HUMAN => "WAIT_HUMAN"` 不进命中（`status_debug` 那张英文表仍然不算文案）。

**自检从 6 条涨到 8 条**：新增 ⑦`零命中 → 红`、⑧`26 条命中 → 绿`。判据本体抽成 `audit_floor()`，常态分支与自检**判同一份实现**——不然「下限」这件事只活在常态分支里，测不到。

**边界三条**：① 下限是 26（= 13+13），第 14 态出现时表变 14+14=28，仍在上限方向安全；若有人真的要把状态**减少**，得同时改 `MIN_HITS`——那时 G19 的前两条（两套表各 13 条）会先红，提醒的不是我；② 它只判「扫描真的跑起来了且命中数够」，判不了「命中的那 26 条是不是全在登记函数里」（那是 `audit_third` 的区间判定）；③ `LC_ALL=C` 下 `[^ -~]` 是**字节**语义，UTF-8 多字节字符的**首字节**即命中，所以「中文文案」与「其它非 ASCII」在这一条判据里不区分——这不影响本判据的用途（它只管「有没有第三张表」）。


### 6.63 T102 · 账写错了，而判据照的是同一面镜子（D158）

**起因**：第八十四轮给 G29 写的判据是「`ci: true` 的 needle 必须在 `stable_check.yml` 里找得到」。这一轮我本来只想做一件事——给「为什么不进 CI」补一句「什么条件下该进」。补的时候顺手核对 G25/G26 的理由（账上写「要 gh + 网络」），发现两件事：

1. **`--refresh` 要网络，判据不要。** G25/G26 的判据只读快照文件（`inbox-snapshot.json` / `upstream-snapshot.json` + `assets/upstream.json`），一行网络都不碰；联网、要 `gh`、还要那个**只装在我这台机器上**的 `csiv_runtime`（`C:\Users\Administrator\.agents\skills\csiv-runtime`，仓库里没有）的，是 `--refresh`。把「我取不到数」写成「判据不能进 CI」——这个借口永远成立，因为每周都还是取不到。
2. **G10/G11 一直跑在 CI 上。** `ui_story_check.ps1` 在 `ui_gate.yml` 的 windows-latest 里、`check_distribution.sh` 在它的 distribution job 里。而我的账把它们记成「只在本机」。原因是判据只照了一面镜子：`wf_text = read(".github/workflows/stable_check.yml")`——它照的地方确实没有这两道，所以它判绿。

登记 **D158：「账写错了，而判据照的是同一面镜子」**。三条 D 系连起来是一条线：D156「没人必须跑」→ D157「网破了读成没鱼」→ D158「账写错了没人能发现」。**判据与账来自同一个视角时，账的错就永远不可见。**

**修法三条**：

| 修法 | 为什么 |
| --- | --- |
| G29 读 **`.github/workflows/` 下每一份** `.yml`（`workflow_texts()`），needle 在**任一份**里出现即算「进 CI」 | 「进 CI」的意思是「有一个 workflow 会跑它」，不是「某一份会跑它」 |
| 账里 `ci: true` 的 G10/G11/G25/G26 逐条更正（needle 换成它们真正在 workflow 里出现的那串字：`ui_story_check.ps1 -Bootstrap` / `check_distribution.sh` / `bash scripts/inbox_check.sh` / `bash scripts/upstream_check.sh`） | G10 原来的 needle 是 `check_gui`——**那串字在仓库里不存在**，说明上一轮是凭印象写的，不是查着写的 |
| `ci: false` 的 6 道（G5/G7/G14/G15/G18/G24）每条加 `when`：**什么条件下该搬进 CI**（≥8 字，且不许照抄 `why`） | 「为什么不进」会腐烂成永久借口；「什么变了就该进」是一个可被推翻的条件 |

**搬家**：`doc-gates` job 里新增两步 `G25 inbox snapshot` / `G26 upstream ledger`——跑的是**判据**，不联网、不调 `csiv`。于是 CI 上 19 道 → **23 道**，本机独有 10 道 → **6 道**。

**读数**：G29 `--selftest` **10/10**（新增 ⑨缺 `when` → 红、⑩`when` 抄 `why` → 红）；正跑 `rc=0`，两行：`✓ 账说得对：CI 上跑 23 道（… G10、G11、… G25、G26 …）` / `✓ 本地独有 6 道（G5、G7、G14、G15、G18、G24），每条都写了为什么、也写了什么条件下该搬进 CI`。

**这次修正是判据自己抓出来的**——把镜子从一面改成全部之后，G29 立刻红了两条：`G11（说不进 CI，但 workflow 里已有 check_distribution.sh）`，以及 `这些门禁只说了「为什么不进」，没说「什么条件下该进」`。**先改判据，让账在它面前现形**；反过来（先改账、再让判据迁就）就只是把错抄一遍。

**一个新后果，说清楚**：G25/G26 的快照有 7 天保质期。判据进了 CI 之后，**过期那天 CI 会红，而 CI 自己修不了它**——得有人在本机跑 `inbox_check.sh --refresh` / `upstream_check.sh --refresh` 并提交快照（或者按 `when` 把这条规矩改掉）。这不是抖动，是**闹钟**：`ci-gates.json` 里 G25 的 `why` 已经写明「有人必须去 `--refresh` 一次」。上一轮我说「账上只写了为什么不进，没写什么时候该进」；这一轮补上的是另一半——**账上还得写「进去之后，谁必须在什么时候做那件只有本机能做的事」**。

**边界三条**：① 它判「说的与做的对不对」，判不了 `needle` 挑得准不准（这轮的 G10 就是挑错了：`check_gui` 在仓库里根本没出现过——所以每条 `why` 都写明它对应 workflow 里的哪一步，供人复核）；② `when` 只判长度与「不许抄 why」，判不了**那个条件值不值得等**（那是人的判断，写在 `why` 里）；③ 快照保质期是判据的一部分（7 天），不是 G29 的疆域——G29 只看「G25/G26 在不在 CI 上跑」，跑得绿不绿归 G25/G26 自己。


### 6.64 T103 · 归因读的证据，读不出第二遍（D159）

**起因**：上一轮收尾时留了一句话——「`ci_status.sh` 把『runner 没领走』读成 `internal-server-error`（server-all），方向对但处置不同」。这一轮去看它到底怎么读的，先追到一条**不可复现的证据**。

第八十六轮的读数提交 `4a39416`（`stable_check.yml` #131）第一次读出来的原文是：

```
⚠ stable_check.yml #131（4a39416）：平台侧 · 服务端故障（整 run：7/7 个 job 都报 Internal server error）
    处置方向：等平台恢复后用同一提交重跑；与 runner 标签、矩阵无关
    … 7 行，每个 job 都标 internal-server-error
```

**现场（`gh api …/attempts/1/jobs`，权威）**：7 个 job 里 **6 个 success**（17/17/13/14/5/6 步），只有 `check (macos-latest)` 是 `cancelled`、**一个 step 都没跑**（`steps=0`，12:50:46 → 13:05:48，整 15 分钟在排队），它的注解是 `The job was not acquired by Runner of type hosted even after multiple attempts` + `Due to capacity constraints…`。**一小时后重读同一个 URL**：run 页只给出 5 个 job id、5 个 job 页 0 条注解、连 job 名都配不到。

登记 **D159：「归因读的证据，读不出第二遍」**。三件事叠在一起才是病：

1. 判据读的是 **HTML 页面**，页面随 attempt 重跑而变 —— 同一份输入第二次读不出同样的结论，那这句话既不可复现、也不可审计；
2. `classify_infra` 里 `covered >= total` 只说明「有 total 个 job 带了**某种**平台注解」，不说明「每个 job 都带 Internal server error」——一条容量注解配几条别的注解，就能凑成「7/7 服务端故障」；
3. **处置方向反了**：真相是「机器没派下来」，正确动作是「用同一提交重跑这个 job」（重跑后 6m11s 即绿），而输出给的是「等平台恢复」。两句话相差一次 15 分钟的无效等待。

**修法：把判据从页面搬到录制。**

| 修法 | 为什么 |
| --- | --- |
| 新增 `assets/ci-runs/stable-131-attempt1.json`：由 `gh api …/attempts/1/jobs` + `check-runs/<id>/annotations` 录制（7 个 job，每个 `name/conclusion/steps/failedSteps/annotations`），并写明 `expect.kind` | 证据必须能**原样读第二遍**；录制是唯一能同时给自检、CI、事后复核用的形态 |
| `classify_records(recs)`：对记录判，kind ∈ `real-bad / not-acquired / server-all / capacity / server-part / unknown`，页面那条路也改成「先读成记录、再交给它」 | 判据只有一份。否则就会出现「回放说没派下来、实时说平台故障」各说一套（D159 的同族错误） |
| 新增归因 `not-acquired`：某 job **`steps=0` 且结论 cancelled** → 机器压根没派下来，处置「用同一提交重跑这个 job」 | 这个事实**不依赖注解**（#131 一小时后注解就没了），而它决定的动作与「服务端故障」正好相反 |
| `server-all` 收紧：`covered >= total` **且每个 job 都带 Internal server error** | 「整 run 都挂了」是一个强断言，不能靠数条数凑出来 |
| 新增 `--replay <json>`：只判录制，断网、不碰 gh、不需要 origin；kind 与 `expect.kind` 不符即退 1 | 判据进 CI 的前提是它不依赖「Actions 当时的状态」——G15 的 `when` 原文就是这么写的 |
| `--selftest` 16 → **23 条**（新增 #131 真身→`not-acquired`、0 步无注解仍 `not-acquired`、若干杂注解凑不出 server-all、真·7/7 server-all、**整 run 都带服务端注解但其中一个 0 步仍判 `not-acquired`**（#132 实况）、step 失败优先、仓库里存着录制并能回放） | 反例比正例重要：第 3 条就是本轮误读的原形，它错了不会报错，只会把人送去等平台 |

**G15 搬家**：账里那条 `when`（「分类器不再依赖 Actions 当时的状态（改成对录制好的 run JSON 判）」）这一轮兑现了，于是 `ci: false → true`，needle 改成 `ci_status.sh --replay assets/ci-runs/stable-131-attempt1.json`，`doc-gates` 多一步 `G15 remote attribution`。CI 上 23 道 → **24 道**，本机独有 6 道 → **5 道**（G5、G7、G14、G18、G24）。

**读数**：`--selftest` **23/23**；`--replay assets/ci-runs/stable-131-attempt1.json` 回放出 `归因：not-acquired —— runner 没派下来（1/7 个 job 一个 step 都没跑就被取消，其中 1 个带平台注解）` / 处置 `用同一提交重跑这个 job`，退 0；**负向**：把录制里的 `expect.kind` 改成上一轮的口径 `server-all`，立刻 `✗ 录制的期望是 server-all，判出来是 not-acquired——分类器与现场对不上（退出码 1）`；G29 正跑 `rc=0`：`✓ 账说得对：CI 上跑 24 道（… G15 …）` / `✓ 本地独有 5 道（G5、G7、G14、G18、G24）`。

**边界三条**：① 录制只钉住「这一次现场」，钉不住「分类器对没录过的形状对不对」——所以构造用例仍在（23 条里 17 条是构造的）；② `not-acquired` 判的是「0 步 + cancelled」，判不了「为什么没派下来」（容量 / 出账 / 标签写错都会长这样，处置都是先重跑一次再看）；③ 录制会腐烂：`expect.kind` 是当时人的判断，若哪天同样的形状该判成别的，改的是 `expect` 与 `classify_records` 两边，而改单边就会被回放判红——这是刻意的。

**补记（真实 #132）**：提交 `1baa047` 推上去后 `stable_check.yml` #132 又是同一形状（macos 排队 15 分钟没被领走），新分类器给出 `平台侧 · runner 没派下来（1/7 个 job 一个 step 都没跑就被取消，其中 1 个带平台注解）`、处置 `用同一提交重跑这个 job`——**判据在真实 run 上生效了**。但它下面的明细行仍把 7 个 job 全印成 `internal-server-error`（含 6 个 success）：页面上连成功的 job 都会被贴上这句文案，正是上一轮「7/7 都报错」的来源。于是第 8 条修法：判 `not-acquired` 时明细只列「一个 step 都没跑」的 job；并补一条自检（「整 run 都带服务端注解、但其中一个 0 步 → 仍判没派下来」），总数 22 → **23**。


## 7. 规范漂移迁移说明

`dev-workflow.md` 描述的是 `image.mbt`（image.codec、PNG 滤波、11 环发版、`scripts/check_*.mjs` 等），与 `walkzzz/apo` 无关，属于「规范层漂移」——团队若照其执行会引用不存在的命令。处理方式：

- 本文成为测试与质量规范的唯一真值源。
- `dev-workflow.md` 保留为历史参考，但**不再作为门禁依据**；其顶部已加迁移提示。
- 新门禁脚本统一放 `scripts/`，与 spec 的 `tasks.md` 任务状态联动。

## 8. 成熟度与演进

当前评估：**L4 闭环型**（覆盖率已数字化、逃逸回写通道已建立并自动化、CI 与本地门禁同源）。

- 已具备：四层结构、双环门禁、缺陷闭环、可复跑脚本、覆盖率数字基线（93.0%，告警线 90%）、Edge Cases 覆盖矩阵门禁（`check_edge_matrix.sh` G9 + CI 步骤，spec 10 条 Edge 全数绑定到真实用例、反向两测可红）、逃逸回写通道 + 自动告警（`escape_watch.sh` + CI job）、`_wbtest` 不变量用例、CI 接口门禁与阈值检查、D1 阻断缺陷修复、D2 五处契约全部接线（嵌套深度 / 防重放 / 套件策略 / 凭证状态 / 审计归档套件）、D5 参数守卫、D7 凭证生命周期落盘、D8 观测文案修复、D9 本地 thinking 模型兼容、需求—实现—用例三点对齐门禁（`trace_matrix.sh` G8 + CI job，36/38 闭环）、US-8 示例 Agent 端到端黑盒覆盖（正常/超时/冲突）、US-9 前端纯函数层（六类着色 / 十三态文案 / 待人工提示 / 四面板，9 例行为断言）、US-9 装配入口（`shell/app` + `cmd/main` + `assets/` + `build_web.sh`，真实浏览器端到端：顺序拓扑 / 交叉校验协同组 / LLM 语义路由三链路）、US-9 逐故事 UI 验收脚本（`scripts\ui_story_check.ps1`：CDP 驱动真实页面，`-All` 16 条断言覆盖 US-1/2/3/4/6/7/8/9 并含动态任务 id；`-Tamper` 改 IDB 审计快照后重载必须出现「断裂点 #N（记录哈希不匹配）/ 已放弃恢复」；`-ClearIdb` 回到干净态；`-Edge` 串起超时上报 / 中断态重试 / 研讨不收敛升级 / 全员离线保护 / 注册表为空拒绝七条边界，一次 13 条断言，场景由 `?demo=timeout|conflict` 演示开关与 `?hb=<秒>` 阈值覆盖注入（每段关旧页开新页、起步先清库，避免历史消息与残留 Agent 造成假绿））、D10 能力词表语义路由、D11 同步桥接协议修复、D6 拒绝收终态、Pages 分发链（`pages-deploy.yml` 复用 `build_web.sh`，产物断言 `check_pages_bundle.sh` 正反向实测）、Proton 桌面链（`desktop/app` native 入口 + `proton.project.json` + `package.sh` 产出 `apo.exe`/`apo.zip`；`desktop_smoke.ps1` 用 CDP 在真窗口里提交任务并轮询落账，三条路径实测：完成 / 能力缺口 / 无 LNA 开关时不卡死）、D12 桌面端 loopback 悬停、D13 无开关快速降级、D14 单实例持久 profile。
- 待补齐：LLM 调用的异步化只做了「任务解析」这一段（T038：`fetch` 预取 + 引擎槽位，`-Overlap` 已证解析在途时 `/status` 仍能被应答）；收敛判断仍在引擎内同步调用（一次任务可能多次），长任务仍会卡界面，根治要把 `@llm.HttpTransport` 换成原生 HTTP（桌面端 loopback 现靠 `--disable-features=LocalNetworkAccessChecks`）；探针自愈只在页面活着时有效（页面关闭/标签冻结即停，退避 3s 起、封顶 12s；T039 已让「先开页面后起服务」不再需要重载），同步 XHR 那条路仍只认探针标记（服务刚断时可能先撞一次）、GUI 断言的「进默认阻断」（T041 已让 `ui_story_check.ps1` 无人值守跑：`-Bootstrap` 自起静态服务与无头 Edge、`-Teardown` 收场，G10 可 `--ui-only` 单跑；但 G10 要本机浏览器 + python + 本地模型，默认只告警，FR-027 / SC-009 仍挂白名单，摘白条件=连续多轮 16/16）、心跳的外部告警通道（定时器已接：页面内 1s 一跳、静置也报警；仍缺邮件/IM/webhook 这类离开页面的通知，且标签被冻结时定时器会停）、演示开关进 CI（`?demo=` 仍依赖静态服务器 + 调试端口浏览器）、视觉验收系统化（滚动/窄屏/长文本折行）、逃逸告警真实数据验证、覆盖率告警线稳定后上调。
- 缺陷来源：`apo-测试系统评估报告.md`（旧快照）经逐条取证后落地——过时的结论（凭证复用 / CI 未跑 / 6 处 warning）已按当前仓库修正，不照搬。
- 演进原则（L4 定律）：先告警、再阻断；门禁强度与团队成熟度匹配，避免被绕过而形同虚设。Windows 环境下的文件锁由 `run_retry` 仅对 `Permission denied` / `LNK1104` 重试，不掩盖真实错误。






