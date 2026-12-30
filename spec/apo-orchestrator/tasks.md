---
description: "Task list for APO Trusted Agent Orchestration Framework (apo-orchestrator)"
---

# Tasks: APO 智能体可信协同框架 V1.0 (apo-orchestrator)

**Input**: Design documents from `spec/apo-orchestrator/`（spec.md 9 用户故事 + FR-001~028；plan.md R1-R8 决策 + 包结构 + 契约）
**Prerequisites**: plan.md (required), spec.md (required for user stories)

**Tests**: 本项目测试为**必选**（dev-workflow.md 门禁：`moon check --target native --deny-warn` 归零 + 四目标测试 + 覆盖率；AGENTS.md：新公共 API 必须黑盒测试）。每个实现任务内含对应黑盒测试；跨包安全/持久化场景单列集成测试任务。

**Organization**: 任务按用户故事分组。同为 P1 的 US-2（动态注册）先于 US-1（编排闭环）执行——注册表是能力检索的前提。依赖单向：engine → orchestration/collab/task/audit → registry/messaging → crypto/types（plan.md 包结构）。

## Format: `[ID] [P?] [Story] Description`

- **[P]**: 可并行（不同文件、无未完成依赖）
- **[Story]**: 所属用户故事（US1~US9，映射 spec.md）
- 所有路径相对 `{PROJECT_ROOT}`（`D:\forMoonbit\apo.mbt`）

## Path Conventions

- MoonBit 按目录组包（每目录一个 `moon.pkg`）；`///|` 分块；黑盒测试 `*_test.mbt`
- 包结构（plan.md）：`core/`（types/crypto/messaging/registry/task/collab/orchestration/audit/llm/engine）+ `shell/`（js/ui）+ `agents/demo` + `scripts/` + `cmd/main` + `assets/` + `.github/workflows/`

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: 模块元数据、依赖与 CI 骨架

- [X] T001 改造根 `moon.mod`：声明依赖 `cc06b/mooncry`（Ed25519/ML-KEM-768/HMAC/SHA-256）、`moonbitstack/moonrand`；创建全部包目录及各自 `moon.pkg` 依赖声明（core 10 包 + shell/js + shell/ui + agents/demo + cmd/main，依赖方向遵循 plan.md 单向规则）—— `moon.mod` + 各包 `moon.pkg`
- [X] T002 [P] 配置 CI 骨架：扩展 `.github/workflows/stable_check.yml`（四目标 check+test + 覆盖率 job），新增 Pages 部署 workflow 占位（推送主分支触发，构建 job 后续 T029 填充）—— `.github/workflows/stable_check.yml` + `.github/workflows/pages-deploy.yml`

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: 全部用户故事依赖的领域类型、密码学端口、消息协议与 JS 绑定

**⚠️ CRITICAL**: 本阶段完成前不得开始任何用户故事任务

- [x] T003 [P] 实现领域类型全集：7 实体（AgentSummary/AgentCredential/TaskNode/CollabPlan/GroupState/AuditRecord/EngineEvent——以 plan.md 数据模型为准）、13 态状态机枚举、10 消息类型枚举、6 角色着色枚举、4 套件枚举、发言策略与收敛状态枚举、`ApError` suberror 错误族；全部实体 `derive(To/FromJson)`；含 StoragePort 端口 trait 与 MemStorage 内存实现；黑盒测试覆盖 Json 往返与错误族 —— `core/types/`（含 `types_test.mbt`）
- [x] T004 [P] 实现 CryptoSuite 端口与四套件：`suite_id/sign/verify/archive_hash` 契约；LegacySuite（mooncry Ed25519）、HybridSuite（Ed25519 + ML-KEM-768 KEM）、PqOnlySuite（ML-KEM-768 + 签名占位接口预留）、ArchiveSuite（HMAC-SHA256）；SHA-256 哈希工具；moonrand 会话随机数接入；黑盒测试用 RFC 8032 官方向量与 NIST SHA 向量 —— `core/crypto/`（含 `crypto_test.mbt`）
- [x] T005 [P] 实现 JS 外部绑定：`fetch_post_json`、`idb_load/idb_save/idb_delete/idb_list/idb_count`、`now_ms`（`extern "js"` 声明 + 宿端 JS 胶水，约 60 行 IndexedDB 封装）；IdbStorage 实现 StoragePort（js 目标）；非 js 目标编译隔离（`cfg` 条件） —— `shell/js/`
- [x] T006 实现消息协议层：公共报文 17 字段封装（msg_id/task_id/session_id/group_id/sender/receiver/role/msg_type/collab_type/converge_status/timestamp/seq/signature 等）、发送前签名/接收先验签管线（挂钩 CryptoSuite）、seq + 时间戳 + 会话随机数防重放校验；黑盒测试覆盖篡改拒绝、重放拒绝 —— `core/messaging/`（含 `messaging_test.mbt`）

**Checkpoint**: 类型/密码学/消息/JS 绑定就绪，用户故事可开始

---

## Phase 3: User Story 2 - 动态注册体系（Priority: P1，US-1 前提）🎯 MVP

**Goal**: 类 MCP 动态注册：注册/卸载/心跳/离线标记/能力检索，无硬编码 Agent

**Independent Test**: 注册新 Agent 后 `/list` 可见；`/unload` 后移除；心跳超时标记离线且编排组队避开

- [x] T007 [US2] 实现注册表：动态注册（签名校验后入表）/卸载/心跳保活（超时标记离线）/轻量摘要缓存（ID、名称、类型、状态、最后心跳、能力标签、身份码、凭证编号、端点）/能力标签检索接口；REGISTER/HEARTBEAT/UNREGISTER 消息处理；黑盒测试覆盖空表、ID 冲突拒绝、心跳超时 —— `core/registry/`（含 `registry_test.mbt`）
- [x] T008 [US2] 凭证初始化集成：注册时签发身份凭证（GB/Z 185 身份码 + 凭证编号，经 CryptoSuite 生成 Ed25519 密钥对）；非法/重复注册报文拒绝并留痕 —— `core/registry/credential.mbt`（含集成测试）

**Checkpoint**: 注册表闭环可用，US-1 能力检索有数据源

---

## Phase 4: User Story 1 - 核心编排闭环（Priority: P1）🎯 MVP

**Goal**: 自然语言任务 → 解析 → 拓扑选择 → 协同执行 → 结果聚合交付

**Independent Test**: 已注册 Agent 前提下提交多步任务，聊天流出现解析/方案/执行/汇聚消息，无人工介入收敛

- [x] T009 [US1] 实现任务模型：任务树（父/子任务）、任务编号、原始需求、协同计划引用、产出物引用；13 态状态机枚举迁移表与合法迁移校验（含 WORKING→CONFLICT_ESCALATE→ESCALATE_TO_TOP→WAIT_HUMAN→HUMAN_RESOLVED/ABORTED 分支）；黑盒测试覆盖全部 13 态合法/非法迁移 —— `core/task/`（含 `task_test.mbt`）
- [x] T010 [US1] 实现三大协同范式：流水线 `|>`（强顺序，前序输出为后序输入，任一节点失败终止上报）、主从 `<=`（Leader 统筹分发收集仲裁）、自由研讨 `|`（平等协商，Auto/RoundRobin 发言策略，DISCUSSING/AGREED/DEADLOCK 收敛计数，最大轮次/超时/分歧阈值达限强制上报钩子）；黑盒测试覆盖三范式正常路径与失败路径 —— `core/collab/`（含 `collab_test.mbt`）
- [x] T011 [US1] 实现主编排器：任务解析 → 注册表能力检索（在线状态 + 能力标签匹配）→ 拓扑选择规则（强顺序→流水线、并行汇总→主从、交叉校验→研讨、混合→嵌套）→ 协同计划生成 → 调度监控 → 结果聚合；黑盒测试覆盖四类拓扑选择与聚合 —— `core/orchestration/`（含 `orchestration_test.mbt`）
- [x] T012 [US1] 编排边界与嵌套：所需能力无在线 Agent 匹配时提示注册（不伪造结果）、注册表为空提示、嵌套组合（子协同组封装虚拟复合 Agent）+ 嵌套深度限制 —— `core/orchestration/boundary.mbt`（含边界测试）

**Checkpoint**: MVP 核心（注册 + 编排 + 协同）可独立演示

---

## Phase 5: User Story 5 - 可信底座（Priority: P2）

**Goal**: 凭证全生命周期 + 套件策略校验 + 安全集成验证

**Independent Test**: 篡改消息验签失败被拒；吊销凭证后该 Agent 消息验签失败

- [x] T013 [P] [US5] 实现凭证全生命周期：签发/更新/冻结/吊销状态机与全程留痕、吊销后注册表状态同步（验签立即失败） —— `core/registry/credential_lifecycle.mbt`（含生命周期黑盒测试）
- [x] T014 [P] [US5] 实现套件策略校验：操作风险等级（L1-L4）建模、L3/L4 高风险操作禁止降级到纯传统算法（强制 HYBRID-1/PQ-ONLY-1）、审计归档强制 ARCHIVE 套件 —— `core/crypto/policy.mbt`（含策略黑盒测试）
- [x] T015 [US5] 安全集成测试：篡改/伪造签名消息拒绝并告警留痕、同 seq 重放识别拒绝、冻结/吊销凭证消息拒绝（跨 registry/messaging/crypto 的黑盒集成测试） —— `core/messaging/security_test.mbt`

**Checkpoint**: 可信底座完整，消息层安全性可验证

---

## Phase 6: User Story 3 - 任务状态机与过程查询（Priority: P2）

**Goal**: 引擎命令门面 + 16 斜杠命令解析 + 任务/协同/组查询

**Independent Test**: 提交任务后 `/task` 可见状态流转；`/abort` 后状态 ABORTED 且审计可查

- [x] T016 [US3] 实现引擎骨架：`submit`（斜杠命令与自然语言文本分流）→ `execute` → `Array<EngineEvent>`；16 斜杠命令解析器（/help /exit /list /info /register /unload /status /task /collab /group /abort /retry /approve /escalate /humanjoin /audit）与命令→子系统分发；黑盒测试覆盖每条命令解析与未知命令错误 —— `core/engine/`（含 `engine_test.mbt`）
- [x] T017 [US3] 实现过程查询与任务操作：/task（任务树+状态机态）、/collab（协同拓扑与方案）、/group（成员/角色/发言策略/收敛状态）、/abort（→ABORTED+协同组解散）、/retry（失败任务重入规划）；黑盒测试覆盖查询与操作路径 —— `core/engine/commands_query.mbt`（含测试）

**Checkpoint**: 用户可观察与干预系统全过程

---

## Phase 7: User Story 4 - 逐级上报与人工介入闭环（Priority: P2）

**Goal**: 固定上报链路 + 人工审批/插话/强制升级，能自动收敛的不打扰人

**Independent Test**: 构造研讨不收敛任务，观察逐级上报至等待人工提示；/approve 后继续流转

- [x] T018 [US4] 实现升级链路：成员/研讨组 → 小组 Leader → 顶层主编排 → HumanAgent 固定链路；触发条件全覆盖（超最大轮次、关键参数不收敛、超时重试失败、高风险需审批、编排无方案）；ESCALATE/HUMAN_REQUEST/HUMAN_APPROVE 消息；黑盒测试覆盖逐级触发与 WAIT_HUMAN 状态 —— `core/orchestration/escalation.mbt`（含测试）
- [x] T019 [US4] 实现人工操作闭环：/approve（WAIT_HUMAN→HUMAN_RESOLVED）、/escalate 强制升级、/humanjoin 会话插话、人工操作带签名入审计、高风险操作未审批不执行、研讨组全员离线走升级而非挂死 —— `core/engine/commands_human.mbt`（含测试）

**Checkpoint**: 人机分层闭环可用

---

## Phase 8: User Story 6 - 签名审计链与持久化（Priority: P2）

**Goal**: 哈希链审计 + IndexedDB 持久化 + 刷新恢复

**Independent Test**: 完整任务后 /audit 全记录且链校验通过；篡改任一条记录校验失败并定位；刷新页面数据完整恢复

- [x] T020 [US6] 实现签名审计链：逐事件哈希链记录（前条哈希 + 本条签名）、链完整性校验与篡改定位、/audit [limit] 时间序分页输出、ARCHIVE 套件归档；黑盒测试覆盖链构建/校验/篡改定位/分页 —— `core/audit/`（含 `audit_test.mbt`）
- [x] T021 [US6] 实现持久化集成：引擎事件落 StoragePort（registry/tasks/audit/sessions/config 五命名空间）、`restore` 恢复注册表/任务历史/审计链、页面执行中关闭后重开标记中断态可重试；js 目标走 IdbStorage、测试走 MemStorage 的集成测试 —— `core/engine/persist.mbt`（含 `persist_test.mbt`）

**Checkpoint**: 全过程可信留痕 + 浏览器持久化

---

## Phase 9: User Story 7 - LLM 适配层（Priority: P3）

**Goal**: 四适配器 + 自动降级链，框架无 LLM 可降级运行

**Independent Test**: 配置端点后模糊任务获 LLM 语义解析；断开端点自动降级规则解析并提示

- [x] T022 [US7] 实现 LlmAdapter 端口与四实现：OpenAI 兼容远程适配器（fetch_post_json）、Ollama 本地适配器（同协议不同端点）、规则降级适配器（关键词解析兜底）、Mock 适配器（确定性单测）；远程→本地→规则自动降级链与非法结构化输出降级（不留半解析状态）；黑盒测试用 Mock + 规则适配器验证降级路径 —— `core/llm/`（含 `llm_test.mbt`）
- [x] T023 [US7] LLM 接入编排决策：任务解析、拓扑选择辅助、研讨收敛判断经 LlmAdapter（LLM 不可用时框架逻辑不受影响）；API Key 与端点配置存 config 命名空间（不硬编码） —— `core/orchestration/llm_hook.mbt` + `core/engine/config.mbt`（含测试）
  > 2026-12-07 收口：实现早已就位，6 个红灯为测试侧缺陷（4 处角色断言错配、1 处 Int64 编码误用、1 处收敛语义错配），已按「测试反馈→根因→回归用例」闭环修复；`moon test --target js` 184/184、`--target native` 182/182 全绿。详见 `TESTING.md` §6.1。

**Checkpoint**: 编排具备 LLM 智能且可降级

---

## Phase 10: User Story 8 - 示例 Agent 与演示场景（Priority: P3）

**Goal**: 内置示例 Agent 跑通全闭环，行为模式可配以触发各上报路径

**Independent Test**: 仅注册内置示例 Agent 即可完成 Story 1 完整演示（含研讨对齐）

- [x] T024 [US8] 实现示例 Agent：文档 Agent + 建模/工具 Agent（虚拟 Agent：注册 → 接收子任务 → 模拟执行产出结构化交付物 → 回传 → 参与研讨 → 异常上报）；行为模式可配置（正常/超时/冲突）触发各上报路径；黑盒测试覆盖三模式 —— `agents/demo/`（含 `demo_test.mbt`）

**Checkpoint**: 验收演示载体就绪

---

## Phase 11: User Story 9 - Web 前端、Pages 部署与 Proton 桌面（Priority: P3）

**Goal**: rabbita 前端呈现全部能力 + CI 自动发布 Pages + proton 桌面封装

**Independent Test**: 本地打开页面可操作全部斜杠命令；CI 推送后 Pages URL 可访问；proton 打包启动后行为与 Web 一致

- [x] T025 [US9] 实现 rabbita 前端：Elm 架构（Model / Update[UserInput + EngineEventReceived 两类消息] / View）；主区聊天消息流 + 命令输入框（斜杠语法）、侧边面板（Agent 列表含在线状态、任务树/状态、协同组、审计日志视图）、六类角色着色（系统青/主编排蓝/业务绿/研讨黄/告警红/人工紫）、等待人工红色提示 —— `shell/ui/`
- [x] T026 [US9] 实现应用装配入口：engine + ui + IdbStorage 组装、/exit 退出会话视图语义、js bundle 构建配置（前端与核心同编为 js 产物，无 wasm 互操作边界） —— `cmd/main/main.mbt` + `assets/` + `shell/app/`（装配层：引擎槽位、同步传输、侧栏快照、rabbita mount）+ `scripts/build_web.sh`
- [x] T027 [US9] 打通 Pages 部署链：CI 构建 js 产物 → 发布 GitHub Pages（推送主分支即发布）；构建产物落 `assets/` 目录约定 —— `.github/workflows/pages-deploy.yml`（build job 复用 `scripts/build_web.sh`，产物断言收口到 `scripts/check_pages_bundle.sh`，artifact 直传 + `deploy-pages`）
- [x] T028 [US9] 实现 proton 桌面打包路径：本地打包脚本（Web 产物 + CEF 内嵌）+ 操作文档；复用全部 Web 代码零功能分叉；CI 不产桌面安装包（plan.md R7 决议） —— `scripts/proton/`（`package.sh` 打包 + `run_desktop.ps1` 启动 + `desktop_smoke.ps1` 验收 + README）｜**第十五轮完成**：`desktop/app`（native 入口，`@proton.asset("dist/index.html")`）+ 根 `proton.project.json`（identifier `walkzzz.apo`）已就位，`proton_cli build/package --release` 出 `desktop-dist/apo/apo.exe` 与 `apo.zip`；打包应用实测：窗口标题「APO 编排台」、页面 `https://proton.localhost/index.html`、提交任务后跑出 task-3 并「LLM 解析：本地 Ollama（qwen3:8b）」、重启进程后恢复「注册表 2 项｜任务 2 条｜审计链 13 条」。三条实测结论已回写 README：①必须 `single_instance` 才有持久 profile（否则重启即清空）②CEF 的 Local Network Access 会把 loopback 请求悬停，需 `--disable-features=LocalNetworkAccessChecks`（由 `run_desktop.ps1` 带上）③直接双击启动不卡死，走规则模式（`shell/js` 启动探测 + 同步调用前置守卫）

**Checkpoint**: 全部用户故事完成，三形态（本地/页面/桌面）可交付

---

## Phase 12: Polish & Cross-Cutting Concerns

**Purpose**: 交付质量收口

- [x] T029 [P] 全仓整理：`moon fmt` + `moon info`，复核全部 `.mbti` 接口 diff 与预期一致（无意外公开 API 变化） —— 全仓｜**完成**：`moon fmt` 幂等（0 改动）、`moon info` 后 57 个 `pkg.generated.mbti` 内容哈希前后完全一致（0 diff）；`moon info --target all` exit 0 无后端矛盾，仅列出 4 个 js-only 包（`cmd/main`、`shell/app`、`shell/js`、`shell/ui`）的 js 接口增量——它们 `supported_targets = "js"`，按工具链「canonical = native」规则本就不写 `.mbti`，属设计内边界而非遗漏
- [x] T030 Edge Cases 逐项加固复核 —— 交付形态改为「机器可校验的覆盖矩阵」而非重复用例：spec.md 10 条 Edge 逐条比对既有用例，确认 10/10 已被覆盖（取证详见 quality-log.md 第十三轮），故新增 `scripts/check_edge_matrix.sh`（spec 条目数 ↔ TESTING.md §4.2 矩阵行数 ↔ 用例名真实存在三重校验，反向实测两种失效均 exit 1），接入 `quality_gate.sh` G9 与 CI `traceability` job —— `TESTING.md §4.2` + `scripts/check_edge_matrix.sh`
- [x] T031 [P] 编写 README：命令表（16 斜杠命令）、本地运行/构建/部署步骤、演示脚本（含研讨冲突触发路径）、proton 打包说明 —— `README.md`（第十六轮落地：16 命令表按 `help_event()` 原文核对；本地运行改为「build_web + 静态服务器」并写明 `moon run cmd/main` 为何不可用（Node 无 `document`）；演示三条路径：正常编排 / 超时→人工批准 / 研讨冲突→升级；Proton 段指向 `scripts/proton/README.md`）

---

## Phase 13: Verification

<!-- verification_scope: build+ui -->

**Purpose**: 构建验证、部署与逐故事 UI 验证（浏览器形态）

- [x] T032 构建验证（四目标门禁）：`moon check --target native --deny-warn` 归零；`moon test` 四目标（native/wasm/wasm-gc/js）全绿；`moon coverage analyze` 输出覆盖率报告；修复循环直至全部门禁通过 —— 第十六轮取证：`check --target {native,js,wasm,wasm-gc} --deny-warn` 四条 exit 0（`_build\t032-check-*.log`）；`build` 四目标 exit 0（`_build\t032-build-*.log`）；`test --target all` → wasm/wasm-gc/native 各 231/231、js 242/242，`--release` 同绿；`--enable-coverage` 231/231，`moon coverage report -f summary` → `Total: 2159/2310`（93.5%，告警线 90%）
- [x] T033 部署验证：构建 js bundle 产物完整（含宿端 JS 胶水），启动本地静态服务器可访问页面；（GitHub Pages 线上发布由 CI 推送后触发，属 T027 链路验证）—— 第十六轮取证：`bash scripts/build_web.sh` 出 `dist/index.html` 439 B + `dist/main.js` 1,440,940 B + `.nojekyll`；`check_pages_bundle.sh` exit 0；`python -m http.server 8790 --directory dist` 下 `/` 与 `/main.js` 均 200（字节数一致），页面 title `APO 编排台`、`#app`、`<script type=module src=./main.js>` 已确认
- [x] T034 UI 验证（逐用户故事）：本地部署后浏览器逐故事验证——US-1 多步任务编排闭环消息流、US-2 注册/卸载/心跳离线、US-3 任务查询与终止/重试、US-4 上报链路与人工审批、US-5 篡改拒绝、US-6 审计查询与刷新恢复、US-7 LLM 降级提示、US-8 示例 Agent 演示、US-9 命令面板与着色 —— 第十六轮取证：新增 `scripts\ui_story_check.ps1`（CDP 驱动真实浏览器，四模式 `-Do/-All/-Tamper/-ClearIdb`）。`-All` 一次跑通 **16/16** 断言（US-1 编排闭环 `任务已受理→任务完成→聚合交付`；US-8 `doc-agent`+`model-agent` 同案参与；US-7 首屏 `LLM：已接入本地 Ollama` + 解析标注 `LLM 解析：本地 Ollama（qwen3:8b）`；US-2 注册/卸载/系统状态；US-3 任务树 + `/abort task-999` → `任务不存在：task-999`；US-4 `高风险删除生产库` → `HUMAN_REQUEST` + `未获人工批准不执行` → `/task task-N` 显示 `[等待人工]` → `/approve` 放行并完成；US-6 `/audit 3` 校验通过 + reload 后 `已从持久层恢复`；US-9 命令表 16 条 + 六类角色着色类全部出现且 CSS 定义齐全）。`-Tamper`：改 IDB 审计快照 `subject_id` 后重载 → `审计链校验失败——断裂点 #93（记录哈希不匹配（内容被篡改））：……已放弃恢复`，exit 0。`-ClearIdb`：回到 `校验：通过` 干净态。**诚实边界**：US-2「心跳离线」只验到 `/status` 在线态，未造离线场景；US-3「重试」只验越界守卫，未验中断态重试成功；研讨冲突→升级路径需改 `install_demo_team` 行为枚举重编，未纳入 GUI 验收（已有单测覆盖）
- [x] T035 GUI 边界路径补齐（T034 遗留的三条边界）：`?demo=timeout|conflict` 演示开关（行为注入，不进命令表）+ `ui_story_check.ps1 -Edge` —— 第十七轮取证：`-Edge` 一次跑通 **10/10**（超时 `Agent 执行失败：doc-agent——超时：示例 Agent 模拟超时` → `协同失败：……已逐级上报，等待人工介入（/approve /retry）` → 任务树 `[等待人工]` → `/retry` 回 `任务重试：task-N——以原请求重新提交（新任务）`；冲突模式 `整理并交叉评审季度报告` → 10 轮 `不同意该方案` → `协同组 g-1 达到轮次上限 10 未收敛——已逐级上报`；卸载全员后 `/approve` → `研讨组全员离线（doc-agent,model-agent）：按失败上报处理，不挂死等待`；注册表为空提交 → `注册表为空：请先注册 Agent（提供能力标签），再提交任务`；正常模式 `/retry` 已中止任务 → 新任务受理并产出 `【交付物】`）
- [x] T036 心跳真正可判定（把 T035 诚实边界里的「只有语义等价物」补成判定）：引擎加 `heartbeat_timeout_ms`（默认 `DEFAULT_HEARTBEAT_TIMEOUT_MS = 60_000`）+ `set_heartbeat_timeout_ms` + `sweep_heartbeats()` / `sweep_heartbeats_at(now_ms)` 双入口（阈值 ≤0 语义化为「立即判离线」，内部传 -1 给 registry，不动 registry 的 `>` 判据）；`set_clock(now_ms)` 让引擎时钟随宿主墙钟前进（浏览器页面开一小时不校准则永远判不出离线）；`bring_agent_online(id)` 把 Agent 标回在线并刷新心跳；`@demo.reattach_demo_team` 恢复 runner 时顺带标回在线。**设计取舍**：绑定了 runner 的 Agent 不参与超时判定（进程内示例团队存活等于页面存活，不该给自己发 HEARTBEAT，否则页面静置一分钟演示团队集体「离线」）；扫描挂在交互节奏上（每次 `run_command` 先 `set_clock` 再 sweep），不是后台定时器。`/status` 改文案 `系统状态：Agent N 个（在线 n｜离线 m，心跳阈值 Xs）｜任务 K 个｜时钟 T`，并支持 `?hb=<秒>` 阈值覆盖（验收用，不进命令表）。第十八轮取证：`moon test --target all` wasm/wasm-gc/native 各 235/235、js 246/246（新增 `core/engine/heartbeat_test.mbt` 4 例）；`ui_story_check.ps1 -Edge` **12/12**（新增 Edge-11 读数含阈值、Edge-12 `?hb=4` 下注册无 runner 的 `a-hb*` 静置 9s → `[告警]Agent 心跳超时：a-hb*（超过 4 秒未心跳，已标记离线——能力检索与派单会跳过它）`，且 `在线 2｜离线 n` 计数同步变化）；`-All` 16/16 回归；`quality_gate.sh` 九道全绿（覆盖率 93.1%）。**诚实边界**：判定只在交互发生时发生（浏览器页不交互不会自己报警），后台守护定时器仍未做

- [x] T037 后台心跳守护（把 T036 的「交互节奏扫描」补成定时器）：`shell/app` 用 rabbita `@sub.every(1000, emit(UiMsg::HeartbeatTick))` 订阅一秒一跳，`update` 里拦下该消息走 `heartbeat_tick()`（校准引擎时钟 → `sweep_heartbeats`），只有真产出「新判离线」事件才回投 `EngineEventReceived`；`shell/ui` 只加一个纯信号变体（`HeartbeatTick => (self, [])`），守住「UI 不持有引擎」的边界。**设计取舍**：节拍固定 1s（注册表只有个位数十几个 Agent，一次扫描是几十次整数比较）；扫描结果为空即不重渲染。第十九轮取证：`moon test --target all` js **247/247**（新增 `heartbeat_tick_is_a_pure_signal` 一例）；`ui_story_check.ps1` 新增 `-Watch`（只读守候，不提交任何命令）与 `-Eval`/`-EvalWait`（页面上跑任意 JS 两段式，用来单独验定时器是否被后台节流）；`-Edge` 扩到 **13/13**：Edge-12「静置也报警」——注册无 runner 的 `a-hb*` 后**不再提交任何命令**，仅读 DOM，5 秒内出现 `[告警]Agent 心跳超时：…（超过 4 秒未心跳，已标记离线…）`；Edge-13「心跳超时计入离线」——随后 `/status` 读数 `在线 2｜离线 n`、阈值 4s。`-All` 16/16 回归、`quality_gate.sh` 九道全绿（覆盖率 93.1%）。**诚实边界**：定时器活在页面里，页面关掉/标签被冻结就停了；离线上报只有「上屏告警 + 审计记录」，没有外部通知（邮件/IM）
- [x] T038 把最贵的一次 LLM 往返（任务解析）从同步 XHR 里摘出来：新建 `core/llm/prefetch.mbt` 承载「请求成形 + 响应解码」两件与传输无关的事——`ChatRequest{endpoint,headers_json,body}` / `is_ready`、`ollama_parse_request`、`openai_parse_request`、`decode_parse_body`（响应体 → `extract_chat_content` → `decode_task_parse`），请求头用 JSON 文本而非数组（元组桥接在本宿主实测会丢）；`core/llm/remote.mbt` 抽出私有 `chat_body(model,prompt,reasoning_effort)` 让同步与预取共用同一份请求体；`core/orchestration/llm_hook.mbt` 抽出 `breakdown_from_parse(parsed, task_text)`（`task_text` 必须显式传：能力标签为空时要退回任务全文，规则适配器 `description==task_text` 只是巧合）；引擎加 `prefetched_parse / prefetched_for / prefetched_source` 三字段与 `prefetch_parse(parsed,task_text,source)` / `has_prefetched_parse` / `capability_vocab`，`run_task_text` **优先消费预取**且要求文本完全匹配（连提两个任务不得张冠李戴），受理提示来源名如实写「（LLM 解析：本地 Ollama（qwen3:8b））」；`shell/js` 新增 `fetch_post_json_async(url,headers_json,body,on_ok,on_err)`（fetch → `r.text()` → 2xx 走 on_ok）；`shell/ui` 只加纯信号 `TaskReady(String)`；`shell/app` 用 `prefetch_plan`（请求+来源名）/`prefetch_cmd`（`@cmd.custom_cmd` + scheduler 回投）在「任务文本」上先发异步预取，`update` 里 `TaskReady` 分支才真正 `run_command`。**设计取舍**：只预取「进入引擎之前」那一次解析（收敛判断仍在引擎内同步调用，一次任务可能出现多次，拆它要动编排循环）；网络失败/解码失败一律不放槽位，让引擎按原降级链走，不伪造「解析过」。第二十轮取证：`moon test --target all` js **254/254**、native/wasm/wasm-gc **242/242**（新增 `core/llm/prefetch_test.mbt` 5 例 + `core/engine/prefetch_test.mbt` 2 例，后者断言「预取命中时适配器 `parse_calls()` 仍为 0」与「不预取时必须仍调适配器 1 次」，防止加个槽位把原路径绕掉）；GUI 真页面（无头 Edge + 8790 静态服务 + 本机 Ollama）：`任务已受理：…（LLM 解析：本地 Ollama（qwen3:8b））` → 两个 Agent 交付 → `任务完成`；新增 `ui_story_check.ps1 -Overlap` 取证「界面不阻塞」——提交任务后只等输入框被清空（解析仍在途）就立刻提交 `/status`，页面上 `[人工]/status` → `系统状态：…` **先于**该任务的 `任务已受理` 行出现；`-Edge` 13/13（Edge-8 的等待改等完整句式 `注册表为空：请先注册 Agent`，否则会命中 `/list` 的空表提示提前判定）、`-All` 16/16、`quality_gate.sh` 九道全绿（覆盖率 93.0%）。**诚实边界**：解析预取只是把「一次」往返挪出主线程，收敛判断与 `?demo=` 兜底仍同步；`probe_network` 在页面加载时就定了网络可用性，Ollama 未起时加载页面会让 fetch 与同步 XHR 一起短路（必须重载）；桌面端 loopback 仍靠 `--disable-features=LocalNetworkAccessChecks`，根治要把 `HttpTransport` 换成原生 HTTP

- [x] T039 让「先开页面、后起服务」不再是死路（全网探来自愈 + 预取自带看门狗）：`shell/js` 新增 `probe_network_watch(url, timeout, first_delay, max_delay)`——首次探测判定不可达后按 3s 起、每次翻倍、封顶 12s 的退避反复重探，拿到响应即把 `__apoNetProbe` 翻回 1 并停表（`bootstrap` 里紧接 `probe_network` 调用）；新增 `probe_network_kick` 但**不重置标记为 0**（重置会让并发同步 XHR 通过守卫、在 CEF 里撞 LNA 悬停）；`fetch_post_json_async` 增 `timeout_ms` 并对**陈旧探针标记免疫**——异步路径有 `AbortController` 与看门狗兜底，不会悬死，吃旧标记反而会造出「服务已起来、页面还按不可达处理」的怪状态，成功时顺手把标记与自愈循环一起翻正；预取加「先 settled、双定时器」的看门狗（`timeout_ms` 中止 + `+2000ms` 兜底回调），保证**任何情况下都会回投 `TaskReady`**，任务不会静默消失；`shell/app` 预取超时给 12s、失败回调里补探一次端点；新增 `@js.prefetch_stat(kind)` 计数（`req/ok/err/ready`，存 `sessionStorage` 以便跨重载读数）。第二十一轮取证：页面在 Ollama**停机状态**加载（`__apoNetProbe===2`、`retries>=1`）→ 提交任务退化（`以下能力暂无在线 Agent：<任务全文>`，即规则解析兜底）；随后**不重载页面**直接启动 Ollama，7 秒内再提交同一类任务即得 `任务已受理：…（LLM 解析：本地 Ollama（qwen3:8b））`，此时探针读数仍为 `2/…`——证明是异步路径自己把标记翻正的；成功后再读为 `1/stopped`（自愈循环已停）。**同时修掉一个验收脚本缺陷 D25**：`-All` 的 US-1 等待条件写的是 `'任务完成|能力暂无在线|中止'`，而 `/help` 的命令表里就有「/abort <task-id> 中止任务」——异步化让任务不再在 250ms 内跑完，这个过松的模式每次都先命中帮助文本，造成 US-1/US-7 双红且读数「req=1/ok=0/err=0/ready=0」（看起来像请求挂死，实际是断言早退）；改为 `'任务已受理：撰写技术方案|能力暂无在线|任务已中止'`，并在 US-1 失败时打印角色行与预取计数以便下次自证。`-All` 连跑 **3/3 均 16/16**（此前 14/16 间歇 5 次）、`-Edge` **13/13**、`-Overlap` exit 0、`quality_gate.sh` 九道全绿（覆盖率 93.0%，用例数不变 242/254）。**诚实边界**：探针自愈只在页面活着时有效（页面关闭/标签冻结即停）；同步 XHR 那条路仍然只认 `__apoNetProbe`，服务刚断时它可能仍按「可达」去撞一次再失败（这是 LNA 保险丝，不改成异步不改）；收敛判断依旧同步

- [x] T040 建立版本库基线并把提交纪律接进钩子（此前 0 提交、全部 untracked，`git diff` 无意义，每轮「改了什么」只能靠 memory）：`git add` 前先分拣——`.deveco/`（53MB，node_modules）、`.repos/`（12.5MB 依赖缓存）、`.workbuddy/`（助手记忆）、`moonbit-docs.zip` 进 `.gitignore`，判据是「能否由脚本重建」；纳入的是**可重建的源码 + 规范 + 验证脚本**（162 个文件，最大 0.27MB）。新增 `.gitattributes` 强制 `.githooks/**` 与 `*.sh` 用 LF（Windows 上 `core.autocrlf=true` 会把 shebang 变成 `#!/bin/sh\r`，钩子在 Git Bash 里**根本不执行**，而这不是「检查没通过」）；重写 `.githooks/pre-commit`：原内容只有一行 `moon check`（等于不拦告警），改为 `moon fmt --check` + `moon check --target native --deny-warn` 两道快门槛，失败时打印修法与「确实要带病提交用 `--no-verify` 并写理由」；`git config core.hooksPath .githooks` 生效；顺手重写 `dev-workflow.md`——旧版是从 `image.mbt` 项目复制来的（`image.codec` / `check_*.mjs` / 11 环发版，照做会引用不存在的命令），改成 APO 自己的「一轮迭代顺序 + 九道门禁 + 提交纪律 + 依赖外部服务的验收 + Windows 坑 + 四种假绿」。第二十二轮取证：首个基线提交 `3429ad9` 在**钩子生效状态下**通过（输出 `pre-commit: moon fmt --check` → `moon check --target native --deny-warn` → `pre-commit: OK`）；反向验证——故意加一个未格式化文件 `core/types/hook_probe.mbt`，`git commit` 被拦（`pre-commit 拦截：存在未格式化文件`，exit 1）且未产生新提交，清理后 `git status` 干净、`moon fmt --check` exit 0。推送：`git remote add origin https://github.com/walkzzz/apo.mbt.git`（本机有 `url.git@github.com:.insteadOf` 改写，实际走 SSH）→ `git push -u origin main` 到空仓，`git ls-remote origin` 的 `HEAD` 与本地 `c7991a7` 一致。**诚实边界**：钩子只保证「格式化 + native 零告警」，四目标测试/覆盖率/release 不在其中（分钟级，留给 CI 与 `quality_gate.sh`）；`--no-verify` 永远可用，钩子拦的是疏忽不是故意；远端 Actions / Pages 是否跑绿未验证

- [x] T041 把「先在终端起静态服务、再开带调试端口的浏览器」收进验收脚本，让 GUI 断言第一次能无人值守跑（FR-027 / SC-009 之所以一直挂在白名单上，缺的就是这一步）：`scripts/ui_story_check.ps1` 新增 `-Bootstrap`（`Test-Port` 探 8790 与 9240，缺哪个起哪个——静态服务用 `Find-Python` 找到的解释器跑 `-m http.server <port> --directory dist`，浏览器用 `Find-Edge` 跑 `msedge --headless=new --remote-debugging-port=9240`，**每起一个立刻把 pid 落盘**到 `_build\ui-gate.pids.json`，最后等页面真挂载出输入框才放行）、`-Teardown`（按 pid 文件收场，没有记录就明说「什么都不用收」）；启动时探 `localhost:11434/api/tags` 得 `$script:LlmUp`，`Assert-Story` 增 `Skipped` 字段并新增 `Skip-Story`——环境没到位时**既不判红也不记绿**；汇总抽成 `Show-Results`（`-All` 与 `-Edge` 共用），分「通过 / 跳过 / 失败」三档，退出码只看真失败。`scripts/quality_gate.sh` 新增 **G10 UI 验收门禁**（抽成 `gate_ui()`：`UI_GATE=1` 启用、跑红默认只告警、`UI_GATE_ENFORCE=1` 才阻断、`--ui-only` 可单独跑），并且**无论断言成败都补一次 `-Teardown`**——否则自启的服务会留在后台，下一轮被「复用」成假环境。

  第二十三轮取证（三条，缺一条这个任务就不算完）：
  1. **冷启动全无人值守**：先杀掉 8790 与 9240 上的进程，再 `bash scripts/quality_gate.sh --ui-only` → `[自启] 静态服务 8790` / `[自启] 无头浏览器` / `[自启] 页面已就绪` → **通过 16 / 16** → `[收场] 已停 http` / `[收场] 已停 browser`，门禁打印 `✓ 通过 16 / 16`，端口复归干净。
  2. **反向（不做假绿）**：停掉 ollama 后同一命令 → 门禁打印 `! UI 断言跑绿但证据不完整：通过 11 / 16（跳过 5，失败 0）`，脚本 exit 0；恢复 ollama 后回到 16/16。也就是说「跳过」既不会把红洗成绿，也不会把环境问题记成产品缺陷。
  3. **顺带发现的产品边界**：模型离线时高风险任务走不到挂起点——规则解析把能力标签退化成任务全文，任务在能力匹配处就被 `以下能力暂无在线 Agent：高风险删除生产库` 中止（任务树里三条同类任务全 `[已中止]`）。这不是门禁问题，故 US-4 的三条断言也如实记「跳过」，并写进诚实边界。

  同时修掉三个「只在冷启动露头」的缺陷：① `Find-Edge` 原写 `"$env:ProgramFiles(x86)\..."`，PowerShell 把 `(x86)` 当字面量拼成 `C:\Program Files(x86)\...`（少一个反斜杠），冷启动必然抛「找不到 msedge」；② `-Bootstrap` 里调 `Get-Page` 时该函数还没定义（PowerShell 顺序执行），把模式分派整段挪到全部函数定义之后；③ 新开页面先经历 about:blank 过渡态，`querySelector('input')` 为 null 时 WebIDL 抛的是 **Illegal invocation**（看着像脚本写坏），改为键入表达式判空 + 自举时等挂载。另把输出统一到 UTF-8——否则重定向到日志的中文全是乱码，门禁红了也读不出证词。

  `quality_gate.sh` 十道全绿（G10 默认关闭时如实打印「未启用」）；用例数不变 242/254、覆盖率 93.0%。**诚实边界**：G10 默认仍不阻断（要本机浏览器 + python + 本地模型，CI 上没有这些），FR-027 / SC-009 继续留在 `trace_matrix.sh` 白名单，摘白条件是「G10 无人值守下连续多轮 16/16」；`-Bootstrap` 只认 Edge（不认 Chrome/Chromium），端口写死 8790/9240；忘了 `-Teardown` 会留进程（pid 文件里写着是谁起的）；16/16 只在本地模型热着时成立，模型离线时那 5 条是「跳过」而不是「通过」。

- [x] T042 把 G10 从「默认不跑」改成「能做就跑」，并把摘白条件做成可读的数字：上一轮的门禁是 `UI_GATE=1` 才跑，于是「连续多轮 16/16」这条摘白条件永远凑不出来——默认不跑的东西，不可能证明自己每次都会被跑。这轮改三件事：① `quality_gate.sh` 的 G10 改三态——`UI_GATE=0` 显式关闭、`UI_GATE=1` 强制尝试、**默认 auto**（`dist/` 在、有 `pwsh`、静态服务已在 8790 或本机有 python 可自启、调试端口已在 9240 或本机有 Edge，四条齐就跑），缺哪条就打印缺哪条，模型不在线时先声明「依赖语义解析的断言会记跳过」；② `ui_story_check.ps1` 新增台账 `_build/ui-gate-ledger.jsonl`，每次跑完追加一条 `{ts, mode, via, commit, total, pass, skip, fail, llm}`；③ 连续轮次只数「`via=gate` 且零失败零跳过」的尾部记录，**且每个提交只算一次**——`via` 由门禁注入 `APO_UI_VIA=gate`，人手单跑记 `manual`，同一提交连跑三次不加工。跑完打印「连续 N 轮门禁全绿（摘白需连续 3 轮）」。

  第二十四轮取证：① 全量 `bash scripts/quality_gate.sh`（不设任何 UI 环境变量）→ G10 **自动执行**、`✓ 通过 16 / 16`、台账记 `{"via":"gate","commit":"72c5cec",…}`、打印「连续 1 轮门禁全绿（摘白需连续 3 轮）」；② 同一提交再跑一次 `--ui-only`（它同样是门禁发起的，`via=gate`）→ 仍是 16/16，但 streak **还是 1**——按提交去重生效，同一天连跑凑不出 3；③ 不经门禁、直接 `pwsh -File scripts\ui_story_check.ps1 -Bootstrap -All` → 台账记 `via=manual`，**不计数也不打断**已有链条（初版把它写成 `break`，会切断门禁的连续链，已修）；④ 台账 JSON 逐行可读，字段含 `llm:true`。

  **诚实边界**：streak 是**提交维度**的计数，不是时间维度——它只证明「门禁跑过的这些提交上 G10 都全绿」，不证明「每天都会跑」；`UI_GATE=0` 能省下本机每轮的 ~4 分钟，但那一轮不计入 streak（关掉的东西不能算证据）；`auto` 判据只看「能不能跑」，不看「跑得稳不稳」，稳不稳由 streak 自己在多轮里体现。另：G10 自动跑让本机全量门禁从约 3–4 分钟变成约 8 分钟，这是为了让「每次都会被跑」成立而付的代价，写进 dev-workflow 与 README。

- [x] T043 把「高风险必须先问人」放在能力匹配之前：上一轮把「无模型时高风险任务走不到挂起点」记成边界观察——规则解析把能力标签退化成任务全文，任务在能力匹配处就被「以下能力暂无在线 Agent」中止，`is_high_risk` 的判断写在 `Ready(plan)` 分支里，根本没机会执行。这等于让「有没有 Agent 认领这份能力」决定了「要不要问人」，而 FR-013 的原意是高风险**无论如何**都要过审批点。这轮改四处：① `engine.mbt` 的边界拒绝分支先判 `is_high_risk(text)`——命中则不再收 `ABORTED`，改走 `hold_high_risk_no_plan`（不挂方案，`INIT → … → WAIT_HUMAN` 走完上报链），把能力缺口原文当成审批时要一并告知的事实（`human_request_message(HighRiskNeedsApproval, "…当前无可用计划：" + gap)`）；② `resume_after_human` 去掉「必有计划」的隐含假设：`plan is None` 时**批准即重判**——用规则分解重新 `orchestrate_with_boundary`，`Ready` 则挂方案照常执行到完成（并上屏「批准后重判：能力缺口已补齐」），仍缺则 `HUMAN_RESOLVED → ABORTED` 并写明「已批准，但能力缺口仍未解除：…」；③ `ui_story_check.ps1` 的 US-4 去掉 `if ($script:LlmUp)` 门控——挂起链路不再依赖模型，`审批放行` 的收尾接受「任务完成」或「能力缺口仍未解除」两种诚实结局；④ 补三条引擎用例（缺口挂起+批准仍缺则中止 / 批准前补齐能力则跑完 / 空注册表同样先问人），全部不依赖模型与网络。

  第二十五轮取证：① `moon test --target native`（引擎包 80 例）→ 80/80；② 全量 `bash scripts/quality_gate.sh` → G1–G10 **十道全绿**，用例 native/wasm/wasm-gc **245/245**、js **257/257**，覆盖率 **93.1%**，G10 `✓ 通过 16 / 16`（US-4 三条断言本次为「通过」而非「跳过」）；③ 台账新增一行 `via=gate`，streak 仍按提交去重累计。

  **诚实边界**：高风险的判据仍是规则式——文本含「高风险」二字才算（没说这两个字的高危意图抓不到，语义判定要等 LLM）；批准只能让「已经补齐能力」的任务继续，不会替人排队等 Agent 上线——仍缺就中止，重新提交靠人；「批准即重判」用的是规则分解而非当次 LLM 解析，模型给的方案在挂起期间不会被记住；本轮**没有**停掉本机 Ollama 重跑 G10 来实证「US-4 与模型无关」——依据是三条无模型的引擎用例加上脚本里已删除的 LLM 门控，这条边界写在这里不掩饰。
- [x] T044 把上一轮留下的两条诚实边界一次性验掉，顺带被自己的计数口径咬了一口：①**模型离线实跑**——停掉本机 Ollama（`Stop-Process ollama`，11434 探不通）后跑 `bash scripts/quality_gate.sh --ui-only` → **通过 14 / 16（跳过 2，失败 0）**，US-4 三条断言（高风险挂起 / 等待人工可见 / 审批放行）**在离线状态下全部通过**，`_build\ui-offline.log` + 台账 `{"via":"gate","skip":2,"llm":false}` 留证；跑完恢复 `ollama serve`（`OLLAMA_ORIGINS` 带 proton.localhost），`/api/tags` 200、9 个模型在线。②**发现 D36**：这次离线记录把 streak 打断了——旧口径逐行扫尾、遇「非全绿」即 `break`，于是「模型没开」这个环境状态被当成质量事件，摘白条件由机器的网络状况决定，`连续` 读数从 2 掉回 **1**。③改成**按提交取最优记录**：同一提交只要出现过一次「零失败零跳过」的 `via=gate` 记录，该提交就算绿；离线记录自己不算绿，但不再株连同提交。复跑 `--ui-only` → `连续 3 轮门禁全绿（已达到摘白条件）`。④**摘白复核（结论：不摘）**：条件虽达成，但摘掉白名单会让 FR-027 / SC-009 立刻从 `⏳ pending` 变成 `⚠ untested`——两个编号代码锚点分别 5 / 3 处、**用例锚点 0 处**；用临时副本（`_build\trace_matrix_nowhite.sh`）实测得到 `untested=2`、`exit 1`。于是把白名单理由改写成实测事实（G10 那半条件已达成、真正的缺口是本矩阵只认 `*_test.mbt` 锚点），并开 T045 去接分发类需求的验收形态。

  第二十六轮取证：① 离线 `--ui-only` → 14 / 16（跳过 2、失败 0），`llm:false`；恢复模型后在线 `--ui-only` → 16 / 16、`连续 3 轮门禁全绿`；② 全量 `bash scripts/quality_gate.sh`（在线）→ G1–G10 十道全绿，245/245（native/wasm/wasm-gc）、257/257（js），覆盖率 93.1%，G10 16/16 记 `via=gate, commit=6b2bfaa`；③ `trace_matrix.sh --enforce` 复跑 `closed=36 pending=2`、缺口无；④ 台账 7 行（含 1 行 `llm:false`）、`_build\trace-matrix.txt` 有 FR-027 / SC-009 的 untested 实测读数。

  **诚实边界**：离线那条证据证明的是「US-4 与模型无关」，不是「G10 与模型无关」——US-1（多步编排闭环）与 US-7（LLM 语义解析）仍然只有模型在线时才算数，离线时如实记跳过；streak 改成「按提交取最优」后，理论上一个提交若同时有绿记录与离线记录，绿记录照样算——这是有意的，但代价是「同提交的离线记录不再有惩罚意义」；摘白仍未完成，且**不是**因为条件没达成，而是因为对齐矩阵不认脚本形态的验收（T045）。

- [x] T045 把分发类需求的验收形态接进三点对齐矩阵：上一轮把「摘白条件已达成但白名单不能摘」的理由落在纸上——矩阵只认 `*_test.mbt` 锚点，而分发类需求的验收天然是脚本。这轮给矩阵加**第五态 `closed(verifier)`**，并且把「写个脚本就算闭环」这条路堵死：验证器必须同时满足**四条**才判闭环——① 脚本存在且非空；② 脚本内出现该编号锚点；③ 脚本被 `quality_gate.sh` **真正调用**（进门槛，不是搁货架）；④ 脚本在 `TESTING.md` 里被登记为证据形态。缺一即退回 `⚠ untested` 并计入缺口。落地三件：① 新脚本 `scripts/check_distribution.sh`——把三形态交付拆成**必检**（Pages 产物完整性复用 `check_pages_bundle.sh`、`dist/index.html` 禁止 `_build/` 绝对路径、`proton.project.json` 的 backend/frontend/output 三段、`cmd/main` native 入口、CDP 验收脚本在位）与**条件检**（`desktop-dist/apo/apo.exe` 在则校验体积、不在则打印「未构建，如实跳过」）；② `quality_gate.sh` 新增 **G11**（放在 G10 之前，因为 G10 最慢）；③ `trace_matrix.sh` 的 `SPEC_PENDING` **清空**（机制保留）、新增 `VERIFIERS` 表登记 `FR-027 / SC-009 → scripts/check_distribution.sh`。

  第二十七轮取证：① `bash scripts/check_distribution.sh` → 六项必检全过、条件检「已校验」（`desktop-dist/apo/apo.exe` 2688512 bytes）、`✓ 分发形态校验通过`；② `trace_matrix.sh --enforce` → `closed=38（含验证器形态 2）untested=0 orphaned=0 missing=0 pending=0`、缺口无——白名单已清空；③ **负向取证**（证明四条件真的会拦）：用临时副本把两个编号分别指向「含锚点但没进门禁」的 `_build/fake_verifier.sh` 与「没有锚点」的 `_build/noanchor.sh` → `untested=2`、缺口 `FR-027(verifier-invalid) SC-009(verifier-invalid)`、`exit 1`；恢复真实表后立刻回到 `closed=38`；④ 全量 `bash scripts/quality_gate.sh` → G1–G11 十一道全绿。

  **诚实边界**：G11 的「通过」只等于「可判定项全成立」——桌面 exe 不在本机时那一条如实跳过，换台机器读数会变；`desktop_smoke.ps1` 仍然要人先起打包应用（CDP 端口），G11 只验它在位且走 CDP，没验它跑起来；这条验证器证明的是「交付契约没断」，不是「Pages 真能在公网打开」——后者只有部署后由人看；`closed(verifier)` 是矩阵的放宽，放宽的边界写在四条里，但那四条本身是代码判据，判据的正确性靠代码评审而不是自动验证。

- [x] T046 把 G10 与 G11 搬进 CI：上一轮的结论是「38 条全闭环」，但那份证据只生产在一台机器上——远程 `stable_check.yml` 只跑 G1–G7，任何人拿到仓库都复现不出这句话。本轮加 `.github/workflows/ui_gate.yml`，两个 job 各有取舍：**G11 跑 ubuntu**（纯文本/文件判据 + bash，先 `bash scripts/build_web.sh` 补上不入库的 `dist/`）；**G10 跑 windows-latest 自带的 Edge**，而不是 ubuntu + `playwright install chromium`——`ui_story_check.ps1` 用 `System.Net.WebSockets` 直连 CDP，唯一外部依赖是「支持 `--remote-debugging-port` 的 Chromium」和 `Start-Process -WindowStyle`，换 playwright 等于在 CI 上验另一套实现，绿了也说明不了本地那条路是通的。

  两处「环境缺席」都必须从**静默跳过**改成**写出来的预期**，这是本轮真正的改造：① `check_distribution.sh` 增加 `DIST_ARTIFACT_EXPECT`（`any` 默认 / `absent` / `present`）与 `DIST_EXE_PATH` 覆盖，固定输出机读行 `EVIDENCE: cond=verified|expected-absent|skipped`；CI 步骤 grep 该行，只接受前两者，出现 `skipped` 即失败。② `ui_story_check.ps1` 增加 `-MaxSkip`（默认 `-1` 不限制=人工探索，门禁与 CI 传 `2`），`Show-Results` 记下本次计数，`Assert-SkipBudget` 在 `-All` / `-Edge` 收尾处判定，超支 `exit 4`；配套 `APO_LLM_FORCE_OFFLINE=1` 把「模型不在线」变成可复现的输入（它只会让断言更可能被跳过、不会让红的变绿）。

  第二十八轮取证：① G11 五态——`verified`（本机 exe 2688512 bytes）/ `expected-absent`（假路径 + `absent`）/ `skipped`（未声明预期的缺席，旧行为）/ `present` + 缺席 → `exit 1` / 非法取值 → `exit 1`；② 跳过预算——`APO_LLM_FORCE_OFFLINE=1 -All -MaxSkip 1` → `通过 14 / 16（跳过 2，失败 0）` + `✗ 跳过 2 条 > 预算 1 条` + `exit=4`；同命令改 `-MaxSkip 2` → `跳过预算 2 条，实际 2 条——未超支` + `exit=0`；③ 全量 `bash scripts/quality_gate.sh` → G1–G11 十一道全绿。

  **诚实边界**：CI 侧的两个 job 只证明「在 runner 上按同一条命令跑得通」——本轮没有 GitHub Actions 的执行日志（`gh` token 401、匿名 API 403），所以「远端绿」是**待验证**而非已证；G10 在 windows-latest 上首次真跑可能因 Edge 版本或首屏 20 秒挂载窗口而不同，那属于要读远端日志才能定的账；`DIST_ARTIFACT_EXPECT=absent` 让桌面链在 CI 只验「可重建的配料齐」，真正打过包这件事仍然只有本地那条 exe 能证明；`-MaxSkip 2` 的「2」是照着 US-7 两条定的常量，将来若再加一条依赖模型的断言，这个数必须跟着改，否则预算会悄悄变成「允许漏验」。

- [x] T047 让远端 CI 的结论变成可引用的事实：`gh` token 失效（401）、匿名 `api.github.com` 被拦（403），所以「远端绿不绿」一直是空白——**既没被证实，也没被证伪**，报告里「38 条全闭环」只覆盖本机。本轮不去修凭据，而是发现了一条不需要任何凭据的通道：公共仓库的 Actions 页面是公开的，页面内嵌 `react-app.embeddedData` 的 JSON 给出每个 workflow 的运行结论，job 页面的 `<check-step data-name data-number data-conclusion>` 给出**步骤级**结论。据此新增 `scripts/ci_status.sh`：`--workflow` 选、`--limit` 看几次、`--steps` 定位到步骤、`--expect-sha` 核某个提交、`--require-green` 供流水线用；退出码刻意分三档——`0` 全绿 / `1` 有非绿 / `2` 读不到（「读不到」既不是绿也不是红，不能混进 1）。

  第二十九轮取证（`bash scripts/ci_status.sh --limit 2 --steps`，`_build/ci-status-steps.log`）：**三个 workflow 从第 1 次运行起就全是 failure**，一次成功都没有。`pages-deploy` #8 → step 4 `Build web bundle (single source with local)`；`stable_check` #8 → 三个平台 check job 的 `moon test (four targets)` + coverage job 的 `moon test --enable-coverage`；`ui_gate` #1 → 两个 job 都在 step 4 `build web bundle`（ubuntu 与 windows 同时红）。而同一份代码在本机跑了二十四轮全绿。推送本轮提交后再查一次（#9）：`pages-deploy` 10s `failure`、`ui_gate` 30s `failure`、`stable_check` `queued`——**连只改文档的提交也红**，进一步说明红在构建/工具链而不是某段代码。顺带修掉脚本自身两个问题：① `origin` 是 SSH 形态时非贪婪正则把 `.git` 吞进 repo 名，三个 workflow 全报 404（当时按设计报「证据不足」而不是「红」）；② 运行中（`queued`）的 run 没有 `conclusion` 键，直接下标 `KeyError` 打成 traceback（D42，改 `state.get`，进行中显式显示 `…` 且仍计为非 success）。

  **诚实边界**：① 本轮只到**步骤级**——失败原因文本仍未读到，因为日志正文（`/commit/<sha>/checks/<job>/logs/<n>`）对未登录用户 404，这一步需要 `gh auth login`，已请求用户接管而用户选择跳过；② 因此「为什么红」目前只有**嫌疑**没有结论：CI 用 `setup-moonbit@latest`（比本地 `0.1.20261126` 新约三周），`moon check` 能过而 `moon test`/`moon build` 挂，版本差是头号嫌疑但未验证；③ `ci_status.sh` 依赖 GitHub 页面结构（`react-app.embeddedData` 与 `<check-step>`），上游改版会让它读不到——所以它把「读不到」单独做成退出码 2，而不是降级成绿或红；④ 它靠公开页面，**只适用于公共仓库**，私有仓库上必然退出码 2。

- [x] T048 把远端为什么红定位到根因并修掉（第三十轮完成）：三条假设里 **① 工具链版本差 被排除**，**③ `build_web.sh` 的隐含前提 命中**，**② 测试运行期差异 部分命中但性质不同**——不是同一份断言在跑，是**大部分断言根本没跑**。结论：两个根因，都与代码无关。

  **怎么在没有日志正文的情况下定位**：`gh` 仍 401、匿名 API 403、日志正文 404（用户已选择不接管登录），于是改用**本机复现**——本机有 WSL Ubuntu 24.04，在里面按 CI 的方式装同一条 install 脚本（`curl -fsSL https://cli.moonbitlang.com/install/unix.sh | bash`）拿到 **moon 0.1.20261207 / moonc 1.0.0-rc2+ca74ebe6d**（比本地 `0.1.20261126 / rc1` 新，正好也是「latest」的样子），再 `git clone` 本地工作副本得到**干净检出**（无 `.mooncakes`）。凡是在这个干净检出上能重复出来的红，就不必等 CI 日志。

  **根因 A：干净检出没有 registry 缓存，`moon build` 0.006 秒就失败。**
  - 现象（原文）：`Failed to calculate build plan / Failed to resolve the module dependency graph / Failed to resolve registry dependency cc06b/mooncry ... module was not found in the registry`（四条依赖全报），耗时 **0.004–0.006 s**。
  - 为什么本机看不到：本机有 `.mooncakes`（2125 文件/24MB）且 `~/.moon/registry` 有缓存，`moon build` 从不缺依赖。
  - 关键分辨：`moon check` / `moon test` **只吃本地 registry 缓存**，冷缓存下同样 0.004 s 失败；只有 `moon update` 会真的去下载。所以「CI 里 check 过、build 挂」不是两个问题，是同一个前提缺失。
  - 命中范围：`pages-deploy` 的 step 4、`ui_gate` 两个 job 的 build 步骤（都走 `build_web.sh`，而它当时直接 `moon build`）。

  **根因 B：`moon test --target all` 会编译 desktop/app，而它的 native 后端要 CEF。**
  - 现象（原文）：`include/capi/cef_browser_capi.h: No such file or directory`（来自 `moonbit-community/proton` 的 C FFI，`desktop/app/moon.pkg` 是全模块**唯一** import proton 的包）。
  - 逐目标实测（干净检出，无 CEF）：`check --target all` ✓ 239 tasks；`test --target js` ✓ 257/257；`--target wasm` ✓ 245/245；`--target wasm-gc` ✓ 245/245；`--target native` ✗ CEF 头文件。
  - 所以「同一份代码本机全绿、三平台全红」不是版本差、不是断言差异，是**依赖图里挂着一个只有本机装了 CEF 才能编的包**。`moon test --enable-coverage` 同样是默认 native，因为同一原因红。
  - 还测到两个决定性细节：① `moon test --target native -p core/engine` → 80/80（**按包限定就能绕开**）；② 只有 5 个包声明了 `supported_targets`（4 个 js-only、`desktop/app` 是 native-only），**且 `-p` 里带上 js-only 包不是「跳过」而是整条命令失败**（`Selected package(s) do not support target backend 'native'`）——所以白名单必须由声明推导，不能手写。

  **修法**（都落在脚本里，workflow 只调用，避免两份真值源）：
  - 新增 `scripts/ci_test_targets.sh`：四目标 `check --deny-warn` + js/wasm/wasm-gc 的 debug 与 release + native 按包限定（排除 `desktop/app` 与 js-only 包）的 debug 与 release；`--all-targets` 给有 CEF 的本机；`--print-native-pkgs` 导出同一份包列表给覆盖率 job 复用。**假绿防御**：解析 `Total tests:` 并断言 >0 且 ≥ 下限，因为包名写错时 moon 只打 Warning、报 `Total tests: 0`、**退出码 0**——这一条是实测踩到的。
  - `scripts/build_web.sh` 补前置：缺 `.mooncakes` 时先 `moon update`，失败时明确说「runner 到 registry 不通」而不是让 0.006 s 的解析错冒充构建错。
  - `stable_check.yml`：`moon test --target all` 与 `--target all --release` 换成 `bash scripts/ci_test_targets.sh`；覆盖率采集改成 `moon test --enable-coverage -p $(bash scripts/ci_test_targets.sh --print-native-pkgs)`。

  **取证**（`_build/ci-repro-t048*.log`）：干净检出（无 `.mooncakes`、无 CEF）上完整跑 `ci_test_targets.sh` → 8 段全过、**用例数与本地完全一致**（js 257/257，wasm / wasm-gc / native debug / native release 各 245/245），1m01s；`build_web.sh` 产出 `dist/main.js` 1549567 bytes 且 `check_pages_bundle.sh` 通过；`--print-native-pkgs` 导出 12 个包、显式列出被排除的 5 个（`cmd/main / shell/app / shell/js / shell/ui` js-only，`desktop/app` CEF）。

  **诚实边界**：① `desktop/app` 的 native 编译在 runner 上**仍然不被覆盖**（要 CEF 头文件），它只由本地 G4 与 G11 的桌面产物覆盖，CI 不假装覆盖——顺带查清该包目前 **0 条用例**，所以排除它不减用例数，只减「能不能编」；② `moon update` 需要访问 `https://mooncakes.io`，本轮验证时 WSL 到该站出现过 133 s 超时（`unable to access .../git/index/`），故「冷 registry 缓存 + 真联网」这一段只在本轮早前成功过一次（13.5 s），断网时用「拷入本机 `.mooncakes`」模拟已解析状态，未把网络可达当成已验证；③ 本轮**尚未**看到远端变绿——修复要等推送后的新 run，`ci_status.sh --require-green` 的结果另记。

  **同轮续（推送四次之后的补记）**：上面两条根因不足以解释全部红。打通 `::error::` annotation 通道后（job 页的 `<job-annotations>` 对未登录可读，日志正文不可读），又拿到两条：

  - **根因 C：只要目标含 native，`moonbit-community/proton` 的 prebuild 就会执行**，要 `pkg-config --cflags gtk+-3.0 x11`。CI ubuntu 原文：`Package gtk+-3.0 was not found in the pkg-config search path`、`Package 'x11' not found`、`Failed to run prebuild script for module moonbit-community/proton`。**按包排除 `desktop/app` 不够**——prebuild 是模块层的，不看 `-p`。本机 WSL 能跑 native 245/245，只是因为那里**恰好装了** gtk+-3.0 与 x11 的 pkg-config，这一点一度让复现结果偏乐观。
  - **根因 D：BSD 的 `find` 不认 `-not`**。macOS job 的 annotation 是空的（= 包列表为空 → 脚本按设计 `exit 1`）。改用 `git ls-files '*/moon.pkg' 'moon.pkg'` 后跨平台一致，且天然不含 `.mooncakes/.repos/_build`；顺带把这类「工具链差异」一次性消掉。
  - **根因 E：覆盖率是两个口径**。`moon coverage analyze` 只认 native trace（js 下 `error: no coverage runtime data`，退出码 255），`--target js` 不是合法参数；js 口径覆盖率 **2404/2766 = 86.9%**（分母比 native 的 2657 多 4 个 js-only 包），所以 90% 这条线搬到 js 上必然误报。处置：CI 删掉 analyze 步骤（未覆盖清单只由本机 G7 出，用 `::notice::` 写明），告警线改 **85**（js 口径基线 86.9%），两个数字在 `TESTING.md` §5 并列表述、禁止互相引用。

  **最终决策**：CI 的 `auto` 模式**不跑 native**（四目标 check + js/wasm/wasm-gc 的 debug 与 release），native 全量交给本机 G4，native 的「按包限定」留给 `--local-native`。并把「未跑 native」**打印成判定的一部分**——脚本结尾写明「本命令的绿含义是『CI 能判定的都成立』，不是『四目标全绿』」。这不是「CI 只跑 js」的偷懒版：check 仍覆盖四目标，用例数一个没少。

  **远端演进（四次推送，`ci_status.sh` 与 `probe_ann.py` 取证）**：`#11 894dd6b` → `ui_gate` **首次 success（1m52s，项目史上第一个绿的 workflow）**，`pages-deploy` 越过 build 改红在 `Deploy`；`#12 e4d1c4b` → CI moon 也是 `0.1.20261207`（版本差假设正式排除）、拿到 C 与 D 的原文；`#13 643230d` → `ui_gate` 再绿、**三平台 `moon test (CI-safe targets)` 全过**，只剩 coverage 与 Deploy；`#14 ade29c9` → `ui_gate` 第三次绿、coverage 已按 E 修正。**结论改写**：不是「没看到远端绿」，而是「`ui_gate` 连续三次 success、三平台测试步骤全绿，只剩一个需要仓库设置的 `Deploy`」。

  **唯一未解（属用户侧）**：`pages-deploy` 的 `Deploy` 步骤红，`actions/deploy-pages@v4` 要求仓库 Settings → Pages 的 Source 设为「GitHub Actions」。这需要仓库管理员点一下，脚本与凭据都改不了，也就**不假装能修**。

  **再续（#15–#17）**：`ui_gate` 已经连续五次 success，但 macOS 的 `moon test (CI-safe targets)` 从 #15 起又红了，且**只报一句 `Process completed with exit code 1`**——脚本自己的 `::error::` 一句都没出来。查出 D49：`annotate_error` 用 `tr '\n' '\001'` + `sed 's/\001/%0A/g'` 压行，而 **BSD sed 不认八进制转义**，于是 macOS 上任何真实失败都会在「报错误」这一步再挂一次，真正原因被上报通道吞掉（Linux/Windows 是 GNU sed，所以只有 macOS 中招）。修法：转义改 `tr` + `awk`（`ORS` 拼 `%0A`）+ `ERR` trap 兜底。**但修完仍只报通用退出码**，说明该失败不经过带注解的路径，于是把 step 本身改成留证——`bash -x` 跑、失败时把 `tail -10` 的 trace 逐行打成 `::error::`。**这是把未知变成可观测，不是修好**：macOS 到底是哪条命令死的，要等 #17 的 annotation（当时仍在 queued）。

- [x] T050 定位 macOS 的 `moon test` 为何退出 1（第三十一轮完成）：结论是 **D51——`set -e` 的隐式退出**，不是 moon 的问题。

  **怎么逼出来的**：#19 的 `bash -x` trace 显示第一次 js 测试 **257/257 全过**（`[ 257 -lt 250 ]`、`[ 0 -gt 0 ]` 全假），随后脚本静默退出，既没走 `fail()` 也没触发 `ERR` trap。中途有个诱人的误判——trace 里 `+ Total tests: 257, passed: 257, failed: 0.` 看着像「字符串被当命令执行」；本机 `bash -x` 复跑同一条命令确认那是 `out=$(...)` **赋值内容的末行**（续行本就没有 `+` 前缀，annotation 单行化后更看不出来）。**先验证再下结论，省掉一整轮错误修复。**

  **修法**：脚本去掉 `set -e`（保留 `-u` 与 `pipefail`），`run_tests` 显式取 `out` 与 `rc`，`total`/`failed` 用 `case` 断言纯数字（否则 `[ -le ]` 报错会被当成假，等于静默放过），主流程末尾显式 `exit 0`。理由：这个脚本本来就每一步都在显式判定，`set -e` 只会在那之外再插一刀，且**落点随 bash 版本变**（macOS 系统 bash 3.2.57 vs 5.x）。

  **负向取证**（关键）：把下限改成 9999 跑一次 → `::error::失败：…（只跑 257 条，低于下限 9999）` 单行、`%0A` 转义正确、`rc=1`、step summary 落盘；正常全量 → 12 段全过 `rc=0`。

  **未验证**：新提交的 #20 因平台侧故障没跑起来，所以「修完是否变绿」要等下一次能分配到机器的 run。

- [x] T052 macOS 的「静默消失」（第三十四轮定位到根因并全量修复）：#29 的注解给出原文 `scripts/ci_test_targets.sh: line 308: TARGETS: unbound variable`，而 308 行是 `step "测试（$TARGETS；…）"`——**D55：bash 3.2 在 `$var` 紧跟多字节字符时把首字节并进变量名**，`set -u` 下直接退出（rc=1，不经过任何判定）。它一次解释 #19（`$total（`）、#24（trace 停在 `+ failed=0`）、#28（check 后 2 秒退出）。**D51（set -e）与 D53（进程被杀）两次归因撤回**：修复后现象没变，就不是根因。已改 28 处为 `${var}`、新增门禁 G12 `check_multibyte_var.sh`（正负向均验）、修 `runner.os` 的 `'Darwin'`→`'macOS'`（写错导致拆分失效）、失败证据压成单条注解（GitHub 单 job 上限 10 条）、wrapper 改 `tee`+`PIPESTATUS`、每个 step 实时写 step summary + notice、`EXIT` trap 兜底未经 `fail()` 的退出。**已验绿**：`#31`（`e42a199`）与 `#32`（`d191dbb`）连续两次整体 SUCCESS；`#32` 的 macOS job `153157498809` 原文 `moon test (js) step 结束 --targets js --no-check：rc=0 耗时=16s 日志=358 行`、`moon test (wasm / wasm-gc) … rc=0 耗时=18s 日志=600 行`，用例数 js 257×2、wasm 245×2、wasm-gc 245×2，环境 `Darwin 25.6.0 arm64；bash 3.2.57`。对照 `#29` 同机 1 秒内退出 + `TARGETS: unbound variable`，即为判决性证据。**仍未解决**：native 测试不在 CI（CEF/gtk，本机 G4 负责）；`pages-deploy · Deploy` 需仓库 Pages Source 设成「GitHub Actions」（用户侧）；G12 在 macOS 上那次 `exit 1` 零输出的原因**已查明，见 T053（D56）**。
- [x] 第三十三轮的 T052 前一半（历史）：`scripts/ci_step_wrapper.sh` 统一诊断层、`ci_test_targets.sh` 的 `--targets` / `--no-check`、Darwin 拆两个 step——这些是「让消失可读」的手段，在本轮被证明方向对但当时没找到根因。

- [x] T053 门禁自身在 macOS 上的「静默退出」（第三十五~三十六轮完成，D56）：把 G12 step 的 `runner.os == 'Linux'` 去掉让三平台都跑之后，`#34` 红了，macOS 注解原文含 `return codecs.charmap_encode(input,self.errors,encoding_table)[0]`——**GitHub 的 macOS runner 上 `python` 是 Python 2.7**，stdout 编码 ASCII，脚本里任何中文 `print` 都抛 `UnicodeEncodeError` 并以 1 退出；一道防「静默退出」的门禁自己静默退出了（#30 那次「exit 1 却零输出」同源）。**修**：`check_multibyte_var.sh` 只接受 `python3`，遇 `python` 先用 `sys.stdout.write(str(sys.version_info[0]))` 验版本（该行本身不能用 `print`），都没有则打印三条理由 + `::notice::` 并 `exit 0`（明确跳过，非静默失败）；该 step 恢复 `if: runner.os == 'Linux'` 并在注释写清理由。**验绿**：`#35`（`fbd83ec`）整体 SUCCESS，6 个 job 全绿——Windows 四目标 check + js 257 / wasm 245 / wasm-gc 245（debug 与 release 各一遍）；macOS `moon test (js) rc=0 耗时=13s`、`moon test (wasm / wasm-gc) rc=0 耗时=14s`；Linux coverage 走 notice。连续第三次整体绿（`#31`、`#32`、`#35`）。**边界**：G12 现在只守 Linux，macOS 侧的多字节行为由真实运行验证（`#35` 的 rc=0 即证据）；`pages-deploy · Deploy` 仍需用户侧把 Pages Source 设为「GitHub Actions」。

- [x] T049 让 native 测试不再被桌面壳拖住（第三十七轮完成，方向 ②）：根因是 proton 是**模块级**依赖，只要它在主模块 `moon.mod` 里，任何含 native 目标的 check/test 都会触发 prebuild（gtk+-3.0 / x11）与 CEF 头文件，按包 `-p` 排除无用。**取证**：往 `desktop/app/main.mbt` 注入语法错 → 主模块 native check 报它的错（在编译面里）；新建 `desktop/moon.mod` 后重复 → `no work to do`（模块边界生效）。**做法**：桌面壳拆成独立模块 `walkzzz/apo-desktop`（`desktop/moon.mod`，只声明 proton）；主模块 `moon.mod` 去掉 proton（只剩 mooncry / moonrand / rabbita）；`proton.project.json` 的 `backend.path` 改为 `desktop`、`package` 改为 `app`；`ci_test_targets.sh` 的 `run_target` 去掉 `-p` 包限定；`stable_check.yml` 的 Linux job 改跑四目标全量（含 native），Windows 保持 js/wasm/wasm-gc，macOS 沿用 T052 两段拆分。**判据**：干净 clone 里 `rm -rf .mooncakes _build` 后 `moon check --target native --deny-warn` 跑 46 任务，`.mooncakes/moonbit-community/` 只有 rabbita，`grep -c proton` = 0。**验绿**：`#37`（`f00dc6b`）整体 SUCCESS，Linux job `153239491041` 的 notice 给出 `ok --target js（257）/ wasm（245）/ wasm-gc（245）/ native（245）`——**本仓库第一次在 CI 上跑 native 测试**。**顺带修空洞**：G11 声称检「native 入口」实际检的是 `cmd/main`（Web 入口，js 目标），现改为检 `desktop/moon.mod` 模块名与 proton 声明、主模块无 proton、`desktop/app/main.mbt` 有 `async fn main`，负向验过 rc=1。**边界**：native 只进 Linux（Windows 要 MSVC 未验过）；桌面壳自身编译仍不在 CI（要 CEF，0 条用例），由本机 G4 / G11 覆盖；新增 `desktop/.mooncakes`（已 gitignore）。

- [x] T054 给桌面壳补上它的第一道验证（第三十八轮完成）：T049 拆模块后暴露的空白是 `desktop/app` 「0 条用例 + 0 条门禁」——它要 CEF，进不了 CI 的四目标，而里面有四条删掉不报错的决策：`single_instance(enabled=true)`（Proton 只在单实例路由下用 `<UserData>/browser`，删掉则 SC-007 恢复路径残）、`@proton.asset(...)` 而非 `file(...)`（`file://` 的 IndexedDB 受限）、资源路径 `"dist/index.html"`（dev 与 `Resources/dist/` 两处必须一致）、`debug(enabled=false)`。**做法**：新增 G13 `scripts/check_desktop_contract.sh`，把四条变成 grep 判据，另加 `async fn main` / `run_or_abort()` / `supported_targets` / `pkgtype` / `preferred_target` 的交叉确认；接入 `quality_gate.sh`（G11 之后、G12 之前）与 `stable_check.yml`（三平台，纯 grep 不需 CEF）。**两种负向取证**：`--selftest` 造坏样本断言每条都红；真实删掉 `single_instance(enabled=true)` 后跑完整门禁 → G13 红、GATE rc=1，恢复后 rc=0。**边界**：G13 证明契约写在代码里，**不证明窗口开得起来**；真实启动归本机 G4 / G10 / `desktop_smoke.ps1`。

- [x] T055 `ci_status.sh` 把「还在排队」判成红（第三十九轮完成）：推完 T054 后 `#39` 处于 `queued`，旧逻辑只有 `latest["concl"] != "success"` 一条判断，于是「没有结论」被当成「结论是红」→ 退出码 1 且打印「门禁判定失败」。**修**：`queued` / `in_progress` / `waiting` / `pending` / `requested` 归入「尚未跑完」，单独一节打印并进 `unknown`，退出码 2（证据不足）；有 step 级失败才走 1，命中平台文案走 3。**证据**：同一份 `queued` 远端状态，修前 `✗ 门禁判定失败 rc=1`，修后 `… 尚未跑完 rc=2`。与 T031「读不到判成红」同族——都是**把「没有信息」当成「信息」**。**过程中踩两坑**：`unknown`/`pending` 在循环后才初始化导致 `NameError`（脚本自己崩、rc 反而成 1）、修完第一处后赋值重复两遍导致收集结果被重置；`bash -n` 通过但逻辑不成立。**边界**：退出码 2 有两个来源（读不到 / 未跑完），只看退出码无法区分，这是刻意的。

- [x] T056 `ci_status.sh` 只认「最新一次」，历史 run 无法复盘（第四十轮完成）：`#39`（`356c850`）排了 **15m4s** 后被平台判 `failure`，6 个 job **全部**带同一条 `Internal server error. Correlation ID: 01552663-a929-4577-be20-7b5f5cbed7b7`，其中一个 macOS job 另带 `was not acquired by Runner of type hosted` 与 `Due to capacity constraints`；抽查 job `153266167533` 的 step 1 `Set up job` → step 7 `Complete job` **全部 success**，没有任何 `run:` 失败——红不在本仓库任何一行上，正是退出码 3 该覆盖的情形。但判定只认 latest，`#40` 一排队 latest 就变成一个 `queued` 的 run，「`#39` 到底算红还是平台侧」只能靠翻网页。**修**：① 新增 `--run <N>` 只判指定那一个 run，窗口里没有则记「读不到」退 2，**不悄悄退回最新一次**；② `--run` 必须配 `--workflow`——run 号是每个 workflow 各自的序列（`stable_check` 的 `#39` 与 `ui_gate` 的 `#39` 无关），只给 `--run` 时别的 workflow 找不到该编号会被算成「读不到」整体退 2，**一个纯用法错误长得跟网络故障一模一样**，故在入口直接拦下。**证据**（同一份 `#39` 数据）：`--run 39` 单独给 → rc=2「必须配 --workflow」；`--run 39 --workflow stable_check.yml --steps` → rc=3「平台侧，不是门禁判定」并逐个列出 6 个 job 的注解；T055 修好前同一份数据是 rc=1「门禁判定失败」。**当天闭环**：`#39`（`356c850`）`failure 15m4s`、`#40`（`2368ada`）`failure 15m3s`，两者 `--run N --workflow stable_check.yml` 复盘均判 **rc=3 平台侧**（6 job 全 `internal-server-error`，一个另带 `runner-not-acquired`+`capacity`）；`#41`（`be27f83`，本轮）`success` **rc=0 / 2m8s**、`#42`（`d444991`）`success 6m11s`、`#43`（`6e9e439`）`success 1m28s`——**连续三次绿**。两次 15 分钟的「失败」时长几乎相同，真跑起来只 1–6 分钟，说明那 15 分钟是平台抖动而非常性成本。**边界**：`--run` 只能在窗口内找（默认 25 次，更早的需放大 `--limit`）；它判的是**归因**，不改变「红在平台侧也不算绿」——`#40` 按 3 处理，`#41` 的 `success 2m8s` 才是那个绿；`#39`/`#40` 为何都 15 分钟才判死仍无答案（`Correlation ID` 只对 GitHub 支持有意义）。

- [x] T051 macOS arm64 的容量与 `Internal server error` 怎么处置（第三十一轮完成第三项；**①② 在 T064 被推翻——依据不成立**）：**③ 已做**——`ci_status.sh` 增加退出码 3「红在平台侧」，判定依据是「没有任何 step 级失败，且至少一个 job 的公开 annotation 命中 `Internal server error` / `was not acquired by Runner` / `capacity constraints`」；归因读不到单列 `unknown` 走退出码 2，不再把不可读判成红。#21 是第一个真实样本：`stable_check` 6 个 job 全 `internal-server-error`（一个还带 `runner-not-acquired` 与 `capacity`）判为平台侧，`pages-deploy · step Deploy` 判为门禁红，判定「1 个门禁失败」。原剩两个方向：① 把 `macos-latest` 换成 x86_64 标签（如 `macos-15-intel`）绕开 arm64 容量；② 保留 arm64 但把 macOS job 标成非阻塞并在 summary 里写清理由。**T064 重判了 #21/#39/#40/#55/#56 五个样本，全部是 6/6 个 job 一起 `Internal server error`（含 4 个 ubuntu job），五次都是 `server-all`——这个仓库至今没有一次真正的 runner 容量不足**。`check (macos-latest)` 只是恰好带了一个 `capacity` 注解，把那种形态读成「arm64 容量」才让 ①② 看起来有必要。结论：①② 不再执行（除非将来出现真的「部分 job 带 capacity」样本），处置改为分类器给出的 `server-all` 方向——等平台恢复后同一提交重跑。

- [x] T057 平台侧归因缺一个「红得反常吗」的参照，且差点据时长判红（第四十一轮完成）：先尝试把「`#39`/`#40` 的 15 分钟花在哪」取证——job 页的 `started`/`completed` 是 JS 渲染，静态 HTML 只有一个 `createdAt`（`#40` 的 job `153275203043` 为 `08:36:15Z`，run 为 `08:36:06Z`），run 页没有 `embeddedData`，**公开页面取证不了，继续标为不知道**。能读的是时长：把它与同 workflow 成功 run 的中位数并列，两簇看似干净——真红 `#34` 1m1s / `#30` 1m3s / `#29` 1m6s（0.6–0.7×），平台侧 `#27` 15m19s / `#39` 15m4s / `#40` 15m3s（9.6–9.8×），「阈值取 5 分钟」几乎要写进文档。**`#23` 5m44s（3.7×）是真红**，把这条路堵死：两簇分离是 25 个样本的巧合而非机制。**做法**：倍数只作旁证打印、末尾明写「旁证，不作判据」，判据仍是 step 级失败与 job 层注解；代码注释直接记下 `#23` 反例。**教训**：只看三个样本规律完美成立，拉到 25 个 run 反例自己跳出来——**小样本里成立的规律通常只是小样本的性质**。**边界**：「15 分钟花在哪」仍不知道（只有 step 全绿 + job 层注解 + 时长离群三条间接证据）；中位数只统计窗口内该 workflow 的 success run、跨 workflow 不通用；`#23` 的具体失败点未重读（T052 已查过 D55 现场）。

- [x] T058 G10 把「探测超时」写成「本地模型未启动」（第四十二轮完成）：`ollama list` 一直能列出 9 个模型（`qwen3:8b` 在），而该命令只有服务在线才列得出；可 G10 连续十几轮打印「本地模型未启动」并把 US-1/US-7 记跳过。真因是探测那一行 `Invoke-WebRequest ... -TimeoutSec 3`：实测该端点稳定 **2041–2061ms**（10s 阈值连测四次全部 200；2s/1s 阈值则超时），**3 秒只剩不到一秒余量**，而 G10 还要同时起 python 静态服务与无头 Edge，超支是常事。**这是同一族错误的第四次**：T031「读不到」判红、T055「没跑完」判红、T056「看不见」当不存在，这次是「没问到」说成「它没有」。**修**：超时 3s→10s、重试 3 次（间隔 500ms）、状态由布尔改三态 `online`/`probe_failed`/`forced_offline`、跳过理由按状态生成（`probe_failed` 明写「不能判定为「未启动」」）、新增 `APO_LLM_PROBE_URL` 以便不停 Ollama 就能复现探测失败。**取证**：正向（同一机器同一断言，只改阈值）→ `在线`、**通过 16/16、跳过 0**；负向（`APO_LLM_PROBE_URL=http://localhost:9/api/tags`）→ `探测失败（第 3 次失败：HttpRequestException（4110ms））`、14/16、跳过 2、理由如实、`rc=0`（既没被吞成通过也没被判红）。**顺带更正**：前两轮「边界」里写的「14/16 因本地模型不在线」归因错误，已就地改为指向 T058。**边界**：2041–2061ms 是这台机器的读数，10 秒是五倍余量而非普适真理；`APO_LLM_PROBE_URL` 是刻意的取证后门（可造失败，也可被用来凑 16/16），代价写明。

- [x] T059 桌面壳「真能开」只存在于记忆里（第四十三轮完成）：先核现状——`FR-027`/`SC-009` 的摘白早已由 T044/T045 的「显式验证器」形态闭环（`closed=38` 含验证器 2、`untested=0`、白名单空），本轮不必再动。真洞在：G13 的脚本头写着「一条 grep 换不来一次真实启动」并把此事交给 `scripts/proton/desktop_smoke.ps1`，而 G11 的判据只是「该脚本存在且含 `remote-debugging-port`」——**全仓库唯一能证明「窗口能开、首屏能读、IndexedDB 能恢复」的脚本从未被任何门禁驱动**，它要人先手动启动应用。这也解释了 `desktop/app` 长期「0 条用例」的另一半含义：不是没人写，是验收形态注定不是单元测试（32 行全是 Proton API 调用）。**做法**：新增 G14 `scripts/check_desktop_runtime.sh`——起（产物 + `--remote-debugging-port=9223` + `--disable-features=LocalNetworkAccessChecks`）、等（CDP 就绪，40s 上限）、探（`desktop_smoke.ps1 -Probe` 只读，不需 Ollama）、收（`trap` + `taskkill //T //F` 杀进程树）；端口已有人听时复用而不启动也不杀（`single_instance` 下新实例会交接参数后消失）。接进 `quality_gate.sh` 排在 G13 之后；无产物时 `EVIDENCE: cond=expected-absent` 如实缺席、不当通过，**不进 CI**。**取证**：`--selftest` 两条负向（产物缺失 → expected-absent；端口 1 上探针非零）；常态 `EVIDENCE: cond=verified`，首屏 `APO 编排台 | 任务 0 | 消息 3`、持久层 `注册表 2 项｜任务 3 条｜审计链 21 条`，跑完进程数归零。**顺带**：首次全量门禁红在 G12，6 处 `$var（` 全是本轮新写的，改 `${var}` 后归零——该缺陷在 Windows 的 bash 5 上永远复现不了，只有 macOS bash 3.2 暴露。**边界**：不证明「提交任务能跑出编排」（要 Ollama，仍属人工）；不重新打包，发现不了「改了源码忘了重打包」。

- [x] T060 「LLM：已接入」这句话在本机从来没真过（第四十四轮完成）：起因是给 T059 的边界找证据，去跑 `desktop_smoke.ps1 -Task`，连错三次、每次错在不同层。**D57**：G14 报 verified，而它验的 `apo.exe` 是 12/14 的、`dist/main.js` 是 12/16 的——上一轮写的边界②当场成真，门禁照样绿。**D58**：一次真跑完 `任务已受理` + `任务完成：task-5` 的编排被脚本判 `exit 3` 能力缺口，因为终态判据用的是**整页 innerText**，上一轮那条缺口消息还在消息流里。**D59**：改成「整页最后一个非空行当锚点」后，锚点落在**侧栏**，240s 报「本轮没有任何新增消息」——顺序是 头部→消息流→输入区→侧栏。**D60（真产品缺陷）**：桌面壳每一次 LLM 请求都失败，启动提示却写「已接入本地 Ollama」。取证：无 Origin 头的 GET 是 405（服务活着）；页面内 fetch 是 `TypeError: Failed to fetch`；`OPTIONS Origin=https://proton.localhost` → **403 无任何 ACAO**，`Origin=http://localhost:3000` → **204 + 全套 CORS 头**；页面探针 `__apoNetProbe=2, retries=2`。即**探针没撒谎，撒谎的是「已接入」**——`enable_llm` 返回真只代表配置可用。**修**：① G14 比 mtime，产物落后源码即判红并打印第一个更新的文件；② 终态只看本轮新增消息，按 `.apo-line` 条数基线切片；③ 启动文案改「已配置 / 可达性在首次请求时判定」；④ 新增 `UiMsg::LlmDowngrade`，把失败原因 + 端点 + 页面起源一起上屏（回调参数此前叫 `_reason`，拿到就丢）。**取证**：`--selftest` 三条负向 + 一条反向对照；真实文件上调快 mtime 验红 `cond=stale-artifact rc=1`（已恢复）；`--deep` → `EVIDENCE: cond=verified+deep`、`编排闭环：桌面端完成一次任务编排`、并如实注明「LLM 未参与本轮」。**D61（同一轮被自己抓的第三个）**：改完 LLM 文案后全量门禁末尾仍打印「全部质量门禁通过」，而 G10 那行是 `通过 15 / 16`——`US-7` 断言还在匹配旧措辞「已接入本地 Ollama」。G10 默认不阻断（`UI_GATE_ENFORCE=0`），于是「15/16」与「全绿」能同时成立；断言改为认三档措辞后单跑 `--ui-only` 复核回 16/16。另外两处顺序错误也记在案：`moon fmt` 重写 mbt 会让 mtime 变新 → 必须先 fmt 再打包（G14 自己抓到了这条）；后台跑门禁时编辑该脚本会让 bash 偏移错位、整份日志作废。**边界**：LLM 仍不通——放行起源是 Ollama 侧环境配置（`OLLAMA_ORIGINS`），应用侧改不了，关浏览器安全换连通性不做；deep 会真往持久层落一条任务（`DESKTOP_DEEP=0` 可退回只读）；切片依赖 `.apo-line` 这个 class，改类名会静默退化成超时。

- [x] T061 「应用侧改不了」这句断言，验完发现墙后面还有一道门（第四十五轮完成）：上一轮边界写着「放行起源是 Ollama 侧环境配置，应用侧改不了」，那是**断言**，没验过。**第一步**把它做成硬证据：新建 `scripts/proton/llm_origin_check.ps1`（三态 allowed/blocked/unreachable → exit 0/3/4；`-Verify` 自起临时实例做对照后零残留）。取证：主实例 11434 + `Origin: https://proton.localhost` → OPTIONS **403 无 ACAO**；临时实例 11435（放行）→ **204 + ACAO**；页面内 `fetch` 11434 → `TypeError: Failed to fetch`，11435 → `status=200`（27ms）；页面内真 POST（qwen3:0.6b）→ `status=200`、22588ms、`content=通路畅通.`。**第二步**拆掉这堵墙，门禁开始撒谎：`--deep` 报「LLM 未参与本轮」，而同一份日志里写着「LLM 解析：本地 Ollama（qwen3:8b）」——**qwen3:8b 真的解析了 task-23**（拓扑 `|>` 与参与方都来自模型）。**D62**：判据是「出现降级告警 = 没参与」，把「一条失败 + 一条成功」压成一句，与 D58/D59 同族。**D63**：判据被复制成三份（ps1 / G14 sh / quality_gate sh），改一处不改其余就会互相矛盾。**D64**：用户级 `setx OLLAMA_ORIGINS` 成功后，从托盘重启 Ollama **仍是 blocked**——`setx` 写注册表用户变量，对**已登录会话无效**，explorer 的环境是登录时快照。**D65**：`-Fix` 结论打完了终端 3 分钟不返回，看着像卡死——`Start-Process` 起的 serve 继承调用方 stdout/stderr 句柄而 serve 永不退出，调用方等不到 EOF；`cmd /c start /b` 同样挂，改走 WMI `Win32_Process::Create` 后 **14s** 返回。**修**：① 判据只留在 smoke，sh 与 quality_gate 只搬运结论词；② smoke 三态、**先认成功证据**（抓到 `LLM 解析：` 就报已参与并打印来源，失败只作「同轮混合」附注）；③ `llm_origin_check.ps1` 加 `-Fix`（停 ollama/app → 以显式环境重启 → 复检）；④ 接进 G14 深验段，blocked 时打印修复命令；⑤ selftest 加到四条负向（新增「连不上 ≠ 不放行」）。**取证**：`--selftest` 四条负向 + 两条对照全过；`-Fix` rc=0、14s、复检 allowed；`--deep` → `EVIDENCE: cond=verified+deep`、`✓ LLM 参与本轮解析：本地 Ollama（qwen3:8b）`；全量门禁 rc=0、G10 16/16、`✓ 桌面壳真实启动 + 一次编排（LLM 真参与：本地 Ollama（qwen3:8b））`——**T028 挂了三十多轮的「LLM 参与编排」首次由门禁自己证明**。**边界**：只证明「通路打开时任务会交给模型且采用其解析结果」，模型质量/超时策略/失败请求重试都没做；「参与」与「降级」可同轮并存，报的是「参与了但有失败」不是「这次全对」；`-Fix` 会重启 Ollama 中断推理，只在显式 `-Fix` 时动；`setx` 那条路没证成可用，文档推荐 `-Fix`；改过用户环境变量 `OLLAMA_ORIGINS`（撤销方式记在 quality-log 第四十五轮边界⑤）；`desktop/app` 仍 0 条单元测试。

- [x] T062 「慢」被报成了「坏」（第四十六轮完成）：上一轮边界留着「参与和降级可同轮并存」，这一轮去查那条降级降的是什么。**先量地基**：`qwen3:0.6b` 1.1GB `100% GPU` 冷启动 13.9s；`qwen3:8b` 6.0GB `31%/69% CPU/GPU` 冷启动 **187s**（6.0GB 装不进显存，31% 溢出到 CPU）。而默认模型就是 `qwen3:8b`，预取超时 **12s**。**D66**：冷启动时先报「LLM 请求失败，本条任务按规则解析」，随后同一任务又显示「（LLM 解析：本地 Ollama（qwen3:8b））」——预取超时被当成「不可用」，而超时后引擎本就会用同步通道再试一次且成功；把「慢」报成「坏」，人就去查网络和 CORS。**D67**：改完文案 smoke 仍打印「同轮另有请求失败后降级」——判据 grep「降级」二字，而新文案写着「不是降级」，关键词判据把否定句也算命中。**D68**：第一次改完慢提示压根没出现——`abort()` 让 promise 先 reject，`catch` 拿到 `AbortError` 走 `String(e)`，「预取超时」只有守卫定时器才产生、永远慢一步。**修**：① 超时 12s → 30s（只为覆盖全 GPU 小模型的 13.9s，8B 给多长都不该等）；② 超时 → 新增 `UiMsg::LlmSlow`，以**系统角色**（不是告警色）上屏「没有在 30 秒内返回，改走同步通道继续等（**不是降级**）」+ 真因 + 下一步（换 `qwen3:0.6b` / `ollama run <模型>` 预热）；③ 只有 HTTP 4xx/5xx 与网络错才走降级文案；④ smoke 判据改认降级文案专属句「本条任务按规则解析」；⑤ js 侧加 `timedOut` 标志归一 reason；⑥ `PrefetchPlan` 带 `model`（预热命令要模型名，不是展示文案）。**取证**（`ollama stop qwen3:8b` 制造真冷启动）：`--deep` rc=0、`✓ LLM 参与本轮解析：本地 Ollama（qwen3:8b）`；同轮页面消息为 `[系统]本地模型没有在 30 秒内返回…（不是降级）。` + `任务已受理…（LLM 解析：本地 Ollama（qwen3:8b））`——**先说「慢」，结果照样来自模型**，不是「先说坏了再偷偷好了」。**新增 3 条用例**（`shell/app/llm_notice_wbtest.mbt`，本包首例，js 257→260）：慢提示必须含「不是降级」、**不得**含 `OLLAMA_ORIGINS`/`Failed to fetch`、必须带模型名与等待秒数；降级提示必须指白名单且不复用「不是降级」。**边界**：8B 依然慢（187s）且没改默认模型（产品决策不是缺陷修法）；30s 是实测保守值不是自适应；**同步通道仍无超时**，8B 冷启动时界面冻结约三分钟，根治要等引擎支持异步适配器；三条用例只覆盖措辞不覆盖「超时真的发生」。

- [x] T063 把「冻结三分钟」换成「看得见的三分钟」（第四十七轮完成）：上一轮边界③说「同步通道没超时，8B 冷启动界面冻结约三分钟」。**机理**：预取异步（界面活着）→ 一旦超时装配层发 `TaskReady` → 引擎用**同步 XHR** 再请求一次，而同步 XHR 按规范不吃 `xhr.timeout`，那 187 秒全落在主线程上。**D69**：8B 冷启动界面冻结约 187s，点任何东西都没反应——预取超时 30s 后转同步硬等。**D70**：把等待拉到 240s 又变成「点完三分钟没有任何反馈」，和卡死在用户眼里一样——长等待没有进度就没有语义。**D71**：进度每 15s 一条，240s 会堆 16 条，把真正的编排消息挤出屏幕。**修**：① 预取超时 30s → **240s**（覆盖实测 187s），把「等」留在异步阶段；② `fetch_post_json_async` 加 `on_tick(elapsed_sec)` 每 15 秒报一次，新 `UiMsg::LlmWaiting` 以系统角色上屏「仍在等…已等 N 秒（界面可用，可以继续操作）」；③ `replace_last_waiting` **只替换自己写的上一条**（按「仍在等 」前缀认，不按位置），别人的消息一条不动；④ 三档文案（<30s 加载到显存 / <90s 仍在生成 / ≥90s 指 `ollama ps` 的 PROCESSOR 列）；⑤ `--deep` 默认超时 240s → 420s（「等 187s 才成功」现在是正常路径，门禁不该判成超时）。**取证**（`ollama stop qwen3:8b` 制造真冷启动）：`--deep` rc=0、`✓ LLM 参与本轮解析：本地 Ollama（qwen3:8b）`；同轮页面消息只有一条 `[系统]仍在等 本地 Ollama（qwen3:8b）：已等 150 秒（界面可用，可以继续操作）。`，随后直接是 `任务已受理…（LLM 解析：本地 Ollama（qwen3:8b））`——15/30/…/150 十条进度只留最后一条说明替换真的在工作，且本轮**没有**「同轮混合」「不是降级」结论，说明全程没进同步通道、**那 150 秒界面是活的**。**新增 7 条用例**（js 260→267）：`shell/app/llm_notice_wbtest.mbt` +4（进度带秒数与「界面可用」、不得含「降级」「失败」、三档真的变化、进度与结论不互相冒充）；`shell/ui/waiting_wbtest.mbt` +4（首条追加、次条替换不新增、别人的消息不动、夹在中间不越界）。**边界**：只是把等待挪到能动的地方，**没把等待消掉**（8B 冷启动仍 187s）；超过 240s 仍会转同步并冻结、那时 `LlmSlow` 如实说；进度每 15 秒不是实时、也没有加载百分比（非流式接口不提供）；`on_tick` 只在真机验证过，CI 不跑桌面壳、这条链路自动化覆盖仍是零。

- [x] T064 「平台侧」一句话掩盖了两种相反的处置（第四十八轮完成）：T063 推上去后 `stable_check` 连红两次（`#55` 47cb8b6、`#56` 0694d78，都是 `failure 15m 3s`）。第一次的判断是「arm64 又拿不到机器了」。第二次把 **job 名**打出来才发现 6 个 job 全挂：`escape-rate (outer loop)` / `requirement-trace (three-point alignment)` / `coverage`（三个都是 `ubuntu-latest`）+ `check (ubuntu-latest)` / `check (windows-latest)` / `check (macos-latest)`。4 个 ubuntu job 一起挂，那不叫 macOS 容量。**D72**：退出码 3 只有一句「平台侧」，把「整 run 全挂」与「一台机器没给到」混成一句——判定只看「有没有 step 失败 + 有没有平台注解」，**没看带注解的 job 占 run 的多少**。**D73**：归因里 6 行全是 `job 153496344952` 这种数字 id，而「挂在哪台机器上」正是唯一能区分这两者的线索；job 名不在 job 页（`<title>` 只有提交信息），得从 run 页卡片配。**修**：① `classify_infra(notes, total)` 拆三种——`server-all`（带注解 job ≥ 总数且有 `internal-server-error`）/ `capacity`（部分 job 带 `capacity` 或 `runner-not-acquired`）/ `server-part`（部分 job 服务端错误），每种配一句处置方向；② job 名两路正则从 run 页配（非矩阵靠 `data-job-id` 卡片、矩阵靠 step 链接里的 `<strong>check (ubuntu-latest)</strong>`，只抓一路时实测 3 个配到 3 个配不到）；③ 新增 `--selftest` 6 条并挂成 **G15**（纯本地、不联网、不依赖 Actions 当时状态）；④ `-h` 的固定行号改成 `sed -n '2,/^set -euo/p'`。**取证**：`--run 56` → `平台侧 · 服务端故障（整 run：6/6 个 job 都报 Internal server error）` + `处置方向：等平台恢复后用同一提交重跑；与 runner 标签、矩阵无关` + 六个 job 名逐个列出；`--run 40`/`--run 39` 同形。**五个样本（#21/#39/#40/#55/#56）全部 `server-all`**——顺带推翻 T051 的 ①②（换标签 / 降级 macOS job 一直没依据）。**边界**：`capacity` 与 `server-part` 没有真实样本、只有 fixture；不解释平台为什么坏；GitHub 改版会让 job 名正则失效（失效退回 job id，**不会把红判成绿**，`server-all` 靠注解计数不靠名字）；`#23`/`#27`/`#21` 已滑出默认 25 次窗口，找不到时如实走 rc=2；本轮远端仍未绿（`#55`/`#56` rc=3，`pages-deploy`/`ui_gate` success），要等平台恢复重跑。
- [x] T065 超时之后不要再进那扇会冻住人的门（第四十九轮完成）：消掉 T063 边界②「超过 240s 仍会转同步通道并冻结」。**方向先修正**：给同步 XHR 加超时按规范无效（`xhr.timeout` 同步模式被忽略），所以不是让同步通道学会超时，而是**别让它进去**——T062 时超时是 12s/30s，「超时后再试一次」合理；现在超时 240s 已宽于实测最慢冷启动 187s，再超时就不该再拿主线程赌。**D74**：超时的语义是「这条别再等」，实现却是「换条路再等一遍」（`TaskReady` → 引擎同步 XHR → 187s 全砸主线程）。**D75**：负向版量到 `4846ms` 主线程被占住，探针却报「本轮验不到」`rc=3`——判据顺序写反，先判「有没有抓到超时专属文案」，文案没抓到就落进缺席分支，**硬读数被软文案否决**。**D76**：恢复代码重新打包后复测仍报 `3541ms`、与预期相反，查了很久引擎——打包时 `apo.exe` 还在跑，`rename` 旧目录 `Access is denied`（rc=1），错误行被 `Select-Object -Last 2` 挤掉、`$LASTEXITCODE` 又被后一条命令覆盖，**跑的是上一版产物**。**D77**：给打包加「进程占用就先报错」的保护，首次实现静默失效——git-bash 把 `tasklist /FI` 的 `/FI` 当路径转成 `C:/Program Files/Git/FI`。**D78**：`skip` 文案写「1500ms 内」而探针用 500ms。**修**：① `Engine` 加 `mut skip_sync_llm_for` + `pub fn Engine::skip_sync_llm_for(self, task_text)`，`run_task_text` 的 `_ =>` 分支前置判断，命中就 `rule_breakdown` 且 `used_llm=false`、根本不调 `self.llm`；② 装配层超时分支先标记再发 `TaskReady`，文案改「本条任务按规则解析（**不是降级**）」+ 不再承诺同步等待 + 「再提交一次通常几秒内有结果」；③ 新增 `?llm_timeout=<ms>` 诊断开关（`@js.query_int`，与 `?hb=`、`?demo=` 同族，只改数字）把「超过 240s」压缩成几十秒可取证；④ `desktop_smoke.ps1 -TimeoutProbe`：CDP 注入 `?llm_timeout=500` → 提交 → 每 300ms 新建连接测 `Runtime.evaluate` 往返，**先判 `worst -ge 3000` 再判文案**，三态 0/1/3；⑤ `Assert-FreshArtifact`：跑探针前比 `apo.exe` 与 `shell/app|js|ui` 的 mtime，旧了 `exit 4`；⑥ `package.sh --release` 占用前置检查（`tasklist | grep -qi '^apo\.exe'` → `exit 5`，不传 `/FI`）；⑦ `check_desktop_runtime.sh` 增「超时路径」段 + `exit 4` 判红分支。**取证**：正向（新产物 + HTTP `keep_alive:0` 卸载模型）`worst=14ms samples=3` `sawTimeout=是` `rc=0`，页面写「（LLM 在限时内没有返回，本条任务按规则解析）」；负向（注释掉 `skip_sync_llm_for` 调用）`最慢往返 3528ms`「主线程被占住了 3528ms——同步通道还在参与」`rc=1`；缺席（模型热）`rc=3` 如实报缺席；产物旧（mtime 改到 2020 年）`rc=4`；占用（起壳后打包）`rc=5`。**全量门禁 rc=0**：native/wasm/wasm-gc **247**、js **270**、覆盖率 **93.1%**、G10 16/16、G14 deep 含 `TIMEOUT_PROBE: ok worst=15ms samples=3`、G15 6 条。**边界**：① 只切断「超时之后」这条路，`SyncTransport` 仍在（预取失败/未预取仍用同步 XHR），真正异步化需引擎侧支持；② `skip_sync_llm_for` 按 `task_text` 精确匹配、不是按任务 id，同文本并发任务会互相影响（语料里没有，未实证）；③ 探针是测量，模型比 500ms 快就 `rc=3` 缺席（G14 里可能 skip），为不产生副作用不由门禁卸载模型；④ 3000ms 阈值是经验线（正常 13–15ms vs 冻结 3528–4846ms，差两个量级）；⑤ 仅覆盖 Windows 桌面壳，CI 不跑桌面壳，这条链路在 CI 上仍零自动化覆盖。
- [x] T066 让「不该发生」变成读数，而不是承诺（第五十轮完成）：收窄 T065 边界①（`SyncTransport` 仍在：预取失败、未预取时仍用同步 XHR）。**先数清还剩几条路**：预取成功→槽位（不碰同步）、预取超时→T065 已拦，只剩**预取确定失败**（HTTP 4xx/5xx、网络错）——装配层只打一句降级文案就照旧发 `TaskReady`，引擎于是拿同步 XHR 再问一遍，几乎必然同样失败，但那次仍压在主线程。**D79**：「失败就交给引擎」等于「失败就进主线程」——把降级当成一句文案，没当成一次路径选择。**D80**（本轮真正的收获）：T065 的判据只有「往返耗时 > 3000ms」一条，而 500ms 窗口里的同步调用可能**很快**返回（连不上就是连不上），耗时判据测不到「进去过」——**用「有没有卡」推断「有没有进」，在快失败时必然漏判**，判据选错了维度（界面冻住是用过同步通道的后果，不是它的定义）。**修**：① `Engine` 加 `mut sync_llm_calls : Int` + `pub fn Engine::sync_llm_calls(self)`，计数放在**调用 `self.llm` 之前**（调用抛不抛、返回什么都不影响「被用过一次」）；② 预取失败分支也调 `skip_sync_llm_for(text)`（与超时同一处置），界面路径上不再有任何一处进同步通道；③ 装配层在 `TaskReady` 里比前后计数，增加了就 `@js.prefetch_stat("sync")`（页面 sessionStorage 的 `apoPrefetchStat`）；④ `-TimeoutProbe` 增 `Get-SyncCount`：提交前记基线、结束后取**差值**（sessionStorage 在一场会话里累积，绝对值会被上一次污染），差 > 0 即 `rc=1`，并把 `sync=N` 写进 `TIMEOUT_PROBE: ok` 行。**取证**：正向（卸载模型）`最慢往返 7ms…同步通道 0 次` → `TIMEOUT_PROBE: ok worst=7ms samples=3 sync=0` rc=0；负向（注释掉超时分支的 skip）`最慢往返 6152ms…同步通道 1 次` →「主线程被占住了 6152ms」rc=1——负向同时给出两种读数且方向一致，比 T065 只靠耗时更结实。**新增 2 条用例**（native 82→84）：预取命中/跳过标记都为 0；无预取无标记 = 1（反例，没有它这个计数可能是个永远为 0 的装饰）。**全量门禁 rc=0**：native/wasm/wasm-gc **249**、js **272**、覆盖率 **93.1%**、G10 16/16、G14 deep 含 `sync=0`。**边界**：① 界面路径不用同步通道了，但 `SyncTransport` 仍在——非界面入口（删除后重建、协同轮次里的收敛判断）仍可能走到引擎同步解析，**没逐条排查**；② 计数不区分任务、不记耗时，只回答「有没有进去」；③ 探针依赖 sessionStorage，清掉即视为 0；④ 预取失败不再重试，一次抖动就按规则解析（有意取舍：宁可快而诚实），将来若做异步重试要同步改这条处置；⑤ 仅覆盖 Windows 桌面壳，CI 零覆盖。
- [x] T067 计数器漏了一个出口，等于给了它一道后门（第五十一轮完成）：查 T066 边界①（非界面入口没逐条排查）。**排查结果：引擎里有两处同步 LLM 调用**——`engine.mbt` 的 `run_task_text`（任务解析，记了）与 `execution.mbt` 的 `execute_discussion`（协同收敛判断 `llm_converged`，**没记**）。**D81**：于是「界面路径 sync=0」只证明了任务解析没进同步通道，协同轮次里每一次收敛判断仍可能是同步 XHR 而计数照旧是 0——**读数漏一个出口，等于给「不该发生」开了一道后门**，门禁越绿越没人去查那条没被记的路。**D82**：为这件事新写的静态门禁第一版用 `grep -q sync_llm_calls` 判「有没有记账」，负向取证把记账行**注释掉**它照样通过——注释里也含这个词（D67 老病复发）。**修**：① `execution.mbt` 先记账再调用；② 新增 `scripts/check_sync_llm_paths.sh` 挂成 **G16**：扫 `core/engine/*.mbt`（跳过 `*_test/_wbtest`），每个 `match self.llm {` 之后 6 行内必须出现**行首赋值** `self.sync_llm_calls = …`；判据挂在**必然出现的形状**上而不是函数名（新增调用点的人不会记得改门禁，但一定会写这个 match）；`total = 0` 判红（「扫不到」不是「没问题」，是扫描失效）；`--selftest` 三条（记账通过 1/0、未记账被抓 1/1、无调用点 0/0）；③ G16 进 `quality_gate.sh`（自检 + 主检各一条）。**取证**：主检 `✓ 引擎里 2 处同步 LLM 调用全部记账` rc=0；负向（注释 execution 的记账行）`UNACCOUNTED core/engine/execution.mbt:467` + `✗ 1/2 处…没有记进` rc=1——**第一版判据在同一个负向里放行了**，这条负向是本轮最重要的产物，没有它 G16 会是一道永远绿的假门禁。**边界**：① 第二处记账目前只有**静态门禁**保证写法正确，没有运行时用例证明它在真实讨论轮次里真的 `+1`（构造要注册多 Agent 并跑到轮次上限，成本高于本轮收益）；② G16 是**形状判据**，改写成 `if self.llm is Some(...)` 会扫不到（`total` 变化会暴露但需人看读数），语义判据要 AST、本仓库无工具链；③ 6 行窗口是经验值，写法更啰嗦会误报，那时改窗口而不是删门禁；④ `sync_llm_calls` 仍是引擎级累计计数：不区分任务、不记耗时、不记哪一处加的。
- [x] T068 抑制只顶了一次，冻结就从解析挪到了讨论（第五十二轮完成）：先补 T067 边界①（第二处记账只有静态门禁、没有运行时证据），补的过程中撞到更实的缺口。**第一半（补证据）**：新增 `sync_llm_calls_counts_discussion_convergence`——注册 `a-1`/`a-2` 两个「评审方案」能力 Agent，预取命中把任务解析摘出同步通道，`submit("评审方案")` 走 CrossCheck/自由研讨，断言 `mock.parse_calls() == 0` 且 `sync_llm_calls() >= 1`；负向（注释 `execution.mbt` 的记账行）在 `prefetch_test.mbt:226` 断言失败（85 total / 84 passed / 1 failed，rc=2）。「第二处确实会 +1」从推理变成读数。**D84（本轮主体）**：`skip_sync_llm_for` 是**一次性指令**（`run_task_text` 读到就当场清空），但一条任务的执行链不止解析这一下——规则解析下「评审/研讨/校验」照样给 `CrossCheck`，研讨组仍会建起来，而轮次中间的收敛判断（`execute_discussion` 的 `llm_converged`）**又是一次同步 XHR**。于是超时路径的实际效果是：解析按规则走了、文案也写了「按规则解析（不是降级）」，然后界面在讨论轮次里**再冻一次**——抑制等于只顶了一次，冻结没消掉，只是从解析挪到了讨论；T065/T066 的 `-TimeoutProbe` 提交的是单 Agent 任务，压根进不了研讨，所以看不出来。**D85**：这条用例一开始想塞进上一条（同一测试里同时断言「有抑制→0」「无抑制→≥1」），后来分开写——**一个行为一条用例**；合在一起时负向只红一次，分不清是记账丢了还是抑制失效，分开后两条负向各自指向一行代码（记账行 / `if` 条件）。**修**：① `Engine` 新增 `mut llm_suppressed_for : String`（记当前被抑制的任务文本），与 `skip_sync_llm_for` 分工明确——后者是装配层下达的**待消费指令**，前者是**已生效状态**；② `run_task_text` 改成薄壳：`run_task_text_inner(text)` 跑完主体后清空 `llm_suppressed_for`（主体有受理/高风险挂起/边界拒绝多个返回点，逐个清理必漏），抑制因此覆盖「解析 → 组队 → 研讨 → 汇总」整段；③ `execute_discussion` 的收敛判断先看 `llm_suppressed_for`，非空就 `None`，退回会话自身收敛规则（保守基线，SC-008「不中断研讨」语义不变）。**取证**：`moon test core/engine` 86/86；负向一（注释记账行）`sync_llm_calls_counts_discussion_convergence` 失败；负向二（把研讨侧抑制条件改成 `if false`）`skip_sync_llm_also_suppresses_discussion_verdict` 失败于 `prefetch_test.mbt:260` 的 `1 != 0`——**一次**多余的同步调用，正好发生在该被抑制的时候；恢复后复跑 86/86、G16 仍报「2 处同步 LLM 调用全部记账」。**边界**：① 抑制期间研讨只能靠会话自身启发式判收敛（两轮以上且末轮无「异议」关键词），与「LLM 判未收敛不阻断」语义一致，但超时路径的研讨可能比正常路径多跑或少跑一轮，语义没坏、体验有别；② `llm_suppressed_for` 按任务文本匹配（与 `skip_sync_llm_for` 同口径），引擎单线程、一条任务跑完才收尾，不会串，但这是**调用时序**的保证、不是类型层面的；③ `-TimeoutProbe` 仍只覆盖「单 Agent 任务解析」这条路径，**研讨路径没有桌面壳级探针**（要验它得先注册两个 Agent 再提交评审任务），本轮证据到「引擎层计数为 0」为止，没到「界面上真的没卡」；④ 抑制是「本任务期间一律不问模型」，不是「这次超时就这次不问」——若用户立刻重提同一条任务，新任务会重新尝试 LLM（收尾已清空状态），有意如此，抑制不跨任务记忆。
- [x] T069 把「研讨不冻」也变成界面级读数（第五十三轮完成）：补 T068 边界③（研讨路径没有桌面壳级探针）——而 T068 修掉的缺陷正好长在这条没被覆盖的路上。**做法**：`desktop_smoke.ps1` 新增 `-CollabProbe`——注入 `?llm_timeout=500`（复用 T065 诊断开关）→ `/unload a-1`、`/unload a-2` → `/register` 两个「评审方案」能力 Agent → 提交「评审方案」（规则解析给 `CrossCheck`）→ 协同组建 `g-*` → 每 300ms 新建 CDP 连接量一次往返，同时从 `.apo-line` 增量里读抑制文案、**研讨痕迹**（`协同组已建立`/`【a-1】`）、任务完成；判据顺序：`worst >= 3000` 红 → 无抑制文案缺席 → **没进研讨缺席** → 「LLM 解析：」红 → `sync` 差 > 0 红。**D86**：探针第一版没加 unload，第二次跑撞 `DuplicateRegistration`，页面随后报「以下能力暂无在线 Agent：评审方案，请注册对应能力的 Agent」——而 `/list` 明明列着这两个 Agent 且能力就是 `[评审方案]`；恢复回来的 Agent 心跳过期被判离线（对的），但文案把「没这个能力」和「有这个能力但不在线」写成一句，用户照提示去注册必然再撞 Duplicate；对探针更要紧的是：**缺席原因必须只对被测的那件事成立**。**D87**：`-CollabProbe` 第一次跑根本没进探针——`$Task` 为空先落进只读分支 `exit 0`；**新开关加进「按输入分派」的脚本，分支顺序本身就是判据**（先判有没有活，再判干哪条）。**D88**：负向打包第一次 rc=1，输出被 `Select-Object -Last 2` 裁成 `sign: no / notarize: no`，错误行在中间被裁掉（D76 同一类病复发），改成 `Tee-Object` 落盘再 grep。**取证**：正向 `COLLAB_PROBE: ok worst=4ms samples=3 sync=0 collab=yes done=1`，研讨痕迹 `协同组已建立：g-4（成员 a-1,a-2，策略 自动发言）`；负向（`execute_discussion` 抑制改 `if false` + 重打包）`最慢往返 4194ms；进过研讨：是；同步通道 1 次` → rc=1「研讨阶段主线程被占住了 4194ms」——两种读数方向一致，且不能用「压根没进研讨」辩解。**接进门禁**：`check_desktop_runtime.sh --deep` 增「研讨路径」段（`_build/desktop_collab_probe.log`，rc 0/3/4/1 四分支），`EVIDENCE` 增第三条；全量门禁 rc=0（251/251、js 274、覆盖率 93.2%、G10 16/16、G14 deep 含 `TIMEOUT_PROBE ok worst=6ms sync=0` 与 `COLLAB_PROBE ok worst=4ms sync=0 collab=yes`、G16 2 处记账）。**边界**：① 探针会 unload/register 两个 Agent 并落一条任务（deep 本来就写），**注册表里固定多出两个评审员 Agent**，要清就 `/unload`；② 验的是「抑制生效后研讨不冻」，不是「LLM 收敛判断正常工作时的性能」；③ 500ms 超时保证抑制必然生效，有意如此；④ 规则适配器关键词改了，探针退化成缺席而不是假绿（`sawCollab` 的用处）；⑤ D86 的产品文案缺陷本轮只登记未修（要动编排边界文案 + 用例）；⑥ 仍只覆盖 Windows 桌面壳，CI 零覆盖。
- [x] T070 一句文案把人送进了一条必然失败的路（第五十四轮完成，修 D86）：上一轮登记未修——探针第二次跑撞 `DuplicateRegistration`，页面却报「以下能力暂无在线 Agent：评审方案，**请注册对应能力的 Agent**」，而 `/list` 里那两个 Agent 就在、能力就是 `[评审方案]`。本轮先在真实场景复现：重打包重启壳，注册表恢复 4 项、`/status` 报「在线 2｜离线 2」，提交「评审方案」→ 恢复回来的 `a-1`/`a-2` 心跳过期被判离线（对的），提示语却把人指向「再注册」，照做必然撞重复注册——**一句文案盖了两种状态，两种状态的修法完全相反**（没这个能力 → 去注册；有这个能力但不在线 → 看状态、接回来）。**修法**：① `registry` 新增 `find_offline_by_capability`，**不改组队口径**（`find_by_capability` 仍只返回在线），只给文案提供「离线侧有没有人」这个事实；② `orchestration` 新增 `boundary_message_with_offline(outcome, offline)`，`offline` 为空时原样返回旧文案（不回归），非空时改成「能力「X」已有 N 个 Agent 注册但都不在线（a-1、a-2）——心跳超时即判离线，不代表能力缺失；先 /list 看状态，要重新接入请先 /unload 再 /register（直接 /register 会撞重复注册）」；③ `engine` 新增私有 `boundary_text`——判定放在引擎而不是 orchestration，**只有引擎拿得到注册表**，orchestration 只知道「组不出队」；`other =>` 分支改成块（MoonBit 不允许 match 分支直接写 let），三处文案统一为 `bmsg`。**D89（本轮观察，不是缺陷）**：本想去界面验「确实没这个能力」的旧文案，提交「翻译文档」却被受理并跑出三个任务——能力匹配是「任一标签相交」、示例团队标签很宽，所以**能力缺口提示在真实使用里几乎只在「已注册但离线」时出现**，恰好是那句话最常被踩到的位置。**取证**：`moon test core/engine` 87/87；负向（`boundary_text` 的离线名单换成 `[]`）`capability_gap_says_registered_but_offline` 失败于 `engine_test.mbt:378` rc=2；界面层重启后提交「评审方案」显示新文案（见 quality-log 第五十四轮）。**边界**：① 文案写死「心跳超时即判离线」的因果，若将来做「恢复时自动上线」要改判定而不是文案；② `find_offline_by_capability` 只认 `Offline` 不认 `Revoked`（吊销是主动处置），这条区分只在注释里没钉用例；③ `missing` 任一能力与某离线 Agent 任一标签相交即算「离线侧有人」，N 的口径是「具备其中任一能力」；④ 这条路径仍无桌面壳级自动化（造「注册但离线」状态的成本与 `-CollabProbe` 相当），用人工复现 + 引擎用例代替。

- [x] T049 的历史决策记录（第三十七轮按方向 ② 完成，原条目保留以便追溯三个方向的取舍）：`desktop/app` 曾是全模块唯一 import `moonbit-community/proton` 的包，于是任何「整模块 native 编译」都要 CEF；且**即使按包排除它，proton 的 prebuild 仍要求 gtk+-3.0/x11**（T048 的根因 C），所以「装 CEF 就够了」是错的判断。三个方向：① 保持现状；② 把 `desktop/app` 摘出模块默认编译面（**已选**，代价是打包链路跟着改，实测只需改 `proton.project.json` 的 `backend` 两行）；③ 给 CI 装 CEF + gtk + x11（体积与许可成本高，且与「核心库不该依赖 GUI 开发库」相反，**否决**）。

---

## 📊 Dependency Graph

```mermaid
graph TD
    T001[T001 moon.mod+moon.pkg] --> T002[T002 CI 骨架]
    T001 --> T003[T003 core/types]
    T001 --> T004[T004 core/crypto]
    T001 --> T005[T005 shell/js 绑定]
    T003 --> T006[T006 core/messaging]
    T004 --> T006
    T003 --> T007[T007 core/registry US2]
    T004 --> T007
    T006 --> T007
    T007 --> T008[T008 凭证初始化 US2]
    T003 --> T009[T009 core/task US1]
    T007 --> T010[T010 core/collab US1]
    T009 --> T010
    T010 --> T011[T011 主编排 US1]
    T007 --> T011
    T011 --> T012[T012 边界与嵌套 US1]
    T008 --> T013[T013 凭证生命周期 US5]
    T004 --> T014[T014 套件策略 US5]
    T006 --> T015[T015 安全集成测试 US5]
    T013 --> T015
    T009 --> T016[T016 引擎+命令解析 US3]
    T011 --> T016
    T016 --> T017[T017 查询与任务操作 US3]
    T010 --> T018[T018 升级链路 US4]
    T016 --> T019[T019 人工操作闭环 US4]
    T018 --> T019
    T004 --> T020[T020 审计链 US6]
    T016 --> T020
    T005 --> T021[T021 持久化集成 US6]
    T020 --> T021
    T003 --> T022[T022 LlmAdapter US7]
    T005 --> T022
    T022 --> T023[T023 LLM 接编排 US7]
    T011 --> T023
    T007 --> T024[T024 示例 Agent US8]
    T011 --> T024
    T016 --> T025[T025 rabbita 前端 US9]
    T025 --> T026[T026 装配入口 US9]
    T021 --> T026
    T002 --> T027[T027 Pages 部署链 US9]
    T026 --> T027
    T026 --> T028[T028 proton 打包 US9]
    T024 --> T029[T029 fmt+info 收口]
    T028 --> T029
    T029 --> T030[T030 Edge Cases 加固]
    T030 --> T031[T031 README]
    T031 --> T032[T032 四目标构建验证]
    T032 --> T033[T033 部署验证]
    T033 --> T034[T034 UI 验证]
```

## ⚡ Parallel Execution Guide

| Phase | Tasks | Required Files | Execution Notes |
|---|---|---|---|
| Setup | T002 | `.github/workflows/*` | 与 T001 后续无依赖的 Foundational 任务可并行 |
| Foundational | T003, T004, T005 | `core/types/`、`core/crypto/`、`shell/js/` | 三者文件不相交，T001 完成后可三路并行 |
| Foundational | T006 | `core/messaging/` | 串行：依赖 T003+T004 |
| US-5 | T013, T014 | `core/registry/`、`core/crypto/policy.mbt` | 两者文件不相交可并行；T015 串行收口 |
| US-9 | T028 | `scripts/proton/` | 依赖 T026 产物，可与 T027 并行 |
| Polish | T031 | `README.md` | 与 T030 不同文件可并行 |

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup（Phase 1）**: 无依赖，立即开始
- **Foundational（Phase 2）**: 依赖 Setup；**阻塞全部用户故事**
- **US-2（Phase 3）→ US-1（Phase 4）**: 注册表是能力检索前提，US-2 先行（同为 P1 按依赖排序）
- **US-5/US-3（Phase 5-6）**: 依赖 US-1/US-2；US-5 与 US-3 无相互依赖
- **US-4（Phase 7）**: 依赖 US-3（引擎命令门面）与 collab 上报钩子
- **US-6（Phase 8）**: 依赖引擎与 JS 绑定
- **US-7/US-8（Phase 9-10）**: 依赖主编排；无相互依赖
- **US-9（Phase 11）**: 依赖全部核心故事（前端呈现层）
- **Polish（Phase 12）**: 依赖全部用户故事完成
- **Verification（Phase 13）**: 依赖 Polish 完成

### User Story Dependencies

- **US-1**: 依赖 US-2（注册表/能力检索）；MVP 第二增量
- **US-2**: 仅依赖 Foundational；MVP 第一增量
- **US-3~US-6**: 依赖 US-1；彼此独立可并行
- **US-7/US-8**: 依赖 US-1；框架无 LLM/无示例 Agent 均可运行
- **US-9**: 呈现层，最后集成；依赖引擎全部命令就绪

### Within Each User Story

- 类型/端口在先，实现在后；实现与黑盒测试同任务交付
- 包内 `///|` 分块，块顺序无关
- 每任务完成即 `moon check --target native --deny-warn` 自检

---

## Parallel Example: Foundational Phase

```text
# T001 完成后，三路并行（不同包目录、无相互依赖）：
Task: "T003 [P] 实现领域类型全集" (core/types/)
Task: "T004 [P] 实现 CryptoSuite 端口与四套件" (core/crypto/)
Task: "T005 [P] 实现 JS 外部绑定" (shell/js/)

# 三者完成后，汇合串行：
Task: "T006 实现消息协议层" (core/messaging/，依赖 T003+T004)
```

---

## Implementation Strategy

### MVP First（US-2 + US-1）

1. Phase 1 Setup + Phase 2 Foundational
2. Phase 3 US-2 动态注册 → 独立验证
3. Phase 4 US-1 编排闭环 → 独立验证 → **MVP 可演示**
4. 后续故事按优先级增量交付

### Incremental Delivery

1. Foundational → US-2 → US-1（MVP）
2. +US-5 可信底座 → +US-3 查询 → +US-4 人工闭环 → +US-6 审计持久化
3. +US-7 LLM → +US-8 示例 Agent → +US-9 三形态交付
4. Polish → Verification（build+ui）

---

## Notes

- [P] 任务 = 不同文件且无未完成依赖
- 全部 16 斜杠命令解析在 T016 一次落地，后续故事仅填充命令实现（T017/T019/T020）
- dev-workflow.md 门禁（deny-warn 归零、四目标、覆盖率、fmt+info）为每任务自检项 + T032 最终门禁
- mooncry API 以 mooncakes 实际发布版本为准；个别 API 不适配四目标时按 spec 假设切换备选 `hustcer/mbt-ed25519`
- Verification 阶段 UI 验证用例以 spec.md 各故事 Acceptance Scenarios 与 SC-001~010 为基准




- [x] T071 两个方向被自己的证据否掉，只剩下「把话说全」（第五十五轮完成）：上一轮结尾建议「下一轮做恢复时自动上线，把文案里的因果前提消掉」。本轮先照做，`registry.restore` 的注释明确「在线状态/最后心跳原样保留，恢复后与持久层 0 差异」，且 `heartbeat_test.mbt` 已有「注册 → 阈值 0 → 判离线 + 告警 + 审计」的正式用例——**「心跳 = 在线」是 US-2 AC2 的规范行为，不是缺陷**，改它要推翻规范（`sweep_heartbeats_at` 的 `!runners.contains` 判据只把问题挪到别处：`/register` 的条目其实由 `virtual_runner` 代执行）。第二个候选「幂等重注册 = 重挂」代码写完后被既有用例 `offline_agent_is_not_revived_by_duplicate_register` 当场拦下（`heartbeat_test.mbt:88` 红），回查发现第十八轮 D19 已裁决「复活入口在 registry 层（heartbeat），引擎层没有也不该有；把重注册当成心跳是概念混用」——**改的是规范、不是缺陷，回退**。**D90（本轮观察）**：上一轮那句建议是在没看恢复路径代码时写的，方向感对、落点错在规范守着的地方——**上一轮留下的建议不是待办，是待验证的假设**。**真正剩下的问题**：重复注册的告警一直是 `error_text` 的裸输出「注册失败：a-1——重复注册：a-1」，既不说「这次注册什么也没改变」，也不说「想回来走哪条路」；D19 的裁决活在一个用例名字里，活不到用户眼前。**修法（不动语义，只补一句）**：`cmd_register` 的 `Err` 分支追加 `duplicate_register_hint(e)`，只在 `DuplicateRegistration` 时返回「（该 id 已在注册表里；重复注册不会刷新状态、也不会复活离线条目——要重新接入请换一条链路：先 /unload 再 /register）」，其余错误返回空串（给所有失败挂同一句话会让人以为是同一种问题）。**取证**：`moon test core/engine` 89/89、`moon test` 254/254；负向一（提示文案改成 `""`）`duplicate_register_hint_names_the_way_back` 失败于 `dup_register_test.mbt:30` rc=2；负向二（去掉 `is` 判断）`duplicate_register_hint_only_attaches_to_duplicates` 失败于 `dup_register_wbtest.mbt:14` rc=2——负向二第一版用黑盒 `/register`（不带参数）造「非重复失败」，它走用法告警、根本不进 `Err` 分支，是一条永远不会红的用例，改白盒直连私有 fn 才对上判据。**边界**：① 文案把「先 /unload 再 /register」写成唯一回来路径，若将来真做「恢复时自动上线」这句要一起改；② 白盒用例守「只有重复才挂话」，守不住「这句话是否让人看得懂」；③ 本轮无界面级取证（改的是告警文案，引擎用例已能完整读到那句话）；④ 两次方向被否意味着本轮没有产出功能，产出的是一条结论和一句把既有裁决带到用户眼前的话。
- [x] T072 结算一条永远不会发生的状态（第五十六轮完成）：触发是 T070 边界②「`find_offline_by_capability` 只认 `Offline` 不认 `Revoked`，只在注释里、没钉用例」。本轮先去钉它，取证把这条边界本身推翻了——`CredentialLifecycle::revoke_and_sync` 做的是 `revoke(credential_id, now)` + `registry.unregister(agent_id)`（带 `try/catch`，注释「表项可能已离线清除：同步幂等」），`Registry` 里所有写 `online` 的点只有 `mark_online`（Online）、`mark_offline` / `sweep_offline`（Offline），全仓 `OnlineStatus::Revoked` 除 `types_test` 的 roundtrip 外为零——**`Revoked` 在运行时到不了**，吊销在用户侧的真身是「表项从注册表消失」。所以 T070 那句边界更正为：不是没钉用例，是钉不出来。但这不等于可以放着：`cmd_status` 当时是 `if Online { online+1 } else { offline+1 }`，「非在线 ⇒ 离线」今天等价，`Revoked` 一旦可达就给出相反建议（离线 = 接回来，吊销 = 不能再接）——**同一个 else，两种结局**。**修法**：① `cmd_status` 改三态显式 `match` 各自计数；② 读数里「吊销」单列且**只在 `revoked > 0` 时出现**（恒为 0 的一栏只让读数变长）；③ 「离线 N，」片段保持连续，既有断言与 grep 口径不受影响。**D91**：`OnlineStatus::Revoked` 是不可达状态（plan.md 的三态、运行时的两态），删变体 = 改规范、让吊销置 `Revoked` 而不移除表项 = 改 D1 语义，故**有意悬置**，只把不可达写成用例与文档。**D92**：用例第一版断言「暂无在线 Agent」，实际文案是「注册表为空：请先注册 Agent（提供能力标签），再提交任务」——吊销后走 `RegistryEmpty`、掉线才走 `NeedRegistration`，这条差异正是「吊销 ≠ 掉线」的证据。**取证**：`moon test core/engine` 92/92、`moon test --target all` 257/257（js 280）；负向一（`Revoked` 并回 `offline`）`status_counts_revoked_separately_from_offline` 失败于 `status_revoked_wbtest.mbt:46` rc=2（第一次没跑成是因为 `let mut revoked` 成了 `unused_mut`，`--deny-warn` 直接编译红——编译器比我先发现那个计数没人用）；负向二（吊销栏恒输出）`:56` 与 `:76` 两处红。**边界**：① 造 `Revoked` 条目靠白盒改 `engine.registry.entries`，是测试专用通道、不是产品能力，用例守的是「如果它可达」；② 脚本若 grep「离线 N」依赖片段连续，本轮保持但无门禁守；③ 没把 `Revoked` 变成可达也没删，有意悬置；④ 无界面级取证（「吊销 1」这一栏在界面上造不出来）。
- [x] T073 把「我们说过的话」变成一道门禁（第五十七轮完成，新增 G17）：前几轮一直在做「把说过的话变成可核对的读数」，但有一类话没人守——**文档里复述的数字**：README §3「命令表（16 条斜杠命令）」、§6「心跳阈值（?hb=<秒>）：默认 60 秒」、示例「达到轮次上限 10 未收敛」，各自只有一个代码真值（`/help` 文案的 `APO 命令表（16）：`、`DEFAULT_HEARTBEAT_TIMEOUT_MS = 60_000L`、`DEFAULT_MAX_ROUNDS = 10`），改常量忘改文档时 **G1–G16 全都还是绿的**。**做法**：`scripts/check_doc_constants.sh` 挂成 **G17**——不做全文数字扫描（会把 quality-log 里「阈值压到 4s 实测」这类一次性读数当成契约，最后只能逼人删证据），只核对有唯一真值的三组：① `/help` 文案自洽（自称 N 条 = 实际列出 N 条）；② 命令条数 = README「命令表（N 条…）」；③ 「默认 N 秒」= 常量 / 1000；④ 「轮次上限 N」= 常量；文档没写则跳过（不强制复述，只要求「写了就得对」）。**D93（本轮最有价值的发现）**：命令数第一版用 `grep -oE '(\||：)/[a-z]+'` 扫**整个** `engine.mbt` 得 16——正好等于真值，但那 16 个来自**别的行**，`/help` 那行的分隔符是 `" | /exit"`（带空格），旧正则根本匹配不上；**凑巧对上的读数比错的读数更危险**（不会红、也不会让人发现判据错），直到 `--selftest` 用两命令的最小样例跑出「自称 2 条、实际 1 条」才抓出来，改成先取 `/help` 行再数 `[|：]\s*/[a-z]+`。**D94**：新脚本第一次进全量门禁，是 **G12** 先红的（`$doc_rounds（` 多字节紧邻展开）——我写过这条门禁与它的说明，还是在新脚本里犯了同一个错，G12 的价值在于抓得住写门禁的人。**取证**：正向四条全绿；负向一（README 的 60 秒改 45 秒）「默认心跳漂移：代码 60s ≠ README 45s」rc=1；负向二（代码常量改 `90_000L`，模拟「改常量忘改文档」）「代码 90s ≠ README 60s」rc=1；`--selftest` 三条（一致不报错 / 心跳不一致红 / 命令数不一致红）；全量门禁 G17 段 `✓ 文档读数自检 3 条` + `✓ 文档读数与代码常量一致（命令 16 条 / 心跳 60s / 轮次上限 10）`。**边界**：① 只核对三个数字（被复述最多、真值唯一的），不是「所有该核对的」——`MAX_PLAN_DEPTH` 等在文档里没有稳定句式，硬加只会误报；② 判据是正则 + 句式约定，把「默认 60 秒」改写成「默认一分钟」会被当成「没复述」而跳过——**守得住格式，守不住语义**；③ 不进 CI（同 G16，本机与 CI 读同一份仓库）；④ 它守「文档与代码一致」，不守「文档说得对」——代码本身错了，门禁只会帮着一错到底。
- [x] T074 「卸载」只卸了半个身子（第五十八轮完成，修 D95）：触发是一个问句——`/unload` 到底卸载了什么？取证：`cmd_unload` 只做 `self.registry.unregister(agent_id)`，引擎里的第二张表 `self.runners`（`set_runner` 写入的行为注入点）**没被碰过**；而 `sweep_heartbeats_at` 的跳过判据正是 `!self.runners.contains(agent_id.text())`。两条后果都用用例先复现再修：① **行为继承**——注册 → `set_runner` → 卸载 → 重新接入同 id → 提交任务，交付物里出现上一个实例的执行体输出「STALE-RUNNER：旧执行体」，`unload_drops_injected_runner_so_re_register_is_clean` 失败于 `:36`；② **心跳分岔**——同一序列后 `sweep(now+120s)` 标记 **0 条**，这条 Agent 永不判离线，而同样的命令在没注入过 runner 的 Agent 上照常生效，`unloaded_agent_does_not_keep_skipping_heartbeat` 失败于 `:52`（`0 != 1`）。两条是同一件事的两面：**同一个 id 的命运取决于它的历史，而不取决于它当下的配置**，而这条实例偏偏是唯一不受「心跳超时判离线」管的那一种——「卸载」做一个半截，比不做更难查。**修法**：`cmd_unload` 成功分支加 `self.runners.remove(agent_id.text())`。**取证**：修复前 engine 94/92（2 红）、修复后 94/94；四目标 259/259（js 282）；全量门禁 rc=0（覆盖率 **93.3%**，上一轮 93.2%——新增清理分支被用例走到；G10 16/16；G14 deep `TIMEOUT_PROBE worst=14ms` + `COLLAB_PROBE worst=4ms collab=yes`；G17 三组数字一致）。**D95**：这个缺陷从 T017（执行链接入）起就在，一直活到今天——**没被任何门禁发现，因为它不改变任何一条既有断言**（既有用例里 `/unload` 与 `set_runner` 从未同时出现），这是「用例覆盖面」与「状态空间」之间的缝，也在 trace_matrix 的视野之外（那张表对齐「需求—实现—用例」，而这里漏的是一个从未被写成需求的状态组合）。**D96（登记不修）**：`set_runner` 是覆盖式写入、不检查 Agent 是否在注册表里，「先注入后注册」仍能造出归属不明的 runner；拒绝注入会牵动装配层初始化顺序（demo 团队先注入还是先注册要重核），且无用户可见差别。**边界**：① 修后「重新接入 = 干净实例」成为规范，若将来持久化 `runners` 要一起改；② **无界面级取证**——界面上没有「给同一 id 先注入行为再卸载」的入口（demo 团队自带注入、`/register` 无注入），这个序列造不出来，只有单元层能表达；③ 心跳跳过判据本身没变，恢复出来的 Agent 一律走虚拟执行、一律受心跳管，这条不对称仍在；④ `/unload` 仍不吊销凭证（旧凭证 Active），是 D1 定下的分工。
- [x] T075 `/status` 不知道有人在等它（第五十九轮完成，登记 D97/D98/D99）：触发是一个运维视角的自问——我在这台机器前坐下，第一件事敲 `/status`，那么这一行读数够不够回答「现在有没有事等着我」？**不够**：它报 `Agent N 个（在线…｜离线…）｜任务 N 个｜时钟 N`，任务数是**总量**不是**待办量**；十二个状态里只有 `WAIT_HUMAN`（失败上报、高风险未审批）是「不看不知道、看了必须动手、不处理就一直停在原地」的，而它在读数里跟「没事」长得一模一样。**先读再改**（临时 `println`，读完即删）：`DBG1=…｜任务 3 个｜时钟 0`、`DBG2=…｜任务 2 个｜待人工 1｜时钟 0`——DBG1 顺手纠正了我自己的一个错判：一次提交跑出的是 **3** 个任务节点（父 + 两级子都在 `tasks` 表里），第一版用例照「任务 1 个」写就红在 `:33`，**断言里的数字是猜的不是读出来的**（改法：不锁数量，只认「｜任务 」栏位存在——数量属拓扑，栏位属契约）。**修法**：`cmd_status` 里现算 `WAIT_HUMAN` 计数、`> 0` 才出「｜待人工 N」，插在「任务 N 个」之后、「｜时钟」之前，与上一轮「吊销」栏同一条原则——恒为 0 的一栏只让读数变长、不变准。**负向两向都带电**：① 栏位拆掉（拼串换成 `""`）→ `status_reports_waiting_human_and_clears_after_approve` 失败于 `:50`（`false` is not true）；② 条件放宽成 `waiting >= 0` → `status_has_no_waiting_column_when_nothing_waits` 失败于 `:34`、同一条用例 `:56` 也红（批准之后不消失）。只做一向时把条件写成恒真也能过——两向合起来才证明「该出现时出现、该消失时消失」。**读数**：engine 96/96、四目标 261/261（js 284）、覆盖率 93.3%、G10 16/16、G14 deep `TIMEOUT_PROBE ok worst=12ms sync=0` / `COLLAB_PROBE ok worst=4ms sync=0 collab=yes done=1`、G16 2 处记账、G17 三读数一致，全量门禁 rc=0。**D97**：这一栏是「拉」的不是「推」的——进入 `WAIT_HUMAN` 那一刻没有任何东西主动发声，界面不跳、提示不响；加一栏解决「看了能知道」，没解决「不看也能知道」，再往前要先回答「谁在盯」（引擎没有后台时钟，推进全由 `/` 命令驱动），属架构级改动。**D98**：报的是个数不是是谁，`待人工 3` 之后仍要逐条 `/task`；本轮不列（一行读数塞进不定长列表就成了第二个 `/task`）。**D99**：`ABORTED` 也是「事在等人」但故意的**不**在这一栏——主动 `/abort` 不该进（人自己停的）、`restore` 被动标掉该进（要人 `/retry`），而两者是同一个状态变体、引擎不记「谁让它中止的」，宁缺勿误；修它要先给 `TaskNode` 加「中止来源」，属规范变更。**边界**：① 无界面级取证——界面造 `WAIT_HUMAN` 需给某个 Agent 注入恒失败执行体，而壳只有两种入口（demo 团队自带注入、`/register` 无注入），与 T074 撞同一道坎；G10/G14 验的是界面没被这一行改坏，不是新栏在界面上的长相。② 准确性依赖每个节点 `status` 是权威值，若有路径改状态却不同步 `tasks` 表，读数会漂，这一点没有门禁守。③ `/status` 的「在线 N｜离线 N，」片段连续性仍无门禁守（T072 边界②遗留），新增 `waiting_note` 只是位置上稳定。
- [x] T076 横幅是记忆，不是事实（第六十轮完成，登记 D100/D101/D102）：上一轮结尾写「下一轮先回答『谁在盯』」，取证发现「后台」并不缺——`shell/app/app.mbt:75` 每秒把 `HeartbeatTick` 接到 `sweep_heartbeats`，界面上也有红色横幅 `awaiting`（`view.mbt:28`）；真正缺的是**横幅说的是不是事实**。**界面取证（旧产物 + CDP 两个动作）**：① 提交「高风险：撰写技术方案三」→ `banner=⚠ 等待人工裁决：任务 task-201 …`；② 只敲一条无关命令 `/list` → `banner=<none>`，而 task-201 仍在等（`/status` 显示「｜待人工 1」）；③ 刷新页面 → `banner=<none>`、`/status` 无「待人工」、恢复摘要「…任务 204 条（其中 1 条标记为可重试中断态）…」。②③ 是同一个病：`awaiting` 是**事件流的记忆**——`TaskStatus::WAIT_HUMAN` 置位、`Submit` 清空，它从不去问引擎「现在还有谁在等」；②的根因在界面层，③的根因在恢复层（FR-025 不重建协同组，未完成一概标 `ABORTED`）。**修法三层**：① 引擎给唯一真值出口 `Engine::waiting_human_ids()`，`/status` 的计数改用它（此前自己遍历一遍——同一条事实两个算法迟早对不上）；② 界面横幅改成引擎状态投影，新增 `UiMsg::AwaitingSynced(String?)`，装配层在首屏与每轮命令之后灌入 `awaiting_now()`，`Submit` 不再清横幅；③ 恢复摘要补一句「含 N 条原本在等你裁决」。**改造后读数（同机同串动作）**：提交 → 横幅在；`/list`、`/status` 后仍在且 `/status` 行内含「｜待人工 1」；`/approve` 后消失（事实变了，横幅才跟着走）；`reload` 后横幅仍无，但恢复摘要变成「…1 条标记为可重试中断态；含 1 条原本在等你裁决：刷新不会替你批准，/task 查看后 /retry 重跑」。**负向三条**：空列表守卫拆掉 → `awaiting_note_is_none_when_nothing_waits` 越界红；`AwaitingSynced` 改成不生效 → `awaiting_synced_overrides_event_memory:213` 与 `submit_keeps_awaiting_banner:230` 双红；恢复摘要 `waiting_note` 恒空 → `persist_test.mbt:157` 红。**读数**：engine 99/99、四目标 264/264（js 292）、覆盖率 93.3%、G10 16/16、G14 deep 双探针 sync=0、G16 2 处记账、G17 三读数一致，全量 rc=0。**D100（本轮最该记住的）**：刷新把「等你裁决」改写成「等你重跑」——横幅消失、`/status` 不报待人工都是**对的**（那一刻引擎里确实没人等），变的是性质；**没**修成「保留等待态」的理由：`/approve` 复执要协同组，FR-025 明确不重建组，保留 `WAIT_HUMAN` 会造出「批准了却跑不动」的死路，要修必须连带处理组恢复/重跑语义，属规范变更——所以本轮把这件事**说出来**，没有假装它还等着。**D101**：横幅文案变短（事件原文带「高风险：需人工裁决（能力缺口：…）」，派生文案只有「任务 X 等待人工裁决」）——一行读数不该复述整段原因，代价是不再自带「为什么」。**D102**：`AwaitingSynced` 与 `EngineEventReceived` 同批发出，同步执行下无碍，异步化后会变成真实竞态。**边界**：① 只在 Windows 桌面壳（CEF）上取证，Pages 版未单独验（同一份 main.js，IndexedDB 与 reload 时序不同）；② 刷新后仍不能保留等待态（D100）；③ 用「高风险」路径造 `WAIT_HUMAN`（受理即挂起，不需失败执行体），真实「流水线失败上报」在同一会话内一致、恢复后同样转中断。
- [x] T077 用 Lean 证明「公理」——先分清哪些是假设（第六十一轮完成，登记 D103/D104/D105）：触发是一句话「请你 lean 进行证明 公理」，无范围无形态，所以第一步不是写证明而是回答「这个系统里什么叫公理」。**取证**：`spec/apo-orchestrator/*.md` 搜「公理 / 不变式 / invariant / axiom」零命中——规范里没有公理表；公理只能从代码读出来，真正撑得住「不变式」的只有两处：十三态迁移表（`core/task/task.mbt:13`）与审计哈希链（`core/audit/audit.mbt`）。**交付**：`proof/` 独立 Lake 工程（`leanprover/lean4:v4.36.0`，不引 mathlib，1–2 秒编完），32 条定理零 `sorry`：`Status.lean`（十三态 + `next` 抄本）/`StatusTheorems.lean`（终态无出边、终态不可迁移、非终态必有出边=无死锁、终态恰好两个、离 WAIT_HUMAN 仅两条路、COMPLETED 唯一出口、COMPLETED 不能中止、十三态全可达、无边指回 INIT）/`Digest.lean`+`Audit.lean`（`ChainOk` = `verify` 的模型 + 三条篡改定理：改 body 不重算 hash 必被发现、改了还重算必在下一环断、连线被强制）/`Axioms.lean`（A1 摘要函数、A2 碰撞自由、A3 模型与实现一致）。**最值钱的不是定理而是公理边界**：A2 是唯一撑起「篡改必被发现」的假设，SHA-256 碰撞自由至今无人证明；若被攻破，`tamper_body_detected` 依然是定理，但保证的内容从「篡改会被发现」变成「能找到碰撞的人可以让篡改不被发现」——证明不失效，解读要变。**门禁 G18**（`scripts/check_proof.sh`，接进 `quality_gate.sh` 末位，5 条自检 + 正跑）：逐项比对两张状态表的出边集合（不是只比条数：`WORKING => [CONVERGED,…]` 改成 `[AGGREGATE,…]` 条数一样语义全变，第一版会绿 → D105 已修）+ `lake build`；读数 13 态逐条一致 / 定理 32 条 / build 通过，rc=0。**负向 3/3 精确红**（要求红在目标定理行号上，第一版只看 rc、三条都红在语法崩 = 假红）：N1 给 `next COMPLETED` 加 ABORTED → `StatusTheorems.lean:48` 与 `:50` 双红；N2 公理 `digest_injective` 改名 → `Audit.lean:60` Unknown identifier（证明篡改定理**真的依赖**该公理，不是空转）；N3 `ChainOk` 的 hash 项换恒真 → `Audit.lean:44`。**D103 是本轮最该记住的**：`core/task/task.mbt:12` 原注释「任意活跃态可 → ABORTED」比表宽——COMPLETED 不是终态也不能中止，写 `completed_cannot_abort` 时撞上，注释已收紧（形式化反过来修了代码文档）。**D104**：`is_terminal` 在 MoonBit 侧位于 `commands_query.mbt:68`，离类型定义远，G18 只守 `legal_transitions`，该集合一致性靠人。**诚实边界**：① 证的是模型不是二进制，A3（模型≡实现）靠 `proof/README.md` 对照表加人；② 签名、重放、时间窗、并发全部未建模（`AuditRecord.signature` 一字未写）；③ `Reachable` 是「存在路径」不是「调度器会走」；④ 本机有 Lean 而 CI 没有，G18 在 CI 打 `SKIP lake build` 不红（`--strict` 才强制）——**CI 绿 ≠ 证明编过了**。
- [x] T078 模型自己对表，撞出一个真实缺口（第六十二轮完成，登记 D106/D107/D108）：入口是上一轮留下的 D104——「`is_terminal` 与 `TaskStatus` 分居两文件，G18 只守 `legal_transitions`」。补这组对表时撞出三份互相打架的证据：① `core/engine/commands_query.mbt:68` 的 `is_terminal` 是**三态** {COMPLETED, ABORTED, AUDIT_PERSIST}；② 上一轮 Lean 的 `isTerminal` 是**两态**（抄错）；③ 全仓 `advance_push(` 的实参**没有任何一处是 AUDIT_PERSIST**。三条合起来的事实：`AUDIT_PERSIST` 是设计里存在、实现里没接线的状态，而 `COMPLETED` 既是「代码意义上的终态」又是「表意义上还有一步」。**D106 是本轮最该记住的**：`is_terminal` 管「还能不能变」、`legal_transitions` 管「允许往哪走」，两个谓词共用一个名字「终态」。**为什么不改行为**：把 COMPLETED 移出 `is_terminal` 会让 `persist.mbt:273` 的 `!is_terminal(node)` 把刷新后的已完成任务标成 ABORTED（灾难）；删掉 `COMPLETED → AUDIT_PERSIST` 要改 FR-013 十三态（规范变更）。所以只做三件事：① 模型对齐实现（`isTerminal` 三态）+ 引入 `isSink` 分离两个概念（D108）；② 把矛盾显式成一条**会自爆的定理** `completed_is_terminal_but_has_exit : isTerminal COMPLETED = true ∧ next COMPLETED = [AUDIT_PERSIST]`——谁哪天修好一半，它就编译失败，逼人回来改结论；③ G18 加两组检查：终态集合对表 + **死状态扫描**（表里有、`advance_push` 没人写），读数「AUDIT_PERSIST 从未被写入（已登记，见 D106）」。**D107：定理全绿、结论全错是形式化最丢人的失败方式**——上一轮 `isTerminal` 抄成两态，`terminal_iff` 就一直「证明」一个实现里不成立的结论，A3 挡不住（它本就说靠人），所以能机器化的角落必须机器化：自检第 6/7 条分别守模型侧与代码侧的终态漂移。**读数**：G18 自检 8/8、正跑 13 态一致 + 终态集合一致 + 死状态 1 个已登记 + 定理 33 条 + `lake build` 通过，rc=0；负向 4/4 精确红（N4 把 COMPLETED 移出终态 → `StatusTheorems.lean:38` 红，正是那条提醒在爆）。**边界**：死状态扫描只认 `advance_push(` 实参（覆盖引擎 40 处推进），绕过它直接 `transition` 会漏；「AUDIT_PERSIST 未接线」是代码事实不是设计意图，该接还是该删要规范回答；模型≡实现仍是 A3。 **门禁自己红了（D109）**：第一遍全量 rc=1 红在 G14 只读探针 `TypeError: Cannot read properties of null (reading 'innerText')`，而本轮没改任何 UI 代码——「红的理由与改动无关」是第一个信号；同一产物单独重跑 deep → rc=0，定性为竞态（CDP 已列 page，DOM 未提交，`document.body` 为 null）。**D109：会偶发红的门禁比没有门禁更坏**——它训练人「红了就重跑」，下一次真红也会被当偶发吞掉。修法：`desktop_smoke.ps1` 新增 `Wait-DomReady`（首屏前轮询 body + readyState，15s 上限、200ms 一次），**等不到照样判红**；负向取证=把闸超时改 0 → G14 rc=1 红在闸自己的 `:150` 抛错行，恢复后哈希一致（`RESTORED=True`）、再跑 deep 绿。此负向只能证「闸会红」，**不能证**「复现了那次竞态」（一次性未复现），故只能说「加闸后两次都绿」。另查出更坏形状：只读分支原本没有「首屏为空就判红」的判据（只数「身份码」行），那次竞态若读到**空串**探针会**绿**——已登记，未加判据。 **D110（门禁文案与读数不符）**：G18 自检从 5 条加到 8 条，而 `quality_gate.sh` 的 pass 文案仍写着那 5 项名字——「8 条全绿」的同时对外宣称 5 项，正是 G17/G18 要治的病，门禁自己犯了。修法：条目名改为从本轮日志动态取（`grep '^  ✓' | sed | paste -sd'/'`），以后加检查项不用改这句；step 标题补全为「13 态出边 / 终态集合 / 死状态 / lake build」。**边界**：动态文案只保证「条数与名字」与实测一致，不保证「每条真在验它名字所说的东西」（名字仍靠人写）。
- [x] T079 「0 个 Agent」让白屏隐身（第六十三轮完成，登记 D111）：起因是 T078/D109 的顺带查出——只读探针只数「身份码」行，不判首屏是否成立。**先取证**：把壳导航到 `about:blank`，用 HEAD 版探针跑得 `[3/4] 已注册 Agent：0 个` → `[4/4] 只读探针结束` → **rc=0**。**D111：一个合法的读数会让假绿隐身**——「0 个 Agent」本是正常读数（新 profile 即如此），白屏与空配置结论完全一致，所以它不响；判据必须先于读数。**判据（窄，不数内容）**：非空 → 顶栏「APO 编排台」→ 顶栏「任务 N」→ 顶栏「消息 N」→ 四个分区标题齐全；故意不判 Agent 个数 / 任务条数 / 审计条数（那是被测状态）。**修后同一场景** rc=1 且不再输出任何读数。**自检**：`desktop_smoke.ps1 -Selftest` 六条（正样本取自真实首屏骨架，负向五项：空串 / 纯空白 / 只剩标题 / 缺分区 / 未渲染源码），`SELFTEST: firstscreen 6/6`；接进 G14 常态段且位置在**产物检查之前**（CI 无产物也要能验判据），产物缺席分支 `exit 0` 改为 `exit "$STATUS"`。**边界**：形状判据不证明内容正确；端到端只验「全空」，「半渲染」仅纯文本自检覆盖；五条负向是构造样本，证的是判据会红而非这些形状真发生过。
- [x] T080 判据在自检里会红，不等于它在真壳上会红（第六十四轮完成，登记 D112/D113）：起因是 T079 自留的边界②。**先看清结构**：CDP 抓首屏骨架，四个分区是并列 `section.apo-panel`（各带 `h3`），所以删一块是局部可控操作。**注入取证** `bash scripts/check_desktop_runtime.sh --inject`：删「审计日志」→ 探针 rc=1 且 `[3/4] 首屏判据不成立：缺分区（匹配 /审计日志/）` → 重启壳 → 恢复通过，`EVIDENCE: cond=verified+inject`。**D112：三条同时成立才算证据**——探针红、原因指向那个分区、重启后恢复；只看 rc 则「删坏整页」与「精确认出缺哪块」是同一件事（范围外的红）。**最值钱的是工具自己的 bug**：注入脚本第二版用 here-string 拼接，`(ConvertTo-Json $Title)` 不执行，`want` 恒不相等而 eval 合法成功，报 `PANEL_NOT_FOUND: …（现有分区：…|审计日志）`——工具的错误被读成被测对象的错误。**负向三条**：`--inject --deep` 互斥 rc=1；端口已有实例时**拒绝**并给 `EVIDENCE: cond=port-busy`（不破坏别人环境）；注入段结束前必重启复核。**D113**：`New-CdpSocket` 的 `VoidTaskResult` 未吞，跟着 `return @{...}` 进管道，`$conn` 实为两项——能取到 `$conn.Socket` 是靠 PowerShell 成员枚举（运气不是接口），已加 `[void]`。**边界**：只验「删一个分区」；`.apo-panel`+`h3` 是判据/自检/注入共用假设（UI 换结构会报「找不到分区」，属工具与界面不一致）；`--inject` 不进 `quality_gate.sh`，按需跑。
- [x] T081 同一个状态，两个出口叫两个名字（第六十五轮完成，登记 D114）：起因是上一轮挂着的 D106（`AUDIT_PERSIST` 该接线还是该删），翻状态文案找论据时先撞到更基础的事——**两套文案表**：`core/engine/commands_query.mbt:9 status_text`（13 行，11–23）与 `shell/ui/ui.mbt:251 task_status_text`（13 行，253–265）。逐条对下来差异恰 5 条：`INIT` 初始化/待接收、`CREATE_GROUP` 建组中/组队中、`ESCALATE_TO_TOP` 逐级上报/上报主编排、`HUMAN_RESOLVED` 人工已决/人工已裁决、`AUDIT_PERSIST` 审计存证/审计落盘。**判断（有意的取舍）**：不要求两套逐字一致——一个是 `/task` 之类文本出口（要短、要对齐），一个是面板上的状态 chip（要像人话），硬凑一致等于把产品文案的决定权塞进门禁。判据改成**差异必须被记账**：新分叉没人知道→红；登记了但差异已消失→也红（allowlist 不许腐烂成过期的谎话）。**新门禁 G19** `scripts/check_status_wording.sh`：`extract_wording <file> <anchor>`（awk 从 anchor 行到第一个行首 `}`，`sed` 抽 `    STATE => "文案"`）→ `diff_rows`（`LC_ALL=C join -t $'\t'` 后取两列不等）→ `audit_pair`（`comm -23` 求新差异 / `comm -13` 求腐烂，任一非空 rc=1 并打印原因）。常态先断言「两套各 13 条」——防止解析锚点失效后比了个空集还判绿（T079/D111 的同一类坑：空读数最像合格）。**自检 4/4**（纯本地构造 TSV）：一致不报错 / 未登记差异红 / 已登记不报错 / 登记表腐烂也红。**端到端负向**（真仓库，证明解析的是真源码不是构造串）：把 `ui.mbt` 的 `ABORTED => "已中止"` 临时改 `"已取消"` → `✗ 状态文案分叉与登记表不一致` + `ABORTED\t已中止\t已取消`，`NEG_RC=1`，恢复后 `RESTORED=True`（哈希一致）。**正跑**：`✓ 两套文案表各 13 条（命令层 13 / 界面 13）` + `✓ 差异与登记表一致（已登记 5 条，没有未登记的分叉）`，rc=0。**登记表**：`spec/apo-orchestrator/status-wording.tsv`（注释头 + 5 行，注释里写明「为什么允许差异、为什么两条方向都要红」）。**G19 已接进 `quality_gate.sh`**（自检 + 正跑两段，pass 文案从日志动态取条目名——D110 的教训；文件头门禁清单补一行）。**D114 是本轮最该记住的**：同一个概念在两个出口叫两个名字，说明这个概念自己还没收敛——它正好是 D106 的旁证（`AUDIT_PERSIST` 命名未收敛、行为未接线、设计里却有它，G18 每轮还报它是 dead state），三件事指同一个判断：这一态目前是**规范里的意向**，不是实现里的功能。**边界三条**：① 只覆盖这两个函数，将来出现第三个出口（JSON 导出 / 日志 / CLI `--json`）不会自动纳入——它比的是两张表，不是全仓所有文案；② 只比文本不比语义，两处都写「审计存证」而含义已漂移时看不出来（那是 D106 那类要被行为证据抓的）；③ 那 5 条差异仍**需要产品拍板**要不要统一，G19 保证的是「不会再悄悄多一条」，不是「文案已定稿」。
- [x] T082 把「将来可能有第三张表」变成「现在拦住第三张表」（第六十六轮完成，登记 D116）：起因是上一轮自留的边界①「将来出现第三个出口（JSON/日志/`--json`）G19 不会自动纳入」——摆着就等于没验，而它其实已经不是「将来」。**取证（判据要先想清）**：不能搜中文词（会命中消息与注释里的自然语言），要搜「状态构造子到字符串的映射」`grep -rnE --include='*.mbt' "(INIT|…|AUDIT_PERSIST)[[:space:]]*=>[[:space:]]*\"" core shell desktop` → 三处各 13 条：`commands_query.mbt`、`shell/ui/ui.mbt`、**`core/engine/zz_debug_test.mbt:65 status_debug`**（baseline 自带）。第三处是**英文构造子名**（"INIT"/"AUDIT_PERSIST"），不是文案。这个差别决定判据：拦所有映射会误伤 `status_debug`，而它其实在帮忙——match 无 `_` 分支，新增第 14 态会让它**编译失败**，是穷尽性守卫；所以只拦「右侧含中文」的映射。**实现**：`range_of`（anchor→首个行首 `}`，现算行区间，不硬编码——与 `extract_wording` 同一套定位规则；算不出区间单独红，不静默比错范围）、`third_hits`（`构造子 => "…[一-龥]"`）、`audit_third`（`path:start:end` 区间判定；解析不出行号也算违规并打印「解析不出的命中」，不悄悄跳过）。**自检 4→6 条**：新增「第三张表落在登记区间内→不报」「落在区间外→红」，且喂的是 **grep 输出形状 `path:line:text`** 而不是构造 TSV——这道检查的输入就是 grep 输出，绕开它等于绕开被测对象；`SELFTEST: wording 6/6`。**端到端负向**（真仓库）：往 `shell/ui/view.mbt` 末尾追加假函数写 `INIT => "初始化中"` → `✗ 出现未登记的第三处状态文案出口` + `未登记的第三处文案：shell/ui/view.mbt:81:    INIT => "初始化中"`，`NEG_RC=1`，`git checkout` 恢复后 `dirty=` 空。**正跑**：`✓ 全仓没有第三张状态文案表（26 条中文映射，全在这两个函数里）`——26=13×2，`status_debug` 的英文 13 条没被数进来，符合判据。**D116 是本轮最该记住的**：把「将来会有的问题」写成边界，就等于把它留给了将来——写边界①时想的是「JSON 导出还没做」，实际一 grep 第三出口早在仓库里（只是恰好不写文案）；**边界保护的是写它的人，不是读它的人**。**边界三条**：① 只抓 `构造子 => "…"` 字面量，`if/else` 或用变量拼出来的文案抓不到（静态扫描的固有上限，能抓的是「复制粘贴再改一张表」这一最可能形态）；② `[一-龥]` 依赖 UTF-8 locale，失效表现是**命中变少**，所以命中数 26 被打印出来——数字掉了就该问为什么；③ 扫 `core/ shell/ desktop/` 全部 `*.mbt` **含测试文件**（在测试里复制一张表同样会让「改文案」出现第二处待改点；`zz_debug_test.mbt` 合法是因为写英文，不是因为叫 test）。
- [x] T083 把 mtime 换掉：代理指标错的是方向，调不准（第六十七轮完成，登记 D118）：起因是上一轮自己记的 D117（G14 用 mtime 判「产物落后于源码」，「改一行→验→git checkout 改回来」会被判 stale-artifact）。上一轮记成「判据保守性、方向是对的」，**本轮改口**——不是翻案，是代价被量出来了：每次负向实验要重打包（约 2 分钟）再跑全量门禁（约 13 分钟），而「不让旧产物冒充当前代码」这个收益用内容指纹可以**无损**拿到；一个判据若每次正常实验都要额外付费，人就会开始绕开它。**mtime 错在方向不在精度**：`改了内容没重打包`/`只碰了文件`/`重打包了` 三种情形 mtime 都是「新」，而正确答案对前两者相反——它没有「内容」这个维度，调阈值修不了。**修法**：`scripts/proton/source_fingerprint.sh` 一份算法两个调用方（打包与门禁 source 同一文件，避免两头算法漂移）：`dist shell desktop/app core` 下 `*.mbt`/`*.js` 按 `LC_ALL=C sort` 排序、每行「文件 sha256 + 相对路径」再总体 sha256（**路径进哈希**，否则「a 的内容挪到 b」会被算成没变）；`package.sh --release` 末尾写 `desktop-dist/apo/build-fingerprint.txt`（`files=87` + `sha256=…`）；G14 在**启动壳之前**比对，三态实测：无指纹→`- 产物没有指纹（…不在位），退回 mtime 判断：没有源码比产物新`（回退必须说出来，否则「没验」与「验过」在日志里长得一样）、一致→`✓ 产物指纹与当前源码一致（4398d968184b…，87 个源文件；mtime 不参与判定）`、不一致→`✗ 产物落后于源码：产物 4398d968184b… / 源码 3743a82dec56…` + `EVIDENCE: cond=stale-artifact`。**负向（D117 修复的直接证明）**：给 `shell/ui/view.mbt` 追加一行注释不重打包 → 红且**壳都没起**（stale 段在启动前，所以不会去验一个不存在的当前代码），`NEG_RC=1`；`git checkout` 改回（mtime 仍新）→ `✓ 指纹一致`、`BACK_RC=0`——**同一场景上轮红、这轮绿，产物内容一个字没变**。**自检 4→6 条**（`--selftest` 共 8 条 ok）：⑤ 先写指纹再 `touch` 同一文件 → 不判陈旧（直接对准 D117 发生条件）、⑥ 改内容 → 判不一致（证明指纹不是恒真）。**D118 是本轮最该记住的**：mtime 在 T060 是对的（抓到过「exe 是 12/14 打的、main.js 是 12/16 的」真陈旧），但当「碰文件」成为常见动作（负向实验、编辑器保存、checkout），它系统性产生假红——**判据要跟着工作方式变，不是跟着精度调**。**边界四条**：① 只覆盖 `*.mbt`/`*.js`，字体图标样式表不在内（原本也不在 mtime 范围，不是新增的洞）；② 产物目录被替换或手动拷 `apo.exe` 时无指纹 → 走 mtime 回退，**回退不减配**（仍是「源码比产物新就红」）；③ 指纹在 `desktop-dist/`（`.gitignore` 内），不进仓库、不影响 CI；④ CI 上产物缺席（`cond=expected-absent`），这条判据在 CI 不生效——与 T060 以来边界一致。
- [x] T084 一张登记表只守一个方向，等于没守（第六十八轮完成，登记 D119/D120/D121）：起因是 D106（`AUDIT_PERSIST` 该接线还是该删）悬了两轮，每轮都写「等规范拍板」。本轮**先查它是什么**：`spec.md` 里 `AUDIT_PERSIST` 只出现 1 次，就在 13 态枚举那一行，**没有任何 FR 说它何时进入、进入后做什么**；`core/engine/persist.mbt:127` 的 `port.save(NS_AUDIT, PersistedAudit{…})` + `restore` 说明**审计链确实落盘**，且是 persist 的伴随动作，不需要一个状态去代表它；`proof/Apo/Axioms.lean:47` 只有 `model_status_count = 13`，**没有「它不可达」的定理**。三条合起来：它不是「未接线的功能」（落盘已做），也不是「该删的状态」（删要动 FR-013），是**规范里的空洞**——规范没定义的事，实现不接线是对的，凭实现凭空造语义才危险。题目因此改写：不是「接线还是删」，是「**谁有权把它关掉**」。**D119（G18 死状态白名单只判单向）**：往 `core/engine/execution.mbt` 追加一句 `advance_push(…, AUDIT_PERSIST)`，改前 `✓ 死状态扫描：每个状态都有写入点` + `WIRE_RC=0`——**一行代码把 D106 关掉了**：扫描从「AUDIT_PERSIST 从未被写入（已登记）」翻成「每个状态都有写入点」，门禁绿、登记表还在说它死着；一个需要规范拍板的问题被一行代码替规范做了决定，而门禁替这行代码签了字。这正是 T081 给 G19 定过的后半句规矩（登记了但差异消失 → **也**红），G18 自己那张同类登记表没照做——**规矩只写在一处门禁里，别处就不会守**。修法：新增 `revived`（`comm -23` 白名单 vs 实际 dead），红时文案直说「代码可能没错，错在账：D106 的结论要重写，别让一行 advance_push 替规范拍板」，改后 `WIRE_RC=1`、`git checkout` 恢复后 `BACK_RC=0`。**D120（自检五条负向用例共享一个红因，比 D119 更值钱）**：给 G18 加第十条时先写「前提自证」（无死状态的树必须绿），它立刻失败——旧自检第④条用 `>>` 把那行补到了 **`isTerminal` 之后**，`next` 里从此缺一条出边，实测该树正版判断为 `✗ 模型侧解析到 3 条状态出边（应为 4）` + `✗ 状态出边不一致  < AUDIT_PERSIST:`。于是 ⑤（同数异向）⑥⑦（终态漂移）⑧（新死状态）四条的红**全来自「模型比代码少一条出边」**，与各自要测的规则无关；四个 ✓ 读起来像四条证据，其实只有一条、被贴了四个标签。修法不是把 `>>` 挪对位置（下次还会写错），而是 `reset_tree()` 把四份临时文件的全量基线与「重置」收成一处，每条用例开头调用——**「改完再改回来」这个模式本身就脆**：恢复语句与修改语句隔几十行，中间任何一次 sed 写偏，后面全歪；**重置比恢复可靠**。自检 8 → **10 条**，并给⑧补对照组⑨（补回写入必须绿）、给⑩（复活检测）补前提自证。**D121（内容指纹对行尾敏感）**：本轮第一次跑全量门禁就红在 G14——`产物 4398d968… / 源码 14add10d…`，而源码语义没变（正是「改一行再 `git checkout` 回来」）。查下去：`core.autocrlf=true`，`git checkout` 把工作区写成 CRLF（21513 字节 / 653 个 CR），HEAD 是纯 LF（18473 字节），`git diff` 空。三方判据各不相同——**git 归一后比 → 没变；编译器不看行尾 → 产物不变；指纹按字节 → 变了**，而后两者才是这道门禁要回答的问题（「这一版产物是不是这批源码打的」），所以错的是指纹：它多算了一个与答案无关的维度。不是理论风险，是每轮都撞——`git checkout` / `git stash pop` 恢复源码是最常见的负向实验收尾动作，T083 刚免掉的附加费（重打包 2 分钟 + 全量门禁 13 分钟）会从这里原样回来。修法与 D118 同一条原则：**判据对准它要回答的问题，不对准代理**——算 hash 前 `tr -d '\r'`，**只归一 CR，其余任何字节都算变**（放宽的是行尾，不是「差不多就算一样」）。实测同一棵树两形态同指纹：`CRLF=165799a2ae18…` / `LF=165799a2ae18…` / 产物记录 `165799a2ae18…`。G14 自检 6 → **7 条**（⑦「行尾由 LF 变 CRLF → 不判陈旧」），实测九条 ok。**判据升级要重建基线**：指纹算法本身变了（`4398d968…` → `165799a2…`），旧产物记的是旧算法的数，故本轮必须重打包一次——这类动作以后要显式说出来，否则下次看到指纹对不上，第一反应会是「源码被人动了」。**读数**：全量门禁两遍 rc=0（第一遍红在 D121，修后两遍全绿）；G18 自检 10 条 / 正跑 5 条 ok（新增 `✓ 登记的死状态仍然没人写入：AUDIT_PERSIST （账没烂）`）/ 13 态一致 / 终态集合一致 / 33 条定理 / `lake build` 通过；G14 指纹 `165799a2ae18…`；覆盖率 93.3%（本轮不改 MoonBit 代码，264/292 不变）。**边界四条**：① `revived` 只在白名单非空时判（空表没什么可烂的，不制造空转的 ✓）；② 复活检测与死状态扫描同源同限——只认 `advance_push(` / `transition(` 实参，将来若有别的迁移入口它看不见，写在脚本注释里；③ 行尾归一之后，**行内**的 CR 也一并被抹掉（静态源码里不该有，但这是一个已知的宽容）；④ **D106 仍未关闭**：本轮只做到「谁想悄悄关掉它，门禁会拦住并要求改写结论」，改不改规范、接不接线仍是人的决定。
- [x] T085 规范从来没参与过对表（第六十九轮完成，登记 D122）：起因是上一轮查 `AUDIT_PERSIST` 时的旁注——「不只它，十三态全都只有名字」。FR-013 写的是「MUST 覆盖十三态及**全部合法迁移**（含 WORKING→CONFLICT_ESCALATE→… 分支）」：这句话声称覆盖一个集合，而那个集合从来没被列出来过，只给了一个分支当例子。**取证**：`spec.md` 无过渡表、`plan.md` 无（都只有名字清单，plan.md:124）；表只存在于 `core/task/task.mbt:16 legal_transitions`（13 条）与 `proof/Apo/Status.lean` 的 `next`（13 条抄本）。G18 从 T077 起守的是这两者——**同一份东西的源与抄本**：改一条边，两边一起改、两边一起绿，规范一动不动也完全说得过去。**修法**：`spec.md` 在 FR-028 后新增「FR-013 附：状态过渡表」，13 行穷举（`| 从状态 | 合法目标状态 |`，构造子用反引号包）；`check_proof.sh` 新增 `spec_counts()`（锚 `^#### FR-013 附`、按 `|` 分列、右侧 `collect()` 抓反引号构造子、表头与 `---` 分隔行跳过、「（无出边，终态）」解析为空集正好与代码侧 `ABORTED:` 同形），与 `moonbit_counts` 逐条 `diff`。三方成环：**spec ←→ 代码 ←→ Lean**，正跑读数 `✓ 规范过渡表与代码逐条一致（13 态，spec.md ←→ task.mbt）`。**必须写在明面上的代价**：这张表是**从既有实现追认来的，不是从需求推导来的**；追认会把「实现已经这样了」写成「需求本来如此」，所以本轮只穷举、一条边都没改。**追认立刻给出的两件事**（代码里读不出来、排成表一眼可见）：① `COMPLETED` 有出边而 `ABORTED` 没有，故 `task.mbt:12` 那句注释「任意活跃态可 → ABORTED」对 `COMPLETED` 不成立（即 T077 的 `completed_cannot_abort`）；② `COMPLETED → AUDIT_PERSIST` 是全表唯一一条通向「规范无定义状态」的边（D106）——它现在显形在规范里，不再只埋在某个 `advance_push` 的调用点。**D122（自检样本形状 ≠ 真实形状）**：第一版解析器退出条件是「遇到第一个非表格行就结束」，自检 12 条全绿、正跑却 `✗ spec 侧解析到 0 条状态出边（应为 13）`——真实那张表上方有三段说明文字，锚与表之间第一个非空非表格行就把它关掉了，而自检临时表里锚下紧跟就是表。与 D120 同族（那次是五条负向用例共享一个红因）。修法：退出条件改成「遇到下一个 `#` 标题」，并把这次踩坑写进注释。**可复用判据：解析器的结束条件该由文档骨架定（下一节标题），不该由内容形状定（第一个非表格行）——前者是结构，后者是排版习惯，后者会变。** **负向**（真仓库）：把 spec 表里 `WORKING` 的 `CONVERGED` 改成 `AGGREGATE`（条数不变、指向变了）→ `✗ 规范过渡表与代码不一致` + 只列一行 `< WORKING:ABORTED,AGGREGATE,CONFLICT_ESCALATE / > WORKING:ABORTED,CONFLICT_ESCALATE,CONVERGED`，`NEG_RC=1`；恢复后 `BACK_RC=0`。13 条里错一条时说「不一致」不够，得说清哪一条。自检 10 → **12 条**（⑪ spec 侧多一条出边会红、⑫ spec 侧少一个状态会红）。**附带修复**：上一轮写 6.45 时把 `TESTING.md` 的 `## 7. 规范漂移迁移说明` 标题行连同锚点一起替换掉了（正文还在、标题没了），本轮补回——这类「用标题当 Edit 锚点、new_string 里却没把它带回去」的失误在长文档里不会报错，只会在下一次导航时露出来。**边界四条**：① 规范侧只对「过渡表」这一件事，FR 里「MUST 覆盖全部合法迁移」的其余含义仍靠人读；② 追认性质未变——表说的是「现在是什么」不是「应该是什么」，若产品认为某条边不该存在，红的会是代码而不是表；③ 表被改成列表或锚点标题改名会让解析到 0 条，`sp_n -ne EXPECT` 会先红，不会静默比空集；④ 本轮不改 MoonBit 代码，用例数与覆盖率不变。
- [x] T086 把「只能靠人」变成门禁，以及它第一次跑就抓到了我（第七十轮完成，登记 D123 第 4 次 / D124 / D125）：上一轮把 D123 写成「门禁覆盖不到，只能靠人」，本轮把它当待办——「覆盖不到」不是结论。**取证**：三次事故是同一个动作（用一行标题当 `Edit` 的 `old_string`、`new_string` 里没把它带回去），被吃的分别是 `TESTING.md` 的 `## 7. 规范漂移迁移说明`、`quality-log.md` 的 `## 逃逸缺陷回写通道（L4 外环）`、第六十九轮「### 边界」下的第 ① 条（标题与 ② 粘成 `### 边界；② 追认性质未变…`）。三次都当场发现，而「当场发现」靠的是恰好又写到附近。**修法**：新门禁 G20 `scripts/check_doc_structure.sh`（纯本地），三件事——① 6 份登记文档的二级标题清单与基线 `spec/apo-orchestrator/doc-structure.tsv` **逐条对齐（顺序也算）**：删一节→第 N 个标题对不上、改名→同位置文本不同、中间插一节→后面全部错位，三种都报「基线 / 实际」两行原文；② 报告 HTML **19 类成对标签**开闭数必须相等；③ `<section>` 数 == `<h2>` 数（比配平更严，能抓「段尾被截断、整节丢了半截」）。正跑读数：66 条标题 / 19 类标签全平 / 71 节。**D124（本轮最值钱，揭穿的是我自己）**：报告配平我手工打印了三十多轮，每轮 `p=459/474`、每轮写「差 15 为既有基线」。写进脚本时才第一次去查那 15：`<p>` 459 + `<p class=` 15 = `</p>` 474——差额全部来自 `<p class="callout">`，我的正则用精确的 `<p>` 漏掉了带 class 的开标签。**一个从未被解释的读数，被「基线」这个词合法化了三十多轮**；改成正则 `<p[ >]` 后 19 类标签全部差 0。与 D118（mtime）/D121（行尾）同族，但更难看：那两次是选错代理指标，这次是**数数数错了，再用「基线」把错数固定成正常**。**自检 7 条**（一致 / 删节 / 改名 / 插节 / 少 `</div>` / `<p class=…>` 计数 / 补回为绿），第 ⑥ 条刻意两处设计：样本里故意不写裸 `<p>`（正则退回 `<p>` 时开标签数成 0 立刻红）、**直接断言计数而不是脚本退出码**（① 已在断言退出码，两条只断言同一件事等于只有一条，D120）。自检样本第一版只造 `README.md`，其余五份登记文档缺失 → 第一条红在「缺少登记过的文档」，与要验的东西无关（**D122 的坑，上一轮刚记下、这一轮立刻用上**），改成六份全造。**端到端负向（真仓库）**：删掉 `TESTING.md` 的 `## 7.` 标题 → `✗ 二级标题少了 1 条（基线 9 → 实际 8）` + `✗ 第 8 个二级标题对不上 / 基线 ## 7. 规范漂移迁移说明 / 实际 ## 8. 成熟度与演进`，`NEG_RC=1`，恢复 `BACK_RC=0`；从报告删一个 `</div>` → `✗ <div> 403 / </div> 402（差 1）`，`NEG2_RC=1`，恢复 `BACK2_RC=0`。**方法论附带**：`NEG2_RC` 第一次读到 0，因为用 `| Select-Object -First 4` 接输出、管道提前终止把退出码吃了——改成 `*>` 重定向才拿到真值 1（读数取错方式，和没有读数一样）。**D123 的第 4 次，在新门禁被写出来的同一天**：写 `TESTING.md` 的 6.47 节时又用同一手法把 `## 7.` 标题吃掉，这次 G20 立刻红并报出「基线 9 → 实际 8」——**本轮唯一一条不是构造出来的负向读数**：没有实验设计、没有先改坏再改回，就是手又滑了，护栏把它接住。**D125**：把第七十轮写进 `quality-log.md` 时用 `IndexOf("## 逃逸缺陷回写通道（L4 外环）")` 定位，而该串在文件里有两处（第六十九轮那句引用 + 真标题），`IndexOf` 取第一个 → 整节插进引用句中间、句子被切断、还造出一个假二级标题；`git checkout --` 恢复后改 `LastIndexOf` 重插才落对。判据：**插入/替换前先数锚点出现次数（期望恰好 1）**，多于 1 就加长上下文或明确定位，不用「第一个命中」当唯一性证明。**门禁接入**：`quality_gate.sh` 末位新增 G20（自检条目名从日志取，沿用 D110 的写法），文件头门禁清单加一行；`README.md` 与 `TESTING.md` §5 的 CI 对照表各加 G20 行，并在表后写明「G18/G19 不在表里不是漏登，『不进 CI』是一个决定」。**边界四条**：① 它挡「无声消失」，不挡「有声变更」——每加一节都要 `--update`，人会习惯性跑，所以「一轮内加了又删」这种往返它看不见；② 只查二级标题（第 3 次事故吃的是三级标题下的条目，那次能红靠的是 HTML 配平那条）；③ 只数标签个数，不验证嵌套（`<div><p></div></p>` 看不出）；④ 开标签要求 `<tag` 后紧跟空格或 `>`，`<p` 后直接换行的写法逃逸——这是现状描述，不是保证。
- [x] T087 第二遍全量门禁红了，而第一遍是绿的（第七十轮附带完成，登记 D126）：第二遍 G14 报 `✗ 只读探针返回 1` / `[2/4] 首屏：正在加载 APO 编排台…` / `[3/4] 首屏判据不成立：缺顶栏计数「任务 N」`，单跑立刻绿（`[2/4] 首屏：APO 编排台 | 任务 0 | 消息 3`）。同一份产物、同一份源码、指纹一致（`165799a2ae18…`）→ **不是回归，是竞态**。**根因**：`check_desktop_runtime.sh` 等到「CDP 端口通」就跑探针，而 CDP 端口通的是 DevTools 协议、比「应用把 DOM 挂完」早得多；探针里 `Wait-DomReady` 等的是 `document.readyState` 不为 `loading`——**应用自己的占位符「正在加载 APO 编排台…」同时满足这两条**。判据（D111 的 `Test-FirstScreen`）没错，错的是**去问它的时机**。**修法**：判据一个字没改，改「什么时候问」——不成立就再等 250ms 再看，直到成立或超时（`scripts/proton/desktop_smoke.ps1` 新增 `-FirstScreenWaitSec`，默认 12s）；超时仍不成立才红，且文案带等待时长，把「等不到」与「判据不成立」分开。**正向**：`-Probe` 绿，且正常启动时**不打印**「首屏在 Xs 时成立」——第一次就读到了，等待没白等；`check_desktop_runtime.sh` 默认单跑 `EVIDENCE: cond=verified`。**负向（关键，证明等待不会把真红等绿）**：`--inject` 删掉「审计日志」分区后跑同一探针 → `[3/4] 首屏判据不成立：缺分区（匹配 /审计日志/）（等了 12.2s / 上限 12s）`，`RC=0`（脚本层面 `--inject` 的期望正好是「注入后探针必须红且原因指向具体分区」），随后 `✓ 重启后首屏恢复（判据通过）`、`EVIDENCE: cond=verified+inject`。**如果只是「多等一会」，这条会变成绿——它没有。** 改动只在 `scripts/proton/desktop_smoke.ps1`，不在源码指纹集合（`dist shell desktop/app core` 的 `*.mbt`/`*.js`）内，指纹未变、无需重打包。**这条缺陷的价值不在于它被修了，而在于它是「两遍读数不一致」才暴露的**：第一遍绿、第二遍红、第三遍绿——若每轮只跑一遍，它会在某天以「门禁偶发红」的形态被人当成噪声重跑掉。**边界**：① 12s 是实测上限（冷启动 1–3s 出首屏），不是理论保证，机器更慢时该调大参数而不是放宽判据；② 等待只在「判据不成立」时发生，判据本身仍是硬判据；③「一次等 3 秒」（竞态）与「每次都等 3 秒」（启动慢）是两件不同的事，本条只保证前者不被误判成红，后者只在日志里留读数、不报警，要不要变成门禁本轮不决定。

- [x] **T088 · G20 加「小节编号递增 + 跳号区间对基线」**（第七十一轮，2026-12-22）
  - 取证：`TESTING.md` 的 `### 6.N` 序列是 `1…11` 然后直接 `38`，26 格断口。查下去不是「26 节被删」：`6.11` 一节里装着第三十二轮到第六十轮的全部内容，编号在第三十一轮之后停了三十轮，T077 恢复时按印象续写成 `6.38`（D127）。
  - 判决：**不补造那 26 个编号**。三十轮的真实记录在 `quality-log.md`；拆 6.11 只会造空壳并打断已有证据链。新增 `### 6.12 断口登记` 说明「断在这里是因为当时没编号」。
  - 判据：`### 6.N` 严格递增 + 无重复（跳号**不**判红，但打印跳号区间）；**跳号区间进基线 `# @TESTING.md-gaps`，变了就红**——第一版只查递增，删掉一整节时序列仍递增会被判绿（负向已取证）。
  - 坑：① 自检样本里 `--update` 写在加小节之前 → 基线登记空区间（D122 同族，上一轮刚记过，本轮又踩）；② 判「有没有登记」不能用「值是否为空」，空值是合法登记（= 没有跳号），必须 `grep -q` 判键在不在。
  - 自检 7 → 11 条；正跑 `RC=0`（24 节 / 跳号 13-37）；负向删 6.47 → `NEG=1`（报「跳号区间变了」）；恢复 `BACK=0`；G12 `RC=0`。
  - 本轮不改 MoonBit 代码，指纹未动（`165799a2ae18…`），免重打包。

- [x] **T089 · G20 加「quality-log 轮次台账」+ 把正跑从 18.3s 降到 4.4s**（第七十二轮，2026-12-22）
  - 起因：§6.49 边界①「quality-log 轮次标题格式不统一，本轮不做」——那就是本轮的活。
  - 取证：68 个标题含「第 N 轮」，序列缺 1 / 32 / 35 / 36。逐个查清：第 1 轮标题没写「第一轮」；第 32 轮内容以加粗行挂在第三十一轮节里；第 35~36 轮是标题里显式合并（`第三十五~三十六轮` 只匹配到 `第三十五`，`三十六轮` 前无「第」）。四条都是登记的事实，不是错误（D128）。
  - 判据：只判「顺序」不判「次数」——去连续重复后严格递增 + 序列与基线 `# @quality-log-rounds` 逐项一致。不判重复：`### 门禁读数（第七十一轮）` 这类小节标题重复轮次名合法，按「重复即红」判这份文档第一天就违例。
  - D129：正跑 18.3s → 4.4s。二级标题逐条比对改一次 `cmp`（红时才 `diff`），报告配平改「一次 `grep -oE` 抠 19 类标签 + `sort|uniq -c` + 一次 awk」。中途「一次 awk 扫 38 次 match」反而 8s（match 回溯）。
  - D130：awk 里写成 `close[t]++`（内置函数名）→ 语法错误 → tsv 空 → while 不循环 → 三条判据全假绿（含「0 节 == 0 标题」）。加守卫 `n_rows == n_tags`，配平通过条件改为 `html_bad == 0 && n_rows == n_tags`。零输入不能算通过。
  - 自检 11 → 13 条（⑫ 删一轮标题、⑬ 轮次倒序；两条断言红因不同）。样本补三个轮次标题且写在 `--update` 之前（D122）。
  - 读数：正跑 `RC=0`（68 条二级标题 / 73 节 / 25 小节 / 跳号 13-37 / 轮次 68 项）；自检 13/13（73s）。本轮不改 MoonBit 代码，指纹未动。

- [x] **T090 · G20 加「报告小节编号 1..N 连续」+ 把报告 §22/§23 的物理顺序改回来**（第七十三轮，2026-12-22）
  - 起因：上一轮把「轮次顺序」做成了判据，收尾时用同一条思路问了一句从没问过的话——报告 74 个小节的编号是**手工写**的，那编号对不对。
  - 取证（D131）：`grep -oE '<span class="n">[0-9]+</span>'` 读出 `1 2 … 21 23 22 24 … 74`，**§23 被插在 §22 前面**。§22「心跳：时钟不走，超时永远不成立」、§23「定时器接上去…」且 §23 首句「上一轮把心跳做成了判定」指的就是 §22 —— 读者先读到结论再读到前因。插 §23 时只确认「插进去了」和「标签配平」，没回头读顺序。
  - 当时三条报告判据全绿（19 类标签配平 / `section` 数 == `h2` 数 / 每个 h2 都在）——**没有一条会问「顺序」**。与 D128 同形：判据覆盖了「有没有」，没覆盖「是不是这个」。
  - 修法：① 按行交换两块（行数 3646 不变，序列变 `1..74`）；② 新判据 `<span class="n">N</span>` 必须 1..N 连续，三条红因独立——读到 0 个（判据失效）、个数 != `<h2>` 数（有标题没编号）、第 N 个不是前一个 +1（插错位置/改了号）。取「连续」不取「递增」：报告是 1..N 流水号，而 `TESTING.md` 的 `### 6.N` 是跨主题编号、跳号是历史事实，两者正确判据本就不同。
  - 自检 13 → 15 条（⑭ 两节对调 → 断言「报告小节编号不连续」；⑮ 抠掉第二节的 span → 断言「有标题没编号」）。样本从单节 `<h2>1</h2>` 改成两节带编号（单节验不出顺序，D122 第三次派上用场）。
  - ⑮ 第一版用 `grep -v '<span class="n">2</span>'` 把**整行 h2 一起删了**，先红的是「`section` 2 / `h2` 1」，⑮ 打印「红了但原因不是编号缺失」——判据没错，是负向样本撞到另一条判据（D120）。改成 `sed` 只抠 span 才落对红因。
  - 真实形状负向（真仓库）：对调报告里 22/23 两个号 → `✗ 报告小节编号不连续：第 22 个是 23，前一个是 21`，`RC=1`；还原 `RC=0`。
  - 读数：正跑 `RC=0`（判据落地时 74 节 / `1..74`；写完文档后 75 节 / `1..75` 连续、19 类标签配平、69 项轮次、70 条二级标题）；自检 15/15（85.8s，比上轮 73s 慢 12.8s，两条用例各多跑一次全量正跑）；两遍全量门禁 `A=0` / `B=0`。本轮不改 MoonBit 代码，指纹未动（`165799a2ae18…`），免重打包。
- [x] **T091 · 新门禁 G21「命令表四方对照」：16 条命令写着四遍，从来没有人对过**（第七十四轮，2026-12-22）
  - 起因：清待办时问了一句朴素的话——16 条斜杠命令一共有几个地方在写。四处：`engine.mbt` 的 `/help` 文案、同文件 `parse` 分支、README §3 表格、`spec.md` FR-002 + 正文示例。各自演进，没有任何东西对过。
  - 取证（D132）：规范正文第 68 行 `/escalate <group-id>`、`/humanjoin <session-id>`；实现是 `/escalate <task-id>`、`/humanjoin [group-id]`。`/escalate` 把「升级哪个任务」写成「升级哪个组」，`/humanjoin` 把「往哪个协同组插话」写成「哪个会话」（`SessionId` 存在，但那是审计里人工会话的编号，不是入参）。三处不影响编译/测试/任何既有门禁，只影响照着文档敲命令的人。
  - 修法：`scripts/check_command_table.sh` —— ① `/help` 表 == 基线 `command-table.tsv`，且自称「命令表（N）」必须真是 N 条；② `parse` 分支集合 == `/help` 表；③ README 表格逐行逐字一致；④ FR-002 集合 == `/help` 表，且两份活文档里带占位符的命令参数名必须一致。修的是规范不是实现（`/escalate` 收 `TaskId`、`/humanjoin` 收 `GroupId`）。
  - D133（三次错，全在写判据的过程中）：① `help_rows` 扫整个 `engine.mbt`，parse 分支的 `"/help" =>` 字面量被当成表项，取证第一次读数本身就错；改成先定位「APO 命令表（N）」行。② `scan_ph` 连裸命令也判，一次 52 条假红；加 `[[ -n "$rest" ]] || continue`。③ 第 4 条原为逐字比，spec 里 4 处 `<task-id>`/`[task-id]` 全红——那只是行文占位符，不是声明必填；改成表格逐字、散文只比参数名（拿排版当语义会造不影响任何读者的红）。
  - 自检九条（一致 / README 多命令 / README 占位符 / 规范正文参数名 / help 表漂移 / parse 少分支 / FR-002 漏项 / 重建为绿 / 基线缺失），0.8s；第 ⑨ 条基线缺失必须红（D130 同族：零输入不算通过）。
  - 接入：`quality_gate.sh` 末位 G21（自检条数从日志取）、文件头清单加一行；README 门禁表 + TESTING §5 表各加 G21 行；TESTING 新增 §6.52；quality-log 第七十四轮；报告 §76。- T092 远端取证的时间窗（D135 / D136，第七十六轮）
  - 起因：上一轮登记「同一 workflow 连续两次卡在 queued，不像偶发」，猜并发组或 workflow 自身问题。
  - 取证（D135）：`stable_check.yml` 无 `concurrency:` 段，6 个 job 无塞点；抓最近 25 条 run 真值 —— `#104` FAILURE 16m15s、`#103` FAILURE 15m3s、`#102` SUCCESS 1m41s、`#101` FAILURE 15m4s、`#100/#99` SUCCESS。三个连续 failure 全是平台侧 server-all（6/6 `Internal server error`）。两轮读到的 queued 只是「读的那一刻」。
  - 修法：① `ci_status.sh --wait <秒>`（每 30s 复查到「要判的 run」有结论，预算用完如实退 2，非数字退 2）；② pending 加「已 X 分钟」+「排队不是结论」提示；③ `wait_pick()` 抽纯函数供自检钉住；④ D136 `fetch()` 抖动重试 3 次（退避 2s/5s，400/401/403/404 不重试）。
  - 读数：自检 16/16；`--expect-sha 1b895ee --wait 120` 第 1 次即「都有结论」→ 平台侧（退出码 3）；`--run 9999 --wait 31` 39s 走完、如实「仍无结论」（退出码 2）；`--wait abc` 被拦（退出码 2）。
  - 边界：`--wait` 只保证等到结论不保证绿；平台侧归因依赖公开 annotation；三次重试仍失败即「读不到」，不编结论。

- T093 工具链版本对齐（D138 + D139，第七十七轮）
  - 起因：`stable_check.yml #106` 三平台同时红在第一步 `format diff`（`moon fmt` 后 `git diff` 不干净，7 文件），本机 `moon fmt --check` 绿。
  - 取证：本机升到最新 stable `0.1.20261218`（原 `0.1.20261126`）；LF 检出上复现 CI 做法 → 零 diff；`setup-moonbit` 的 `version` 只认 `latest|nightly|pre-release`，钉不住版本号。
  - 修法第一版（被推翻，D139）：`moon-toolchain.txt` 真值源 + composite `.github/actions/moonbit` 按文件装 + 5 处 `uses:` 全换，推 `681b6ca`；16 秒后 `pages-deploy #108` / `ui_gate #101` 红在 `Install MoonBit toolchain`。实测 `binaries/0.1.20261218/...` 与 `cores/core-0.1.20261218.tar.gz` 均 403、`binaries/latest/...` 200——官方 CDN 只发通道别名，`unix.sh` 拼 `binaries/$version/...`，版本号装不出来（Windows 脚本退回通道，故本机「装上了」）。
  - 修法第二版（定稿）：workflow 回到 `setup-moonbit`（通道 latest）+ **装完紧跟** `check_toolchain_pin.sh --ci`（runner 版本 ≠ 文件即红，打印「升这一行 + 跑 moon fmt 看 diff」）；删 composite；G22 改判据（版本行形如 `0.1.YYYYMMDD` / composite 不许复活 / 装了工具链必须紧跟比对且顺序在后 / 本机版本一致）。
  - 读数：G22 自检 6/6；三模式实跑 `check_toolchain_pin.sh` 绿、`--ci` 绿、`APO_MOON_VER=0.1.20261220 --ci` 红并打印两行修法（退 1）；新版工具链下 `moon fmt --check`、`moon check --target native --deny-warn` 均绿，无 `.mbt` 改动。
  - 边界：只把漂移从「7 文件 fmt 红」换成「一条比对步红 + 一句怎么改」，挡不住漂移本身；`--ci` 在真实 runner 上的行为由下一次推送证明；升级手工，不追最新只追同版。

- [x] **T094 · 新门禁 G23「门禁清单四方对照」：一共几道门禁，四个地方说四个数**（第七十八轮，2026-12-30）
  - 起因：清待办时问了一句朴素的话「我们一共几道门禁」。四处答案各不相同——脚本实跑 **22**（`step "G…"` 行，任意缩进）、同脚本头部「门禁清单」块 **21**、`README.md` §5 表 **20** 行、`dev-workflow.md` §2 表 **13** 行而 §1 散文写「**十一道**一次跑完（G1–G11）」。**没有一道门禁读这四份清单中的任何一份**（D140）。照着 `dev-workflow.md` 做的人会在 G11 收工并以为跑完了，而 G12/G13/G16 每轮都在跑。
  - 取证（形状缺陷五条）：**D141** 取样正则 `^step "G` 顶格只能数到 20——G7 在 `if` 里、G10 在 `ui_gate()` 里都缩进；`TESTING.md` 门禁号在第二列，同一正则读成 **0**（假绿，D130 同族）。**D142** `--fast` 的 `G3 快速测试` 与完整模式 `G3 四目标静态检查` **撞号**（真正跑测试那步叫 G4）。**D143** `TESTING.md` §5 第 133 行空行把一张表劈成两张，G21 被劈进第二张。**D144** G22 的 step 标题与注释仍写「workflow 全走 composite」，而 composite 上一轮已 `git rm -r`。**D145** `pass "$(grep -m1 '^✓ 工具链版本三处一致' …)"` 而脚本成功行已改 `✓ 工具链对齐：…` → grep 无命中，**打出一个没有内容的绿勾**。
  - 修法：① 新建 `scripts/check_gate_table.sh`（**G23**），真值 = 每个 `step "G<n>"` 行（任意缩进）+ 升序去重，六条判据——头部清单块 == 真值 / 同号不许两个 step / `README.md` §5 表 == 真值且升序 / `dev-workflow.md` §2 表 == 真值且升序 / §1 散文「N 道」的 N == 真值条数（中文数字判红并说明读不出）/ `TESTING.md` §5 表 ⊆ 真值（该节自定位为「本地有 CI 也要有对应」的子集）。空行后跟 `| --- |` 算另起表（合法），夹在表中算劈开（D143 判红）。② `quality_gate.sh`：头部补 G16/G23、G22 描述去 composite、`--fast` 第三步改名（D142）、G22 grep 改 `^✓ 工具链对齐`、`pass()` 加**空读数守卫**（D145）、末尾新增 G23 两块调用（先 `--selftest` 再正跑）。③ 四份清单补齐 **23 道**：README §5 升序 23 行（补 G12/G13/G23，G22 从第 8 位挪到 G21 之后）、dev-workflow §1 改「23 道门禁（G1–G23…）」+ §2 表 13→23 行、TESTING §5 去空行 + 补 G23 行 + 换回升序。
  - 自检 **12/12**，其中第 ⑦ 条把样本里的 G7 **缩进两格**——D141 钉在样本形状里而不是注释里；第 ⑫ 条零输入必须红（D130 同族）。
  - 真形状负向三条（真仓库，改坏→读数→恢复→复读）：删 README 的 G12 行 → `✗ README §5 表格：少了「G12」——脚本在跑，清单没写`（`NEG1_RC=1`，恢复 0）；散文条数改 22 → `✗ dev-workflow 说「22 道门禁」，脚本里实跑 23 道——照着它做的人会以为剩下的不存在`（`NEG2_RC=1`，恢复 0）；删头部 `#   / G16` 行 → `✗ 脚本头部清单少了「G16」——它在脚本里会跑，却在自家目录里没有`（`NEG3_RC=1`，恢复 0）。
  - 读数：正跑 `rc=0`（`✓ 头部…一致（23 道）` / `✓ README…23 道…升序` / `✓ dev-workflow…23 道…升序` / `✓ 散文条数与实跑一致（23 道）` / `✓ TESTING §5 表格：22 道…（子集）`）；全量门禁（`UI_GATE=0`）`rc=0`，G22 实跑行确认为 `✓ 工具链对齐：moon-toolchain.txt=0.1.20261218 / workflow 装完即比对 / 本机 moon=0.1.20261218`。
  - 本轮自己犯的错（登记）：**D123 第 5、6 次**——重排 README 表时 `drop={"G22"}` 却忘放回，**整行丢失**（从 `git show HEAD:README.md` 取回 602 字符原文）；改 TESTING 时 `new_string` 漏带 **G21 行**，被吃掉后补回。首版 `set_diff` 语义写成「B − A」，红因标签把「缺 G16」报成「多写了 G16」，改为「A − B」。**D146** 说明段原样抄旧错话「十一道门禁一次跑完（G1–G11）」→ G23 当现行声明判红（判据读不出「这是引用」），改写为「把条数写成了「十一」（G1–G11）」后转绿。**D147** 首版头部判据扫整个头部注释块，说明段里也有「G16」字样 → 删清单行的负向**竟然没红**；改成只读「`# 门禁清单：` 行 + 连续 `#   / ` 续行」才正确变红——**「这个号在文件里出现过」不是「这个号在清单里」**（T091 第 ① 条同族）。
  - 附带 **D148**：报告 §77 标题原写「第七十五轮」，实为 T092 = 第七十六轮，本轮顺手改正（没有新增判据）。
  - 边界五条：① 判「清单 ↔ 实跑」与升序，**判不了括注里的执行顺序是否还准确**；② 「按编号升序」是定下的约定，改约定得同时改判据；③ TESTING §5 按子集判，该节结构再变判据要同步；④ 头部只认 `# 门禁清单：` + 连续 `#   / ` 续行，换个格式写清单会红（刻意）；⑤ 条数必须写阿拉伯数字，中文数字判红不猜。
  - 远端：推送 `510166f` 后 `--expect-sha 510166f --wait 900` 读到三条 success（`stable_check #111` 1m58s / `ui_gate #104` 1m52s / `pages-deploy #111` 40s，退出码 0）——G23 在真实 runner 上同样绿。顺手归因旧红：`9bd7396`（T093c）的 `#110` failure 15m03s 是平台侧 server-all（6/6 `Internal server error`，903s = 中位数 7.2×），不是门禁结论。另把 `ci_status.sh` 头部注释里遗留的「本地十一道门禁」改成不带数字的「本地门禁全绿」——同一族问题不该在脚本注释里留一个会漂的数。
- [x] **T095 · 接入测试框架 `walkzzz/mtest`，并给「接上了」配一道能判假的真门禁（G24）**（第七十九轮，2026-12-30）
  - 起因：用户说「接入 测试框架」，并贴出 `D:\forMoonbit365\MTestFramework\mtest` 上 `moon publish` 的输出——`walkzzz-mtest-0.1.91.zip` 打包解压校验全过，`Server status: 200 OK`。问题因此不是「要不要接」，而是**接进来之后怎么证明它真在跑**。
  - 发现协议：mtest 不认配置文件、也没有 `moon test --xxx` 开关，它靠约定装载——**找导出 `pub fn mtest_register(registry: TestRegistry, fixtures: FixtureRegistry)` 的包**。所以「接入」= 造这样一个包 + 一个装配 runner。
  - 落地五件套：① `mtest_suite/`（`supported_targets = "native"`；import mtest + `core/{audit,crypto,task,types}` + `moonbitlang/core/test`；`suite.mbt` 导出 `mtest_register`，注册 **12 个用例**：十三态出边表 1 条、迁移真值 7 条参数化、审计 2 条、任务 2 条）；② `cmd/mtest_runner/`（`pkgtype(kind: "executable")` + native；`TestRegistry`/`FixtureRegistry`/`PluginBus`/`RunOptions.with_verbose(true)` → `run_with_plugins` → `render_summary` → `@env.exit(summary.gate().exit_code())`；另留 `APO_MTEST_EMPTY=1` 空执行探针）；③ `scripts/mtest_suite.sh`（**G24**）；④ `quality_gate.sh` 头部 +1 行、末尾 +2 块（先 `--selftest` 再正跑，日志 `_build/gate_mtest_selftest.log` / `_build/gate_mtest.log`）；⑤ 四份清单升到 **24 道**（README §5 / dev-workflow §1 散文与 §2 表 / TESTING §5 子集 23 道）——接进来就必须同时把 G23 的账对上。
  - 编译期四次教训（都写进代码注释与 §6.56）：包**不能叫 `cmd/mtest`**（黑盒隐式别名 `@mtest` 与框架撞名 → 0029 warning，`--deny-warn` 下红）；`fn main` 必须在 `pkgtype(kind: "executable")` 包里（否则 4069）；`supported_targets` 不写会让 wasm-gc/js 也去编 webdriver/lua 依赖链；`@test.assert_true` **不存在**（只有 `assert_eq`/`assert_not_eq`/`assert_raise`/`expect_error`/`fail`，改自写 `check()`），`fn { }` 匿名闭包该版本解析失败（用例体写成具名函数），`add_parametrized` 的 axes 是笛卡尔积（逐行配对要用 `add_parametrized(name, Array[String], f)`），`@env.get_env_var` 回 `String?`（只能与 `None` 比）。
  - G24 判据：`judge()` 六条红因（读不到 `total` / runner 非 0 / `total ≤ 0` 零用例不是绿 / `total ≠ 基线 12` / `failed ≠ 0` / `passed ≠ total`）+ 正跑三条实事（日志 `^\[PASSED\]` 行数 == 12 / 空执行 `APO_MTEST_EMPTY=1` 必须非 0 退出）+ `--selftest` 六条（一致 / 零用例 / 有失败 / 跳过混绿 / 空读数 / 基线不符）。
  - 读数：`moon run cmd/mtest_runner --target native` → `12 run, 0 failed`（`total=12 passed=12 failed=0`）；`APO_MTEST_EMPTY=1` → `0 run` 且 `EMPTY_RC=1`；三目标 `check --deny-warn` 0 错 0 警；G24 自检 **6/6**、正跑三 ✓；G23 判 **24 道**（TESTING 子集 23 道）。
  - 真形状负向：把真值表 `("COMPLETED->ABORTED", …, false)` 改成 `true` → 退出码 **1**、日志点名 `FAILED default::迁移合法性[COMPLETED->ABORTED]` 与「应合法，却被判非法」；恢复后 `BACK_RC=0`、12 用例回全过——**判据能判假**。
  - 本轮登记 **D149**：「接上了」是假绿。注册表空（0 用例）/ 用例过滤写错（一个没跑）/ runner 只打印不 exit（退出码恒 0），三种病都编译通过、进程正常结束、日志有字，**全绿**。所以判据必须是数出来的数字对得上基线，不是「跑起来了」。已写进 README 的 G24 行与 `mtest_suite.sh` 头注释。
  - 自己撞的墙：全量门禁第一遍 **rc=1，红在 G1**——三个新 `.mbt` 没 `moon fmt`；`moon fmt` 后重跑 rc=0。`moon fmt` 顺带重写了 `core/engine/execution.mbt` / `shell/ui/view.mbt` 的 mtime，但 `git diff` 为空（只有 LF/CRLF 提示），`git update-index --refresh` 后 status 干净，**不是内容改动**。
  - 本轮登记 **D150**（与 D149 是一对）：全量门禁 `rc=0`，但 G7 打出 `! 覆盖率 87.5% 低于告警线 90%`（上一轮 93.3%）——`moon test` 采集的覆盖率看不到 mtest 通道里执行的代码，`mtest_suite\suite.mbt` 0/152 与 `cmd\mtest_runner\main.mbt` 0/14 共 166 行全算「从未执行」。修法：新增 `mtest_suite/suite_wbtest.mbt`（2 个白盒用例：注册一次 + 12 个用例体逐个直调 + 专打 `status_of`/`transition_expect` 的未知名字拒绝分支）。读数：`suite.mbt` 149/152、`moon test` 264→**266** 全过、覆盖率 **93.1%**（2489/2674）；剩余 0.2 点全在可执行入口 `cmd\mtest_runner\main.mbt`（末句 `@env.exit`，`moon test` 里跑会杀掉测试进程，结构上不可覆盖）。D149 说「跑起来了不算跑过」，D150 说「跑过了也可能不计」。
  - 边界四条：① 判得了「12 个用例都跑过且都过」，判不了覆盖是否够（归 G7）；② `BASE_CASES=12` 是常量，增删用例必须同步改脚本，刻意让「加用例」被看见一次；③ 与 `moon test` 是两条并行通道，G4 不变强也不变弱，用例重叠是刻意的（快通道 vs 装配通道）；④ G24 **不进 CI**（native 编译 webdriver/lua 性价比低），远端仍只跑原有三条。
  - 远端：推送 `3361124` 后 `--expect-sha 3361124 --wait 900` 读到 `stable_check #113` 1m55s / `ui_gate #106` 1m55s / `pages-deploy #113` 57s，三条 success、退出码 0（G24 不进 CI，远端仍是原三条）。
  - 未决三条：G24 是否进 CI（现写「不进」，改要同步 §5 与 workflow）；7 条参数化用例落在 mtest 的 `default` suite，是否归到 `state-machine` suite 未定；**D106**（`AUDIT_PERSIST` 该接线还是该删）仍待人拍板，本轮未碰。
- [x] **T096 · 开工第一件事是「有没有人找我们」：收件箱闭环（G25）**（第八十轮，2026-12-30）
  - 起因：用户加流程——「如果开发的项目，首先检查自身项目是否收到 issues+pr，如果有则自动进入解决流程，然后修复后自动回复」。与 csiv-runtime 的「每一轮三步」一致：`upstream watch` + `inbox list` 是第一步，`inbox reply` 的回复必须带 `fixedIn` 与验证命令，缺一项直接拒。
  - 取证：仓库原先**没有任何脚本读过 issue/PR**，`dev-workflow.md §1` 第一步是「改代码」。三件事都能悄悄发生——新 issue 没人分诊、修好了一句不回、以及最隐蔽的「**0 条**」与「**没看过**」长得一样。登记 **D151**（D140 同族：没人读的清单等于没有）。更细一层：`csiv inbox list --json` 在零条时 `evidence.asOf` 是**空字符串**，所以快照必须自带 `collectedAt`。
  - 修法三段：① **收到没有** —— 新建 `scripts/inbox_check.sh`（**G25**）的 `--refresh` 跑 `csiv inbox list` + `csiv inbox triage`，写快照 `spec/apo-orchestrator/inbox-snapshot.json`；**读不到就不写快照**（让下一道判据红，而不是绿）。② **进不进入解决流程** —— 每条必须有出口，取值取自 triage 的 `route`（`fix-on-branch`/`review-then-merge`/`review-with-owner`/`ask-owner`/`clarify`）。③ **修完回不回** —— 已关的条目必须同时有 `fixedIn` 与 `verify`，且 `verify` 是可执行命令（`bash scripts/`、`moon `、`python -m ` 等前缀）；`--reply <编号> --fixed-in <版本> --verify "<命令>"` 走 `csiv inbox reply` 出草稿，`--submit` 才真发。
  - G25 判据七条（`judge()` 单一实现，自检与正跑同路径）：快照在且是 JSON / `repo` 对得上 / `collectedAt` 可解析且 ≤ 7 天 / `count` 与条数一致 / 每条 `exit` 合法 / 已关的 `fixedIn+verify` 齐 / `verify` 是可执行命令。零条 + 新鲜时间戳 = 绿；缺快照 = 红。
  - 读数：`--selftest` **9/9**；正跑 `rc=0`（`✓ 收件箱 0 条，每条都有出口；已关的都有 fixedIn+verify`）；真形状负向：快照塞一条 `i-99` 且 `exit` 空 → `✗ i-99 没有出口（exit=「」）`，`NEG_RC=1`，恢复 `BACK_RC=0`；快照 `collectedAt=2026-12-30T11:01:56+08:00`、`count=0`。
  - 接线：`quality_gate.sh` 头部 +1 行、末尾 +2 块（先 `--selftest` 再正跑，**门禁本身不联网**）；四份清单升 **25 道**（README §5 / dev-workflow §1 散文与 §2 表 / TESTING §5 子集 24 道），`check_gate_table.sh` 判绿；`dev-workflow §1` 固定顺序前面加第 **0** 步「先看收件箱」，顺序图改 `先看收件箱 → 改代码 → …`。
  - 出站（同一轮，用户要求「重新把缺口提交」）：`csiv upstream report --upstream walkzzz/MTestFramework --findings _build/findings_mtest.json --submit` 交了两条真事实缺口——**MT-001** 参数化用例无法归属到 suite（`CaseMeta::with_suite` 存在，`Param` 的 12 个 `with_*` 里没有 suite，`add_parametrized`/`add_parametrized_meta` 都不收 `CaseMeta`）→ `walkzzz/MTestFramework#6`；**MT-002** 承载 runner 的包不能叫 `mtest`（黑盒隐式别名 `@mtest` 撞框架同名，`--deny-warn` 下红）→ `#7`。账本 `.csiv/upstream/ledger.jsonl` 带 `number` + `issue`；`utream audit` 读回两条「还开着」（INSUFFICIENT，按口径开着的条目不算关）。
  - 提交前两次撞墙（反面教材）：① `--repo` 只给 `watch/sync` 用，`report/audit` 认 `--upstream`；拿 `--repo` 传仓库名 → 账本写成 `repo=upstream`（两条错账已按 `repo+id` 去重重写）。② `walkzzz/mtest` 是**包名**不是仓库名，`gh` 报 `Could not resolve to a Repository`；真仓库是 `walkzzz/MTestFramework`（`mtest` 是其子目录）。**包名 ≠ 仓库名。**
  - 边界四条：① G25 不联网，只判快照，所以不进 CI；② 判不了 issue 内容对错，只判有没有出口、修了有没有证据；③ 判不了回复发没发出去（草稿与已发在 csiv 账本里是两种状态）；④ 7 天过期是刻意的。
  - 远端：推送 `4eac006` 后 `--expect-sha 4eac006 --wait 900` 读到 `stable_check #114` 1m53s / `ui_gate #107` 1m53s / `pages-deploy #114` 49s，三条 success、退出码 0。
  - 未决三条：零条时 csiv 的 `asOf` 为空（我们用 `collectedAt` 兜底，要不要当作第三条缺口交出去未定）；G25 是否进 CI 未定；**D106**（`AUDIT_PERSIST` 该接线还是该删）仍待人拍板。
- [x] **T097 · 上游与出站账本：红在动手之前（G26）**（第八十一轮，2026-12-30）
  - 起因：用户说「继续」。按 csiv 三步跑开工第一步，`csiv upstream watch` 给 **INSUFFICIENT**：`assets/upstream.json 空着，等于没人看`——查文件，**这个文件根本不存在**。T096 只做了入站那本账。
  - 实测：上游本地 `D:\forMoonbit365\MTestFramework`（模块在子目录 `mtest/`）`moon.mod` = **0.1.94**、head `abc92b3`、`ahead 2 / behind 0`、tag 本地 `v0.1.94` / 远端 `v0.1.93`；`moon add walkzzz/mtest@0.1.94` 报 `has no version 0.1.94`（未发 mooncakes），所以 apo.mbt 只能钉 **0.1.91**。**上游前进两步、依赖没动、文档一个字没写。**
  - 登记 **D152**（两本账只读一本：空配置被读成「全部最新」= 「没人看」冒充「没问题」，D140/D151 同族）与 **D153**（两个读数陷阱：`audit --json` 的 open 行 `repro` 恒空；上游 `moon.mod` 在子目录，按根读 version 读成空 → 照抄就会永远红或永远绿）。
  - 修法：新建 `scripts/upstream_check.sh`（**G26**）三段——`--refresh` 跑 `csiv upstream watch` + `csiv upstream audit`（JSON 前有人话，`raw_decode` 抽取）+ 读上游 `moon.mod` 的 `version` 与依赖声明比对 → 写快照 `spec/apo-orchestrator/upstream-snapshot.json`（`watch[]`/`deps[]`/`openItems[]`/`closedItems[]`/`collectedAt`）；配置 `assets/upstream.json`（`repos[]` = `{name,module,slug,path,ref}`，`drift[]` = `{module,why,waitFor}`）；判十类红因：快照缺失/非 JSON、`project` 不符、`collectedAt` >7 天、配置空、声明的上游没读数、`behind ≠ 0`、依赖版本漂移未登记（`why`≥8 字 + `waitFor`）、开着的缺 `against`/`repro`、已关的缺 `fixedIn`。
  - 读数：`--selftest` **10/10**；正跑 `rc=0`（`✓ 上游 1 个都最新（behind=0），2 条开着的缺口都带 against+repro，0 条已关`）；真形状负向：快照里 `behind` 改 2 → `✗ 上游「mtest」落后 2 个提交 —— 红在动手之前：先 sync 再干活`，`NEG_RC=1`，恢复 `BACK_RC=0`。
  - 两个坑：① `upstream_version()` 多路径探测（根 → 模块名同名子目录），探不到返回空——**空判红不判绿**；② `ledger_fields()` 从 `.csiv/upstream/ledger.jsonl` 合并 `repro`/`against`（草稿与已发两条账，已发那条常缺 repro，只让非空值覆盖），仍缺则 `repro_from_body()` 取正文「### 复现命令」代码块。
  - 接线：`quality_gate.sh` 头 +1 行、末尾 +2 块（`--selftest` 后正跑，**不联网**）；四份清单升 **26 道**（TESTING §5 子集 25 道），`check_gate_table.sh` 判绿；`dev-workflow §1` 第 **0** 步扩成「先看两本账（入站 T096 / 上游与出站 T097）」。
  - 边界：判不了「上游会怎么处理那条 issue」；**不自动回上游**（回「已修」要上游新版本 + `fixedIn`，走 csiv 关单口径）；`behind=0` 只是「读得到且没落后」，读不到本地工作树判红；7 天过期是刻意的。
  - 未决：G24/G25/G26 是否进 CI；7 条参数化用例是否归 `state-machine` suite（MT-001 动机）；**D106**（`AUDIT_PERSIST` 该接线还是该删）待人拍板；csiv 零条时 `asOf` 为空要不要作第三条缺口。
  - 全量门禁两遍：第一遍打印 `全部质量门禁通过`（分离进程，退出码未截到），第二遍 **`rc=0`**；两遍均无 `✗`。提交 `195c9a8` 后 `ci_status.sh --expect-sha 195c9a8 --wait 900` 读到 `stable_check #116` success 6m11s / `ui_gate #109` success 1m59s / `pages-deploy #116` success 39s，三条 success、退出码 0（`stable_check` 6m11s 是冷缓存变慢，不是变红）。
  - 出站第三条（用户「重新把缺口提交」的延续）：`csiv upstream report --upstream walkzzz/MTestFramework --findings _build/findings_mtest2.json --submit` → **MT-003**「仓库根没有 `moon.mod`：模块在 `mtest/` 子目录，下游按仓库根读版本读不到」→ `walkzzz/MTestFramework#15`（复现 `test -f moon.mod || echo ...`；本仓库 G26 首版就是这么红在 upstreamVersion 读成空）。刷新后 `开着 3 条`，`judge rc=0`。
  - 三次提交的远端读数（均 `--expect-sha … --wait 900`、退出码 0）：`195c9a8` → stable #116 6m11s / ui #109 1m59s / pages #116 39s；`5772f1e` → stable #117 11m5s / ui #110 1m45s / pages #117 42s；`fc5cd89` → stable #118 2m17s / ui #111 1m51s / pages #118 46s。均 success；`stable` 的 11m5s 是冷缓存与排队，不是变红。
- [x] **T098 · 覆盖率只告警，所以掉了也没人管——棘轮 G27**（第八十二轮，2026-12-30）：`scripts/coverage_ratchet.sh`（`judge` / `--update --reason` / `--selftest` 11 条）、基线 `assets/coverage-baseline.json`（93.08% = 2489/2674，`tolerance=0.3`）、接进 `quality_gate.sh`（G7 黄字改指基线）、四份清单升 27 道、TESTING §6.59、报告 §83
  - 全量门禁两遍 `rc=0`（`_build/gate_t098_run1.log` / `_build/gate_t098_run2.log`），G27 读数一致；`check_gate_table.sh` 判绿（27 道）
  - 远端：`9830e5a` → stable #120 success 2m 1s / ui #113 success 1m 55s / pages #120 success 41s（`ci_status.sh --expect-sha 9830e5a --wait 900` 退出码 0）
  - 远端（读数回写提交）：`f4bb1a0` → stable #121 success 6m 12s / ui #114 success 1m 47s / pages #121 success 36s（同样退出码 0）
  - 远端（第三次回写）：`75f869d` → stable #122 success 2m 13s / ui #115 success 1m 55s / pages #122 success 56s（退出码 0）
  - 远端（第四次回写）：`2a3a1ba` → stable #123 success 10m 54s / ui #116 success 1m 46s / pages #123 success 40s（退出码 0）
  - 起因：用户「全权交给你」，本轮自选题目。翻 G7 看到 `COV_ENFORCE` 默认 0，低于告警线只打一行黄字，而黄字里**连基线都是写死的常量**（`（基线 93.9%，见 quality-log.md）`）。
  - 登记 **D154：「判据打印了，但没人必须读」**。两处证据：本机 G7 只告警（90% 告警线、93.9% 基线都是 printf 文案）；CI `stable_check` 的覆盖率步骤同样只 `::warning::`（js 口径、线 85%）。这解释了 T095 的 93.3%→87.5% 全量门禁仍然 `rc=0`：不是没人测，是测了没人必须读。D150 说「跑过了也可能不计」，D154 说「计了也可能没人看」。
  - 修法：新建 `scripts/coverage_ratchet.sh`（**G27**）——基线落盘 `assets/coverage-baseline.json`（`pct`/`covered`/`all`/`tolerance`/`reason`/`measuredAt`，理由 ≥8 字）；低于基线 −0.3 点红；**高于 +0.3 点也红**（涨了要重钉，否则基线腐烂成低值）；基线缺/坏、摘要缺、`Total` 读不出、分母 0 全红；`--update --reason` 只许抬高（降着重钉被拒）。
  - 读数：`--selftest` **11/11**；正跑 `rc=0`（`✓ 覆盖率 93.08%（2489/2674）在基线 93.08% 的 ±0.3 点内`）；真形状负向：摘要改成 `2400/2674` → `✗ … 掉了 3.33 点（容差 0.3）`，`NEG_RC=1`，恢复 `BACK_RC=0`。
  - 接线：`quality_gate.sh` 头 +1 行；G7 的黄字改成指向基线文件；G27 放在 `NO_COV=0` 块内、紧跟 G7；四份清单升 **27 道**（TESTING §5 子集 26 道），`check_gate_table.sh` 判绿。
  - 边界四条：① 只判总量比例，判不了哪几行没测（G7 的 caret 清单管）；② 不跑测试只读摘要，故必须排在 G7 之后；③ `tolerance=0.3` 是抗抖动带宽，设 0 会变掷骰子；④ `--update` 只许抬。
  - CI 列写 **不进 CI**：CI 的覆盖率是 js 口径（基线 86.9%、线 85%，同样只 `::warning::`），本机是 native + `moon coverage report`；两套口径不许混用（D142 的教训）。
  - 未决：tolerance 是否收到 0.1（要连续几轮实测抖动说话）；CI 那条 js 口径的告警是否也做棘轮（本轮没动，它是另一套口径、另一份基线）。

- [x] **T099 · 同一个常量抄了两份，两份都烂了——G28**（第八十三轮，2026-12-30）：第二份基线 `assets/coverage-baseline-js.json`（86.33% = 2501/2897，取自 `stable_check #124` 的 Total 行）、CI 换成同一把尺子（删掉 `coverage threshold`，改 `coverage ratchet` 调 `coverage_ratchet.sh`，`COV_ENFORCE` 退场）、`scripts/check_coverage_consistency.sh`（G28，`--selftest` 9 条）、四份清单升 28 道、TESTING §6.60、报告 §84、§5 口径表与 §3/§4.1 里会腐烂的读数改成指文件
  - 起因：CI 的 coverage job 步名写死「基线 86.9%」、注释写死「2404/2766」，实测 `Total: 2501/2897` = 86.33%（D155）
  - 读数：G28 `--selftest` 9/9、正跑 `rc=0`（七行全绿）；真形状负向：README 塞 `2469/2657` → `NEG_RC=1`，删除后 `BACK_RC=0`
  - 全量门禁两遍 `rc=0`（`_build/gate_t099_run1.log` / `_build/gate_t099_run2.log`），G28 读数一致；`check_gate_table.sh` 判绿（28 道）
  - 远端：`88f6b44` → stable #125 success 2m 5s / ui #118 success 1m 58s / pages #125 success 38s（退出码 0）；coverage job 日志实测 `✓ 覆盖率 86.33%（2501/2897）在基线 86.33% 的 ±0.3 点内` —— 同一把尺子在 CI 上真的跑起来了

- [x] **T100 · 门禁只在本地跑，等于没有人必须跑——G29 + doc-gates job**（第八十四轮，2026-12-30）：新建账 `assets/ci-gates.json`（29 条，19 进 CI / 10 仅本机，每条带 `needle` + 理由）、`scripts/check_ci_gates.sh`（G29，`--selftest` 8 条）、`stable_check.yml` 新增 `doc-gates` job 跑 G16/G17/G19/G20/G21/G23/G28/G29、四份清单升 29 道、TESTING §5 七行 CI 列改写 + §6.61、报告 §85
  - 起因：把 `stable_check.yml` 的 job 与 `quality_gate.sh` 的 28 条 `step` 行对表，发现 **CI 上只跑 11 道**，另 17 道只在本地；而 G23 核的是「本地那一次」的清单齐不齐。登记 **D156**（D154/D155 的第三次同形：判据没问题，缺的是执行位置的必然性）
  - 读数：G29 `--selftest` 8/8、正跑 `rc=0`（CI 上 19 道 / 本地独有 10 道，每条写了为什么）；反向两条：needle 改成不存在的串 → 红（嘴上说接了）、`ci` 改成 `false` 而它就在 workflow 里 → 红（偷偷进了 CI）
  - 踩到的边界：G7 的 needle 初版 `moon coverage report -f summary` 与 coverage job 的 js 口径撞车 → 被 G29 判成「偷偷进 CI」，改成 `moon coverage report -f caret` 才成立
  - 全量门禁两遍 `rc=0`（`_build/gate_t100_run1.log` / `_build/gate_t100_run2.log`）；`check_gate_table.sh` 判绿（29 道）
  - 远端：`611e295` → stable #127 success 6m 16s（含新 `doc-gates` job，该 job success 9s）/ ui #120 success 1m 59s / pages #127 success 48s（退出码 0）；doc-gates 日志八道全绿且打印「CI 上跑 19 道 / 本地独有 10 道」

- [x] **T101 · 网破了不能读成没鱼——G19 扫描的假绿（D157）**（第八十五轮，2026-12-30）：`check_status_wording.sh` 的第三张表扫描改用 `[^ -~]` + `LC_ALL=C`（不再用 `[一-龥]` 区间）、stderr 收进 `$HITS_ERR` 且 grep 退出码 >1 判红、新增命中下限 `MIN_HITS=26`（判据抽成 `audit_floor()`）、`--selftest` 6→8 条、TESTING §6.62、报告 §86、README §5 G19 行补一句
  - 起因：T100 的 `stable_check #127` doc-gates 日志打出「✓ 全仓没有第三张状态文案表（**0 条**中文映射）」——本机是 26 条；`[一-龥]` 区间在 glibc 的 UTF-8 locale 下报 `Invalid range end`，被 `2>/dev/null || true` 吞成「零命中＝干净」
  - 读数：正跑 `rc=0`（26 条命中）；`--selftest` 8/8；端到端负向 `_build/neg19/x.mbt` 塞一行中文映射 → `NEGRC=1`，英文映射不误伤
  - 全量门禁两遍 `rc=0`（`_build/gate_t101_run1.log` / `_build/gate_t101_run2.log`）
  - 远端：`99b5ac2` → stable #128 success 10m 59s / ui #121 success 1m 44s / pages #128 success 39s（退出码 0）；doc-gates 日志里 G19 在 ubuntu 上打出「26 条中文映射」（修之前是 0 条，两边都绿）

- [x] **T102 · 账写错了，而判据照的是同一面镜子——G29 改照全部 workflow + when 字段（D158）**（第八十六轮，2026-12-30）：`check_ci_gates.sh` 改读 `.github/workflows/` 下每一份 `.yml`、`ci:false` 必须有 `when`（≥8 字且不许抄 `why`）、`--selftest` 8→10 条；账更正 G10/G11/G25/G26 为 `ci:true`（needle 换成 workflow 里真有的那串，G10 旧的 `check_gui` 在仓库里根本不存在）、余下 6 道补 `when`；`stable_check.yml` 的 `doc-gates` 新增 G25/G26 两步；TESTING §6.63、报告 §87、README/dev-workflow/TESTING §5 三处清单同步
  - 起因：核对 G25/G26 的「要 gh + 网络」发现那是 `--refresh` 的需求、判据只读快照；且 G10/G11 一直在 `ui_gate.yml` 里跑而被账记成「只在本机」——G29 只读 `stable_check.yml` 一面镜子
  - 读数：`--selftest` 10/10；正跑 `rc=0`（CI 上 23 道 / 本地独有 6 道）；先改判据后账立刻红了 G11 与「没说 when」两条
  - 后果：G25/G26 快照 7 天过期 → CI 会红且 CI 修不了（得本机 `--refresh` 一次并提交）：是闹钟，不是抖动

## T103 · 归因读的证据，读不出第二遍（D159）

- 题目来源：第八十六轮收尾留的话「`ci_status.sh` 把『runner 没领走』读成 `internal-server-error`，方向对但处置不同」。
- **登记 D159**：`4a39416` / `stable_check.yml #131` 首读判成「7/7 个 job 都报 Internal server error（server-all）」，处置「等平台恢复」；`gh api …/attempts/1/jobs` 的真相是 6 个 job success + `check (macos-latest)` `steps=0` / `cancelled`（排队 15 分钟没被领走），正确处置是「同一提交重跑」（重跑 6m11s 即绿）。且一小时后重读同一页面只剩 5 个 job、0 条注解——**证据读不出第二遍**。
- 修法 7 条：① 录制 `assets/ci-runs/stable-131-attempt1.json`（7 个 job + `expect.kind`）；② `classify_records(recs)` 成为唯一判据（页面路先读成记录）；③ 新归因 `not-acquired`（`steps=0` + `cancelled`，不依赖注解）；④ `server-all` 收紧为「每个 job 都带 Internal Server Error」；⑤ `--replay` 断网判录制，不符 `expect.kind` 退 1；⑥ `--selftest` 16 → 23 条；⑦ G15 `ci:false → true`，`doc-gates` 加 `G15 remote attribution`，CI 23 → **24 道**、本机独有 6 → **5 道**。
- 读数：`--selftest` 23/23；`--replay` 退 0（`not-acquired` / 处置「用同一提交重跑这个 job」）；负向改 `expect.kind=server-all` → 退 1；G29 正跑 `rc=0`（`CI 上跑 24 道` / `本地独有 5 道`）。
