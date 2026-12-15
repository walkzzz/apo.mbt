# Implementation Plan: APO 智能体可信协同框架 V1.0（Web 形态 MVP）

**Input**: Feature specification from `spec/apo-orchestrator/spec.md`

## Summary

多智能体编排调度框架：聊天式输入 → 命令解析/任务提交 → 主编排（LLM 辅助解析 + 规则兜底）→ 动态注册表检索 → 协同拓扑组队（流水线/主从/自由研讨/嵌套）→ 执行与逐级上报（成员→Leader→主编排→人工）→ 签名审计链 → 结果聚合交付。核心框架 100% MoonBit、目标平台无关、同步事件驱动（无浏览器依赖、`moon test` 全量可测）；Web 壳用 rabbita（Elm 架构，js 目标）+ 浏览器持久化（IndexedDB 胶水）；CI 部署 GitHub Pages；proton 桌面封装为本地打包路径。签名采用确定性模拟套件（接口按 LEGACY/HYBRID-1/PQ-ONLY-1/ARCHIVE 抽象），真实 PQC 后续接入。

## Technical Context

**Language/Version**: MoonBit（moon 0.1.20261126，模块名 `walkzzz/apo`，moon.mod 新格式）
**Primary Dependencies**: `moonbitlang/core`（Json/To/FromJson derive、collections）、`cc06b/mooncry`（纯 MoonBit 密码学：SHA-256/Ed25519/ML-KEM-768/HMAC，零 FFI，R5 定案主依赖）、`moonbitstack/moonrand`（会话随机数）、`moonbit-community/rabbita`（Web UI，Elm 架构）、`moonbit-community/proton`（CEF 桌面封装，仅打包层）；不引入 async 运行时与第三方 LLM/DB 库（决策见 Research）
**State Management**: 核心为同步事件驱动引擎（命令→状态转移→事件），无协程无共享可变状态问题；UI 侧为 rabbita 的 Elm 架构（Model-Update-View 单向数据流）
**Storage**: 浏览器 IndexedDB（审计/任务历史/注册表/会话），经最小 JS 胶水暴露 4 个异步操作；测试环境用内存实现（同一端口 trait）
**Testing**: 每核心包黑盒测试（`*_test.mbt`）为主 + spec 驱动契约（`#declaration_only` + easy/mid/difficult 分层）；四目标门禁（`moon check --target native --deny-warn` + wasm/wasm-gc/js）；Mock LLM 保证编排链路确定性
**Target Platform**: 浏览器（GitHub Pages，js bundle 交付；核心包保持 wasm/wasm-gc/js/native 四目标可编译可测）；Windows/macOS/Linux 桌面（proton CEF，本地打包）
**Project Type**: web-app（含框架 library 部分与桌面打包）
**Performance Goals**: 单页应用规模：注册表 ≤100 Agent、单任务消息 ≤1000 条、审计 ≤10⁴ 条时全部命令交互响应 <100ms（内存态）；IndexedDB 写入为异步批量
**Constraints**: 浏览器沙箱（无真实进程/文件，示例 Agent 为虚拟执行）；离线可用（远程 LLM 不可达时降级不中断）；核心包在无浏览器环境可完整单测
**Scale/Scope**: 单用户单页面；16 个斜杠命令；13 态状态机；3 种协同拓扑 + 嵌套（深度上限 3）；10 种消息类型

## Project Structure

### Documentation (this feature)

```text
spec/apo-orchestrator/
├── spec.md              # 需求规格（Phase 1 产物，已定稿）
├── plan.md              # 本文件（/spec-plan 产物）
└── tasks.md             # Phase 3 产物
```

### Source Code (repository root)

```text
apo.mbt/                        # 模块根（moon.mod: walkzzz/apo）
├── core/                       # 目标无关核心（所有包四目标可编译；承载全部业务逻辑）
│   ├── types/                  # 公共值类型：ID、能力标签、六类消息角色、套件枚举、suberror 错误族
│   ├── crypto/                 # CryptoSuite 端口 trait + 四套件实现（LegacySuite=Ed25519 / HybridSuite=Ed25519+ML-KEM-768 / PqOnlySuite=ML-KEM-768+签名占位 / ArchiveSuite=HMAC-SHA256，经 mooncry）+ 哈希工具
│   ├── messaging/              # 公共报文结构、签名封装、验签、seq/时间戳/会话随机数防重放
│   ├── registry/               # 注册表：动态注册/心跳/离线/卸载、轻量摘要、GB/Z 185 凭证生命周期
│   ├── task/                   # 任务树 + 十三态状态机（迁移表与守卫条件）
│   ├── collab/                 # 三拓扑（流水线/主从/研讨）+ 嵌套虚拟组 + 收敛状态与阈值
│   ├── orchestration/          # 主编排：解析→检索→拓扑选择→调度→聚合；升级链；人工介入点
│   ├── audit/                  # 哈希链审计：追加（前条哈希+签名）、完整性校验、篡改定位
│   ├── llm/                    # LlmAdapter 端口 trait + 规则降级适配器 + Mock 适配器（远程/本地适配器在 shell/js 实现）
│   └── engine/                 # 编排引擎聚合根：16 个斜杠命令解析、命令→状态转移→事件、降级链编排
├── agents/                     # 示例智能体（目标无关；实现 core 的 Agent 端口）
│   └── demo/                   # 文档 Agent + 工具 Agent：可配置 正常/超时/冲突 行为模式
├── shell/                      # 浏览器壳（js 目标专用，moon.pkg 限定 supported_targets）
│   ├── js/                     # extern "js" 绑定层：fetch 封装、OpenAI 兼容客户端、IndexedDB 端口实现、远程/本地 LLM 适配器
│   └── ui/                     # rabbita 前端：Model-Update-View、聊天流/侧边面板/着色、事件桥接 engine
├── assets/                     # index.html、样式、IndexedDB 最小 JS 胶水、proton 桌面封装配置
├── scripts/                    # .mbtx 构建自动化（bundle 组装、本地预览）、proton 打包脚本
├── cmd/main/                   # js 入口（装配 engine + storage + llm + ui 并启动）
├── .github/workflows/          # CI：四目标 check + test + 构建 js bundle + Pages 部署
└── dev-workflow.md             # 既有开发门禁（保持有效）
```

**Structure Decision**: 本特性为 MoonBit 模块（非 HarmonyOS/ArkTS），不适用 MVVM 分层，采用 MoonBit「目录=包」的组织方式。结构为新建（现有仓库仅空脚手架）：单一 `core/` 域承载全部目标无关业务逻辑（9 个包，按领域边界拆分：类型/密码/消息/注册/任务/协同/编排/审计/LLM/引擎），`shell/` 为 js 目标专属浏览器绑定与 UI，`agents/` 为框架本体之外的示例。包数量与领域实体一一对应（spec Key Entities 的 7 个实体分布在对应包中），不再细拆更多包；跨包依赖单向：engine → orchestration/collab/task/audit/llm → registry/messaging → crypto/types。前端遵循全栈教程验证过的「前端 js + 核心共享」单模块多目标模式。

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| 核心拆为 9 个包（而非单包） | 领域边界清晰（密码/审计/编排互不污染）；四目标门禁与测试按包隔离；MoonBit 每目录一包的强制约束下单包 5000+ 行不可维护 | 单包：所有类型/实现/测试混居，审计与编排耦合，无法独立契约测试 |
| IndexedDB 走 JS 胶水（而非纯 MoonBit 绑定） | IndexedDB 的请求/事务/游标 API 复杂，纯 extern 绑定工作量大且脆弱 | 纯 MoonBit extern 绑定：需在 MoonBit 侧重建整套异步请求状态机，收益为零 |
| 保留 wasm/wasm-gc 目标门禁（即使交付用 js） | spec 承诺双后端；核心逻辑保持后端中立可防 js 特有 API 渗入核心包 | 仅 js 单目标：核心包可能悄悄依赖 JS 语义，违背 FR-028（无浏览器环境可测） |

## Research & Decisions

- **Decision R1（编译目标组合）**：Web 交付物为 **js bundle**（前端 rabbita 与核心框架同编至 js，单一产物，无 wasm/JS 互操作边界）；核心 `core/*` 与 `agents/*` 包保持 **wasm/wasm-gc/js/native 四目标**可编译且测试通过（CI 门禁）。
  **Rationale**: rabbita 官方教程即 js 目标；js bundle 消除 wasm↔js 跨界封送成本与双产物复杂度；四目标门禁强制核心包目标中立（FR-028），wasm 产物能力保留（可编译）但不作为 V1.0 页面交付物。
  **Alternatives considered**: 核心→wasm + 前端 js 加载 wasm（互操作胶水多、调试难，放弃）；全部固定 js（丢失目标中立约束，违背 FR-028 精神，放弃）。

- **Decision R2（异步模型）**：核心引擎为**同步事件驱动状态机**（命令进 → 状态转移 + 事件出，函数纯净、确定性可测）；LLM HTTP 与 IndexedDB 的异步性收敛在 `shell/js` 边界层（JS Promise 回调再注入引擎事件队列），V1.0 不引入 `moonbitlang/async` 运行时。
  **Rationale**: 编排/协同/审计本质是离散事件序列，同步模型让 13 态状态机、上报链、审计链全部可在 `moon test` 下确定性验证（SC-010）；`moonbitlang/async` 在 js 后端仅支持 IO 无关 API 且增加运行时依赖。
  **Alternatives considered**: 全面 async 化（`moonbitlang/async`，js 后端限制多、测试需运行时，放弃）；Web Worker 消息循环（V1.0 规模不需要并发，放弃）。

- **Decision R3（LLM 适配层）**：`core/llm` 定义 `LlmAdapter` 端口 trait（结构化请求→任务分解/拓扑建议/收敛判断）；**自研轻量 OpenAI 兼容客户端**（`shell/js`：fetch + Chat Completions 非流式 JSON），远程适配器与本地 Ollama 适配器共享该客户端（仅 baseUrl/模型名不同）；规则降级适配器与 Mock 适配器在 core（无 IO）。
  **Rationale**: OpenAI 兼容协议仅两个端点 + 一个 JSON 结构，自研约百余行且完全受控；moonllm 等第三方库带来额外依赖与维护风险，其 SSE 流式能力 V1.0 非必需。
  **Alternatives considered**: 引入 `DC-Z-lab/moonllm`（依赖重、超出需求，放弃，保留为实现期参考）。

- **Decision R4（IndexedDB 持久化）**：`core/engine` 依赖 `StoragePort` 端口 trait（键值式：按命名空间加载/保存/删除/列举）；`shell/js` 提供 IndexedDB 实现（经 `assets/` 中约 60 行手写 JS 胶水封装为 4 个 Promise 函数，MoonBit extern "js" 绑定）；测试用内存实现。
  **Rationale**: 引擎与持久化解耦（FR-028）；IndexedDB 原生 API 过于繁琐，最小胶水使 MoonBit 侧接口保持纯净；放弃引入 `mizchi/js_browser`（个人库，绑定面远超所需，维护风险）。
  **Alternatives considered**: `mizchi/js_browser`（依赖面大，放弃）；localStorage（容量/结构化能力不足，放弃）。

- **Decision R5（密码学选型——已定案：真实算法 + PQC 签名占位）**：经生态密码学库全量调研（2026-11-09 索引快照 + GitHub/mooncakes 双渠道活性验证 2026-12-04），MoonBit 生态密码学版图：
  - **真实可用**：`cc06b/mooncry`（纯 MoonBit、零 FFI、1177 测试、官方向量验证；SHA-2/SHA-3、HMAC、Ed25519/Ed448、RSA、ECDSA、SM2、ChaCha20-Poly1305、**ML-KEM-512/768/1024 (FIPS 203 后量子 KEM)**）、`hustcer/mbt-ed25519@0.6.2`（Ed25519 专精，活跃维护，API 含 SigningKey/VerifyingKey 与 suberror 建模）、`moonbitstack/moonrand`（可复现伪随机）、`moonbitstack/mooncrypt`、`wenlittle/MoonEvidence`（哈希链证据包+篡改定位，作审计链参考实现）
  - **幽灵条目（已验证不存在）**：`ruifeng/moondsa`（Dilithium）——GitHub 404、全局搜索 0 结果；**MoonBit 生态实际不存在可用的后量子签名（ML-DSA/Dilithium）实现**，用户「真实 PQC 签名后置独立项目」决策被调研证实
  - **定案（用户 2026-12-04 确认方案 A，spec.md US-5/FR-023 已同步修订）**：LEGACY 套件 = mooncry Ed25519（RFC 8032 确定性非对称签名，32B 种子/64B 签名/32B 公钥）；HYBRID_1 套件 = Ed25519 签名 + mooncry ML-KEM-768 真实后量子 KEM（混合模式真实演示）；PQ_ONLY_1 套件 = ML-KEM-768 真实 + 签名占位（等 ML-DSA 接入，接口预留）；ARCHIVE 套件 = HMAC-SHA256 归档认证；审计链哈希 = mooncry SHA-256；会话随机数 = moonrand；主依赖 mooncry 单库覆盖（ed25519 专精库作备选切换点）

  **Rationale**: 以极低成本（1 个依赖）实现真实算法：篡改/伪造/重放检测（SC-006）与非对称公私钥分离的演示说服力远超模拟；ML-KEM 真实可用使 HYBRID-1 成为真实混合模式而非纯标签；Ed25519 本身即确定性签名（RFC 8032），验签可测性与模拟等价。
  **Alternatives considered**: 全模拟（方案 B，演示力弱，用户弃）；自研 SHA-256 + 模拟签名（原 R5 初版，被生态调研取代）；等待/引入 ML-DSA（生态不存在，维持后置）；`mizchi/experimental_crypto`（自标 EXPERIMENTAL not production，弃）。

- **Decision R6（Agent 运行时多态）**：`core/types` 定义 `Agent` 端口 trait（接收子任务→产出响应/研讨发言/异常上报），业务 Agent 以 trait object（`&Agent`）存入注册表实现动态挂载；`/register` 从配置 JSON 构造。示例 Agent 在 `agents/demo`。
  **Rationale**: 特征对象是 MoonBit 运行时多态的标准机制（学习材料已验证对象安全约束）；注册表存 `&Agent` 使 /register 动态增删天然成立（FR-004/005）。
  **Alternatives considered**: 枚举分发（静态枚举无法表达"无硬编码动态注册"，放弃）；虚拟包（实验性，弃）。

- **Decision R7（proton 桌面封装范围）**：V1.0 提供**本地打包路径**（`scripts/` 内 proton 打装脚本 + 文档说明），CI **不**产出桌面安装包；桌面版复用同一 js bundle 与 IndexedDB（CEF 环境 IndexedDB 可用）。
  **Rationale**: proton 0.7.0 的跨平台安装包 CI 矩阵（三平台构建链）成本高且非核心价值；spec Open Question 3 以此为决议——桌面封装验证"同一前端可打包为桌面应用"即可（SC-009 的本地构建语义）。
  **Alternatives considered**: CI 三平台安装包产物（成本/收益失衡，放弃）；完全砍掉 proton（用户已确认纳入，不采纳）。

- **Decision R8（前端壳）**：rabbita Elm 架构单页应用：Model 持有引擎快照（消息流/注册表/任务树/审计视图的展示态），Update 处理「用户输入命令」与「引擎事件回流」两类消息，View 渲染聊天流 + 侧边面板；`cmd/main` 装配 engine + IndexedDB 存储 + LLM 适配器 + UI 并启动。
  **Rationale**: 官方教程验证过的成熟模式；Elm 单向数据流与同步引擎天然契合（引擎事件即 Update 消息）；着色/面板均为纯 View 映射（FR-003）。
  **Alternatives considered**: 原生 DOM 操作（无状态管理框架，消息流一多即失控，放弃）。

## Data Model

### 值类型（core/types）

- **ID 族**：`AgentId`、`TaskId`、`GroupId`、`SessionId`、`MsgId`、`CredentialId`（均为字符串包装类型，防混用）
- **能力标签**：`Capability`（字符串标签集合，匹配语义为集合相交）
- **消息角色**：`MsgRole` 六类——System / Orchestrator / BusinessAgent / Discussion / Alert / Human（着色依据，FR-003）
- **套件枚举**：`CipherSuite`——LEGACY / HYBRID_1 / PQ_ONLY_1 / ARCHIVE
- **错误族**（suberror）：`ApoError` 下挂 `RegistryError`（重复注册/未找到/签名失败）、`TaskError`（非法迁移/任务未找到）、`CollabError`（超轮次/死锁/超时）、`VerifyError`（验签失败/重放/凭证吊销）、`LlmError`（网络/解析/超时）——均自动提升 `Error`

### 实体（对应 spec Key Entities）

- **RegistryEntry**：agent_id、名称、类型、在线状态（Online/Offline/Revoked）、最后心跳时间戳、能力标签集、GB/Z 185 身份码、凭证编号、端点描述
- **AgentCredential**：身份码（`G185-AG-*` 格式）、凭证编号、所属套件、生命周期状态（Issued/Updated/Frozen/Revoked）、签发/更新时间戳
- **CollabPlan**：任务编号、协同类型（Pipeline `|>` / LeaderSlave `<=` / FreeDiscuss `|` / NestedGroup）、参与者 ID 列表、组长、发言策略（Auto/RoundRobin）、最大轮次、超时、分歧阈值、嵌套子计划（深度 ≤3）
- **Task**：任务编号、父任务编号（任务树）、原始需求文本、当前状态（十三态枚举）、协同计划引用、所属组、决策关联列表、产出物引用列表
- **TaskStatus 十三态**：INIT、PLANNING、CREATE_GROUP、WORKING、CONVERGED、AGGREGATE、COMPLETED、CONFLICT_ESCALATE、ESCALATE_TO_TOP、WAIT_HUMAN、HUMAN_RESOLVED、ABORTED、AUDIT_PERSIST；合法迁移表集中定义（FR-013），非法迁移抛 `TaskError`
- **Session/Group**：会话编号、群组编号、成员角色表、发言策略、收敛状态（DISCUSSING/AGREED/DEADLOCK）、会话随机数、当前轮次/分歧计数
- **Message**：公共报文（FR-018 全字段）+ 签名块（算法标识、签名值）；`MsgType` 十种：REGISTER、HEARTBEAT、UNREGISTER、TASK_ASSIGN、GROUP_CHAT、RESPONSE、ESCALATE、HUMAN_REQUEST、HUMAN_APPROVE、AUDIT_LOG
- **AuditRecord**：事件类型、时间戳、主体 ID、内容摘要、前条哈希、本条记录哈希、签名块；链首为创世记录（前条哈希为固定哨兵值）
- **EngineEvent**：引擎对壳的输出事件——消息上屏（含角色着色）、注册表变更、任务状态变更、等待人工提示、审计追加、降级提示

### 持久化命名空间（IndexedDB，经 StoragePort）

`registry`（注册表+凭证）、`tasks`（任务树+状态）、`audit`（审计链，追加式）、`sessions`（会话与组）、`config`（LLM 端点配置等）

## Contracts & Interfaces

### core 内端口 trait（实现期以 `.mbti` 契约 + 黑盒测试固化）

- **CryptoSuite**：`suite_id() -> CipherSuite`、`sign(credential, payload) -> Signature`、`verify(credential, payload, signature) -> Bool`、`archive_hash(records) -> Hash`；实现：LegacySuite（Ed25519）/ HybridSuite（Ed25519 + ML-KEM-768）/ PqOnlySuite（ML-KEM-768 + 签名占位）/ ArchiveSuite（HMAC-SHA256）（core/crypto，经 mooncry）
- **LlmAdapter**：`analyze_task(text, capabilities) -> TaskBreakdown | LlmError`（任务分解 + 拓扑建议）、`judge_convergence(transcript) -> ConvergeVerdict | LlmError`、`describe() -> AdapterKind`（Remote/Local/Rule/Mock）；实现：`RuleAdapter`（关键词规则）、`MockAdapter`（脚本化响应，core/llm）；`OpenAiCompatAdapter`（远程/Ollama 共用，shell/js）
- **Agent**（trait object `&Agent`）：`agent_id() -> AgentId`、`capabilities() -> Set<Capability>`、`handle(assignment) -> AgentResponse`（含正常产出/研讨发言/异常上报/超时模拟）、`heartbeat_tick()`；实现：`agents/demo` 的文档 Agent 与工具 Agent（行为模式：Normal/Timeout/Conflict 可配）
- **StoragePort**：`load(ns, key) -> Json?`、`save(ns, key, value)`、`delete(ns, key)`、`list(ns) -> Array<(key, value)>`、`count(ns) -> Int`；实现：`MemoryStorage`（测试）、`IndexedDbStorage`（shell/js，异步桥接）

### engine 对外壳的接口（命令层）

- **EngineCommand**：16 个斜杠命令 + 自然语言任务提交的统一入口——`submit(text) -> CommandParse`（解析结果：管理命令 / 任务文本）
- **Engine.execute(command) -> Array<EngineEvent>**：同步执行、返回需上屏/持久化的事件序列；异步续作（LLM/存储回调完成）以后续事件注入
- **Engine.restore(snapshot) -> Array<EngineEvent>**：页面重开时从 StoragePort 恢复全量状态（SC-007）
- 命令语义边界：`/exit` 定义为「退出当前会话视图」（会话归档、聊天流清空、引擎保持）， resolves spec Open Question 2 的运行时语义（最终以 UI 行为验收）

### shell/js 边界（extern "js" 绑定，接口最小化）

- `fetch_post_json(url, headers, body, callback)` / `fetch_post_text(...)`：非流式 HTTP POST（LLM 客户端专用）
- `idb_open/db_get/db_put/db_list/db_count/db_delete`：IndexedDB 胶水函数（assets/idb_glue.js 提供，Promise→callback 桥）
- 时间源 `now_ms()`（引擎时钟注入点，测试用固定时钟）

### UI 契约（shell/ui，rabbita）

- Model：展示态快照（消息流数组、注册表视图、任务树视图、协同组视图、审计分页、等待人工标记、降级横幅）
- Update 消息两类：`UserInput(text)`（转发 engine）与 `EngineEventReceived(EngineEvent)`（引擎回流）
- View：聊天流（六类着色：系统青/主编排蓝/业务绿/研讨黄/告警红/人工紫）、输入框（斜杠命令高亮）、侧边面板四视图（Agent/任务/组/审计）

### CI/交付契约（.github/workflows + scripts）

- 门禁 job：`moon check --target native --deny-warn`（0 警告）+ wasm/wasm-gc/js check + `moon test`（全目标）+ `moon fmt` 校验
- 发布 job：构建 js bundle（core+agents+shell+cmd/main → ESM/IIFE）+ assets 静态资源 → GitHub Pages
- 本地：`scripts/` 提供 bundle 组装 `.mbtx` 脚本、本地预览、proton 桌面打包脚本（R7 范围）

## Changelog

- 2026-12-04：初版生成。基于 spec.md（含 rabbita+proton 修订）与 MoonBit 生态/官方文档调研（rabbita 全栈教程、moonbitlang/async 能力矩阵、FFI/特征对象/cfg/错误处理语义、生态索引 18 场景参考）产出 R1-R8 决策、包结构、数据模型与端口契约。
- 2026-12-04（第二版）：应用户要求补全生态密码学库调研。重写 R5：验证 `ruifeng/moondsa` 为幽灵条目（PQC 签名生态缺失，后置决策证实）；发现 `cc06b/mooncry`（真实 Ed25519/SHA-2/ML-KEM-768/HMAC，零 FFI）与 `hustcer/mbt-ed25519`；R5 升级为两档方案（A=真实算法，需 spec US-5/FR-023 小幅修订；B=维持模拟），待评审门定案。同步更新 Technical Context 依赖与 core/crypto 包描述。
- 2026-12-04（第三版，定稿）：用户评审门选定方案 A → spec.md 已按回退规则同步修订（US-5/FR-023/Input/PQC 假设：模拟→真实算法+PQC 签名占位）并重过 Phase 1 门。plan.md R5 定案为方案 A（四套件真实算法映射），CryptoSuite 契约实现体由 `SimSuite` 更新为四套件，Primary Dependencies 补入 moonrand。Phase 2 设计就绪，进入 Phase 3 任务拆解。
