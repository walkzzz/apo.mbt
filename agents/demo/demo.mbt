///|
// T024 示例 Agent（US-8）：文档 Agent + 建模 Agent。
//
// 锚点：FR-008（三大协同范式的真实执行路径）、FR-010（研讨轮次/分歧阈值
// 触发上报）、SC-004（/register 后 /list 即时可见）、SC-005（构造的超时/
// 冲突 100% 触发逐级上报）。
//
// 它们不是「假数据填充物」：除执行体是模拟的（runner 返回构造好的交付物），
// 注册、凭证签发、能力检索、方案生成、子任务、审计、上报全部走真实链路——
// 因此这组 Agent 同时是演示载体与端到端回归载体。
//
// 行为模式可配（正常 / 超时 / 冲突），对应三条上报路径：
//   正常   → 交付结构化产出（流水线串行 / 研讨收敛）
//   超时   → 节点或发言失败 → 逐级上报人工
//   冲突   → 研讨持续异议 → 僵局或超轮次 → 逐级上报人工

///|
/// 演示任务：强顺序（无拓扑关键词）→ 流水线。
///
/// 注意：规则模式（无 LLM）下能力标签按**任务全文**匹配，故能力标签与任务
/// 文本保持一致；接上 LLM 后可按语义能力匹配（见 FR-026 与 D6 待办）。
pub const DEMO_PIPELINE_TASK : String = "撰写技术方案"

///|
/// 演示任务：含「评审」→ 规则解析判为交叉校验 → 自由研讨。
pub const DEMO_DISCUSSION_TASK : String = "撰写评审文档"

///|
/// 示例 Agent 行为模式。
#derive(Eq, @debug.Debug)
pub(all) enum DemoBehavior {
  Normal // 正常交付
  Timeout // 模拟超时（执行/发言失败）
  Conflict // 持续异议（研讨僵局/超轮次）
}

///|
/// 示例 Agent 定义：摘要式能力声明 + 交付物形态 + 行为模式。
pub(all) struct DemoAgent {
  agent_id : String
  name : String
  capabilities : Array[String]
  deliverable_kind : String
  outline : Array[String]
  behavior : DemoBehavior
}

///|
/// 文档 Agent：需求理解 → 方案结构 → 风险与待确认。
pub fn DemoAgent::doc(behavior : DemoBehavior) -> DemoAgent {
  {
    agent_id: "doc-agent",
    name: "文档Agent",
    capabilities: [DEMO_PIPELINE_TASK, DEMO_DISCUSSION_TASK],
    deliverable_kind: "技术文档草案",
    outline: [
      "背景与目标", "方案要点", "接口与约束", "风险与待确认",
    ],
    behavior,
  }
}

///|
/// 建模/工具 Agent：数据口径 → 建模步骤 → 校验与回退。
pub fn DemoAgent::modeling(behavior : DemoBehavior) -> DemoAgent {
  {
    agent_id: "model-agent",
    name: "建模Agent",
    capabilities: [DEMO_PIPELINE_TASK, DEMO_DISCUSSION_TASK],
    deliverable_kind: "建模与工具方案",
    outline: [
      "数据口径与输入", "建模步骤", "工具与参数", "校验与回退",
    ],
    behavior,
  }
}

///|
/// 结构化交付物渲染：固定字段 + 编号要点 + 自检结论。
/// 刻意保持「可被下游解析」的形态（字段名固定），而不是一段散文。
fn render_deliverable(agent : DemoAgent, input : String) -> String {
  let mut outline = ""
  let mut index = 1
  for section in agent.outline {
    outline = outline + index.to_string() + ". " + section + "\n"
    index = index + 1
  }
  "【交付物】" +
  agent.deliverable_kind +
  "\n" +
  "责任 Agent：" +
  agent.agent_id +
  "（" +
  agent.name +
  "）\n" +
  "任务输入：" +
  input +
  "\n" +
  "结构要点：\n" +
  outline +
  "质量自检：结构完整 / 术语一致 / 待确认项已标注"
}

///|
/// 行为模式 → runner：正常返回交付物，超时返回 Timeout，冲突返回异议陈述。
/// 冲突文本含「不同意」——执行侧据此记反对票，研讨无法收敛即触发上报。
fn demo_runner(
  agent : DemoAgent,
) -> (String) -> Result[String, @types.CollabError] {
  input => {
    match agent.behavior {
      Normal => Ok(render_deliverable(agent, input))
      Timeout =>
        Err(
          @types.CollabError::Timeout(
            "示例 Agent 模拟超时：" + agent.name,
          ),
        )
      Conflict =>
        Ok(
          "不同意该方案：" +
          agent.deliverable_kind +
          "的参数口径与验收标准存在分歧，建议重新对齐后再推进。",
        )
    }
  }
}

///|
/// 安装演示团队：按真实命令路径注册（凭证签发 + 验签 + 入表），再挂接 runner。
///
/// 返回注册过程产生的事件（供调用方直接渲染/断言）；注册失败时事件里是
/// 告警文案，而不是静默成功——演示链路同样不允许假绿。
pub fn install_demo_team(
  engine : @engine.Engine,
  doc : DemoAgent,
  model : DemoAgent,
) -> Array[@types.EngineEvent] {
  let events : Array[@types.EngineEvent] = []
  for agent in [doc, model] {
    let command = @engine.submit(
      "/register " +
      agent.agent_id +
      " " +
      agent.name +
      " " +
      agent.capabilities.join(","),
    )
    for event in engine.execute(command) {
      events.push(event)
    }
    engine.set_runner(@types.AgentId(agent.agent_id), demo_runner(agent))
  }
  events
}

///|
/// 重挂演示团队：**只挂 runner，不注册**（页面重开时注册表已从持久层恢复）。
///
/// 为什么需要：runner 是进程内对象，不会被持久化；不重挂的话，恢复出来的
/// doc-agent/model-agent 会走「虚拟执行」——演示还在跑，但交付物文案没了。
/// 顺带解决心跳误判：绑定了 runner 的 Agent 不参与心跳超时（见 sweep_heartbeats）。
pub fn reattach_demo_team(
  engine : @engine.Engine,
  doc : DemoAgent,
  model : DemoAgent,
) -> Unit {
  for agent in [doc, model] {
    let _ = engine.bring_agent_online(@types.AgentId(agent.agent_id))
    engine.set_runner(@types.AgentId(agent.agent_id), demo_runner(agent))
  }
}

///|
/// 事件流里是否有包含指定文案的消息（演示断言用）。
pub fn events_contain_text(
  events : Array[@types.EngineEvent],
  needle : String,
) -> Bool {
  for event in events {
    if event is @types.EngineEvent::MessageShown(_, text) &&
      text.contains(needle) {
      return true
    }
  }
  false
}

///|
/// 事件流里是否有待人工事件。
pub fn events_await_human(events : Array[@types.EngineEvent]) -> Bool {
  for event in events {
    if event is @types.EngineEvent::AwaitHuman(_, _) {
      return true
    }
  }
  false
}
