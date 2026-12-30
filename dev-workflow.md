> **本文档 2026-12-15 重写**：旧版是从 `image.mbt` 项目复制来的（提到 `image.codec`、`check_*.mjs`、
> 11 环发版、PNG/PDF 样本，均不属于本仓库 `walkzzz/apo`），照它执行会引用不存在的命令。
> 现在这份描述的是 APO 自己的流程；质量规范真值源仍是 [`TESTING.md`](./TESTING.md)，
> 门禁脚本仍是 `scripts/quality_gate.sh`。

# 开发流程与质量门禁（APO）

这份文档只回答两件事：**改一行代码要按什么顺序验证**，以及**哪些「看起来绿了」其实是假绿**。

每条门禁都是能机器复跑的脚本，不是口号。

## 1. 一轮迭代的固定顺序

```text
先看收件箱 → 改代码 → check --deny-warn → 四目标 test → UI 逐故事验收 → quality_gate.sh → 回写文档 → 提交
```

顺序有理由，不是仪式：

0. **开工第一步：先看两本账**（T096 入站 / T097 上游与出站）。`bash scripts/inbox_check.sh --refresh` 拉一次
   issue 与 PR，并让每条分诊出一个出口（`csiv inbox triage` 给的 route）；修好的用
   `bash scripts/inbox_check.sh --reply <编号> --fixed-in <版本> --verify "<命令>"` 回一条
   （加 `--submit` 才真发）。**读不到就记「没看」，不记「没有」**：快照缺失或超过 7 天，G25 直接红——
   陈快照等于没看。**另外半本账**：`bash scripts/upstream_check.sh --refresh` 跑 `csiv upstream watch`
   + `csiv upstream audit`——落后就红（**红在动手之前**），`assets/upstream.json` 空着也算红
   （空配置不是「全部最新」），依赖钉的版本与上游版本不一致时必须在同一份配置里登记 `drift`。
   这条排在最前面，因为「别人在等一个下文」欠的时间比「代码没写」更贵。
1. **先让 `moon check --target native --deny-warn` 归零**。警告即失败：新增枚举分支、未读字段、
   废弃 API 都会在这里先被拦下，比在四目标测试里翻出错误便宜得多。
2. **四目标测试**（native / js / wasm / wasm-gc）：数字必须四份都对得上。js 目标通常比其余三个多
   （UI 纯函数与装配层用例只在那里编得过），差异要能解释，不能「反正多了几个」。
3. **UI 逐故事验收**：`scripts/ui_story_check.ps1 -All`（16 条）/ `-Edge`（13 条边界）/
   `-Overlap`（异步不阻塞）。这一层依赖真浏览器与静态服务，见第 4 节。
4. **`bash scripts/quality_gate.sh`**：29 道门禁一次跑完（G1–G29；`--no-coverage` 不跑 G7，G10 环境齐时默认自己跑、`UI_GATE=0` 跳过），任何一道红都别往下走。
5. **回写文档**：`spec/apo-orchestrator/tasks.md` 登记任务、`quality-log.md` 记判断与缺陷、
   `TESTING.md §8` 改「待补齐」、`README.md` 改使用语义、`测试系统落地报告-apo.html` 加一节。
   文档不回写等于这轮没做完——下一轮会照着旧边界做错决定。
6. **提交**：见第 3 节，pre-commit 会自动拦未格式化与带告警的代码。

## 2. 门禁清单

| 门 | 脚本/命令 | 阻断条件 |
| --- | --- | --- |
| G1 | `moon fmt --check` | 有未格式化文件 |
| G2 | `moon check --target native --deny-warn` | 任一 warning |
| G3 | `moon check --target all` | 任一目标报错 |
| G4 | `moon test --target all` | 任一失败 |
| G5 | `moon test --target all --release` | 任一失败 |
| G6 | `moon info` | 接口文件未同步（人工审阅 `.mbti` diff） |
| G7 | 覆盖率采集 + 摘要 | `COV_ENFORCE=1` 时低于 90% 阻断，否则告警 |
| G8 | `scripts/trace_matrix.sh --enforce` | 需求—实现—用例三点对不上（missing / orphaned / untested） |
| G9 | `scripts/check_edge_matrix.sh --enforce` | spec 的 10 条 Edge 与真实用例不一一对应 |
| G10 | `scripts/ui_story_check.ps1 -Bootstrap -All -MaxSkip 2`（默认自动；`UI_GATE=0` 关闭） | `UI_GATE_ENFORCE=1` 时断言有失败；跳过超过 `-MaxSkip` 预算即 `exit 4`；默认只告警 |
| G11 | `scripts/check_distribution.sh`（G10 之前） | 分发形态契约不成立（Pages 产物 / proton 工程 / **桌面壳模块边界** / native 与 Web 两个入口 / CDP 脚本）；桌面产物缺席要显式声明为预期 |
| G12 | `scripts/check_multibyte_var.sh` | 多字节字符紧邻变量展开（bash 3.2 会读串变量名、`set -u` 下静默退出；只在 macOS 暴露） |
| G13 | `scripts/check_desktop_contract.sh`（G11 之后） | 桌面壳的契约被改动：`single_instance(enabled=true)` 缺失（SC-007 的 profile）、用 `file` 而非 `asset`、资源路径不是 `dist/index.html`、`debug(enabled=true)`、入口形态或模块声明不对 |
| G14 | `scripts/check_desktop_runtime.sh`（G13 之后） | 桌面壳真的开不起来：产物在位但 CDP 40s 内不通、只读探针非零退出、或首屏/持久层读不到。**另三条**：产物比源码旧（`cond=stale-artifact`）也判红；默认 `--deep` 会真提交一次任务，`编排闭环` 没出现同样判红；deep 前先问 Ollama 放不放行本页起源（`llm_origin_check.ps1`，blocked 时打印修复命令）。产物不在时如实缺席（`cond=expected-absent`），不算通过 |
| G15 | `scripts/ci_status.sh --replay assets/ci-runs/stable-131-attempt1.json`（+ `--selftest`） | 远端归因把「整 run 全挂」读成「容量」、把「机器没派下来」读成「平台故障」，或证据读不出第二遍（D159） |
| G16 | `scripts/check_sync_llm_paths.sh` | 引擎新增一处同步 LLM 调用却没记进 `sync_llm_calls`；或扫描失效（一处调用点都没扫到） |
| G17 | `scripts/check_doc_constants.sh` | 改了常量没改文档（或反过来）：命令条数 / 默认心跳秒数 / 轮次上限 |
| G18 | `scripts/check_proof.sh` | 代码与 Lean 模型对不上（十三态出边 / 规范过渡表 / 终态集合 / 死状态）、定理条数变化、`lake build` 失败 |
| G19 | `scripts/check_status_wording.sh` | 状态文案有未登记的分叉，或登记表里那条差异已经消失，或全仓冒出第三张中文文案表 |
| G20 | `scripts/check_doc_structure.sh` | 文档结构被无声改动：二级标题少一条 / 改名 / 错位，报告 HTML 标签不配平，报告小节编号不连续；结构确实变了要 `--update` 并说明 |
| G21 | `scripts/check_command_table.sh` | 16 条命令的四份拷贝不一致（help 表 / parse 分支 / README / 规范 FR-002），或散文里参数名指错 |
| G22 | `scripts/check_toolchain_pin.sh` | 本机与 CI 的 formatter 不是同一版（远端 `format diff` 红而本机绿）；版本行不像 `0.1.YYYYMMDD`、composite 复活、装完没紧跟比对 |
| G23 | `scripts/check_gate_table.sh` | 门禁清单与脚本不一致：头部漏一条、清单多一条、少行或乱序、条数写错、表格被空行劈成两张 |
| G24 | `scripts/mtest_suite.sh` | mtest 套件没真跑：用例数 ≠ 基线（12）、有失败、`passed≠total`、读不到 `total`，或空注册表没被拦（`APO_MTEST_EMPTY=1` 必须非 0 退出） |
| G25 | `scripts/inbox_check.sh` | 收件箱悬着：快照缺失或超过 7 天没刷新、有条目没有出口、已关但缺 `fixedIn`/`verify`、`verify` 不是可执行命令、`count` 与条数不符 |
| G26 | `scripts/upstream_check.sh` | 上游账本不成立：快照缺失或 >7 天、`assets/upstream.json` 空、声明的上游没读数、`behind≠0`、依赖版本漂移未登记、开着的缺口缺 `against`/`repro`、已关的缺 `fixedIn` |
| G27 | `scripts/coverage_ratchet.sh` | 覆盖率棘轮不成立：基线缺失/无理由、摘要缺失或读不出 `Total`、低于基线 −0.3 点、高于基线 +0.3 点却没重钉 |
| G28 | `scripts/check_coverage_consistency.sh` | 覆盖率读数出现第二个出处：两份基线有一份不自洽（pct 与 covered/all 对不上/没理由）、CI 的 coverage job 不再指向 js 基线或 `COV_ENFORCE` 复活、job 里又写死百分比、README 里的 `A/B` 不是基线里的数 |
| G29 | `scripts/check_ci_gates.sh` | 门禁的**运行地**没有账：`assets/ci-gates.json` 缺一道、`ci` 不是布尔、理由写成「不需要」、说不进的却没写「什么条件下该进」（或把 `when` 抄成 `why`）、说进 CI 却在**任何一份** `workflows/*.yml` 里都找不到那一步、说不进 CI 却在某份 workflow 里躺着（偷偷搬进 CI 而账没改）——任一条都红 |

一次全跑约 3–4 分钟；`release` 与覆盖率是大头。G10 环境齐时默认就会跑，再加约 4 分钟（它自己起静态服务与无头 Edge、跑完自己收场；只跑这一道用 `--ui-only`，想省时间用 `UI_GATE=0` 但那轮不计入摘白 streak）。

**这张表不再是孤本**（T094）：它和 `README.md` §5 表、`quality_gate.sh` 头部清单、`TESTING.md` §5 表由 **G23**（`scripts/check_gate_table.sh`）对表——真值取脚本里每个 `step "G…"` 行。少一行、多一行不存在的门、不是升序、本节的条数写错，都会红。T094 之前的真实状态是：脚本实跑 22 道、头部 21 道（漏 G16）、README 20 行、这张表 13 行，而本节第 4 步把条数写成了「十一」（G1–G11）——**照着它做的人会停在 G11 收工，并以为自己跑完了**。表格按编号升序，执行顺序写在「脚本」列的括注里（G11 在 G10 之前跑、G13 在 G11 之后）；`--fast` 的第三步不占 G 号（它是 G4 的 native 子集，以前叫「G3 快速测试」，与完整模式的「G3 四目标静态检查」撞号，D142）。

**G10/G11 也在 CI 上**：`.github/workflows/ui_gate.yml`——G11 跑 ubuntu（先 `build_web.sh`，`DIST_ARTIFACT_EXPECT=absent`），G10 跑 windows-latest（自带 Edge，与本地同一份脚本）。本地绿而远端红，说明证据依赖了本机状态；那种绿不能算绿。别把新门禁只挂本地，也别在 CI 上换一套实现去「跑通」。

**桌面壳的契约由 G13 守，但它只证明契约写在代码里**：`desktop/app` 要 CEF，进不了 CI 的四目标，所以 `single_instance` / `asset` / `dist/index.html` / `debug=false` 这四条决策由 `check_desktop_contract.sh` 用 grep 守（三平台都跑）。**不要把它读成「桌面壳验过了」**——窗口真的开得起来归 **G14**（T059）：它自己起打包产物、等 CDP、跑 `desktop_smoke.ps1 -Probe` 只读探针（首屏 + 持久层），跑完杀掉进程树。改 `main.mbt` 里这四处之前，先读脚本头的理由。`bash scripts/check_desktop_contract.sh --selftest` 与 `bash scripts/check_desktop_runtime.sh --selftest` 各自自证「坏的情况一定被拦下」。G14 **不进 CI**：`desktop-dist/apo/apo.exe` 在 runner 上永远不存在，它只在本机有意义。

**CI 的测试面用 `scripts/ci_test_targets.sh`，不要直接写 `moon test --target all`**：脚本负责「干净检出先 `moon update`」与「解析 `Total tests:` 断言非零」这两件必做的事（后者防「包名写错 → 0 条 → 退出 0」的假绿）。~~runner 上没有 CEF，而 `desktop/app` 依赖 `proton`~~ ——**这一段已过时**：T049 把桌面壳拆成独立模块 `walkzzz/apo-desktop`（`desktop/moon.mod`），主模块依赖图里不再有 proton，CI 的 Linux job 现在跑四目标（含 native 245 条）。改 workflow 时改脚本，不要把包清单抄到 yaml 里。

**拆模块的代价要记住**（T049）：桌面壳有自己的依赖缓存 `desktop/.mooncakes`（已 gitignore），首次构建要在 `desktop/` 下 `moon update`；`proton.project.json` 的 `backend.path` 是 `desktop`。`check_distribution.sh`（G11）会检三件事防止拆分被无意撤销：`desktop/moon.mod` 存在且模块名正确、它声明了 proton、**主模块 `moon.mod` 里没有 proton**。往主模块加回 proton 会让 CI 的四目标立刻退回「要 CEF」，G11 会红并说明后果。

同理，**干净检出里 `moon build` 不会自己解析依赖**（0.006 秒失败于 `Failed to resolve the module dependency graph`）：任何在 CI 上调构建的脚本，都要在缺 `.mooncakes` 时先 `moon update`，否则红在准备不足、被误读成交付坏了。

**CI 里跑这套脚本要用 `scripts/ci_step_wrapper.sh` 包一层，别在 yaml 里内联诊断**：wrapper 负责 `bash -x` 落盘、失败时打出「退出码 / 耗时 / 日志行数 / bash 版本 / trace 末尾 3 条 `+` 行 / 错误关键字 / 末 8 行」、成功时打 `::notice::step 结束 …`。诊断逻辑写在 yaml 里的下场是：一旦想把一个 step 拆成多个（macOS 就这么干），同一段代码要复制几份，然后分叉。`CI_LOG` 给每段不同文件名，否则互相覆盖；`CI_TARGET_SCRIPT` 只在做负向取证时用（换成一个「跑两条命令就自杀」的假脚本，验证「进程被收走」时还能不能留下可读证据）。

**「一整段跑完才判死活」是诊断的对立面**：macOS 上进程会在 js 全过之后直接消失，塞在同一个 step 里就只能说「某处」。拆成 `--targets js` 与 `--targets wasm,wasm-gc` 两个 step 后，「哪一段消失」由 step 状态直接回答。注意 `--no-check` 只跳过脚本内 check；`check` 段**固定四目标**，不随 `--targets` 收缩（native check 是「不跑 native 测试」时唯一还留在 CI 里的 native 信号）。

## 3. 提交纪律

```bash
git config core.hooksPath .githooks   # 仓库内已配置
```

`.githooks/pre-commit` 只跑两道**快且必须过**的：`moon fmt --check` 与
`moon check --target native --deny-warn`。理由：格式化漂移会让后续 diff 全是无关搅动，
告警则会被当成「一直有的噪声」而永久留存；四目标测试与覆盖率是分钟级，放 CI / `quality_gate.sh`。

- 确实要带病提交：`git commit --no-verify`，并在提交说明里写清原因。
- `.gitattributes` 强制 `.githooks/**` 与 `*.sh` 使用 LF：Windows 上 `core.autocrlf=true` 会把
  shebang 变成 `#!/bin/sh\r`，钩子在 Git Bash 里直接跑不起来（不是「检查没通过」，是根本没执行）。
- 不进版本库的东西：`_build/`、`dist/`、`desktop-dist/`、`.mooncakes/`、`.repos/`、`.deveco/`、
  `.workbuddy/`。判据是「能否由脚本重建」——能重建的一律不提交。

## 4. 依赖外部服务的验收

`ui_story_check.ps1` 需要三样东西同时在线，缺一样就会得到**看起来像产品 bug** 的假红：

1. 静态服务：`python -m http.server 8790 --directory dist`（`dist/` 由 `scripts/build_web.sh` 生成）。
2. 带调试端口的浏览器：`msedge --headless=new --remote-debugging-port=9240 --user-data-dir=_build/edge-profile`。
3. 本地模型：`ollama serve`，且 `OLLAMA_ORIGINS` 含 `http://localhost:*`。

两个容易忘的前提：

- **页面必须在服务在线时加载**。`probe_network` 判定不可达后虽然会退避自愈（3s 起、封顶 12s），
  但同步 XHR 那条路仍只认标记，服务刚断时会先撞一次。
- **每次改完 `dist/main.js` 要重开页面**：浏览器缓存的是旧 bundle，断言会读到上一版 UI。

## 5. Windows / PowerShell 的坑

- 本机 Bash 工具不可用：shell 脚本一律用 `C:\Program Files\Git\bin\bash.exe scripts/xxx.sh` 执行。
- `moon fmt` / `moon check` 与正在跑的构建会抢 `_build` 锁，报 `Permission denied` 时先停掉并发的 moon 进程。
- 多行文本走 PowerShell 单引号 here-string（`@' … '@`），不要用双引号（反引号与 `$` 会被吃）；
  `String.Replace` 的第三参数是 `StringComparison` 枚举，传空串会抛 `MethodException`。
- CDP 读页面：`Invoke-RestMethod` 返回的 JSON 数组不会自动展开，必须先落到变量再 `Where-Object`。

## 6. 「绿了」的四种假象（都被真实踩过）

1. **旧文本命中**：页面上历史消息里就有要等的字，`Wait-Text` 一上来就返回。对策：等专属句式
   （如 `任务已受理：<任务前缀>`），或先等回声行再等结果。
2. **等待条件过松**：`'中止'` 同时命中 `/help` 里的「/abort … 中止任务」。异步化后任务不再秒回，
   这类模式每次都先命中帮助文本，断言在任务回来前就早退了（D25）。
3. **探针陈旧**：服务起晚了一步，页面仍按「不可达」短路，任务退化成规则解析且看起来「功能坏了」。
4. **清场被自己阻塞**：另一张同源页面占着 IndexedDB 连接，`deleteDatabase` blocked，数据其实没删；
   重载后旧执行上下文失效再读会抛 `Illegal invocation`。对策：清场前先关同源页面，重载后重取页面并重试读数。

判断标准只有一条：**能不能用一条命令重复跑出同一组读数**。跑不出，就先怀疑验收脚本，而不是先改产品。

第 5 条（T060 实测撞上的第五种假象）：**「验的是旧产物」**。门禁全绿可以只是在说「两天前那个 exe 还能跑」——打包产物是快照，源码改了（甚至只是 `moon fmt` 改了 mtime）而没重打包，读数一样漂亮。现在 G14 会自己比 mtime 并判红，但更根本的规矩是：**改完源码 → `package.sh --release` → 再跑门禁**，顺序不能反。

第 6 条（同一轮踩的）：**后台跑门禁时不要编辑被跑的那个脚本**。bash 是边读边执行，改自己的脚本会让文件偏移错位，实测出现 `line 250: $'…': command not found` 和 G10 之后的乱序输出——那一轮的日志整份作废，只能重跑。改文档没关系，改 `.sh` / `.mbt` 要等门禁跑完。

第 7 条（同一轮踩的）：**「全部质量门禁通过」不等于 G10 满了**。G10 默认不阻断（`UI_GATE_ENFORCE=0`），所以 `! UI 断言失败但不阻断：通过 15 / 16` 会和末尾的「全部通过」同时存在。T060 改了 LLM 提示文案却没改 `US-7` 的断言，就是这么被盖住的。**读日志要读到 G10 那一行**（`Select-String 'G10|通过 1'`），改产品文案时顺手 grep 一遍 `ui_story_check.ps1` 里的正则。

第 8 条（T061 踩的）：**「连不上」不等于「不放行」**。同一个端点，OPTIONS 403（白名单没放行）和连接被拒（服务没起）是两件事，修法完全不同：一个改环境变量，一个启动服务。混成一句「LLM 不可用」，人就会照着错误的指南去改。`llm_origin_check.ps1` 因此分三态（allowed / blocked / unreachable，exit 0/3/4），G14 的 selftest 专门有一条负向守这个区分。

第 9 条（同一轮踩的）：**「一条失败」会把「一条成功」盖掉**。T061 那一轮 qwen3:8b 真的解析了任务（日志里写着 `LLM 解析：本地 Ollama（qwen3:8b）`），但同轮另有一条请求失败降级，门禁就报「LLM 未参与」。**先认成功证据，再报失败**——混合事实要分两句说，不要压成一句结论。这与第 5、6、7 条同族：都是「一句话盖住两件事」。

第 10 条（T062 踩的）：**「慢」不是「坏」**。超时是最容易被误报成故障的一类读数。预取 12s 超时，本机 `qwen3:8b` 冷启动要 187s（6.0GB 装不进显存，31% 溢出到 CPU），于是每次冷启动都先报「请求失败、按规则解析」，再偷偷用同步通道等 187s 拿到结果——**两句话互相打脸，而两句都是系统自己写的**。现在超时归「慢」档（`LlmSlow`，系统色不是告警色，明写「不是降级」），只有 HTTP 4xx/5xx 与网络错才是「坏」。判断一个超时该报成哪档，先问：**这个通道失败后，还有别的通道会试吗？** 有，就说「慢」。

第 11 条（同一轮踩的两次，都是判据的错）：① **关键词判据会把否定句也算命中**——文案写成「不是降级」，grep「降级」照样命中，于是「慢」又被算成「坏」。判据要认**专属句**（`本条任务按规则解析`），不要认单个词。② **`abort()` 抛的是 `AbortError`，不是你要的那句 reason**——`fetch` 被 abort 时 promise 先 reject、`catch` 先跑，守卫定时器那句「预取超时」永远慢一步；想在 `catch` 里分辨，得自己先立个 `timedOut` 标志。

第 12 条（T063）：**长等待必须配进度，否则和卡死同义**。把预取超时从 30s 提到 240s 解决了「进同步通道冻结界面」，但立刻制造了新问题：三分钟没有任何反馈，用户只会以为点漏了，然后点第二遍第三遍。等待时长和等待可见性是一个改动的两面——**只调时长不调反馈，等于把「卡住」换成「像是卡住」**。配套还要限流：进度每 15 秒一条、240 秒就是 16 条，会把自己的消息流刷满，所以进度必须**替换**上一条而不是追加（按前缀认自己写的那条，不按位置）。

第 13 条（T064）：**「平台侧」不是一个结论，是一个还没归因的桶**。`#55`/`#56` 两次 15m3s 的红，先被读成「macOS arm64 又拿不到机器」，直到把 job 名打出来才看到 6 个 job 全挂、其中 4 个是 ubuntu——那不是容量，是服务端故障。两者处置方向正好相反：容量要换标签/降级矩阵，服务端故障只能等。判据差在**「带注解的 job 占 run 的多少」**这一个量上，而缺了它之后人只能靠猜。同一件事的另一半：归因输出只打 `job 153496344952` 这种 id，而「挂在哪台机器」恰是唯一线索——**读不出来的判据等于没有判据**，所以名字也要从 run 页配出来。附带一个更贵的教训：这个误判让 T051 的两个备选方向（换 `macos-15-intel` / 降级 macOS job）挂了几轮，重判五个历史样本后发现**一次真容量都没有**——**归因错了，后面所有「待定方向」都在为一个不存在的问题排队**。
第 14 条（T065）：**「我在取证」这件事本身也需要一道绿**。这一轮的正向复测连续两次报出与代码相反的结果（`3541ms` 主线程被占住），我因此去查引擎、查降级分支——真正的答案是 `apo.exe` 还在跑，`package.sh` 的 `rename` 拿到 `Access is denied`、rc=1，而错误行被我自己的 `Select-Object -Last 2` 挤掉、`$LASTEXITCODE` 又被后一条命令覆盖，于是**跑的是上一版产物**。三个相互独立的教训：① **打包前先关进程**，并且让脚本自己拦（`tasklist` 命中 `apo.exe` 就 `exit 5`）；② **探针先断言产物新鲜**（比 `apo.exe` 与 `shell/app|js|ui` 的 mtime，旧了 `exit 4` 而不是照跑）——判据再硬，也只能给「这一份产物」背书；③ **别用 `Select-Object -Last N` 收代理命令的输出**，失败行往往就在被裁掉的那几行里，而 `$LASTEXITCODE` 只记最后一条。还有一条判据纪律（D75）：**硬读数优先于软文案**——负向版明明量到 `4846ms` 冻结，却因为「没抓到超时专属文案」落进「本轮验不到」的缺席分支；缺席分支是为「真的没发生」准备的，不该替「发生了但我没认出」背锅。



## 7. 读远端状态的四条纪律

1. **没有结论 ≠ 红**。`queued` / `in_progress` 是「还没跑」，不是「跑坏了」（T055）。退出码 `2` 同时表示
   「读不到」和「未跑完」——两者都在说「此刻不能判」，此时唯一正确的动作是等，不是改代码。
2. **红在平台侧 ≠ 门禁失败**（退出码 `3`）。`Internal server error. Correlation ID: …` 与
   `The job was not acquired by Runner` 出现在 job 层、不经任何 `run:`。判据不是「注解里有没有这句话」，
   而是「有没有任何 step 级失败」——`#39` 的 job `153266167533` 从 `Set up job` 到 `Complete job` 全 success。
3. **判之前先确认你看的是哪个 run**。默认只判最新一次，而平台抖动时下一次推送会立刻把它盖住（T056）。
   复盘历史用 `--run <N> --workflow <file>`；`--run` 单给会被拦下，因为 run 号是每个 workflow 各自的序列。
4. **别按时长判红**。平台侧的红确实慢（`#39`/`#40`/`#27` 都在 15 分钟上下，约 9.6–9.8× 中位数），但 `#23` 用
   5m44s（3.7×）证明了真红也可以很慢（T057）。归因输出里的「时长 / 倍数」是**旁证**，判据只有 step 级失败与 job 层注解。
5. **「跳过」的措辞必须说得出原因**。G10 曾连续十几轮把 US-1 / US-7 记成「本地模型未启动」，真因是探测超时 3 秒
   贴边（实测 2 秒，T058）。凡是「环境缺席」的跳过，理由里要带上**探测失败还是服务真不在**的区别，
   否则下一个人会去启动一个本来就在跑的服务。

