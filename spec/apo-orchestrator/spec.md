# Feature Specification: APO 智能体可信协同框架 V1.0（Web 形态 MVP）

**Created**: 2026-12-04  
**Status**: Draft  
**Input**: 《APO-智能体可信协同框架-开发文档-v1.0.md》+ 用户澄清决策（Web 形态、LLM 降级链、密码学真实算法 + PQC 签名占位、rabbita+proton 前端）

## Overview

APO（Agent PQC Orchestrator）是一套**多智能体编排调度框架**：用户在 Web 聊天界面提交任务，主编排智能体自动拆解任务、检索已注册的专业智能体、动态选择协同拓扑（流水线 / 主从 / 自由研讨 / 嵌套组合），调度自治注册的智能体协同完成工作；过程支持群聊研讨、异常逐级上报、人工兜底审批，全过程消息带签名写入审计链。

V1.0 形态（经用户确认，较原文档的终端 REPL 形态变更）：**核心框架 100% MoonBit 实现，运行于浏览器；前端采用 MoonBit 官方函数式 Web UI 框架 rabbita（Elm 架构，聊天式 REPL + 侧边面板）；部署至 GitHub Pages，含 CI/CD；并基于 moonbit-community/proton 提供 CEF 桌面封装（同一 Web 前端打包为原生桌面应用，功能语义不变）。**

框架自身只做**集成、调度、路由、安全与审计**，不接管任何业务智能体的内部配置与业务逻辑。

## User Scenarios & Testing *(mandatory)*

### User Story 1 - 核心编排闭环：自然语言任务 → 协同执行 → 结果交付 (Priority: P1)

用户在聊天输入框提交一段自然语言任务（如"设计底座零件，生成三维模型，写技术说明，最后输出汇报 PPT"）。主编排 Agent 解析任务目标与约束，检索注册表中在线 Agent 的能力标签，自动选择协同拓扑（强顺序依赖选流水线、多项并行汇总选主从、交叉校验选研讨、复杂任务选嵌套），生成协同计划并组队执行；各 Agent 执行、回传结果、必要时研讨对齐；收敛后主编排聚合交付物，以结构化消息流返回聊天界面（含分级着色：主编排蓝、业务 Agent 绿、研讨黄、告警红、人工紫）。

**Why this priority**: 这是框架的核心价值闭环——没有"任务→编排→协同→交付"，其余一切功能（注册、审计、上报）都无意义。对应原文档验收标准的主干。

**Independent Test**: 在已注册若干 Agent 的前提下，提交一个多步任务，观察聊天流中出现：任务解析、协同方案、各 Agent 执行消息、最终汇聚交付；全程无人工介入即可收敛。

**Acceptance Scenarios**:

1. **Given** 注册表中存在具备对应能力标签的在线 Agent，**When** 用户提交多步任务，**Then** 编排器生成协同计划、按拓扑组队执行、聚合结果并返回交付摘要
2. **Given** 任务存在强顺序依赖特征，**When** 编排器选择拓扑，**Then** 采用流水线模式，前序输出作为后序输入，任一节点失败即终止并上报
3. **Given** 所需能力无在线 Agent 匹配，**When** 用户提交任务，**Then** 系统提示用户注册对应能力的 Agent，不伪造执行结果

---

### User Story 2 - 动态注册体系（类 MCP）：注册、卸载、心跳、在线状态 (Priority: P1)

用户通过聊天命令 `/register <配置>` 接入新 Agent（Agent 自带配置：身份、能力标签、安全套件等），通过 `/unload <agent-id>` 注销。框架不内置任何硬编码 Agent 列表；注册表由运行时动态维护，总线只缓存轻量摘要（ID、名称、类型、在线状态、能力标签、身份码、凭证编号），完整配置归属 Agent 自身。Agent 周期心跳保活，超时标记离线；侧边面板实时展示 Agent 列表（在线/离线）。`/list`、`/info <agent-id>`、`/status` 提供注册摘要查询。

**Why this priority**: 动态注册是"类 MCP、无硬编码"原则（P2 原则）的落地基础，是 Story 1 能力检索的前提，必须与 Story 1 同期可用。

**Independent Test**: 注册一个新 Agent 后 `/list` 可见；`/unload` 后 `/list` 不再显示（或标记注销）；心跳超时的 Agent 显示离线且编排器组队时避开。

**Acceptance Scenarios**:

1. **Given** 系统启动后注册表为空（框架不内置 Agent），**When** 用户执行 `/register` 提交合法 Agent 配置，**Then** 注册表新增该条目、身份凭证初始化、`/list` 可见
2. **Given** 某 Agent 已注册，**When** 超过离线阈值未收到心跳，**Then** 该 Agent 被标记离线，编排器组队时跳过
3. **Given** 某 Agent 已注册，**When** 用户执行 `/unload <agent-id>`，**Then** 该 Agent 被移除，审计留痕
4. **Given** 非法/重复的注册报文（签名校验失败或 ID 冲突），**When** 尝试注册，**Then** 拒绝并给出明确错误

---

### User Story 3 - 任务状态机与过程查询 (Priority: P2)

每个任务拥有唯一编号、任务树（父/子任务）、十三态状态机（INIT / PLANNING / CREATE_GROUP / WORKING / CONVERGED / AGGREGATE / COMPLETED / CONFLICT_ESCALATE / ESCALATE_TO_TOP / WAIT_HUMAN / HUMAN_RESOLVED / ABORTED / AUDIT_PERSIST）。用户通过 `/task <task-id>` 查看任务树与当前状态、`/collab <task-id>` 查看协同拓扑与方案、`/group <group-id>` 查看协同组成员/角色/发言策略/收敛状态；`/abort` 终止任务、`/retry` 重试失败任务。任务历史持久化，刷新页面后可继续查询。

**Why this priority**: 状态机是编排、协同、上报三层的共同骨架；查询命令是用户观察与干预系统的窗口。

**Independent Test**: 提交任务后立即 `/task` 可见状态流转；终止任务后状态变为 ABORTED 且审计可查。

**Acceptance Scenarios**:

1. **Given** 任务处于执行中，**When** 用户执行 `/task <task-id>`，**Then** 返回任务树、子任务与当前状态机状态
2. **Given** 任务执行中，**When** 用户执行 `/abort <task-id>`，**Then** 任务状态转为 ABORTED，协同组解散，审计记录
3. **Given** 任务失败/中止，**When** 用户执行 `/retry <task-id>`，**Then** 任务重新进入规划流程

---

### User Story 4 - 逐级上报与人工介入闭环 (Priority: P2)

执行链路中发生协商失败、参数冲突、超时、死锁、能力不足时，按固定链路逐级上报：成员/研讨组 → 小组 Leader → 顶层主编排 → 人工（HumanAgent）。升级触发条件包括：超过最大研讨轮次、关键参数无法收敛、任务超时重试失败、高风险操作需审批、编排器无法确定方案。到达人工层级时，聊天流出现红色等待人工提示；用户可通过 `/approve <task-id>` 审批、`/escalate <group-id>` 强制升级、`/humanjoin <session-id>` 加入会话插话（紫色人工消息）。人工不是常规流程节点——能自动收敛的不打扰人。

**Why this priority**: 人机分层闭环（P4 原则）是"可信协同"区别于普通任务队列的核心；无兜底链路的编排系统不可用于真实业务。

**Independent Test**: 构造一个研讨无法收敛的任务（分歧阈值触发），观察上报链路逐级触发，最终出现等待人工提示；`/approve` 后任务继续流转。

**Acceptance Scenarios**:

1. **Given** 研讨组超过最大轮次仍未共识，**When** 触发升级，**Then** 依次上报 Leader → 主编排 → 出现 WAIT_HUMAN 状态与等待人工提示
2. **Given** 任务处于 WAIT_HUMAN，**When** 用户执行 `/approve <task-id>`，**Then** 状态转为 HUMAN_RESOLVED，流程继续，人工操作带签名入审计
3. **Given** 高风险操作（如需审批的破坏性动作），**When** Agent 尝试执行，**Then** 强制进入人工审批点，未审批不执行

---

### User Story 5 - 可信底座：身份凭证、签名验签、密码套件框架 (Priority: P2)

所有参与者（含人工）统一建模为智能体并在 GB/Z 185 体系内注册身份（身份码、凭证生命周期：签发/更新/冻结/吊销）。所有报文发送前签名、接收方先验签再处理；序列号 + 时间戳 + 会话随机数防重放。密码套件按 LEGACY / HYBRID-1 / PQ-ONLY-1 / ARCHIVE 枚举建模；L3/L4 高风险操作禁止降级到纯传统算法；审计归档使用 ARCHIVE 套件。**V1.0 密码学采用真实算法（经生态调研确认，2026-12-04 由模拟占位升级）**：签名用 Ed25519（RFC 8032 确定性非对称签名）、后量子密钥封装用 ML-KEM-768（FIPS 203）、审计链哈希用 SHA-256、归档认证用 HMAC-SHA256，统一经纯 MoonBit 库 `cc06b/mooncry` 提供；后量子签名（ML-DSA/SLH-DSA）在 MoonBit 生态尚无可用实现（调研证实），以可替换套件接口占位，作为独立后续项目开发后接入框架（用户已确认此路线）。

**Why this priority**: 签名验签与身份模型是审计链可信的前提，必须与消息协议同期落地；但真实 PQC 移植不阻塞 V1.0。

**Independent Test**: 篡改一条消息后验签失败并被拒绝；吊销凭证后该 Agent 的消息验签失败。

**Acceptance Scenarios**:

1. **Given** Agent 已注册并持有凭证，**When** 发送任意消息，**Then** 消息携带签名，接收方验签通过才处理
2. **Given** 一条被篡改/伪造签名的消息，**When** 接收方验签，**Then** 验签失败、消息被拒绝、告警留痕
3. **Given** 一条重放的历史消息（同序列号），**When** 接收方校验，**Then** 识别为重放并拒绝
4. **Given** 凭证被吊销的 Agent，**When** 发送消息，**Then** 验签失败，注册表状态同步

---

### User Story 6 - 签名审计链与持久化 (Priority: P2)

全过程的消息、决策、仲裁结论、人工审批写入签名审计链（哈希链式防篡改：每条记录含前条哈希与本条签名）；`/audit [limit]` 输出带签名的审计日志并支持链完整性校验。审计日志、任务历史、注册表在浏览器端持久化（IndexedDB），刷新/重开页面后数据完整恢复。

**Why this priority**: "全过程可在 /audit 中查到带签名的完整记录"是原文档明确的验收标准之一。

**Independent Test**: 执行一次完整任务后 `/audit` 可见全部记录；篡改任一条记录后链校验失败。

**Acceptance Scenarios**:

1. **Given** 系统发生过注册、任务执行、审批等事件，**When** 用户执行 `/audit`，**Then** 按时间序输出带签名记录，链校验通过
2. **Given** 审计链中某条记录被篡改，**When** 执行链完整性校验，**Then** 校验失败并定位断裂点
3. **Given** 页面刷新或关闭后重新打开，**When** 查询任务历史/审计/注册表，**Then** 数据从 IndexedDB 完整恢复

---

### User Story 7 - LLM 适配层：本地 Ollama（测试）+ 网络 API（生产）+ 降级链 (Priority: P3)

主编排的任务理解/意图解析由 LLM 驱动：测试环境走本地 Ollama（OpenAI 兼容接口），生产环境走网络 API，网络 API 不可用时自动降级到本地。LLM 适配层为可替换接口：远程适配器（OpenAI 兼容协议）、本地 Ollama 适配器、规则降级适配器（无 LLM 时的兜底关键词解析）、Mock 适配器（单元测试用）。LLM 仅用于编排决策辅助（任务解析、拓扑选择、研讨收敛判断），框架核心逻辑不依赖特定 LLM。

**Why this priority**: LLM 是编排"智能"的来源，但框架可在无 LLM 时降级运行，故列 P3——可在核心闭环（Story 1-2）跑通后接入。

**Independent Test**: 配置 Ollama 端点后提交模糊任务，观察解析结果含 LLM 语义理解；断开端点后提交任务，系统降级到规则解析并提示。

**Acceptance Scenarios**:

1. **Given** 已配置可用 LLM 端点，**When** 用户提交任务，**Then** 意图解析由 LLM 完成，返回结构化任务分解
2. **Given** 网络 API 不可用，**When** 用户提交任务，**Then** 自动降级到本地端点；本地也不可用时降级到规则解析，功能不中断
3. **Given** 单元测试环境，**When** 使用 Mock 适配器，**Then** 编排流程可确定性验证，无外部依赖

---

### User Story 8 - 示例 Agent 与内置演示场景 (Priority: P3)

框架内置 1-2 个示例智能体（建议：文档 Agent + 建模/工具 Agent）以虚拟 Agent 形式跑通完整闭环：注册 → 接收子任务 → 执行（模拟产出结构化交付物）→ 回传 → 参与研讨 → 异常上报。示例 Agent 用于开发自测、演示与适配器开发参考，其行为可配置为正常/超时/冲突等模式以触发各上报路径。

**Why this priority**: 示例 Agent 是验收演示的载体与适配器契约的参考实现，但不属于框架本体。

**Independent Test**: 仅用内置示例 Agent 即可完成 Story 1 的完整演示（含研讨对齐环节）。

**Acceptance Scenarios**:

1. **Given** 仅注册内置示例 Agent，**When** 提交"建模并写文档"类任务，**Then** 全流程闭环成功且产出结构化虚拟交付物
2. **Given** 示例 Agent 配置为冲突模式，**When** 参与研讨，**Then** 触发分歧计数与升级链路

---

### User Story 9 - Web 前端（rabbita）、GitHub Pages 部署与 Proton 桌面封装 (Priority: P3)

轻量 Web 前端采用 moonbit-community/rabbita（Elm 架构：Model-Update-View）：主区为聊天消息流 + 命令/任务输入框（保留斜杠命令语法）；侧边面板含 Agent 列表（在线状态）、任务树/状态、协同组、审计日志视图。输出按文档 7.4 分级着色。构建产物通过 GitHub Actions 自动构建并部署至 GitHub Pages；推送主分支即发布。同一 Web 前端通过 moonbit-community/proton（Web 前端 + CEF 内嵌 Chromium）打包为原生桌面应用，作为可选交付形态——桌面封装复用全部 Web 代码，不引入功能分叉。

**Why this priority**: 前端是所有用户故事的呈现层，但其本身不承载业务逻辑，技术壳可后置集成；proton 桌面封装为纯打包层，不阻塞核心链路。

**Independent Test**: 本地构建后打开页面（或启动 proton 桌面应用）可完整操作全部斜杠命令；CI 推送后在 Pages URL 可访问。

**Acceptance Scenarios**:

1. **Given** 用户打开部署页面，**When** 输入 `/help`，**Then** 输出全部命令帮助
2. **Given** 消息流中不同来源消息，**Then** 按角色着色（系统青/主编排蓝/业务绿/研讨黄/告警红/人工紫）
3. **Given** 代码推送到主分支，**When** CI 流水线执行，**Then** 自动构建并发布到 GitHub Pages
4. **Given** Web 前端构建完成，**When** 执行 proton 桌面打包并启动，**Then** 生成独立窗口桌面应用，全部斜杠命令与持久化行为与 Web 版一致

### Edge Cases

- 注册表为空时提交任务 → 提示注册 Agent，不进入编排（不伪造结果）
- 编排边界拒绝（空注册表 / 能力缺口）→ 已建的根任务 MUST 立即收终态 ABORTED 并记 `TASK_REJECT` 审计，不得滞留 INIT 形成孤儿任务
- LLM 解析出的能力标签须优先取自已注册能力；命中不了在线能力时 MUST 回退规则解析并如实声明回退，仍命中不了才提示注册
- 同一 Agent ID 重复注册 → 拒绝或按更新语义处理，需明确
- 研讨组所有成员同时离线 → 任务进入升级链路而非挂死
- 任务执行中 Agent 被卸载 → 正在执行的任务按失败/上报处理，不允许悬空引用
- 审计记录数量增长 → IndexedDB 容量内分页查询（/audit limit）
- LLM 返回非法结构化输出 → 解析失败进入规则降级，不留半解析状态
- 页面在任务执行中关闭 → 重开后任务状态从持久层恢复（未完成任务标记为可重试的中断态）
- 重放攻击（同 seq 消息）→ 拒绝并告警审计

## Requirements *(mandatory)*

### Functional Requirements

**交互与命令**
- **FR-001**: 系统 MUST 提供 Web 聊天界面：消息流 + 输入框，以 `/` 开头的输入识别为管理命令，纯文本识别为任务提交
- **FR-002**: 系统 MUST 实现全部斜杠命令：`/help`、`/exit`(退出会话视图)、`/list`、`/info`、`/register`、`/unload`、`/status`、`/task`、`/collab`、`/group`、`/abort`、`/retry`、`/approve`、`/escalate`、`/humanjoin`、`/audit`
- **FR-003**: 系统 MUST 按六类角色对输出着色：系统/主编排/业务 Agent/研讨/告警/人工

**动态注册**
- **FR-004**: 框架 MUST NOT 内置任何硬编码 Agent 列表；注册表仅由运行时动态维护
- **FR-005**: 系统 MUST 支持注册（签名校验后入表）、心跳保活（超时标记离线）、摘要更新、注销/卸载全生命周期
- **FR-006**: 总线侧 MUST 只缓存轻量摘要（ID、名称、类型、状态、最后心跳、能力标签、身份码、凭证编号、端点），不存储完整业务配置

**编排与协同**
- **FR-007**: 主编排 Agent MUST 完成任务解析 → 能力检索（在线状态 + 能力标签匹配）→ 协同计划生成 → 调度监控 → 结果聚合
- **FR-008**: 系统 MUST 实现三大协同范式：流水线（`|>`，强顺序依赖，任一节点失败终止上报）、主从（`<=`，Leader 统筹分发收集仲裁）、自由研讨（`|`，平等协商，含 Auto/RoundRobin 发言策略）
- **FR-009**: 系统 MUST 支持嵌套组合（子协同组封装为虚拟复合 Agent，对外统一接口），且 MUST 限制嵌套深度防止复杂度失控
- **FR-010**: 研讨 MUST 配置最大轮次、超时、分歧阈值；达阈值强制上报，防止无限闲聊
- **FR-011**: 编排器选择拓扑 MUST 遵循：强顺序→流水线、并行汇总→主从、交叉校验→研讨、混合→嵌套

**任务模型**
- **FR-012**: 任务 MUST 含：编号、父任务（任务树）、原始需求、状态机、协同计划、所属组、决策关联、产出物引用
- **FR-013**: 任务状态机 MUST 覆盖十三态及全部合法迁移（含 WORKING→CONFLICT_ESCALATE→ESCALATE_TO_TOP→WAIT_HUMAN→HUMAN_RESOLVED/ABORTED 分支）
- **FR-014**: 系统 MUST 支持任务查询（树/拓扑/组）、终止（/abort）、重试（/retry）

**上报与人工**
- **FR-015**: 系统 MUST 实现固定上报链路：成员/研讨组 → 小组 Leader → 顶层主编排 → HumanAgent；能自动收敛的 MUST NOT 打扰人工
- **FR-016**: 升级触发 MUST 覆盖：协商超轮次、参数冲突、任务超时重试失败、高风险操作需审批、编排无法确定方案
- **FR-017**: 人工 MUST 能：审批/否决、补充指令、加入会话插话、强制升级、终止、重试；全部人工操作带签名入审计

**消息协议**
- **FR-018**: 公共报文 MUST 含：msg_id、task_id、session_id、group_id、sender（agent_id + gbz185_id）、receiver、role、msg_type、collab_type、converge_status、timestamp、seq、signature
- **FR-019**: 系统 MUST 实现消息类型：REGISTER、HEARTBEAT、UNREGISTER、TASK_ASSIGN、GROUP_CHAT、RESPONSE、ESCALATE、HUMAN_REQUEST、HUMAN_APPROVE、AUDIT_LOG
- **FR-020**: 每条消息 MUST 绑定任务与会话；发送前签名、接收先验签；seq + 时间戳 + 会话随机数防重放

**安全与审计**
- **FR-021**: 系统 MUST 建模 GB/Z 185 身份凭证（身份码、凭证签发/更新/冻结/吊销生命周期）并全程留痕
- **FR-022**: 密码套件 MUST 按 LEGACY / HYBRID-1 / PQ-ONLY-1 / ARCHIVE 枚举建模；高风险操作禁止降级纯传统算法；审计归档用 ARCHIVE
- **FR-023**: V1.0 密码学 MUST 采用真实算法实现（Ed25519 签名 / ML-KEM-768 KEM / SHA-256 哈希 / HMAC-SHA256 归档，统一经纯 MoonBit 库 `cc06b/mooncry`）且 MUST 通过可替换的套件接口暴露；后量子签名（ML-DSA/SLH-DSA）MUST 以套件接口占位，真实 PQC 签名后续接入时零业务代码改动
- **FR-024**: 审计链 MUST 为哈希链式（含前条哈希 + 本条签名），支持完整性校验与篡改定位
- **FR-025**: 审计、任务历史、注册表 MUST 持久化至浏览器 IndexedDB，刷新/重开后完整恢复

**LLM 与部署**
- **FR-026**: LLM 适配层 MUST 提供：OpenAI 兼容远程适配器（生产）、Ollama 本地适配器（测试）、规则降级适配器（兜底）、Mock 适配器（单测），并支持 远程→本地→规则 的自动降级链
- **FR-027**: 系统 MUST 通过 CI 自动构建（MoonBit → Web 产物）并部署至 GitHub Pages；同一 Web 前端 MUST 可通过 proton 打包为原生桌面应用（CEF），桌面封装 MUST NOT 改变任何功能语义与持久化行为
- **FR-028**: 框架核心（编排/协同/总线/安全/审计）MUST 与目标平台无耦合，可在无浏览器环境运行单元测试

#### FR-013 附：状态过渡表（`G18` 逐条对表；改这张表要同时改三处）

FR-013 要求「覆盖十三态及**全部合法迁移**」。但在 T085 之前，这个「全部」只存在于实现里，规范没有穷举——于是「是否覆盖全部」这句话根本无法核对：`core/task/task.mbt` 的 `legal_transitions` 改了、`proof/Apo/Status.lean` 的 `next` 跟着改，两边一起绿，而规范一动不动。

诚实标注：**这份表是从既有实现追认来的，不是从需求推导来的。** 追认之后它才有约束力；在追认之前，「全部合法迁移」是一句没有内容的话。追认本身也有代价——它把「实现已经这样了」写成了「需求本来如此」，所以这里只做穷举，不改任何一条边。

| 从状态 | 合法目标状态 |
| --- | --- |
| `INIT` | `PLANNING`, `ABORTED` |
| `PLANNING` | `CREATE_GROUP`, `ABORTED` |
| `CREATE_GROUP` | `WORKING`, `ABORTED` |
| `WORKING` | `CONVERGED`, `CONFLICT_ESCALATE`, `ABORTED` |
| `CONVERGED` | `AGGREGATE`, `ABORTED` |
| `AGGREGATE` | `COMPLETED`, `CONFLICT_ESCALATE`, `ABORTED` |
| `CONFLICT_ESCALATE` | `ESCALATE_TO_TOP`, `WORKING`, `ABORTED` |
| `ESCALATE_TO_TOP` | `WAIT_HUMAN`, `ABORTED` |
| `WAIT_HUMAN` | `HUMAN_RESOLVED`, `ABORTED` |
| `HUMAN_RESOLVED` | `WORKING`, `AGGREGATE`, `COMPLETED`, `ABORTED` |
| `COMPLETED` | `AUDIT_PERSIST` |
| `ABORTED` | （无出边，终态） |
| `AUDIT_PERSIST` | （无出边，终态） |

这张表上有两件在代码里读不出来的事，摆到规范里就一眼可见：

1. **`COMPLETED` 有一条出边，而 `ABORTED` 没有。** 所以「任意活跃态可 → ABORTED」这句概括对 `COMPLETED` 不成立——它是「不能中止、但也不是终点」的那一态（Lean 里 `completed_cannot_abort` 就是这条）。
2. **`COMPLETED → AUDIT_PERSIST` 通向一个语义未定义的态。** 全表只有这一条边指向一个「规范里没有进入条件、没有后续动作」的状态（D106）。它在这里显形，而不是埋在某个 `advance_push` 的调用点里。

### Key Entities *(include if feature involves data)*

- **RegistryEntry（注册表条目）**: Agent 的总线侧摘要——ID、名称、类型、在线状态、最后心跳时间、能力标签、GB/Z 185 身份码、凭证编号、端点
- **AgentCredential（身份凭证）**: 身份码、凭证编号、所属套件、生命周期状态（签发/更新/冻结/吊销）
- **CollabPlan（协同计划）**: 任务编号、协同类型（Pipeline/LeaderSlave/FreeDiscuss/NestedGroup）、参与者、组长、发言策略、超时、升级阈值、嵌套子计划
- **Task（任务）**: 编号、父任务、原始需求、状态机状态、协同计划、所属协同组、决策关联、产出物引用
- **Session/Group（会话与协同组）**: 会话编号、群组编号、成员与角色、发言策略、收敛状态（DISCUSSING/AGREED/DEADLOCK）、随机数（防重放）
- **Message（消息）**: 公共报文结构（见 FR-018），含签名块
- **AuditRecord（审计记录）**: 事件类型、时间、主体、内容、前条哈希、本条签名

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 用户提交一个多步任务后，无需人工介入即可看到"解析→组队→执行→聚合交付"完整链路，全过程消息在聊天流中可见
- **SC-002**: 全部 16 个斜杠命令可用且行为符合定义（每个命令至少一条验收用例）
- **SC-003**: 任一任务全过程可在 `/audit` 中查到带签名的完整记录，且审计链校验通过；篡改任意一条记录后校验失败
- **SC-004**: `/register` 与 `/unload` 可动态增删 Agent，前后 `/list` 结果即时变化
- **SC-005**: 构造的冲突/超时场景 100% 触发逐级上报（成员→Leader→主编排→人工），`/approve` 后流程恢复
- **SC-006**: 篡改消息、重放消息、吊销凭证三种攻击场景均被验签层拒绝并留痕
- **SC-007**: 页面刷新后注册表、任务历史、审计链从 IndexedDB 完整恢复（0 条丢失）
- **SC-008**: LLM 端点断开时任务提交流程不中断（自动降级并有提示）
- **SC-009**: 推送主分支后 CI 自动完成构建与 GitHub Pages 发布；proton 桌面封装在本地可构建并在桌面环境独立窗口运行全部功能
- **SC-010**: 框架核心单元测试在无浏览器环境（moon test）全部通过，覆盖三大协同模式、状态机迁移、验签、审计链、上报链路

## Assumptions

- **形态变更**：原文档的终端 REPL 形态变更为 Web 形态（用户已确认）；MoonBit 核心编译目标支持 wasm/wasm-gc/js，核心框架与前端壳的具体编译目标组合在 Phase 2 技术方案中确定
- **前端技术栈**（用户已确认）：前端壳采用 `moonbit-community/rabbita`（函数式 Web UI，Elm 架构，编译至 js 目标）；桌面封装采用 `moonbit-community/proton`（CEF 内嵌 Chromium）；核心业务逻辑 100% 在 MoonBit 侧，前端只做呈现与输入转发
- **PQC 路线**（用户已确认；2026-12-04 生态调研后升级）：V1.0 采用真实算法——LEGACY 套件 = Ed25519 签名；HYBRID-1 套件 = Ed25519 签名 + ML-KEM-768 KEM（混合模式真实演示）；PQ-ONLY-1 套件 = ML-KEM-768 KEM + 签名占位（等 ML-DSA 接入）；ARCHIVE 套件 = HMAC-SHA256 归档认证。ML-DSA/SLH-DSA 后量子签名在 MoonBit 生态无可用实现（`ruifeng/moondsa` 经验证为幽灵条目），以套件接口占位，作为独立后续项目开发接入
- **密码学依赖**：统一经 `cc06b/mooncry`（纯 MoonBit、零 FFI、1177 测试、官方测试向量验证，含 SHA-2/Ed25519/ML-KEM/HMAC）；会话随机数用 `moonbitstack/moonrand`；实现期若 mooncry 个别 API 与四目标门禁冲突，Ed25519 备选 `hustcer/mbt-ed25519@0.6.2`
- **GB/Z 185 建模**：身份码与凭证为格式化建模（如 `G185-AG-xxxx`），非真实标准协议栈实现
- **LLM 协议**：本地与生产端均遵循 OpenAI 兼容 Chat Completions 协议；测试环境为用户本机 Ollama（已有 qwen3、deepseek-r1:8b、llama3:8b 等模型）
- **示例 Agent 为虚拟 Agent**：浏览器沙箱内模拟执行并产出结构化虚拟交付物，不产生真实文件
- **范围裁剪**：原文档"本期不做"清单继续有效（无 GUI 工作台之外的图形化、无分布式总线、无多租户、无硬件安全、无 MCP 生态市场、无知识沉淀系统）
- **仓库**：代码推送到 github.com/walkzzz/apo.mbt，GitHub Pages 承载部署

## Open Questions

- 生产环境网络 LLM API 的具体厂商、端点与浏览器端 API Key 的管理方式（浏览器明文存 Key 的安全风险需权衡：V1.0 可要求用户在界面自行填入并存于本地）
- `/exit` 在 Web 形态下的语义：退出当前会话视图还是清空聊天流（原终端语义为退出进程，Web 下需重新定义）
- proton 桌面封装的 CI 产物形态（是否在 GitHub Actions 中产出桌面安装包，还是仅保留本地打包路径）——Phase 2 结合 proton 的构建要求确定
