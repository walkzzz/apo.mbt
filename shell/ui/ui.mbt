///|
// T025（US-9 / FR-001 / FR-003）Web UI 的状态与更新逻辑。
//
// 三类消息：
//   InputChanged   用户输入（斜杠命令或任务文本）
//   Submit         提交 → 产出「待执行命令」（UI 不直接跑引擎）
//   EngineEventReceived  引擎事件回灌 → 消息流 / 任务状态 / 待人工提示
//   PanelsRefreshed      侧栏快照（见下方说明）
//
// 为什么多出 PanelsRefreshed：引擎事件里 RegistryChanged / AuditAppended 是
// **无载荷信号**（FR-019 只定义报文类型，不定义事件快照），侧栏的 Agent 列表、
// 任务树、协同组、审计日志只能靠查询命令（/list、/task、/group、/audit）取文本。
// 与其在 UI 里解析人读文案（脆且假），不如让装配层把查询结果整段灌进来。

///|
/// 一条上屏消息：角色 + 文本（角色决定着色，FR-003 六类）。
#derive(Eq)
pub(all) struct UiLine {
  role : @types.MsgRole
  text : String
}

///|
/// 任务面板的一行：任务号 + 当前状态文案。
#derive(Eq)
pub(all) struct UiTaskRow {
  id : String
  status : String
}

///|
/// 侧栏四个面板的纯文本内容（由查询命令产出，UI 不解析）。
#derive(Eq)
pub(all) struct UiPanels {
  agents : Array[String]
  tasks : Array[String]
  groups : Array[String]
  audit : Array[String]
}

///|
/// 空侧栏（首次挂载、尚未执行查询命令时）。
pub fn UiPanels::empty() -> UiPanels {
  { agents: [], tasks: [], groups: [], audit: [], }
}

///|
/// UI 消息。
#derive(Eq)
pub(all) enum UiMsg {
  InputChanged(String)
  Submit
  EngineEventReceived(Array[@types.EngineEvent])
  PanelsRefreshed(UiPanels)
  /// 预取完成（T038）：解析已经拿到，装配层据此把任务真正交给引擎。
  TaskReady(String)
  /// LLM 请求失败要如实说明原因（T060）：失败原因只有发起请求的那一处知道，
  /// 在回调里丢掉就等于把「为什么降级」永久丢掉——用户在页面上只能看到
  /// 「已自动降级：规则降级适配器」，却永远不知道为什么。
  LlmDowngrade(String)
  /// LLM 只是慢，不是坏（T062）：预取超时后引擎还会走同步通道再试一次，
  /// 把这种「等不及」报成「降级」，会让人去查网络和 CORS，而原因只是模型没加载完。
  LlmSlow(String)
  /// 等待进度（T063）：每 15 秒一条「已等 N 秒」。它不是错误也不是降级，
  /// 存在的理由是让「界面还活着」这件事看得见——否则 240 秒和卡死没有区别。
  LlmWaiting(String)
  /// 后台心跳（定时器到点）：本包不做事，由装配层借这个信号去扫注册表。
  /// 放在消息里而不是让 UI 自己持有引擎，是为了守住「本包不持有引擎」的边界。
  HeartbeatTick
  /// 待人工横幅的**事实同步**（T076）。
  ///
  /// 此前横幅由事件累积出来：`TaskStatus::WAIT_HUMAN` → 置位，`Submit` → 清空。
  /// 两个后果都是同一个病——把「事件流的记忆」当成了「引擎的事实」：
  /// ① 刷新页面模型重建，事件流里没有那条 WAIT_HUMAN，横幅凭空消失，而任务还在等；
  /// ② `/approve` 把任务推进完了，事件流里没有「等待解除」这条，横幅继续挂着。
  /// 所以改由装配层在每次命令后把引擎的真实状态灌进来，横幅只是这面镜子。
  AwaitingSynced(String?)
}

///|
/// UI 模型（全部为可比较的纯数据，便于 rabbita 的 Eq 短路重渲染）。
#derive(Eq)
pub(all) struct UiModel {
  lines : Array[UiLine]
  tasks : Array[UiTaskRow]
  panels : UiPanels
  input : String
  awaiting : String? // 待人工裁决原因（有值即红色提示条）
  notice : String // 一次性提示（空输入、已提交等）
}

///|
/// 初始模型：空白会话 + 一句欢迎语（说明可输入斜杠命令）。
pub fn UiModel::new() -> UiModel {
  {
    lines: [
      {
        role: @types.MsgRole::System,
        text: "APO 编排台就绪。输入任务文本开始协同，或以 / 开头执行管理命令（/help 查看命令表）。",
      },
    ],
    tasks: [],
    panels: UiPanels::empty(),
    input: "",
    awaiting: None,
    notice: "",
  }
}

///|
fn upsert_task(
  rows : Array[UiTaskRow],
  id : String,
  status : String,
) -> Array[UiTaskRow] {
  let mut replaced = false
  let next : Array[UiTaskRow] = []
  for row in rows {
    if row.id == id {
      next.push({ id, status, })
      replaced = true
    } else {
      next.push(row)
    }
  }
  if !replaced {
    next.push({ id, status, })
  }
  next
}

///|
/// 事件 → 模型增量（消息流、任务状态、待人工）。
pub fn UiModel::absorb_events(
  self : UiModel,
  events : Array[@types.EngineEvent],
) -> UiModel {
  let mut lines = self.lines
  let mut tasks = self.tasks
  let mut awaiting = self.awaiting
  for event in events {
    match event {
      @types.EngineEvent::MessageShown(role, text) =>
        lines = lines + [{ role, text, }]
      @types.EngineEvent::TaskStatusChanged(task_id, status) => {
        let text = task_status_text(status)
        tasks = upsert_task(tasks, task_id.text(), text)
        if status == @types.TaskStatus::WAIT_HUMAN {
          // 状态本身已说明在等人，具体原因由随后的 AwaitHuman 事件补齐
          awaiting = Some("任务 " + task_id.text() + " 等待人工裁决")
        }
      }
      @types.EngineEvent::AwaitHuman(_, reason) => awaiting = Some(reason)
      @types.EngineEvent::DegradeNotice(text) =>
        lines = lines + [{ role: @types.MsgRole::Alert, text, }]
      @types.EngineEvent::RegistryChanged | @types.EngineEvent::AuditAppended =>
        () // 无载荷信号：侧栏内容由 PanelsRefreshed 提供
    }
  }
  { ..self, lines, tasks, awaiting, }
}

///|
/// 更新函数：纯函数，返回 (新模型, 待执行命令列表)。
///
/// 命令只是文本——斜杠命令原样下发，纯文本也原样下发（引擎的 submit
/// 自己区分两者，FR-001）。UI 不做语法判断，避免与引擎口径分叉。
pub fn UiModel::apply(self : UiModel, msg : UiMsg) -> (UiModel, Array[String]) {
  match msg {
    InputChanged(text) => ({ ..self, input: text, notice: "", }, [])
    Submit => {
      let text = self.input.trim().to_owned()
      if text == "" {
        return (
          { ..self, notice: "输入为空：请输入任务文本或 /help", },
          [],
        )
      }
      let plan = match self.awaiting {
        Some(_) =>
          "▶ 已提交（当前有任务等待人工裁决）：" + text
        None => "▶ 已提交：" + text
      }
      let lines = self.lines + [{ role: @types.MsgRole::Human, text, }]
      // T076：提交不再清空 awaiting——它现在是引擎事实的投影，由装配层在命令
      // 执行后重灌。清空会让红条闪一下，而那一瞬间正好是「有没有处理完」最容易看错的时候。
      let next = { ..self, lines, input: "", notice: plan, }
      (next, [text])
    }
    EngineEventReceived(events) => (self.absorb_events(events), [])
    AwaitingSynced(reason) => ({ ..self, awaiting: reason, }, [])
    PanelsRefreshed(panels) => ({ ..self, panels, }, [])
    // 时钟到点不改变模型：判离线的事在装配层做，产出的事件仍走 EngineEventReceived。
    HeartbeatTick => (self, [])
    // 预取完成：模型不动（「已提交」那行在 Submit 时就已经写上），只把命令放出去。
    TaskReady(text) => (self, [text])
    // LLM 降级要留痕（T060）：以告警色写进消息流，而不是只留在控制台。
    LlmDowngrade(text) =>
      (
        {
          ..self,
          lines: self.lines + [{ role: @types.MsgRole::Alert, text, }],
        },
        [],
      )
    // 「慢」也留痕，但用普通角色（T062）：它不是错误，不该和告警混在一个颜色里。
    LlmSlow(text) =>
      (
        {
          ..self,
          lines: self.lines + [{ role: @types.MsgRole::System, text, }],
        },
        [],
      )
    // 进度也留痕，但**只留最后一条**（T063）：每 15 秒一条会很快把消息流刷满，
    // 把用户真正要看的东西挤出去。替换上一条自己写的进度，语义仍是「现在等到哪了」。
    LlmWaiting(text) =>
      ({ ..self, lines: replace_last_waiting(self.lines, text), }, [])
  }
}

///|
/// 把「上一条进度」换成新的一条（T063）。
///
/// 判据是「这条是我们自己写的进度」——用文本前缀认，而不是位置：
/// 位置会被别的消息插进来，而前缀是这个函数唯一写得出的形态。
fn replace_last_waiting(lines : Array[UiLine], text : String) -> Array[UiLine] {
  let prefix = "仍在等 "
  let out : Array[UiLine] = []
  let mut replaced = false
  for i = lines.length() - 1; i >= 0; i = i - 1 {
    let line = lines[i]
    if !replaced && line.text.has_prefix(prefix) {
      out.push({ role: line.role, text, })
      replaced = true
    } else {
      out.push(line)
    }
  }
  let reversed = out.rev()
  if replaced {
    reversed
  } else {
    reversed + [{ role: @types.MsgRole::System, text, }]
  }
}

///|
/// 任务状态中文文案（十三态，FR-013）。UI 自己映射而不复用引擎内部函数：
/// 该函数是私有实现细节，UI 依赖它会把「呈现口径」绑死在引擎内部。
pub fn task_status_text(status : @types.TaskStatus) -> String {
  match status {
    INIT => "待接收"
    PLANNING => "规划中"
    CREATE_GROUP => "组队中"
    WORKING => "执行中"
    CONVERGED => "已收敛"
    AGGREGATE => "聚合中"
    COMPLETED => "已完成"
    CONFLICT_ESCALATE => "冲突升级"
    ESCALATE_TO_TOP => "上报主编排"
    WAIT_HUMAN => "等待人工"
    HUMAN_RESOLVED => "人工已裁决"
    ABORTED => "已中止"
    AUDIT_PERSIST => "审计落盘"
  }
}

///|
/// 角色 → 中文标签（消息行前缀）。
pub fn role_label(role : @types.MsgRole) -> String {
  match role {
    System => "系统"
    Orchestrator => "主编排"
    BusinessAgent => "业务"
    Discussion => "研讨"
    Alert => "告警"
    Human => "人工"
  }
}

///|
/// 角色 → CSS 类（FR-003：系统青 / 主编排蓝 / 业务绿 / 研讨黄 / 告警红 / 人工紫）。
pub fn role_class(role : @types.MsgRole) -> String {
  match role {
    System => "apo-role-system"
    Orchestrator => "apo-role-orchestrator"
    BusinessAgent => "apo-role-business"
    Discussion => "apo-role-discussion"
    Alert => "apo-role-alert"
    Human => "apo-role-human"
  }
}

///|
/// 样式表：六类角色配色 + 两栏布局。由装配层注入 <style>（T026）。
pub fn app_css() -> String {
  ".apo-app{display:flex;flex-direction:column;height:100vh;font-family:system-ui,'Segoe UI',sans-serif;background:#0f1115;color:#e6e6e6}\n" +
  ".apo-head{display:flex;align-items:center;gap:12px;padding:10px 16px;border-bottom:1px solid #23262d;background:#151821}\n" +
  ".apo-head h1{font-size:15px;margin:0;font-weight:600;letter-spacing:.02em}\n" +
  ".apo-chip{font-size:12px;padding:2px 8px;border-radius:10px;background:#23262d;color:#9aa4b2}\n" +
  ".apo-chip-await{background:#3a1416;color:#ff7b7b;border:1px solid #7a2326}\n" +
  ".apo-body{flex:1;display:flex;min-height:0}\n" +
  ".apo-main{flex:1;display:flex;flex-direction:column;min-width:0}\n" +
  ".apo-stream{flex:1;overflow:auto;padding:14px 16px;display:flex;flex-direction:column;gap:8px}\n" +
  ".apo-line{font-size:13px;line-height:1.6;white-space:pre-wrap}\n" +
  ".apo-role-tag{font-size:11px;opacity:.85;margin-right:8px}\n" +
  ".apo-role-system{color:#4fd1c5}\n" +
  ".apo-role-orchestrator{color:#5b9dff}\n" +
  ".apo-role-business{color:#5ddb8c}\n" +
  ".apo-role-discussion{color:#e7c14a}\n" +
  ".apo-role-alert{color:#ff6b6b}\n" +
  ".apo-role-human{color:#b98cff}\n" +
  ".apo-await{padding:8px 16px;background:#3a1416;color:#ff9a9a;font-size:12px;border-bottom:1px solid #7a2326}\n" +
  ".apo-input{display:flex;gap:8px;padding:10px 16px;border-top:1px solid #23262d;background:#151821}\n" +
  ".apo-input input{flex:1;padding:8px 10px;border-radius:6px;border:1px solid #2c313a;background:#0f1115;color:#e6e6e6;font-size:13px}\n" +
  ".apo-input button{padding:8px 16px;border-radius:6px;border:none;background:#3b6fd4;color:#fff;font-size:13px;cursor:pointer}\n" +
  ".apo-notice{font-size:12px;color:#8b95a5;padding:0 16px 6px}\n" +
  ".apo-side{width:320px;border-left:1px solid #23262d;background:#12141b;overflow:auto;padding:10px 12px;display:flex;flex-direction:column;gap:10px}\n" +
  ".apo-panel h3{font-size:12px;margin:0 0 4px;color:#9aa4b2;font-weight:600;letter-spacing:.04em}\n" +
  ".apo-panel pre{margin:0;font-size:12px;line-height:1.55;color:#cfd6e0;white-space:pre-wrap;word-break:break-all}\n" +
  ".apo-panel{padding-bottom:8px;border-bottom:1px dashed #23262d}"
}
