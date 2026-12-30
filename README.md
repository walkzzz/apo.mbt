# walkzzz/apo · APO 可信多智能体编排

一个用 MoonBit 写的多智能体编排框架：**能力匹配 → 协同拓扑 → 多 Agent 交付 → 审计留痕**，
三种交付形态共用同一份业务代码（本地 / GitHub Pages / Proton 桌面）。

- 本地：`moon run cmd/main --target js` 起开发服务器
- 页面：`bash scripts/build_web.sh` 出 `dist/`，CI 推送即发布 Pages
- 桌面：`bash scripts/proton/package.sh --release` 出 `desktop-dist/apo/apo.exe`

---

## 1. 环境要求

| 项 | 版本 / 位置 | 说明 |
| --- | --- | --- |
| MoonBit | `moon 0.1.20261126` | `~/.moon/bin/moon.exe` |
| Git Bash | 任意 | 仓库的 `.sh` 脚本要在 bash 下跑（Windows 下 Bash 工具不可用时用 `bash scripts/xxx.sh`） |
| Proton CLI（仅桌面） | `proton_cli 0.11.5` | `moon install moonbit-community/proton_cli@0.11.5` + `proton_cli setup` |
| 本地模型（可选） | Ollama + `qwen3:8b` | 不装也能用：自动降级为规则模式 |

开箱即用的本机模型配置（写在页面配置命名空间，不是环境变量）：

```
端点：http://localhost:11434/v1/chat/completions
模型：qwen3:8b（必须 reasoning_effort=none，见 scripts/ollama_probe.sh）
```

---

## 2. 三分钟跑起来

```bash
moon check --target js         # 首次会拉依赖到 .mooncakes/
bash scripts/build_web.sh      # → dist/index.html + dist/main.js
python -m http.server 8787 --directory dist   # 打开 http://localhost:8787
```

本地开发**没有**打包器式的热更新：`cmd/main` 是浏览器入口（依赖 `document` / `indexedDB`），
`moon run cmd/main --target js` 会在 Node 里跑并报 `document is not defined`——改完代码
重跑 `build_web.sh` 再刷新页面即可；桌面形态的开发回环用 `proton_cli dev --no-frontend`。

页面顶部是消息流，底部是命令输入框：**直接输入任务文本**提交，或 **以 `/` 开头**执行管理命令。

---

## 3. 命令表（16 条斜杠命令）

| 命令 | 作用 |
| --- | --- |
| `/help` | 命令表 |
| `/exit` | 退出会话视图 |
| `/list` | Agent 列表（含在线状态） |
| `/info <agent-id>` | Agent 详情 |
| `/register <agent-id> <name> <caps>` | 接入 Agent（能力用逗号分隔） |
| `/unload <agent-id>` | 卸载 Agent |
| `/status` | 系统状态 |
| `/task [task-id]` | 任务树 |
| `/collab [task-id]` | 协同方案 |
| `/group [group-id]` | 协同组 |
| `/abort <task-id>` | 中止任务 |
| `/retry <task-id>` | 重试任务 |
| `/approve <task-id>` | 人工批准 |
| `/escalate <task-id>` | 强制升级 |
| `/humanjoin [group-id]` | 人工插话 |
| `/audit [limit]` | 审计日志 |

参数都是强校验的：`/audit abc`、`/audit 0`、`/unload a b` 这类会返回用法提示，而不是静默吞掉。

---

## 4. 演示脚本（三条路径）

一起手就有两个示例 Agent（`doc-agent` 文档Agent / `model-agent` 建模Agent，能力都是
`撰写技术方案,撰写评审文档`），安装走的是真实 `/register` 路径（签凭证 + 验签 + 入表）。

**① 正常编排（顺序拓扑）**

```
撰写技术方案：为跨模块调用链补充可观测埋点
```

预期：主编排受理 → 建协同组 → 两个 Agent 串行发言 → 聚合交付。装了 Ollama 时提示里会写
`LLM 解析：本地 Ollama（qwen3:8b）`；没装则是规则模式。

**② 超时上报 → 人工批准**

打开 `http://localhost:8790/?demo=timeout`（演示开关，见下），再提交同一条任务。
预期：`Agent 执行失败：doc-agent——超时：示例 Agent 模拟超时` →
`协同失败：……已逐级上报，等待人工介入（/approve <task-id> 批准，/retry <task-id> 重试）`
→ `/task` 显示 `[等待人工]` → `/approve task-N` 放行，或 `/retry task-N` 以原请求重开。

**③ 研讨冲突（不收敛就升级）**

打开 `http://localhost:8790/?demo=conflict`——两个 Agent 的产出固定包含「不同意」，
执行侧据此记反对票，研讨轮次用尽仍不收敛即触发上报：

```
整理并交叉评审季度报告
```

预期：`[研讨]` 角色下 10 轮 `不同意该方案：…` → `协同组 g-1 达到轮次上限 10 未收敛——
已逐级上报`；此时把两个 Agent 都 `/unload` 再 `/approve`，会得到
`研讨组全员离线（doc-agent,model-agent）：按失败上报处理，不挂死等待`（不上报成死等）。

**演示开关（`?demo=`）**：`timeout` / `conflict` 把示例 Agent 的行为切成超时 / 冲突，
切模式时先 `/unload` 旧团队再按新模式重装（注册表里存的是凭证与能力，不存行为）。
它是**装配层的行为注入**，故意不放进 16 条斜杠命令：用户不该能命令一个 Agent 假装超时。
不带参数就是正常模式。
**心跳阈值（`?hb=<秒>`）**：默认 60 秒。页面上每次输入命令时先校准引擎时钟、
再扫一遍注册表，把「超过阈值没心跳」的 Agent 标离线——离线条目仍留在 `/list` 里，
但能力检索与派单会跳过它，`/status` 会写 `[告警]Agent 心跳超时：…` 并更新
`在线 n｜离线 m` 计数。`?hb=4` 是用来现场看这条判定的（静置 9 秒再 `/status` 即可）。
两个设计取舍要记住：**绑定了 runner 的 Agent 不参与判定**（进程内示例团队活着等于页面活着，
它没有独立进程给自己发心跳，否则演示页静置一分钟就集体「离线」）；**扫描有两个触发点**——
页面里有个 1 秒一跳的定时器（静置也会报警），每次输入命令前也会再扫一遍（保证刚打开就有一致读数）。
定时器活在页面里：页面关掉或标签被冻结，节拍就停，它不是服务端守护进程。

**LLM 解析预取（`prefetch`）**：提交任务文本时，页面先用 `fetch` 异步把「任务解析」
这一次往返取回来（本机 Ollama 优先，其次远程），取到了才把任务交给引擎；引擎里留了一个
按**任务文本指纹**匹配的槽位，文本对不上就作废——连提两个任务不会张冠李戴。收益是界面在
解析期间还能吃命令：提交一条慢任务后立刻再交 `/status`，状态读数会排在「任务已受理」之前上屏
（`ui_story_check.ps1 -Overlap` 就是验这一条）。三条要记住的前提：

1. 只预取了**解析**这一次；收敛判断仍在引擎里同步调用（一次任务可能出现多次），长任务仍会卡界面。
2. 预取失败（网络断、解码失败）不放槽位，引擎按原降级链走并在受理提示里如实写来源，
   成功时文案是「（LLM 解析：本地 Ollama（qwen3:8b））」这种带来源的形式。
3. 网络探针会自愈：页面加载时探一次，判定不可达之后再按 3s 起、翻倍、封顶 12s 退避重探，
   服务起来后**不需要刷新页面**就能恢复（下次提交任务即可走 LLM）。要留意的是反向场景：
   服务**断掉**时同步那条路要等下一次探针才会重新判定。

**高风险审批点（文本含「高风险」）**：这条判定**先于**能力匹配。哪怕注册表里没有任何 Agent
认领这份能力，任务也先挂起等人工，而不是在能力匹配处直接中止——能力缺口是审批时要一并
告知的事实，不是可以跳过人的理由。挂起后 `/task` 显示 `[等待人工]`；`/approve` 会**重新判定**：
期间补齐了能力就照常执行到完成，仍缺就中止并写明「已批准，但能力缺口仍未解除：…」，
不留一个「已批准」的假象。它不依赖模型：没装 Ollama、走纯规则模式时同样能走到挂起点
（`ui_story_check.ps1` 里 US-4 的三条断言因此不再随模型上下线而跳过）。

---

## 5. 构建与测试

```bash
moon check --target native --deny-warn   # 单目标零告警
moon check --target all                  # 四目标（native/js/wasm/wasm-gc）
moon test --target all                   # 四目标测试
moon test --target all --release         # 发布态同跑
moon test --enable-coverage              # 采集覆盖率 trace
moon coverage report -f summary          # 汇总（G7 用的就是这两条）
moon fmt && moon info                    # 格式化 + 刷新 .mbti
```

四项基线（2026-12-15）：native/wasm/wasm-gc **242/242**、js **254/254**，
覆盖率 **93.0%**（代码增长后小幅回落，告警线 90%）。

一条命令跑完全部门禁：

```bash
bash scripts/quality_gate.sh
```

| 门 | 脚本 | 阻断条件 |
| --- | --- | --- |
| G1 | `moon fmt --check` | 有未格式化文件 |
| G2 | `moon check --target native --deny-warn` | 任一 warning |
| G3 | `moon check --target all` | 任一目标报错 |
| G4 | `moon test --target all` | 任一失败 |
| G5 | `moon test --target all --release` | 任一失败 |
| G6 | `moon info` | 接口文件未同步（人工审阅 diff） |
| G7 | `scripts/` 覆盖率采集 | `COV_ENFORCE=1` 时低于 90% 阻断，否则告警 |
| G8 | `scripts/trace_matrix.sh --enforce` | missing / orphaned / untested 非零 |
| G9 | `scripts/check_edge_matrix.sh --enforce` | Edge 矩阵与 spec 不一致、或用例名不存在 |
| G10 | `scripts/ui_story_check.ps1 -Bootstrap -All -MaxSkip 2`（默认自动，`UI_GATE=0` 关闭；T102 更正：一直跑在 `ui_gate.yml` 的 windows-latest 里） | `UI_GATE_ENFORCE=1` 时断言有失败；跳过数超过 `-MaxSkip` 预算即 `exit 4`；默认只告警 |
| G11 | `scripts/check_distribution.sh`（G10 之前执行；T102 更正：跑在 `ui_gate.yml` 的 distribution job） | 分发形态契约不成立（Pages 产物 / proton 工程 / native 入口 / CDP 脚本）；CI 用 `DIST_ARTIFACT_EXPECT=absent` 声明桌面产物缺席 |
| G12 | `scripts/check_multibyte_var.sh` | 多字节字符紧邻变量展开（`$x中文` 却没写成 `${x}`）：bash 3.2 会把多字节字符的首字节并入变量名，`set -u` 下直接退出——**只在 macOS 暴露**，本地跑一万遍也发现不了（T034/D51） |
| G13 | `scripts/check_desktop_contract.sh`（G11 之后执行） | 桌面壳的契约被改动：`single_instance(enabled=true)` 缺失、用 `file` 而非 `asset`、资源路径不是 `dist/index.html`、`debug(enabled=true)`、入口形态或模块声明不对（只证明契约写在代码里，不证明窗口开得起来——后者归 G14） |
| G14 | `scripts/check_desktop_runtime.sh`（默认 `--deep`，`DESKTOP_DEEP=0` 只读） | 产物**内容指纹**与当前源码不一致（T083 起用 `build-fingerprint.txt`，不再用 mtime；老产物无指纹才退回 mtime；T084 起指纹按行尾归一后算，`git checkout` 把工作区写成 CRLF 不算陈旧）、CDP 起不来、首屏/持久层读不到、深验拿不到一次真实编排、**或预取超时之后主线程被同步通道占住**（T065，CDP 往返 >3000ms；T066 再加一条硬读数：引擎同步调用计数差值必须为 0）；T069 起 deep 还会提交一条「评审方案」让**研讨轮次**也进证据（`-CollabProbe`：进过研讨 + 往返 + 计数三重读数）；T086 起探针**等首屏成立**（默认 12s）再看判据——`CDP 端口就绪` 与 `readyState 不 loading` 都会被应用自己的「正在加载…」占位符满足，早读一次就会把 2 秒后的正常页面报成红（D126，实测第二遍全量门禁偶发红在「缺顶栏计数」） |
| G15 | `scripts/ci_status.sh --replay assets/ci-runs/stable-131-attempt1.json`（+ `--selftest` 23 条；都断网） | 远端归因把「整 run 全挂」读成「容量」、把「机器没派下来」读成「平台故障」，或读到的事实根本读不出第二遍（T103：同一页面一小时后再读只剩 5 个 job、0 条注解——D159） |
| G16 | `scripts/check_sync_llm_paths.sh`（静态扫描；T100 起也在 CI 的 `doc-gates` job 里跑） | 引擎里新增了一处同步 LLM 调用却没记进 `sync_llm_calls`（读数漏出口），或扫描本身失效（扫不到调用点） |
| G17 | `scripts/check_doc_constants.sh`（读源码 + README；T100 起也在 `doc-gates` job 里跑） | 改了常量没改文档（或反过来）：命令表条数与 `/help` 文案不符、README 的默认心跳秒数／轮次上限与代码常量不一致 |
| G18 | `scripts/check_proof.sh`（需本机 Lean；CI 无 Lean 时打 SKIP，`--strict` 才强制） | 代码与 Lean 模型对不上：十三态出边逐条不符、**`spec.md` 的「FR-013 附」过渡表与代码不符**（T085：规范第一次进环，spec ←→ 代码 ←→ Lean 三方对表）、终态集合不符、冒出新的死状态、**已登记的死状态忽然被写入**（T084：登记表不许腐烂，谁想悄悄接线 `AUDIT_PERSIST` 会红并要求改写 D106 的结论）、定理条数变化、`lake build` 失败 |
| G19 | `scripts/check_status_wording.sh`（读两处源文件 + 登记表 + 全仓扫描；T100 起也在 `doc-gates` job 里跑） | 状态文案出现**未登记**的分叉（如命令层「初始化」vs 界面「待接收」）；或登记表里那条差异已经消失（这张表不许腐烂）；或全仓冒出**未登记的中文状态文案映射**（第三张表，T082）；或**全仓扫描自己一条都没命中也算红**（D157：ubuntu 上它曾以「0 条中文映射」假绿——区间 `[一-龥]` 在 glibc 的 UTF-8 locale 下报 `Invalid range end`，被 `2>/dev/null` 吞掉；现在用字节安全的 `[^ -~]` + `LC_ALL=C` + 命中下限 26 条） |
| G20 | `scripts/check_doc_structure.sh`（读 6 份文档 + 报告 HTML + 登记基线 `spec/apo-orchestrator/doc-structure.tsv`；T100 起也在 `doc-gates` job 里跑） | 文档**结构**被无声改动：二级标题少了一条（正文还在、标题被吃掉——D123 的原始症状，T085 一轮撞三次）、标题改名、中间插了一节导致后面全部错位；或 `TESTING.md` 的 `### 6.N` 小节编号重复/倒序/跳号区间变了（T088：删掉一整节时序列仍然递增，只有跳号区间会变，所以区间也进基线——跳号本身不判红，那是历史事实，见 TESTING §6.12 断口登记）；或 **`quality-log.md` 的轮次顺序变了**（T089：轮次标题被删/被合并/被改写轮次号——只判「第 N 轮首次出现的顺序」，不判次数，因为小节标题里重复轮次名是合法的）；或报告 HTML 有标签不闭合（19 类成对标签开闭必须相等，且 `<section>` 数 == `<h2>` 数）；或**报告小节的编号顺序乱了**（T090：74 个小节是手工编号 `<span class="n">N</span>`，必须 1..N 连续——取证时发现 §23 被插在 §22 前面，读者会先看到结论再看到它的前因，而当时三条判据全绿，没有一条会问「顺序」）。结构确实变了要跑 `--update` 重新登记并在提交信息里说明原因 |
| G21 | `scripts/check_command_table.sh`（读 `engine.mbt` + `README.md` + `spec.md` + 登记基线 `spec/apo-orchestrator/command-table.tsv`；T100 起也在 `doc-gates` job 里跑） | 16 条命令有**四份拷贝**（`/help` 打的表、parse 分支、README 表格、规范 FR-002 + 正文示例），谁也不知道别人改没改：命令集合不一致（能敲出来却打不出来）、README 表格与 `/help` 不逐字一致、`/help` 文案自称的条数与实际条数不符、**散文里的参数名指错**（T091：规范把 `/escalate` 的参数写成「组」、把 `/humanjoin` 的参数写成「会话」，实现收的是任务与协同组——照着文档敲会敲到别人身上）。`/help` 文案被改也要 `--update` 并说明原因 |
| G22 | `scripts/check_toolchain_pin.sh`（纯本地读 `moon-toolchain.txt` + 三个 workflow + 本机 `moon version`；CI 里以 `--ci` 跑同一脚本） | **本机与 CI 的 formatter 不是同一版**：CI 装的是 `latest`（当时 0.1.20261218），本机停在 0.1.20261126，于是三个平台同时红在 CI 的**第一步** `format diff`（T093/#106：7 个文件），而本机 `moon fmt --check` 是绿的；远端一红又把后面所有步骤的证据一起遮住。官方 CDN 只发通道别名（`binaries/0.1.20261218/…` 403，`binaries/latest/…` 200），**钉不住版本**（`MOONBIT_INSTALL_VERSION` 装不出指定版本，D139）——所以改成盯漂移：workflow 装通道后紧跟 `check_toolchain_pin.sh --ci`，runner 版本与文件不符就红并打印「升这一行 + 跑 moon fmt 看 diff」。判据：版本行像 `0.1.YYYYMMDD`、composite 不许复活、装了工具链的 workflow 必须紧跟比对步且顺序在后、本机版本与文件一致 |
| G23 | `scripts/check_gate_table.sh`（读 `quality_gate.sh` 头部注释 + `README.md` + `dev-workflow.md` + `TESTING.md` §5；T100 起也在 `doc-gates` job 里跑） | 门禁**清单**与脚本不一致：头部漏一条（T094 之前漏了 G16）、清单多一条不存在的门、少行或不是升序、散文自称的条数写错（或写成中文数字，读不出）、一张表被空行劈成两张。真值取脚本里每个 `step "G…"` 行且**吃任意缩进**——G7 长在 `if` 里、G10 长在函数里，顶格正则只能数到 20 道（D141） |
| G24 | `scripts/mtest_suite.sh`（真编译真跑 `moon run cmd/mtest_runner --target native`，跑 `mtest_suite` 注册的 12 个用例） | **测试框架接上了，但没真跑**：`moon test` 与 mtest 是两条独立通道——把 `walkzzz/mtest` 加进 `moon.mod`、写一个导出 `mtest_register` 的包、再写个 runner，编译通过就等于「接上了」；可注册表空了（0 个用例）、或过滤/发现写错（一个没跑），两种都全绿。判据：`total` 必须等于基线（12）、`failed=0`、`passed==total`、日志里 `[PASSED]` 行数与计数一致；另跑**空执行探针**（`APO_MTEST_EMPTY=1`），mtest 的 `summary.gate()` 必须 BLOCK（退出码非 0）——零用例不是绿（T095，D149） |
| G25 | `scripts/inbox_check.sh`（判快照 `spec/apo-orchestrator/inbox-snapshot.json`；T102 起**判据进 CI**（`doc-gates`），`--refresh` 才联网、仍留本机） | **别人报的 issue/PR 悬着没人接**：开发一个项目，第一件事应该是「有没有人找我们」。原先这条流程只写在文档里，没人读它，于是三件事都能悄悄发生——新 issue 挂着没人分诊、修好了一句话都不回、快照是上个月的（**读不到就记「没看」，不记「没有」**）。判据：快照必须在且 7 天内刷新、每条要有出口（`fix-on-branch`/`review-then-merge`/`review-with-owner`/`ask-owner`/`clarify`）、已关的必须同时有 `fixedIn` 与 `verify` 且 `verify` 是一条能贴进终端的命令、零条也必须带采集时间。门禁本身不联网：拉数据是开工第一步的 `--refresh`（T096） |
| G26 | `scripts/upstream_check.sh`（判快照 + `assets/upstream.json`；T102 起判据也进 CI，`--refresh` 才联网、仍留本机） | **我依赖的上游前进了没有、交出去的缺口还开着吗**：这两件事原先只在 `csiv` 命令行里「谁想起来谁跑」，没人核。三种假绿——`assets/upstream.json` 空着被读成「全部最新」（其实是没人看）、落后 2 个提交但没人 sync、交出去的缺口在账本里开着而依赖还钉在旧版本却一句解释都没有。判据：快照 7 天内、声明的每个上游都有读数且 `behind=0`（**红在动手之前**）、依赖钉的版本 ≠ 上游版本时必须登记漂移（`drift.why` ≥8 字 + `drift.waitFor`）、开着的条目带 `against`+`repro`、已关的带 `fixedIn`（T097） |
| G27 | `scripts/coverage_ratchet.sh`（判 `assets/coverage-baseline.json` + `_build/coverage-summary.txt`；`--update --reason` 才重钉） | **覆盖率掉下来，门禁会红吗**：G7 一直在测、一直在打印，却只告警（低于 90% 打一行 `!`，`COV_ENFORCE=1` 才阻断）——T095 从 93.3% 掉到 87.5%，全量门禁照样 `rc=0`。这是「判据打印了但没人必须读」的典型。G27 把数字变成棘轮：低于基线 −0.3 点即红；**高于基线 +0.3 点也红**（涨了得重钉，否则基线腐烂成低值，下次掉回去没人发现）；基线缺理由、摘要缺失、`Total` 读不出，全红（T098） |
| G28 | `scripts/check_coverage_consistency.sh`（两份基线各自自洽 + 判 CI 的 coverage job 是否真的在跑 G27 那把尺子 + README 的读数只许来自基线） | **同一个数字抄了两份，两份都烂了**：T098 给本机装了棘轮，CI 里却还是「步名写死 86.9% + 85% 告警线 + `COV_ENFORCE: "0"`」——实测 2501/2897 = 86.33%，差 0.57 点没人发现，因为它只打黄字（D155）。G28 把「读数只有一个出处」变成判据：CI 用**同一把尺子、第二份基线**（`assets/coverage-baseline-js.json`），`COV_ENFORCE` 不许复活，README 里贴的 `A/B` 必须等于基线里的数（T099） |
| G29 | `scripts/check_ci_gates.sh`（读 `assets/ci-gates.json` + `quality_gate.sh` 的 step 行 + **`.github/workflows/` 下每一份** workflow；`--selftest` 10 条） | **门禁只在本地跑，等于没有人必须跑**：G23 管住了「29 道都在四份清单里」，可它管的是**本地那一次**——CI 上到底跑了几道，此前没人算过（T100 前是 11 道）。「只在本地跑」的实际含义是本机可以忘、忘了也没人红。账逐道写明在不在 CI、凭什么、**什么条件下该进去**：说进 CI 的在任一份 workflow 里要找到那个 needle，说不进的 needle 不许出现，说不进的还必须写清「什么变了就该进」（T102：只照 `stable_check.yml` 一面镜子，会把真跑在 `ui_gate.yml` 里的 G10/G11 记成「只在本机」——D158） |

这张表**按编号升序**写，执行顺序另记在「脚本」列的括注里（G11 在 G10 之前跑、G13 在 G11 之后）：
两种信息分开表达，插一行时才不会看不出插错。清单本身由 **G23** 对表——头部注释、这张表、
`dev-workflow.md` §2 表、`TESTING.md` §5 表四份，谁少了/多了/乱了都会红（T094 之前：脚本实跑 22 道、
头部 21、这张表 20、`dev-workflow` 13，谁也不知道别的三份写着什么）。

其它可单独跑的脚本：

```bash
bash scripts/trace_matrix.sh --enforce     # 需求—实现—用例三点对齐 → _build/trace-matrix.txt
bash scripts/check_edge_matrix.sh --enforce # spec 的 Edge 清单 ↔ 真实用例名
bash scripts/check_pages_bundle.sh         # 产物完整性（缺 IndexedDB / XHR / 样式胶水就红）
bash scripts/escape_watch.sh               # 逃逸缺陷回写通道巡检
bash scripts/ollama_probe.sh               # 本机模型三步体检（端点 / 模型 / 真实补全）
bash scripts/quality_gate.sh --ui-only     # 只跑 G10 GUI 验收（约 4 分钟）
UI_GATE=0 bash scripts/quality_gate.sh     # 本轮不跑 G10（省 4 分钟，但不计入摘白 streak）
bash scripts/check_distribution.sh          # 单跑 G11：三形态交付契约（FR-027 / SC-009）
bash scripts/check_desktop_contract.sh      # 单跑 G13：桌面壳契约（single_instance / asset / dist 路径 / debug 关）
bash scripts/check_desktop_contract.sh --selftest  # 自测：造坏样本，断言每条检查都会红
bash scripts/check_desktop_runtime.sh       # 单跑 G14：起打包产物 → 等 CDP → 只读探针（首屏 / 持久层）→ 杀掉进程树
bash scripts/check_desktop_runtime.sh --deep       # 深验：再真提交一次任务，让「编排能跑出来」也进证据（会落一条任务）
bash scripts/check_desktop_runtime.sh --selftest   # 自测：产物缺失如实缺席、CDP 连不上报错、产物陈旧被抓到、端点连不上≠不放行
pwsh -NoProfile -File scripts/proton/desktop_smoke.ps1 -Port 9223 -Task 撰写技术方案 -TimeoutProbe  # 单跑「超时之后不进同步通道」（0 成立 / 1 主线程被占 / 3 本轮验不到 / 4 产物比源码旧）
pwsh -NoProfile -File scripts/proton/desktop_smoke.ps1 -Port 9223 -CollabProbe  # 单跑「研讨轮次也不冻」（会 unload/register a-1、a-2 并落一条任务；0 成立 / 1 主线程被占或计数增加 / 3 没进研讨或没超时 / 4 产物旧）
DIST_ARTIFACT_EXPECT=absent bash scripts/check_distribution.sh  # 无桌面产物时的预期形态（CI 用）
bash scripts/ci_status.sh --steps            # 远端 CI 到底绿不绿、红在哪一步（零凭据，读公开页面）
bash scripts/ci_status.sh --run 39 --workflow stable_check.yml --steps   # 只看某个历史 run（--run 必须配 --workflow）
bash scripts/ci_status.sh --expect-sha 1b895ee --wait 900   # 收尾用：等这个提交的 run 有结论再判（排队不是结论，D135）
bash scripts/ci_status.sh --replay assets/ci-runs/stable-131-attempt1.json  # 单跑 G15：对录制判（#131 的真身）
bash scripts/ci_status.sh --selftest        # 单跑 G15：构造用例 23 条（四类归因 / 真红优先 / 等待对象 / 抖动重试）
bash scripts/check_sync_llm_paths.sh        # 单跑 G16：引擎每处 match self.llm 都必须在 6 行内记进 sync_llm_calls
bash scripts/check_sync_llm_paths.sh --selftest   # 自测：记账通过 / 未记账被抓 / 无调用点报 0（由主流程判红）
bash scripts/ci_test_targets.sh              # CI 同款测试面：四目标 check + js/wasm/wasm-gc + native（T049 后 native 不再要 CEF）
bash scripts/ci_test_targets.sh --all-targets  # 全模块四目标一次跑完（等价 G4）
bash scripts/ci_test_targets.sh --print-native-pkgs  # 导出 native 参测包（规则备查；运行已不再需要它）
bash scripts/check_toolchain_pin.sh          # 单跑 G22：moon-toolchain.txt / 装完即比对 / 本机 moon 三处一致
bash scripts/check_toolchain_pin.sh --ci     # CI 里那一步：runner 上的 moon 必须等于 moon-toolchain.txt
```

**GUI 逐故事验收（T034 / T041 / T042）**：`scripts/ui_story_check.ps1` 用 CDP 驱动真实页面，
`-Bootstrap` 会自己起缺的服务（静态服务 8790、无头 Edge 9240），跑完用 `-Teardown` 收场：

```powershell
pwsh -File scripts\ui_story_check.ps1 -Bootstrap -All   # 自起服务 + US-1…US-9 共 16 条断言
pwsh -File scripts\ui_story_check.ps1 -Bootstrap -All -MaxSkip 2  # 与门禁/CI 同参：跳过最多 2 条
pwsh -File scripts\ui_story_check.ps1 -Teardown         # 收掉自启的 python / Edge（pid 见 _build\ui-gate.pids.json）
pwsh -File scripts\ui_story_check.ps1 -Tamper           # 篡改审计链 → 必须拒绝恢复
pwsh -File scripts\ui_story_check.ps1 -ClearIdb         # 清持久层，回到 GENESIS 干净态
pwsh -File scripts\ui_story_check.ps1 -Do "/task"       # 探索：提交一条，看回复
pwsh -File scripts\ui_story_check.ps1 -Edge             # 边界路径：超时上报 / 研讨升级 / 全员离线 / 重试跑完
```

全量门禁里 G10 **默认就会跑**（环境齐时；`UI_GATE=0` 跳过）。每次跑完会往 `_build/ui-gate-ledger.jsonl` 记一行，并打印「连续 N 轮门禁全绿（摘白需连续 3 轮）」——只有门禁发起的执行（`via=gate`）才计数，同一提交重跑不加工。

**本地模型的探测（T058）**：`ui_story_check.ps1` 用 `http://localhost:11434/api/tags` 判断模型在不在，
超时 **10 秒**、重试 3 次。这个数字不是拍脑袋的：实测该端点在这台机器上稳定 2.04–2.06 秒，早先的
3 秒阈值只剩不到一秒余量，而 G10 同时还要起 python 与无头 Edge——于是「探测超时」被写成「本地模型未启动」，
一写就是十几轮，而 `ollama list` 一直列得出 9 个模型。现在状态分三态并如实措辞：在线 / 探测失败（带异常与耗时）/ 强制离线。
想看「探测失败」长什么样而不停 Ollama：`APO_LLM_PROBE_URL=http://localhost:9/api/tags`。

**桌面壳里的 LLM 为什么不通（T060）**：启动提示原来写「LLM：已接入本地 Ollama」——**这句话在本机从来没真过**。
`enable_llm` 返回真只代表配置可用，一个包都没发出去过。真实原因是 Ollama 的起源白名单不放行桌面壳的页面起源
`https://proton.localhost`，预检直接 403（对照：`Origin: http://localhost:3000` 是 204 + 全套 CORS 头）。
所以「探测不可达」是对的，撒谎的是那句「已接入」。现在：启动文案改「已配置；可达性在首次请求时判定」，
请求失败时把原因、端点、页面起源一起打上屏。**要真的让模型参与**，得在 Ollama 侧放行。一条命令：

```
pwsh -NoProfile -File scripts/proton/llm_origin_check.ps1          # 先看：allowed / blocked / unreachable
pwsh -NoProfile -File scripts/proton/llm_origin_check.ps1 -Verify  # 对照：自起临时实例证明「墙只有白名单一处」，不动你的 Ollama
pwsh -NoProfile -File scripts/proton/llm_origin_check.ps1 -Fix     # 修：以显式环境重启 Ollama（OLLAMA_ORIGINS 写并集：桌面壳 + UI 静态服务；会中断在跑的推理）
```

`setx OLLAMA_ORIGINS "https://proton.localhost"` 这条路**不管用**（T061 实测）：它写的是注册表里的用户变量，
对**已登录会话无效**——explorer 的环境是登录那一刻的快照，从托盘重新拉起的 Ollama 照样读不到，一直是 blocked。
要么重新登录，要么用 `-Fix` 在启动时直接把变量交给进程。

放行之后 `bash scripts/check_desktop_runtime.sh --deep` 会打出 `✓ LLM 参与本轮解析：本地 Ollama（qwen3:8b）`——
这是全仓库唯一一处能自动证明「桌面壳真的把任务交给了模型、并且用了模型给的解析」的证据。

应用侧改不了页面起源（`bridge_page_policy_for_entry`：起源由入口形态决定），除非自起 HTTP 服务换掉入口形态，
或把浏览器安全关掉——两条都不划算。

**「本地模型慢」和「本地模型坏」是两件事（T062）**：桌面壳的预取通道等 30 秒就转同步通道继续等，
期间页面上会出现一行系统提示「本地模型没有在 30 秒内返回，本条任务改走同步通道继续等（**不是降级**）」。
看到它不要去找网络问题，先看模型在哪个设备上跑：

```
ollama ps      # 看 PROCESSOR 那列
```

本机实测：`qwen3:0.6b` 1.1GB `100% GPU` 冷启动 **13.9 秒**；`qwen3:8b` 6.0GB `31%/69% CPU/GPU`
冷启动 **187 秒**（显存装不下，31% 溢出到 CPU 上跑）。想让每条任务都快点：换小模型，或先
`ollama run qwen3:8b` 把模型预热进显存。只有 HTTP 4xx/5xx 或网络错误才会出现「按规则解析」那种真降级文案。

**等的时候界面是活的（T063）**：桌面壳的预取通道给到 240 秒，等待期间每 15 秒在消息流里更新一条
「仍在等 … 已等 N 秒（界面可用，可以继续操作）」，**只保留最新一条**，不会把自己的进度堆满屏幕。
所以看到这条提示不用重复点任务——它不会更快，只会多排几个。超过 240 秒才会转同步通道，那时界面会真的卡住。

汇总分三档：`通过 16 / 16`、`通过 14 / 16（跳过 2，失败 0）`、或带 ✘ 的失败。
**跳过不是通过**：本地模型（`localhost:11434`）没起时，依赖语义解析的 US-7
两条断言（接入提示 / 语义解析）记「跳过」，G10 也只告警「证据不完整」，不会把 14 条说成 16 条。
而且跳过**有预算**：门禁传 `-MaxSkip 2`，第 3 条跳过就 `exit 4`——少验一点可以，少验多少要有数。

**验收不只在本地（T046）**：G10/G11 已搬进 `.github/workflows/ui_gate.yml`。G11 跑 ubuntu
（先 `build_web.sh`，再 `DIST_ARTIFACT_EXPECT=absent`：桌面 exe 缺席是预期，但必须以
`EVIDENCE: cond=expected-absent` 写出来，静默跳过会让 CI 断言失败）；G10 跑 windows-latest
（自带 Edge，与本地同一份脚本、同一条 CDP 路径，`-MaxSkip 2`）。换句话说，`stable_check.yml`
回答「代码有没有坏」，`ui_gate.yml` 回答「交付形态和界面故事还成不成立」。


---

## 6. 部署

**GitHub Pages**：`.github/workflows/pages-deploy.yml` 在推送主分支时复用
`scripts/build_web.sh` 构建、`scripts/check_pages_bundle.sh` 断言产物，再 `deploy-pages`。
`dist/` 是产物目录，不入库。

**本地静态**：`python -m http.server 8787 --directory dist`（`file://` 直开会因 ES module
跨源策略被浏览器拦住，别用双击）。

**Proton 桌面**：

```bash
bash scripts/proton/package.sh --release            # → desktop-dist/apo/ + apo.zip
pwsh -File scripts/proton/run_desktop.ps1           # 启动（带本地 LLM 放行开关）
pwsh -File scripts/proton/desktop_smoke.ps1 -Probe  # CDP 验收：首屏 / 持久层 / Agent 列表
```

细节（工程结构、三条实测踩坑、为什么必须 `single_instance`）见
[`scripts/proton/README.md`](scripts/proton/README.md)。

---

## 7. 目录结构

```
core/            引擎：编排 / 协同 / 总线 / 安全 / 审计 / 持久化 / LLM 适配（与宿主无关）
agents/demo/     示例 Agent（正常 / 超时 / 冲突三种行为）
shell/ui/        纯函数视图层（Model / Update / View，9 例行为断言）
shell/app/       装配层：引擎槽位、同步传输、启动探测、侧栏快照
shell/js/        宿主胶水：IndexedDB、同步 XHR、样式注入
cmd/main/        入口：idb_open → mount("app")
desktop/app/     Proton native 入口（仅窗口 + 资源加载）
spec/            规范真值源：spec.md（FR/SC/Edge）/ plan.md / tasks.md / quality-log.md
proof/           Lean 4 形式化证明（十三态状态机 + 审计哈希链；证的是模型，见 proof/README.md）
scripts/         构建、门禁、桌面打包与验收脚本
TESTING.md       测试与质量规范（门禁定义、Edge 矩阵、缺陷闭环）
```

---

## 7.1 形式化证明（`proof/`）

`proof/` 是一个独立的 Lake 工程，只依赖 Lean 4 core（不引 mathlib，编一遍 1–2 秒）：

```bash
cd proof && lake build
bash scripts/check_proof.sh            # 顺带比对代码与模型的十三态出边
```

它证的是**两条不变式**：任务状态机的性质（终态无出边、非终态必有出边即无死锁、
离开 `WAIT_HUMAN` 只有两条路、`COMPLETED` 唯一出口是落审计、十三态全可达），
以及审计哈希链的篡改可见性（改内容不重算 hash 必被发现；重算了必在下一环断）。

三件必须说清的事：

1. **证明的是模型，不是 MoonBit 二进制。** 模型与实现的一致由 `proof/README.md`
   的逐条对照表加人负责，这是显式公理 A3。
2. **「篡改必被发现」等价于「SHA-256 碰撞自由」这条假设**（公理 A2，至今无人证明）。
   假设被攻破时定理仍成立，但解读要变——证明不失效，是保证的内容变了。
3. **签名、重放、时间窗、并发都没进模型**；`Reachable` 是「存在路径」，
   不是「调度器一定会走」。运行时行为仍由用例套件与全量门禁管（见 `TESTING.md`）。
4. **十三态里有一态从未被写入**：`AUDIT_PERSIST`（D106）。G18 每次跑都会报这条读数；
   该接还是该删属规范决定，代码这边只保证「不再多出第二个」。

---

## 8. 已知边界

- **LLM 调用只异步化了「解析」这一段**：任务解析已改成 `fetch` 预取（见 §4），解析期间界面
  仍能应答命令；但收敛判断仍在引擎里同步调用（本地 4–5s/次可接受），长任务仍会卡界面。
  根治要把 `@llm.HttpTransport` 换成原生 HTTP，记在 `TESTING.md §8`。
- **探针自愈的边界**：退避重探只在页面活着时跑（页面关掉/标签冻结即停）；服务刚断时，
  同步 XHR 可能先按旧标记撞一次再失败。异步预取则完全不认旧标记（有超时与看门狗兜底），
  所以「先开页面、后起服务」不再需要重载。
- **桌面端 LLM 需要 Chromium 开关**：`https://proton.localhost` → `http://localhost:11434`
  会被 Local Network Access 拦，`run_desktop.ps1` 已带
  `--disable-features=LocalNetworkAccessChecks`；不带开关直接启动不会卡死，但只走规则模式。
- **分发类需求（FR-027 / SC-009）已摘白，改由验证器形态闭环**：这两条的验收注定不是单元测试
  （没有哪个 `*_test.mbt` 能证明「Pages 打开能跑」或「桌面 exe 能起窗口」），所以它们现在声明
  验证器 `scripts/check_distribution.sh`，由 **G11** 执行、并在 `TESTING.md` 登记为证据形态；
  `trace_matrix.sh` 要求四条同时成立（脚本存在且含编号锚点、真的被 `quality_gate.sh` 调用、
  在测试规范里登记），缺一就退回 `untested`——「写个脚本就算闭环」这条路是堵着的（已用假验证器
  实测拦下）。G11 的判据分两档：必检项在仓库内可判定，条件检项（本机构建的 `apo.exe`）在则校验、
  不在则如实跳过，所以「通过」是「可判定的全成立」，不是「全都验过了」。
- **上一轮未覆盖的 GUI 场景已被收进脚本**：心跳超时判离线、中断态 `/retry` 跑完、研讨冲突→升级，
  现在由 `?hb=` / `?demo=` 两个 URL 开关造场景、`ui_story_check.ps1 -Edge` 一次断言 13 条。
- **「跳过」不等于「通过」**：本地模型（`localhost:11434`）没起时，依赖语义解析的
  US-1 / US-7 共 2 条断言在汇总里记「跳过」（离线实跑：通过 14 / 16，跳过 2，失败 0），G10 会告警「证据不完整」而不是打勾。
  高风险那条（US-4）自 T043 起不再依赖模型：判定先于能力匹配，缺口下也先挂起问人，
  所以它不再随模型上下线而跳过。
- **持久化按 app 隔离**：dev 与打包应用的 profile 是两份，互不干扰。
- **远端 CI 从第 1 次运行起就是红的，原因在 T048 查明：红在依赖图太长，不在代码不对**。三处失败最终归为四个成因：
  1. **干净检出没有依赖缓存**。`scripts/build_web.sh` 曾直接 `moon build`，而 `moon build` 不会自己解析依赖——
     实测 0.004–0.006 秒就失败于 `Failed to resolve the module dependency graph`（四条依赖全 not found）。
     本机有 `.mooncakes/` 与 registry 缓存所以从不缺依赖；runner 每次都是干净的。现在脚本在缺 `.mooncakes` 时先 `moon update`，
     失败时会直说「到 registry 不通」而不是让 6 毫秒的解析错冒充构建错。
  2. **`moon test --target all` 会编译桌面壳**。`desktop/app` 曾是全模块唯一 import `moonbit-community/proton` 的包，
     其 native 后端要编 C（`#include "include/capi/cef_browser_capi.h"`），CEF 只在本机存在。
     干净 Ubuntu 上 `check --target all` ✓、`js` ✓ 257/257、`wasm`/`wasm-gc` ✓ 245/245，只有 `native` 挂在 CEF 上；
     而 `moon test --target native -p core/engine` 是 80/80——**按包限定就能绕开**。
     这一条与第 3 条已在 **T049 从根上消解**：桌面壳拆成独立模块 `walkzzz/apo-desktop`（`desktop/moon.mod`），
     主模块的依赖图里不再有 proton，于是 **native 不再需要 CEF**，CI 的 Linux job 现在跑四目标全量（含 native 245 条）。
  3. **即使按包排除桌面壳，目标含 native 也会触发 GUI 开发库**。`proton` 的 prebuild 是**模块级**的，不看 `-p`：
     CI ubuntu 的原文是 `Package gtk+-3.0 was not found` / `Package 'x11' not found` / `Failed to run prebuild script`。
     本机 WSL 一度能跑 native，只是因为它恰好装了 gtk+-3.0 与 x11 的 pkg-config——**这台机器能跑，不等于 runner 能跑**。
     拆模块之后这条不再成立；但「这台机器能跑 ≠ runner 能跑」这句判断本身仍然有效，所以留着它。
     判据用的是更硬的一条：干净 clone 里 `rm -rf .mooncakes _build` 再 `moon check --target native`，
     `.mooncakes/` 下**一个 proton 包都不出现**（只有 rabbita），46 个任务就跑完了。
  4. **覆盖率是两个口径**：native（本机 G7，只有它能出未覆盖行清单）与 js（CI coverage job），
     分母差了 4 个 js-only 包。两边的读数都**只从基线文件来**：`assets/coverage-baseline.json`
     与 `assets/coverage-baseline-js.json`（T099 起，CI 也由同一把尺子 `coverage_ratchet.sh` 判）。
     两个数字**不可互相引用**：拿本机那条 90% 告警线去卡 js 会永久误报，拿 js 那个数说本机「退步」同样是误读。
  5. 于是「什么红」有了结论：**本机全绿是因为这台机器有 `.mooncakes`、CEF 和 gtk/x11，不是因为 CI 上那份代码更好**。
     拆完模块后，CI 的四目标（含 native）已经能跑；剩下的唯一空白是**桌面壳自己的编译**——
     `desktop/app` 目前 0 条用例，且它的 native 构建要 CEF，只由本机 G4 与 G11 的桌面产物覆盖。
     **不要把「CI 四目标全绿」读成「桌面壳也验过了」**：那是两个不同的东西。
- **T049 的边界说清楚**：native 只进 Linux job（ubuntu-latest 自带 gcc，确定能编）。
  Windows 的 native 需要 MSVC 环境、本仓库没验过；macOS 沿用 T052 的两段拆分以保住「哪一段消失」的可读性。
  **不要为了「三平台对齐」把 native 塞进另外两个 job**——那是拿稳定性换表面一致。
- **远端已经在变绿**：`ui_gate` 连续六次 success（含 build_web + G11 + G10 16 条 GUI 断言）。`stable_check` 的三种远端结论要分开读：
  - **测试步骤真的红** → 门禁问题，去改代码或断言（#19 的 macOS 就是这一类：`set -e` 在 bash 3.2 上隐式退出，已按 D51 修掉）。
  - **`Internal server error. Correlation ID: …`** → 平台侧故障。它出现在 job 层、不经任何 `run:` 步骤，同一 run 的多个 job 会共用一个 ID。
  - **`The job was not acquired by Runner of type hosted`** → 平台侧容量（macOS arm64 官方明写会排队）。机器没给到 ≠ 断言失败。
  后两类读成红会让人去改本来没坏的代码，读成绿会让门禁失去意义——所以 `scripts/ci_status.sh` 直接把它们分开：
  `0` 全绿 / `1` 门禁失败 / `2` 证据不足 / `3` 红在平台侧。看远端状态时用退出码判断，别只看 ✗ 的个数。
  **退出码 3 内部还要再分三种**（T064）：`server-all` 整 run 的 job 全都报 Internal server error——
  这时连 ubuntu 的 job 也挂，处置方向是**等平台恢复后用同一提交重跑**，换 runner 标签是白费功夫；
  `capacity` 只有部分 job 带 `capacity`/`runner-not-acquired`——这才是机器没给到，处置是换标签或降级；
  `server-part` 部分 job 服务端错误。归因输出现在会把每个 job 的名字一起打出来（`check (macos-latest)`、
  `coverage`…），因为「挂的是哪台机器」正是区分这两者的唯一线索——以前那里是光秃秃的 job id，读不出来。
- **复盘某一个历史 run**：默认只判「最新一次」，而平台抖动时下一个 run 会立刻盖住上一个（`#39` 排了 15 分钟才判死，
  同时 `#40` 已在排队，「#39 算红还是平台侧」就查不了了）。用 `bash scripts/ci_status.sh --run 39 --workflow stable_check.yml --steps`
  指定那一个 run；`--run` **必须**配 `--workflow`，因为 run 号是每个 workflow 各自的序列（`stable_check` 的 #39 与 `ui_gate` 的 #39 无关）。
- **别按时长判红**：平台侧的红确实慢（`#39`/`#40`/`#27` 都在 15 分钟上下、约 9.6–9.8× 成功 run 的中位数），
  但 `#23` 用 5m44s（3.7×）证明了真红也可以很慢。归因输出里的「时长 / 倍数」是**旁证**，判据只有 step 级失败与 job 层注解。
- **唯一还红的 `Deploy`**：`pages-deploy` 的 `Deploy` 步骤要求仓库 Settings → Pages 的 Source 设为「GitHub Actions」，
  这是仓库侧的一次点击，脚本与凭据都改不了，也不假装能修。
- **别把本机的 245/245 与 93.1% 当成 CI 结论引用**：它们只证明这台机器。远端状态请跑
  `bash scripts/ci_status.sh --steps`；T048 的修法能否让 run 变绿，以推送后的新 run 为准。
