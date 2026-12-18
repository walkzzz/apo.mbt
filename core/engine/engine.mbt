///|
// T016 引擎骨架（US-3）：
//   submit（斜杠命令与自然语言文本分流）→ execute → Array[EngineEvent]；
//   16 斜杠命令解析器与命令→子系统分发；
//   自然语言任务文本 → 编排边界判定（orchestrate_with_boundary）。
//   查询/任务操作命令实现见 commands_query.mbt（T017），
//   执行链实现见 execution.mbt（T017），
//   人工操作命令由 T019 填充，审计命令由 T020 填充（本层先给占位应答）。

///|
/// 引擎命令（16 斜杠命令，FR-006/FR-007）。
#derive(Eq, @debug.Debug)
pub(all) enum EngineCommand {
  Help // /help：命令表
  Exit // /exit：退出当前会话视图
  List // /list：Agent 列表
  Info(@types.AgentId) // /info <agent-id>：Agent 详情
  Register(String) // /register <配置>：接入新 Agent
  Unload(@types.AgentId) // /unload <agent-id>：卸载 Agent
  Status // /status：系统运行状态
  Task(@types.TaskId?) // /task [task-id]：任务树+状态机态
  Collab(@types.TaskId?) // /collab [task-id]：协同拓扑与方案
  Group(@types.GroupId?) // /group [group-id]：成员/角色/发言策略/收敛状态
  Abort(@types.TaskId) // /abort <task-id>：中止任务
  Retry(@types.TaskId) // /retry <task-id>：失败任务重入规划
  Approve(@types.TaskId) // /approve <task-id>：人工批准
  Escalate(@types.TaskId) // /escalate <task-id>：强制升级
  HumanJoin(@types.GroupId?) // /humanjoin [group-id]：人工插入会话
  Audit(Int32?) // /audit [limit]：审计时间序分页
}

///|
/// submit 解析结果：管理命令 / 自然语言任务文本 / 空输入 / 未知命令。
#derive(Eq, @debug.Debug)
pub(all) enum CommandParse {
  Command(EngineCommand)
  TaskText(String)
  Empty
  Unknown(String)
}

///|
/// 纯解析入口（无引擎状态）：斜杠命令分流 / 自然语言任务文本。
/// FR-002 / SC-002：十六个斜杠命令在此统一分流，未知命令一律用法提示。
pub fn submit(text : String) -> CommandParse {
  let view = text.trim()
  if view.length() == 0 {
    return Empty
  }
  let trimmed = view.to_owned()
  if trimmed[0] != '/' {
    // 自然语言任务文本
    return TaskText(trimmed)
  }
  // 斜杠命令：首词为命令名，其余为参数
  let parts : Array[StringView] = trimmed
    .split(" ")
    .filter(p => p.length() > 0)
    .to_array()
  let name = parts[0].to_owned()
  let argc = parts.length() - 1
  match name {
    "/help" => Command(Help)
    "/exit" => Command(Exit)
    "/list" => Command(List)
    "/status" => Command(Status)
    "/audit" =>
      if argc == 0 {
        Command(Audit(None))
      } else if argc == 1 {
        match parse_limit(parts[1].to_owned()) {
          Some(n) => Command(Audit(Some(n)))
          None =>
            Unknown("用法：/audit [limit]——limit 需为非负整数")
        }
      } else {
        Unknown("用法：/audit [limit]")
      }
    "/info" =>
      if argc == 1 {
        Command(Info(@types.AgentId(parts[1].to_owned())))
      } else {
        Unknown("用法：/info <agent-id>")
      }
    "/register" =>
      if argc >= 3 {
        Command(Register(config_text(parts)))
      } else {
        Unknown("用法：/register <agent-id> <name> <cap1,cap2,...>")
      }
    "/unload" =>
      if argc == 1 {
        Command(Unload(@types.AgentId(parts[1].to_owned())))
      } else {
        Unknown("用法：/unload <agent-id>")
      }
    "/task" =>
      if argc == 0 {
        Command(Task(None))
      } else if argc == 1 {
        Command(Task(Some(@types.TaskId(parts[1].to_owned()))))
      } else {
        Unknown("用法：/task [task-id]")
      }
    "/collab" =>
      if argc == 0 {
        Command(Collab(None))
      } else if argc == 1 {
        Command(Collab(Some(@types.TaskId(parts[1].to_owned()))))
      } else {
        Unknown("用法：/collab [task-id]")
      }
    "/group" =>
      if argc == 0 {
        Command(Group(None))
      } else if argc == 1 {
        Command(Group(Some(@types.GroupId(parts[1].to_owned()))))
      } else {
        Unknown("用法：/group [group-id]")
      }
    "/abort" =>
      if argc == 1 {
        Command(Abort(@types.TaskId(parts[1].to_owned())))
      } else {
        Unknown("用法：/abort <task-id>")
      }
    "/retry" =>
      if argc == 1 {
        Command(Retry(@types.TaskId(parts[1].to_owned())))
      } else {
        Unknown("用法：/retry <task-id>")
      }
    "/approve" =>
      if argc == 1 {
        Command(Approve(@types.TaskId(parts[1].to_owned())))
      } else {
        Unknown("用法：/approve <task-id>")
      }
    "/escalate" =>
      if argc == 1 {
        Command(Escalate(@types.TaskId(parts[1].to_owned())))
      } else {
        Unknown("用法：/escalate <task-id>")
      }
    "/humanjoin" =>
      if argc == 0 {
        Command(HumanJoin(None))
      } else if argc == 1 {
        Command(HumanJoin(Some(@types.GroupId(parts[1].to_owned()))))
      } else {
        Unknown("用法：/humanjoin [group-id]")
      }
    _ => Unknown(name)
  }
}

///|
/// /audit limit 参数解析（严格非负整数，D5 修复）。
///
/// 旧实现先按 JSON 数字解析再取整：`1.9 → 1`、`1e20 → Int32 溢出`，
/// 与「limit 需为非负整数」的规范不符——参数守卫只做了否定判断，
/// 没做类型判断。改为逐字符扫描：只接受纯数字串，且不得越过 Int32 上限。
fn parse_limit(s : String) -> Int32? {
  if s.length() == 0 {
    return None
  }
  let mut acc : Int32 = 0
  for ch in s {
    if ch < '0' || ch > '9' {
      return None
    }
    let digit = ch.to_int() - 48
    // 2147483647 上限：先比高位，再比末位，避免乘法溢出
    if acc > 214748364 {
      return None
    }
    if acc == 214748364 && digit > 7 {
      return None
    }
    acc = acc * 10 + digit
  }
  Some(acc)
}

///|
/// 命令词之后的参数重组为配置文本（/register 专用）。
fn config_text(parts : Array[StringView]) -> String {
  let mut rest = parts[1].to_owned()
  let n = parts.length()
  for i in 2..<n {
    rest = rest + " " + parts[i].to_owned()
  }
  rest
}

///|
/// 编排引擎聚合根：注册表 + 凭证生命周期 + 任务库 + 协同组 + 行为注入 + 时钟。
pub struct Engine {
  suite : &@crypto.CryptoSuite
  // 人工操作报文套件（FR-022）：L3 高风险动作禁止降级到纯传统算法，
  // 故人工通道固定走 HYBRID_1（Ed25519 签名语义不变，仅策略口径升级）。
  op_suite : &@crypto.CryptoSuite
  mut now_ms : Int64 // 引擎时钟注入点（测试固定时钟；装配层按交互节奏校准到真实时间）
  mut replay_last_seq : Int64 // 人工通道接收侧 seq 水位（防重放，-1 表示尚未收报）
  registry : @registry.Registry
  lifecycle : @registry.CredentialLifecycle
  tasks : @task.TaskStore
  mut group_seq : Int32 // 协同组号自增（g-1、g-2…）
  groups : Map[String, @collab.GroupSession] // 进行中/留档协同组（研讨拓扑）
  runners : Map[String, (String) -> Result[String, @types.CollabError]] // Agent 行为注入点
  human_ops : Array[@messaging.Message] // 人工操作签名报文留痕（T020 并入审计链）
  mut human_seq : Int64 // 人工操作报文序列号（human-1、human-2…）
  audit : @audit.AuditChain // 签名审计链（FR-024：逐事件哈希链留痕）
  audit_suite : &@crypto.CryptoSuite // 审计归档套件（FR-022：恢复时校验必须为 ARCHIVE）
  mut storage : &@types.StoragePort? // 持久化端口（T021/FR-030：None=纯内存运行）
  mut llm_config : LlmConfig // LLM 接入配置（T023/FR-026：远程+本地双端点）
  mut llm : &@llm.LlmAdapter? // LLM 适配器（配置降级链或直挂；None=纯规则运行）
  mut llm_chain : @llm.LlmChain? // 降级链（与 self.llm 同一对象，共享 last_source；直挂适配器为 None）
  mut heartbeat_timeout_ms : Int64 // 心跳超时阈值（超时即判离线；装配层可按演示需要调小）
  // T038 异步预取槽位：装配层先异步取回解析结果，再带着结果进引擎，
  // 让最贵的一次 LLM 往返不再压住主线程。一次性消费（用完即清）。
  mut prefetched_parse : @llm.TaskParse?
  // 预取结果对应的任务文本：文本不匹配就作废（防止连提两个任务时张冠李戴）
  mut prefetched_for : String
  // 预取解析的来源名（/status 与受理提示要如实写明是哪条链给的解析）
  mut prefetched_source : String
  // T065：「这一条任务别再走同步 LLM」的标记。装配层的异步预取已经等满了上限
  // （240s 都没回），此时再让引擎用**同步** XHR 试一次，代价是主线程整整冻住
  // 同样的时长甚至更久——同步 XHR 按规范不吃 timeout，没有任何办法中断它。
  // 所以超时之后不是「再等一次」，而是「这一轮按规则走，并如实说没等到」。
  // 仍然按任务文本匹配：连提两个任务时，标记只对触发它的那一条生效。
  mut skip_sync_llm_for : String
  // T066：同步通道被用过几次。同步 XHR 会占住主线程，装配层的目标状态是
  // **一次都不要用**（预取成功用它，预取失败也按规则走）。这个计数不是为了
  // 报进度，是为了让「不该发生的事发生了」变成可断言的读数——它比文案可靠：
  // 页面上写「没走同步通道」是承诺，计数为 0 才是事实。
  mut sync_llm_calls : Int32
  // T068：本条任务执行期间不调 LLM（含协同轮次里的收敛判断）。
  // 与 `skip_sync_llm_for` 的区别：那个是**待消费的一次性指令**（装配层在预取超时
  // 或确定失败时下达），这个是**执行期间的生效状态**。讨论轮次发生在解析之后，
  // 只消费前者的话，收敛判断仍会在轮次里调一次同步 XHR——冻结只是从解析挪到了讨论。
  mut llm_suppressed_for : String
}

///|
/// 构造引擎（注入时钟：测试固定时钟，生产传真实时间）。
pub fn Engine::new(now_ms : Int64) -> Engine {
  // 审计链归档签名（FR-022）：ARCHIVE 套件（HMAC-SHA256）+ 派生归档密钥
  let archive_key = @crypto.sha256(b"apo:audit:archive-key")
  let archive_suite : &@crypto.CryptoSuite = @crypto.archive_suite(archive_key)
  {
    suite: @crypto.legacy_suite(),
    op_suite: @crypto.hybrid_suite(),
    now_ms,
    replay_last_seq: -1L,
    registry: @registry.Registry::new(),
    lifecycle: @registry.CredentialLifecycle::new(),
    tasks: @task.TaskStore::new(),
    group_seq: 0,
    groups: Map([], capacity=8),
    runners: Map([], capacity=8),
    human_ops: [],
    human_seq: 0L,
    audit: @audit.AuditChain::new(archive_suite, archive_key),
    audit_suite: archive_suite,
    storage: None,
    llm_config: LlmConfig::empty(),
    llm: None,
    llm_chain: None,
    heartbeat_timeout_ms: DEFAULT_HEARTBEAT_TIMEOUT_MS,
    prefetched_parse: None,
    prefetched_for: "",
    prefetched_source: "",
    skip_sync_llm_for: "",
    sync_llm_calls: 0,
    llm_suppressed_for: "",
  }
}

///|
/// 心跳超时默认阈值：60 秒。取值理由——本地演示里一次任务 4–5 秒、人工审批可能停几分钟，
/// 阈值过小会把「人在看」的 Agent 判死；过大则离线不可见。阈值可被装配层调小（演示/验收）。
pub const DEFAULT_HEARTBEAT_TIMEOUT_MS : Int64 = 60_000L

///|
/// 调小心跳阈值（装配层验收用：`?hb=<秒>`）。
pub fn Engine::set_heartbeat_timeout_ms(
  self : Engine,
  timeout_ms : Int64,
) -> Unit {
  self.heartbeat_timeout_ms = timeout_ms
}

///|

///|
/// 把 Agent 标回在线并刷新心跳（宿主代持的进程内 Agent 重挂时用）。
/// 未注册返回 false（不静默成功）。
pub fn Engine::bring_agent_online(
  self : Engine,
  agent_id : @types.AgentId,
) -> Bool {
  let refreshed = self.registry.heartbeat(agent_id, self.now_ms) catch {
    _ => return false
  }
  let _ = refreshed
  true
}

///|
/// 心跳扫描：把「超过阈值未心跳」的在线 Agent 标记离线，发告警 + 审计留痕。
///
/// 为什么扫在引擎里、由装配层按交互节奏调用，而不是起后台定时器：
/// js 单线程里定时器与同步 XHR 会互相踩（请求期间定时器排队，回来一起触发），
/// 「每次交互前扫一次」既确定又可复现，语义上也够——没有交互就没有人看状态。
///
/// **绑定了 runner 的 Agent 不参与超时判定**：示例团队是进程内对象，它的存活等于页面
/// 存活，不会（也不该）给自己发 HEARTBEAT 报文。只有真的走消息通道的远端 Agent 才需要
/// 心跳——否则演示页面静置一分钟后，示例团队会集体「离线」，把演示变成不可用。
pub fn Engine::sweep_heartbeats(self : Engine) -> Array[@types.EngineEvent] {
  self.sweep_heartbeats_at(self.now_ms)
}

///|
/// 同上，但用调用方给的「现在」（宿主墙钟）。
///
/// 为什么需要：引擎时钟是构造时注入的固定值（测试可复现），浏览器里页面开着
/// 一小时也不会自己走。心跳判定必须对**真实时间**做差，否则永远判不出离线。
pub fn Engine::sweep_heartbeats_at(
  self : Engine,
  now_ms : Int64,
) -> Array[@types.EngineEvent] {
  let events : Array[@types.EngineEvent] = []
  // 阈值 ≤ 0 表示「立即判离线」（验收/演示用：把等一分钟压成一次操作）。
  let timeout = if self.heartbeat_timeout_ms <= 0L {
    -1L
  } else {
    self.heartbeat_timeout_ms
  }
  for summary in self.registry.summaries() {
    if summary.online is @types.OnlineStatus::Online &&
      !self.runners.contains(summary.agent_id.text()) &&
      now_ms - summary.last_heartbeat_ms > timeout {
      let offline = self.registry.mark_offline(summary.agent_id) catch {
        _ => summary
      }
      events.push(
        @types.EngineEvent::MessageShown(
          @types.MsgRole::Alert,
          "Agent 心跳超时：" +
          offline.agent_id.text() +
          "（超过 " +
          (self.heartbeat_timeout_ms / 1000L).to_string() +
          " 秒未心跳，已标记离线——能力检索与派单会跳过它）",
        ),
      )
      self.audit_log(
        "AGENT_OFFLINE",
        offline.agent_id.text(),
        "reason=heartbeat_timeout,timeout_ms=" +
        self.heartbeat_timeout_ms.to_string(),
      )
    }
  }
  events
}

///|
/// 注册表现存能力词表（装配层预取时要把同一份词表放进提示词，
/// 否则异步预取与同步解析会拿到不同约束，模型输出也对不上）。
pub fn Engine::capability_vocab(self : Engine) -> Array[String] {
  self.capability_vocabulary()
}

///|
/// 放入一次异步预取的解析结果（T038）：下一次任务文本执行时优先使用并清空。
///
/// 为什么是「一次性」：预取与执行之间隔着一次用户提交，若池化复用，
/// 用户连提两个任务时第二个会拿到第一个的解析结果——那是数据错配，不是性能优化。
pub fn Engine::prefetch_parse(
  self : Engine,
  parsed : @llm.TaskParse,
  task_text : String,
  source : String,
) -> Unit {
  self.prefetched_parse = Some(parsed)
  self.prefetched_for = task_text
  self.prefetched_source = source
}

///|
/// 是否有待消费的预取结果（装配层据此判断要不要再发起异步请求）。
pub fn Engine::has_prefetched_parse(self : Engine) -> Bool {
  self.prefetched_parse is Some(_)
}

///|
/// 声明「这一条任务不要再走同步 LLM」（T065）。
///
/// 调用方只有一处：装配层在预取**超时**时调用。语义是「异步通道已经等满了上限，
/// 别再拿同步通道去换一次同样的等待」——同步 XHR 的等待不占异步、直接压主线程，
/// 而且没有超时可设（按规范 `xhr.timeout` 对同步请求无效），一旦进去就只能等它结束。
///
/// 一次性、按文本匹配：连提两个任务时，标记只对触发它的那一条生效，
/// 不会让后一条莫名其妙地也失去模型解析。
pub fn Engine::skip_sync_llm_for(self : Engine, task_text : String) -> Unit {
  self.skip_sync_llm_for = task_text
}

///|
/// 同步通道被用过几次（T066）。
///
/// 「同步通道」指引擎在 `run_task_text` 里直接调 `self.llm`——在桌面壳里那就是同步
/// XHR，整段时间压在主线程上。装配层把每条任务都先异步预取一遍，所以正常路径上
/// 这个计数**应该一直是 0**；它不是 0，就说明有一条路绕过了预取（预取失败、
/// 非界面入口，或者 skip 标记没生效）。
pub fn Engine::sync_llm_calls(self : Engine) -> Int32 {
  self.sync_llm_calls
}

///|
/// 引擎当前时钟。
pub fn Engine::clock(self : Engine) -> Int64 {
  self.now_ms
}

///|
/// 校准引擎时钟到宿主真实时间（浏览器里页面开着不会自己走表）。
///
/// 为什么必须显式校准、而不是每次内部取 Date.now：引擎的时钟是**可注入**的，
/// 测试靠固定时钟换取确定性；生产侧由装配层在每次交互前喂真实时间。
pub fn Engine::set_clock(self : Engine, now_ms : Int64) -> Unit {
  self.now_ms = now_ms
}

///|
/// 同步执行：解析结果 → 命令分发 → 事件序列（FR-005/R8）。
/// 每次执行结束把引擎状态快照落盘（T021/FR-030：挂接端口时静默持久化）。
pub fn Engine::execute(
  self : Engine,
  parse : CommandParse,
) -> Array[@types.EngineEvent] {
  let events : Array[@types.EngineEvent] = match parse {
    Empty => []
    Unknown(bad) =>
      [
        @types.EngineEvent::MessageShown(
          @types.MsgRole::Alert,
          "未知命令或用法错误：" + bad + "（/help 查看命令表）",
        ),
      ]
    TaskText(text) => self.run_task_text(text)
    Command(command) => self.dispatch(command)
  }
  self.persist_snapshot()
  events
}

///|
/// 命令 → 子系统分发。
fn Engine::dispatch(
  self : Engine,
  command : EngineCommand,
) -> Array[@types.EngineEvent] {
  match command {
    Help => [help_event()]
    Exit =>
      [
        @types.EngineEvent::MessageShown(
          @types.MsgRole::System,
          "已退出当前会话视图：聊天流归档清空，引擎保持运行（/list 查看当前状态）",
        ),
      ]
    List => self.cmd_list()
    Info(agent_id) => self.cmd_info(agent_id)
    Register(config) => self.cmd_register(config)
    Unload(agent_id) => self.cmd_unload(agent_id)
    Status => self.cmd_status()
    Task(id) => self.cmd_task(id)
    Collab(id) => self.cmd_collab(id)
    Group(id) => self.cmd_group(id)
    Abort(id) => self.cmd_abort(id)
    Retry(id) => self.cmd_retry(id)
    Approve(id) => self.cmd_approve(id)
    Escalate(id) => self.cmd_escalate(id)
    HumanJoin(id) => self.cmd_humanjoin(id)
    Audit(limit) => self.cmd_audit(limit)
  }
}

///|
/// /help：16 斜杠命令表。
fn help_event() -> @types.EngineEvent {
  @types.EngineEvent::MessageShown(
    @types.MsgRole::System,
    "APO 命令表（16）：/help 命令表 | /exit 退出会话视图 | /list Agent 列表 | /info <agent-id> Agent 详情 | /register <agent-id> <name> <caps> 接入 Agent | /unload <agent-id> 卸载 Agent | /status 系统状态 | /task [task-id] 任务树 | /collab [task-id] 协同方案 | /group [group-id] 协同组 | /abort <task-id> 中止任务 | /retry <task-id> 重试任务 | /approve <task-id> 人工批准 | /escalate <task-id> 强制升级 | /humanjoin [group-id] 人工插话 | /audit [limit] 审计日志",
  )
}

///|
/// /list：注册表概览（空表提示注册）。
fn Engine::cmd_list(self : Engine) -> Array[@types.EngineEvent] {
  let summaries = self.registry.summaries()
  if summaries.is_empty() {
    return [
      @types.EngineEvent::MessageShown(
        @types.MsgRole::System,
        "注册表为空：/register <agent-id> <name> <caps> 接入首个 Agent",
      ),
    ]
  }
  let lines = summaries.map(s => {
    s.agent_id.text() +
    "（" +
    s.name +
    "）能力 [" +
    s.capabilities.map(c => c.text()).join(",") +
    "] 身份码 " +
    s.identity_code
  })
  [
    @types.EngineEvent::MessageShown(
      @types.MsgRole::System,
      "已注册 Agent（" +
      summaries.length().to_string() +
      "）：\n" +
      lines.join("\n"),
    ),
  ]
}

///|
/// /info <agent-id>：Agent 详情；不存在 → 告警。
fn Engine::cmd_info(
  self : Engine,
  agent_id : @types.AgentId,
) -> Array[@types.EngineEvent] {
  let found : Result[@registry.RegistryEntry, Error] = Ok(
    self.registry.find(agent_id),
  ) catch {
    e => Err(e)
  }
  match found {
    Ok(entry) =>
      [
        @types.EngineEvent::MessageShown(
          @types.MsgRole::System,
          entry.summary.agent_id.text() +
          "：" +
          entry.summary.name +
          "｜类型 " +
          entry.summary.agent_type +
          "｜能力 [" +
          entry.summary.capabilities.map(c => c.text()).join(",") +
          "]｜身份码 " +
          entry.summary.identity_code +
          "｜凭证 " +
          entry.summary.credential_id.text() +
          "｜端点 " +
          entry.summary.endpoint,
        ),
      ]
    Err(_) =>
      [
        @types.EngineEvent::MessageShown(
          @types.MsgRole::Alert,
          "Agent 未注册：" +
          agent_id.text() +
          "（/list 查看已注册 Agent）",
        ),
      ]
  }
}

///|
/// /register <agent-id> <name> <cap1,cap2,...>：
/// 凭证签发 → 自签注册报文 → 入表 → 生命周期入册（T008/T013 链路）。
/// SC-004：注册与卸载即时反映到 /list（表项增删即视图变化，无缓存滞后）。
fn Engine::cmd_register(
  self : Engine,
  config : String,
) -> Array[@types.EngineEvent] {
  let parts : Array[StringView] = config
    .split(" ")
    .filter(p => p.length() > 0)
    .to_array()
  if parts.length() < 3 {
    return [
      @types.EngineEvent::MessageShown(
        @types.MsgRole::Alert,
        "注册配置格式错误：/register <agent-id> <name> <cap1,cap2,...>",
      ),
    ]
  }
  let agent_id_text = parts[0].to_owned()
  let name = parts[1].to_owned()
  let caps = parts[2]
    .to_owned()
    .split(",")
    .filter(c => c.length() > 0)
    .map(c => @types.Capability(c.to_owned()))
    .to_array()
  let (issued, register_msg) = @registry.build_credential_register(
    self.suite,
    @types.AgentId(agent_id_text),
    name,
    "business",
    caps,
    "apo://agent/" + agent_id_text,
    self.now_ms,
    self.next_seq(),
  )
  // D1 修复（SC-006）：吊销只清当下不够——重注册会签发新凭证号绕过吊销。
  // 按身份码（由 agent_id 确定性派生）查历史：若该主体已有 Revoked 凭证，
  // 拒绝注册，避免「注册表认为在线 / 生命周期仍 Revoked」的状态矛盾。
  if self.lifecycle.identity_revoked(issued.credential.identity_code) {
    return [
      @types.EngineEvent::MessageShown(
        @types.MsgRole::Alert,
        "注册失败：" +
        agent_id_text +
        "——身份已被吊销，禁止重新注册（凭证 " +
        issued.credential.credential_id.text() +
        "）",
      ),
    ]
  }
  let registered : Result[@types.AgentSummary, Error] = Ok(
    self.registry.handle_register(self.suite, register_msg),
  ) catch {
    e => Err(e)
  }
  match registered {
    Ok(_) => {
      self.lifecycle.track(issued) catch {
        _ => ()
      }
      self.audit_log(
        "REGISTER",
        agent_id_text,
        "接入 Agent：" +
        name +
        "｜身份码 " +
        issued.credential.identity_code,
      )
      [
        @types.EngineEvent::RegistryChanged,
        @types.EngineEvent::MessageShown(
          @types.MsgRole::System,
          "Agent 已接入：" +
          agent_id_text +
          "（" +
          name +
          "）身份码 " +
          issued.credential.identity_code +
          " 凭证 " +
          issued.credential.credential_id.text(),
        ),
      ]
    }
    Err(e) =>
      // T071：把 D19（第十八轮）的裁决直接说给用户听。
      //
      // D19 裁决：复活入口在 registry 层（heartbeat），引擎层没有也不该有——
      // 「重注册」不等于「心跳」，把它当心跳是概念混用。这条裁决此前只活在
      // 一个用例的名字里，用户撞上来只看到一句 error_text 的裸输出「重复注册」，
      // 既不知道自己其实在线，也不知道「重新接入」该走哪条路。
      [
        @types.EngineEvent::MessageShown(
          @types.MsgRole::Alert,
          "注册失败：" +
          agent_id_text +
          "——" +
          error_text(e) +
          duplicate_register_hint(e),
        ),
      ]
  }
}

///|
/// 重复注册时的补充说明（T071）：只在 `DuplicateRegistration` 时给出。
///
/// 其余错误（未找到/签名失败）原样不加字——给所有失败都挂一句话，
/// 会让人以为是同一种问题。
fn duplicate_register_hint(e : Error) -> String {
  if e is @types.RegistryError::DuplicateRegistration(_) {
    "（该 id 已在注册表里；重复注册不会刷新状态、也不会复活离线条目——要重新接入请换一条链路：先 /unload 再 /register）"
  } else {
    ""
  }
}

///|
/// /unload <agent-id>：卸载移除（表项删除；不在表则告警）。
fn Engine::cmd_unload(
  self : Engine,
  agent_id : @types.AgentId,
) -> Array[@types.EngineEvent] {
  let removed : Result[@registry.RegistryEntry, Error] = Ok(
    self.registry.unregister(agent_id),
  ) catch {
    e => Err(e)
  }
  match removed {
    Ok(_) => {
      // T074：卸载也要摘掉执行体。否则同一个 id 重新接入会带着上一个实例的行为回来，
      // 而 `sweep_heartbeats_at` 的跳过判据正是 `runners.contains`——残留 runner 会让
      // 这条 Agent 永不判离线。「卸载」做一个半截，比不做更难查：它让两条规范行为
      // （干净接入、心跳超时判离线）在同一条命令上分岔。
      self.runners.remove(agent_id.text())
      self.audit_log(
        "UNREGISTER",
        agent_id.text(),
        "卸载 Agent：" + agent_id.text(),
      )
      [
        @types.EngineEvent::RegistryChanged,
        @types.EngineEvent::MessageShown(
          @types.MsgRole::System,
          "Agent 已卸载：" + agent_id.text(),
        ),
      ]
    }
    Err(e) =>
      [
        @types.EngineEvent::MessageShown(
          @types.MsgRole::Alert,
          "卸载失败：" + agent_id.text() + "——" + error_text(e),
        ),
      ]
  }
}

///|
/// /status：系统运行概览。
///
/// T072：三态显式分支。此前是 `if Online { online } else { offline }`——
/// 把 `Revoked` 吞进「离线」。而两者的人话是相反的：离线是「它掉线了，
/// 可以接回来」，吊销是「它被撤了，不能再接」。当前运行时造不出 Revoked 条目
/// （吊销走的是「移出注册表」，见 `CredentialLifecycle::revoke_and_sync`），
/// 所以这个分支今天走不到；但它一旦可达，旧写法会建议运维去复活一个已被撤销的主体。
/// 显式写出来，是让「吊销算在哪一栏」成为一条读得到的决定，而不是 else 的副产品。
fn Engine::cmd_status(self : Engine) -> Array[@types.EngineEvent] {
  let mut online = 0
  let mut offline = 0
  let mut revoked = 0
  for summary in self.registry.summaries() {
    match summary.online {
      @types.OnlineStatus::Online => online = online + 1
      @types.OnlineStatus::Offline => offline = offline + 1
      @types.OnlineStatus::Revoked => revoked = revoked + 1
    }
  }
  // 吊销为 0 时不出现在读数里：多一栏恒为 0 的数字，只会让读数变长、不变准。
  let revoked_note = if revoked > 0 {
    "｜吊销 " + revoked.to_string()
  } else {
    ""
  }
  // T075/T076：「等待人工」是唯一一种「不看不知道、看了必须动手」的任务状态。
  // `/status` 只报任务总数，运维得逐条 `/task` 才知道有没有事等着他——
  // 而这件事的性质是「不处理就一直停在原地」。同样只在 >0 时出现。
  //
  // T076：真值出口收敛到 `waiting_human_ids` 一处——界面横幅、`/status` 计数
  // 都从它派生。两处各写一遍遍历，迟早会出现「读数说 1、横幅说没有」。
  let waiting = self.waiting_human_ids().length()
  let waiting_note = if waiting > 0 {
    "｜待人工 " + waiting.to_string()
  } else {
    ""
  }
  [
    @types.EngineEvent::MessageShown(
      @types.MsgRole::System,
      "系统状态：Agent " +
      self.registry.len().to_string() +
      " 个（在线 " +
      online.to_string() +
      "｜离线 " +
      offline.to_string() +
      revoked_note +
      "，心跳阈值 " +
      (self.heartbeat_timeout_ms / 1000L).to_string() +
      "s）｜任务 " +
      self.tasks.len().to_string() +
      " 个" +
      waiting_note +
      "｜时钟 " +
      self.now_ms.to_string(),
    ),
  ]
}

///|
/// 当前正在等人工裁决的任务号（按任务表顺序）。
///
/// T076：这是「有没有事在等人」的唯一真值出口——`/status` 的计数、界面红色横幅
/// 都从这里派生。让同一条事实有两个算法，是让它们迟早对不上的最省事办法。
pub fn Engine::waiting_human_ids(self : Engine) -> Array[String] {
  let ids : Array[String] = []
  for node in self.tasks.all() {
    if node.status is @types.TaskStatus::WAIT_HUMAN {
      ids.push(node.task_id.text())
    }
  }
  ids
}

///|
/// 注册表能力词表（D10 语义路由）：去重后的全部在线能力标签，
/// 交给 LLM 解析器作为可选集合，避免模型造新标签导致「能力缺口」误报。
fn Engine::capability_vocabulary(self : Engine) -> Array[String] {
  let vocabulary : Array[String] = []
  let seen : Map[String, Bool] = Map([], capacity=16)
  for summary in self.registry.summaries() {
    for capability in summary.capabilities {
      let key = capability.text()
      if !seen.contains(key) {
        seen.set(key, true)
        vocabulary.push(key)
      }
    }
  }
  vocabulary
}

///|
/// 自然语言任务文本 → 建根任务 → 编排边界判定（T011/T012 链路）：
/// 空注册表/能力缺口 → 提示注册；有能力 → 受理并驱动执行链（T017）。
/// SC-001：无人工介入时，解析 → 组队 → 执行 → 聚合交付的全程事件都进消息流。
fn Engine::run_task_text(
  self : Engine,
  text : String,
) -> Array[@types.EngineEvent] {
  // T068：LLM 抑制要覆盖**整条任务的执行期间**，不只是解析那一下。
  // 任务解析只是一条路；研讨组轮次里的收敛判断（`execute_discussion`）是另一条，
  // 而它发生在解析之后——所以标记不能在解析处就清掉，必须由这里统一收尾。
  let events = self.run_task_text_inner(text)
  self.llm_suppressed_for = ""
  events
}

///|
/// `run_task_text` 的主体（不含抑制标记的收尾）。
fn Engine::run_task_text_inner(
  self : Engine,
  text : String,
) -> Array[@types.EngineEvent] {
  // T023 LLM 语义解析优先（FR-026）：链降级 → 规则产物 + 不可用提示；
  // 裸适配器解析失败 → 规则兜底 + 回退提示；未接入 → 纯规则（无提示）。
  // SC-008：LLM 端点断开流程不中断，提示降级来源。
  // D10：把注册表能力词表交给模型（语义路由），模型只在已有能力里挑。
  let vocabulary = self.capability_vocabulary()
  let (breakdown, parse_note, used_llm) : (
    @orchestration.TaskBreakdown,
    String,
    Bool,
  ) = match self.prefetched_parse {
    // T038 预取命中：解析已经在装配层异步完成，这里不再发任何网络请求。
    // 文本必须对得上——连提两个任务时，先回来的结果只属于它那一个任务。
    Some(parsed) if self.prefetched_for == text => {
      self.prefetched_parse = None
      self.prefetched_for = ""
      let note = if self.prefetched_source == "" {
        "（LLM 解析）"
      } else {
        "（LLM 解析：" + self.prefetched_source + "）"
      }
      (@orchestration.breakdown_from_parse(parsed, text), note, true)
    }
    _ =>
      // T065：装配层的异步预取已经超时（等满上限还没回），这一条别再进同步通道。
      // 同步 XHR 没有超时可设，进去就是主线程真冻住——「慢」已经见过一次，
      // 不该再让用户看第二次同样的等待，只是这次连界面都不动。
      if self.skip_sync_llm_for != "" && self.skip_sync_llm_for == text {
        self.skip_sync_llm_for = ""
        // T068：标记改成「这条任务执行期间都不调 LLM」，由 `run_task_text` 收尾清空。
        // 只在解析处清掉的话，后面的研讨轮次照样会调一次同步 XHR——冻结挪了个地方而已。
        self.llm_suppressed_for = text
        (
          rule_breakdown(text),
          "（LLM 在限时内没有返回，本条任务按规则解析）",
          false,
        )
      } else {
        match self.llm {
          Some(adapter) => {
            // T066：这里就是「同步通道」。计数放在调用之前——调用抛不抛、返回什么
            // 都不影响「它被用过一次」这个事实。
            self.sync_llm_calls = self.sync_llm_calls + 1
            match
              @orchestration.llm_task_breakdown_with_vocab(
                adapter, text, vocabulary,
              ) {
              Some(b) => (b, self.llm_parse_note(), true)
              None =>
                (
                  rule_breakdown(text),
                  "（LLM 解析失败，已回退规则解析）",
                  false,
                )
            }
          }
          None => (rule_breakdown(text), "", false)
        }
      }
  }
  let root = self.tasks.create_root(text)
  let mut outcome = @orchestration.orchestrate_with_boundary(
    self.registry,
    root.task_id,
    breakdown,
  )
  let mut note = parse_note
  // D10 兜底：模型仍可能给出词表外标签 → 能力缺口时用规则分解再试一次，
  // 命中则继续执行（并把回退如实写进受理提示），未命中才提示注册。
  match outcome {
    @orchestration.BoundaryOutcome::NeedRegistration(_) =>
      if used_llm {
        let retry = @orchestration.orchestrate_with_boundary(
          self.registry,
          root.task_id,
          rule_breakdown(text),
        )
        match retry {
          @orchestration.BoundaryOutcome::Ready(_) => {
            outcome = retry
            note = "（LLM 能力标签未命中已注册能力，已回退规则解析）"
          }
          _ => ()
        }
      }
    _ => ()
  }
  match outcome {
    Ready(plan) => {
      let events : Array[@types.EngineEvent] = []
      events.push(
        @types.EngineEvent::MessageShown(
          @types.MsgRole::Orchestrator,
          "任务已受理：" +
          text +
          "（任务 " +
          root.task_id.text() +
          "，拓扑 " +
          @types.collab_type_symbol(plan.collab_type) +
          "，参与 " +
          plan.participants.map(a => a.text()).join(",") +
          "）" +
          note,
        ),
      )
      self.audit_log(
        "TASK_ACCEPT",
        root.task_id.text(),
        "受理任务：" +
        text +
        "｜拓扑 " +
        @types.collab_type_symbol(plan.collab_type),
      )
      if is_high_risk(text) {
        // FR-013/Edge：高风险操作未审批不执行（挂起等待 /approve）
        self.attach_and_hold(events, root, plan)
      } else {
        self.start_execution(events, root, plan)
      }
      events
    }
    other => {
      // T070：边界文案要带上「能力在、人不在线」这一层——
      // 只说「请注册」会把「已注册但离线」的用户送进重复注册。
      let bmsg = self.boundary_text(other)
      // T043：高风险判定先于能力匹配——能力缺口不是「可以不问人」的理由。
      if is_high_risk(text) {
        let events : Array[@types.EngineEvent] = [
          @types.EngineEvent::MessageShown(
            @types.MsgRole::Orchestrator,
            "任务已受理：" +
            text +
            "（任务 " +
            root.task_id.text() +
            "，高风险：先挂起等人工审批）" +
            note,
          ),
        ]
        self.hold_high_risk_no_plan(events, root, bmsg)
        events
      } else {
        // 边界拒绝（空注册表/能力缺口）不是"什么都没发生"：根任务已建出来，
        // 若留在 INIT 就在任务树里成为永久孤儿（D6）。这里显式收终态为 ABORTED，
        // 并在消息流与审计链留下可追溯记录（拒绝原因 + 状态迁移）。
        let events : Array[@types.EngineEvent] = [
          @types.EngineEvent::MessageShown(@types.MsgRole::Orchestrator, bmsg),
        ]
        let aborted : Result[@types.TaskNode, @types.TaskError] = Ok(
          self.tasks.transition(root.task_id, @types.TaskStatus::ABORTED),
        ) catch {
          e => Err(e)
        }
        match aborted {
          Ok(_) => {
            self.audit_log(
              "TASK_REJECT",
              root.task_id.text(),
              "边界拒绝：" + bmsg,
            )
            events.push(
              @types.EngineEvent::TaskStatusChanged(
                root.task_id,
                @types.TaskStatus::ABORTED,
              ),
            )
            events.push(@types.EngineEvent::AuditAppended)
          }
          Err(_) => () // 迁移不合法（不应发生）：保持原状，不伪造状态
        }
        events
      }
    }
  }
}

///|
/// 边界提示文案（T070）：把「没有这个能力」与「有这个能力但都不在线」分开说。
///
/// 判定放在引擎里而不是 orchestration：只有引擎拿得到注册表，能回答
/// 「这些能力有没有人注册过、他们现在在不在线」。orchestration 那边只知道
/// 「组不出队」这个结论——**结论相同、原因不同、修法相反**。
fn Engine::boundary_text(
  self : Engine,
  outcome : @orchestration.BoundaryOutcome,
) -> String {
  match outcome {
    @orchestration.BoundaryOutcome::NeedRegistration(missing) =>
      @orchestration.boundary_message_with_offline(
        outcome,
        self.registry.find_offline_by_capability(missing),
      )
    _ => @orchestration.boundary_message(outcome)
  }
}

///|
/// 报文序列号（注册报文等自增序号）。
fn Engine::next_seq(self : Engine) -> Int64 {
  self.registry.len().to_int64() + 10L
}

///|
/// 错误转文案（告警上屏）：Error 实现 Show，直接取文本表示。
fn error_text(e : Error) -> String {
  e.to_string()
}
