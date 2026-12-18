///|
// T026（US-9 装配）引擎持有 + 命令执行 + 侧栏快照。
//
// 单线程 js 运行时里，引擎实例放在模块级数组里（MoonBit 无全局 mut 变量，
// 用长度 1 的数组当槽位）。挂载流程：idb_open 回调 → engine 就绪 → mount。

///|
/// 本地 Ollama 默认配置（本机实测可用：qwen3:8b + reasoning_effort=none，
/// 见 scripts/ollama_probe.sh）。用户首次打开页面时写入配置命名空间，
/// 之后可在配置里改写为远程端点——装配层不覆盖已有配置。
pub const DEFAULT_LOCAL_ENDPOINT : String = "http://localhost:11434/v1/chat/completions"

///|
pub const DEFAULT_LOCAL_MODEL : String = "qwen3:8b"

///|
/// 引擎槽位（0 或 1 个元素）。
let engine_slot : Array[@engine.Engine] = []

///|
/// 安装引擎（挂载时调用一次；重复调用以后者为准，用于测试与热重载）。
pub fn install_engine(engine : @engine.Engine) -> Unit {
  engine_slot.clear()
  engine_slot.push(engine)
}

///|
/// 取当前引擎；未安装即中止——装配错误应当立刻暴露，而不是静默空转。
pub fn engine() -> @engine.Engine {
  if engine_slot.length() == 0 {
    abort("装配错误：引擎尚未安装（先调用 install_engine）")
  }
  engine_slot[0]
}

///|
/// 执行一条命令文本：submit 解析 → execute 推进 → 返回全部事件。
pub fn run_command(text : String) -> Array[@types.EngineEvent] {
  let events : Array[@types.EngineEvent] = []
  // 交互节奏心跳：先把引擎时钟校准到真实时间，再扫一次超时
  // （js 单线程里后台定时器与同步 XHR 会互相踩，「交互前扫」既确定又可复现）。
  engine().set_clock(@js.now_ms())
  for event in engine().sweep_heartbeats() {
    events.push(event)
  }
  for event in engine().execute(@engine.submit(text)) {
    events.push(event)
  }
  events
}

///|
/// 后台心跳节拍（毫秒）。
///
/// 一秒一次：注册表通常只有个位数十几个 Agent，一次扫描是几十次整数比较，
/// 代价可以忽略；换来的是「页面放着不动也会判离线」——上一轮靠交互前扫描，
/// 缺少交互时永远不发告警。
pub const HEARTBEAT_TICK_MS : Int32 = 1000

///|
/// 一次后台心跳：校准时钟 → 扫注册表 → 只把「新判离线」的事件交给 UI。
///
/// 扫出来是空数组就直接不重渲染（rabbita 的 Eq 短路已经能挡，但这里先挡更省）。
pub fn heartbeat_tick() -> Array[@types.EngineEvent] {
  engine().set_clock(@js.now_ms())
  engine().sweep_heartbeats()
}

///|
/// 订阅：把定时器接到 UiMsg::HeartbeatTick 上（挂载时交给 rabbita）。
pub fn subscriptions(
  _model : @ui.UiModel,
  emit : @cmd.Emit[@ui.UiMsg],
) -> @sub.Sub {
  @sub.every(HEARTBEAT_TICK_MS, emit(@ui.UiMsg::HeartbeatTick))
}

///|
/// 是否是一条「任务文本」（不走斜杠命令）。预取只对任务文本有意义。
fn is_task_text(text : String) -> Bool {
  let t = text.trim()
  t.length() > 0 && !t.has_prefix("/")
}

///|
/// 预取计划：请求本体 + 来源名（来源名要一路带到受理提示里，不能只剩下半句
/// 「（LLM 解析：）」——那等于把「谁解析的」这个信息丢了）。
priv struct PrefetchPlan {
  request : @llm.ChatRequest
  source : String
  model : String
}

///|
/// 为一条任务文本组装预取计划（T038）。
///
/// 只从**已配置的真实端点**建请求：没有端点就没有网络可省，直接返回 None，
/// 让引擎走原来的同步/规则路径。本地优先（浏览器演示默认就是本地 Ollama）。
fn prefetch_plan(text : String) -> PrefetchPlan? {
  let config = engine().load_llm_config()
  let vocabulary = engine().capability_vocab()
  if config.local_endpoint != "" {
    return Some({
      request: @llm.ollama_parse_request(
        config.local_endpoint,
        config.local_model,
        text,
        vocabulary,
      ),
      source: "本地 Ollama（" + config.local_model + "）",
      model: config.local_model,
    })
  }
  if config.endpoint != "" {
    return Some({
      request: @llm.openai_parse_request(
        config.endpoint,
        config.api_key,
        config.model,
        text,
        vocabulary,
      ),
      source: "远程 LLM（" + config.model + "）",
      model: config.model,
    })
  }
  None
}

///|
/// 预取超时（毫秒）。默认 240 秒：本机实测最慢的冷启动是 187 秒
/// （qwen3:8b，6.0GB 装不进显存、31% 溢出到 CPU），留出余量。
///
/// `?llm_timeout=<ms>` 只为诊断：验「超时之后不再进同步通道」时，
/// 真等 240 秒没法反复跑。它与 `?hb=<秒>` 是同一族开关——只改数字，不改判定。
fn prefetch_timeout_ms() -> Int32 {
  @js.query_int("llm_timeout", 240_000)
}

///|
/// 发起预取：异步取回解析结果放进引擎槽位，再让 UI 走 TaskReady 把任务交给引擎。
///
/// 为什么用 `custom_cmd` 而不是直接在这里 fetch：update 里发起的东西必须作为
/// Cmd 返回，rabbita 才会在渲染后执行它；回调里通过 scheduler 回投消息，
/// 保证「异步完成」这件事仍然走正常的 update 路径，而不是偷偷改状态。
fn prefetch_cmd(
  plan : PrefetchPlan,
  text : String,
  emit : @cmd.Emit[@ui.UiMsg],
) -> @cmd.Cmd {
  let req = plan.request
  let source = plan.source
  let timeout_ms = prefetch_timeout_ms()
  @cmd.custom_cmd(fn(scheduler : &@cmd.Scheduler) {
    @js.prefetch_stat("req")
    @js.fetch_post_json_async(
      req.endpoint,
      req.headers_json,
      req.body,
      // T063：这一条是「异步通道能等多久」，不是「模型多久算坏」。
      // 给足 240s 是为了让 8B 那种冷启动（本机实测 187s，6.0GB 装不进显存、
      // 31% 溢出到 CPU）也能在**异步阶段**跑完——异步期间界面照常响应；
      // 而一旦转进同步通道，界面会整整冻住那 187s（同步 XHR 没有超时可用）。
      // 所以「等」要尽量留在这里，配上 on_tick 的进度提示，等待才是看得见的。
      timeout_ms,
      fn(body : String) {
        // 解析成功才放槽位；失败就让引擎按原路走（降级链/规则），
        // 不在这里造一个「假装解析过」的结果。
        @js.prefetch_stat("ok")
        match @llm.decode_parse_body(body) {
          Ok(parsed) => engine().prefetch_parse(parsed, text, source)
          Err(_) => ()
        }
        scheduler.add(emit(@ui.UiMsg::TaskReady(text)))
      },
      fn(reason : String) {
        // 失败就顺手补探一次（T039）：这次请求是被探针挡下的可能性很高（服务刚起或刚断），
        // 补探成功后下一条任务即可走 LLM，不必干等退避窗口。
        @js.prefetch_stat("err")
        @js.probe_network_kick(req.endpoint, 1500)
        // T062：超时不是「不可用」。预取只是「快点拿到结果」的加速通道，超时之后
        // 引擎还会用同步通道再试一次——把超时说成「已自动降级」，等于把「慢」报成「坏」，
        // 用户会照着文案去查网络和 CORS，而真正的原因只是模型还没加载完。
        // 只有拿到确定的失败（HTTP 4xx/5xx、网络错误）才报降级。
        if reason.has_prefix("预取超时") {
          // T065：超时之后**不再**让引擎用同步通道再试一次。
          // T062 那会儿这样做是对的——当时超时只有 12s/30s，模型其实只是慢，
          // 同步再试一次常常就成功了。现在超时是 240s，已经把本机实测最慢的
          // 冷启动（187s）都覆盖进去；再超时就不该是「再等一遍」，因为下一次
          // 用的是同步 XHR：没有超时可设，主线程真冻住，而且是在用户已经看过
          // 240 秒进度之后。宁可这一条按规则走，把「为什么」说清楚。
          engine().skip_sync_llm_for(text)
          scheduler.add(
            emit(
              @ui.UiMsg::LlmSlow(
                llm_slow_notice(
                  req.endpoint,
                  source,
                  plan.model,
                  timeout_ms / 1000,
                ),
              ),
            ),
          )
        } else {
          // T060：把失败原因如实上屏。此前这里收 `_reason` 就丢掉，页面上只剩
          // 「已自动降级：规则降级适配器」——用户看得见降级，永远看不见为什么。
          // T066：确定失败（HTTP 4xx/5xx、网络错）也不再让引擎用同步通道重问一遍。
          // 失败已经说明这个端点在这次请求里不可用；同步再试一次几乎必然同样失败，
          // 却要占住主线程——而同步 XHR 没有超时可设，赌输一次就是界面卡住。
          // 直接按规则解析、把原因说清，比赌一次更快也更诚实。
          engine().skip_sync_llm_for(text)
          scheduler.add(
            emit(
              @ui.UiMsg::LlmDowngrade(
                llm_downgrade_notice(req.endpoint, source, reason),
              ),
            ),
          )
        }
        // 网络失败：同样交给引擎走降级路径（会留下「LLM 不可用」提示）。
        scheduler.add(emit(@ui.UiMsg::TaskReady(text)))
      },
      // T063 进度回调：每 15 秒报一次「已等 N 秒」。没有它，240 秒的等待和卡死
      // 在用户眼里没有区别——而这两件事的处置方式完全相反（一个该等，一个该查）。
      fn(elapsed_sec : Int32) {
        scheduler.add(
          emit(@ui.UiMsg::LlmWaiting(llm_waiting_notice(source, elapsed_sec))),
        )
      },
    )
  })
}

///|
/// LLM 请求失败的诊断文案（T060）。
///
/// 为什么要在页面上说这么多：`TypeError: Failed to fetch` 是所有跨源失败的同一张脸，
/// 而真实原因至少有三种——CORS 预检被拒、LNA 拦截、服务没起。三者的修法完全不同，
/// 只说「失败」等于让用户去猜。这里把「端点 / 页面起源 / 最可能的那个原因」一次讲清。
///
/// 为什么不写死 `https://proton.localhost`：同一份前端既在桌面壳里跑，也在 Pages 上跑，
/// 起源不同；白名单要加的是**当前这个页面的起源**，所以从 `location.origin` 取。
fn llm_downgrade_notice(
  endpoint : String,
  source : String,
  reason : String,
) -> String {
  let origin = @js.page_origin()
  "LLM 请求失败，本条任务按规则解析。\n" +
  "  端点：" +
  endpoint +
  "（" +
  source +
  "）\n" +
  "  原因：" +
  reason +
  "\n" +
  "  若这是本机 Ollama：「Failed to fetch」几乎都是它的起源白名单没放行本页——" +
  "本页起源是 " +
  origin +
  "，把它加进 OLLAMA_ORIGINS 并重启 Ollama 即可。"
}

///|
/// 「还在等」的进度文案（T063）：每 15 秒一次，写在系统角色里。
///
/// 为什么值得单独一条消息：240 秒里界面是**活的**（异步 fetch 不占主线程），
/// 但用户看不见这件事。没有进度的长等待会被读成「点漏了」或「卡死了」，
/// 于是人去点第二遍、第三遍——那才是真正制造混乱的地方。
fn llm_waiting_notice(source : String, elapsed_sec : Int32) -> String {
  let stage = if elapsed_sec < 30 {
    "模型可能正在加载到显存"
  } else if elapsed_sec < 90 {
    "仍在生成（小模型正常，大模型首次会久）"
  } else {
    "很慢：多半是显存装不下、部分层跑在 CPU 上（用 ollama ps 看 PROCESSOR 列）"
  }
  "仍在等 " +
  source +
  "：已等 " +
  elapsed_sec.to_string() +
  " 秒（界面可用，可以继续操作）。\n" +
  "  " +
  stage
}

///|
/// 模型「慢」的提示（T062，T065 改口径）：预取没在限定时间内回来。
///
/// T062 写的是「改走同步通道继续等」——那时确实如此，也确实有用（30s 超时挡住的是
/// 只是慢的模型，同步再试一次常常成功）。T065 起不再进同步通道了，因为同步 XHR
/// 没有超时可设、会真冻住主线程，而 240s 已经把本机实测最慢的冷启动（187s）覆盖进去。
/// 所以文案必须跟着改：写成「本条任务按规则解析」，并且**仍然不是降级**——
/// 模型没坏、端点没错、配置没缺，只是这一轮没等到。
fn llm_slow_notice(
  endpoint : String,
  source : String,
  model : String,
  waited_sec : Int32,
) -> String {
  "本地模型没有在 " +
  waited_sec.to_string() +
  " 秒内返回，本条任务按规则解析（不是降级）。\n" +
  "  端点：" +
  endpoint +
  "（" +
  source +
  "）\n" +
  "  首次加载慢是正常的：本机实测 qwen3:0.6b（100% GPU）冷启动 13.9s，" +
  "qwen3:8b（6.0GB，显存装不下，31%/69% CPU/GPU）冷启动 187s。\n" +
  "  这一次不会再拿同步通道去等一遍——那会把界面冻住同样的时长。" +
  "模型现在多半已经在显存里了，直接再提交一次，通常几秒内就有模型解析结果。\n" +
  "  想让它一次就对：换个小模型（如 qwen3:0.6b），或先跑一次 " +
  "ollama run " +
  model +
  " 把模型预热到显存里。"
}

///|
/// 从事件里抽出所有上屏文本（侧栏面板只认 MessageShown）。
fn shown_texts(events : Array[@types.EngineEvent]) -> Array[String] {
  let texts : Array[String] = []
  for event in events {
    if event is @types.EngineEvent::MessageShown(_, text) {
      texts.push(text)
    }
  }
  texts
}

///|
/// 侧栏快照：跑四条查询命令，把各自的上屏文本整段交给面板。
///
/// 不做解析：`/list`、`/task`、`/group`、`/audit` 的输出本就是给人读的，
/// UI 再拆一次只会制造第二套格式，引擎改文案时两边都错。
pub fn sidebar_snapshot() -> @ui.UiPanels {
  {
    agents: shown_texts(run_command("/list")),
    tasks: shown_texts(run_command("/task")),
    groups: shown_texts(run_command("/group")),
    audit: shown_texts(run_command("/audit 20")),
  }
}

///|
/// 待人工横幅文案（T076）：**由引擎当前状态派生**，不是事件记忆。
///
/// 为什么放在装配层而不是 UI：文案要读引擎，而 `@ui` 守住「不持有引擎」的边界；
/// 判据（有哪些任务在等）也只能是引擎说了算。
pub fn awaiting_note(ids : Array[String]) -> String? {
  if ids.is_empty() {
    return None
  }
  let head = "任务 " + ids[0] + " 等待人工裁决"
  if ids.length() == 1 {
    Some(head)
  } else {
    Some(head + "（另有 " + (ids.length() - 1).to_string() + " 件在等）")
  }
}

///|
/// 读当前横幅文案：引擎里正在等人工的任务 → 一句话（没有就 None）。
pub fn awaiting_now() -> String? {
  awaiting_note(engine().waiting_human_ids())
}

///|
/// 未配置时写入默认本地 Ollama 配置；返回是否本次写入（供提示文案使用）。
pub fn seed_llm_config_if_empty() -> Bool {
  let config = engine().load_llm_config()
  if config.is_configured() {
    return false
  }
  engine().save_llm_config(
    @engine.LlmConfig::make(
      "",
      "",
      "",
      DEFAULT_LOCAL_ENDPOINT,
      DEFAULT_LOCAL_MODEL,
    ),
  )
  true
}

///|
/// 启动装配：恢复持久化 → 接 LLM（本地优先）→ 安装示例团队，返回启动事件。
///
/// 顺序有意为之：先 restore（否则注册表是空的，示例团队会重复签发凭证），
/// 再 enable_llm（降级链要读配置），最后装团队（用真实 /register 命令）。
pub fn bootstrap(engine : @engine.Engine) -> Array[@types.EngineEvent] {
  install_engine(engine)
  // 启动即校准时钟：注册/审计时间戳都取引擎时钟，挂载时注入的那个值可能已经落后。
  engine.set_clock(@js.now_ms())
  let events : Array[@types.EngineEvent] = []
  for event in engine.restore() {
    events.push(event)
  }
  let seeded = seed_llm_config_if_empty()
  // 先异步探一次端点的跨源可达性（3s 超时）。CEF 桌面壳里 loopback 请求会被
  // Local Network Access 悬停，同步 XHR 一旦撞上就等于界面卡死；探测结果让
  // 同步调用走快速失败，降级到规则模式。
  @js.probe_network(DEFAULT_LOCAL_ENDPOINT, 3000)
  // 探针自愈（T039）：探针只在 bootstrap 跑一次，而「先开页面、后起服务」是最常见的
  // 使用顺序错误——不做自愈，之后每个任务都会静默退化成规则解析。这里让它在不可达时
  // 按退避重探（3s 起、封顶 24s），服务起来后页面自己恢复，不需要用户重载。
  @js.probe_network_watch(DEFAULT_LOCAL_ENDPOINT, 3000, 3000, 12000)
  let llm_on = engine.enable_llm(SyncTransport::new())
  // T060：措辞改「已配置」而不是「已接入」。
  // `enable_llm` 返回真只说明**配置可用**，一句话都还没发出去过——而本机实测，
  // 桌面壳的页面起源 `https://proton.localhost` 被 Ollama 默认白名单拒掉（预检 403），
  // 于是「已接入」这句在整整十几轮里都是假的。可达性由后续请求判定，这里不许先断言。
  let notice = if llm_on && seeded {
    "LLM：已写入本地 Ollama 配置（" +
    DEFAULT_LOCAL_MODEL +
    "，端点 " +
    DEFAULT_LOCAL_ENDPOINT +
    "）；端点可达性在首次请求时判定，不可达会给出具体原因"
  } else if llm_on {
    "LLM：已按既有配置就绪（远程/本地降级链）；端点可达性在首次请求时判定"
  } else {
    "LLM：未接入，当前为规则模式（语义能力匹配退化为任务全文匹配）"
  }
  events.push(@types.EngineEvent::MessageShown(@types.MsgRole::System, notice))
  // 已注册过（恢复出来的）就不再重复注册，避免注册告警噪音
  let listed = shown_texts(run_command("/list")).join("\n")
  // 演示开关（`?demo=timeout|conflict`）：示例 Agent 的行为注入。
  //
  // 恢复出来的注册表里存的是「凭证 + 能力」，不存 runner 行为——所以切模式必须先
  // 把旧团队摘掉再重装，否则旧 runner 会继续按 Normal 跑，页面显示与预期不符。
  let mode = @js.demo_mode()
  // 心跳阈值覆盖（`?hb=<秒>`）：把「等一分钟」压到几秒，仅用于验收在线→离线。
  let hb = @js.hb_timeout_sec()
  if hb > 0 {
    engine.set_heartbeat_timeout_ms(hb.to_int64() * 1000L)
  }
  let demo_behavior = match mode {
    "timeout" => @demo.DemoBehavior::Timeout
    "conflict" => @demo.DemoBehavior::Conflict
    _ => @demo.DemoBehavior::Normal
  }
  let switching = mode == "timeout" || mode == "conflict"
  if switching {
    for id in ["doc-agent", "model-agent"] {
      if listed.contains(id) {
        for event in run_command("/unload " + id) {
          events.push(event)
        }
      }
    }
    events.push(
      @types.EngineEvent::MessageShown(
        @types.MsgRole::System,
        "演示模式：示例 Agent 已切到「" +
        (if mode == "timeout" { "超时" } else { "冲突" }) +
        "」——这是行为注入，只用于验收上报链路，不是业务能力",
      ),
    )
  }
  if switching || !listed.contains("doc-agent") {
    for
      event in @demo.install_demo_team(
        engine,
        @demo.DemoAgent::doc(demo_behavior),
        @demo.DemoAgent::modeling(demo_behavior),
      ) {
      events.push(event)
    }
  } else {
    // 恢复出来的注册表里已有示例团队：runner 不持久化，必须重挂，
    // 否则演示退化成「虚拟执行」，且它们会被心跳扫描当成远端 Agent 判离线。
    @demo.reattach_demo_team(
      engine,
      @demo.DemoAgent::doc(demo_behavior),
      @demo.DemoAgent::modeling(demo_behavior),
    )
  }
  events
}

///|
/// rabbita 更新胶水：先纯函数推进模型，再把「待执行命令」变成「回投消息」。
///
/// 命令执行是同步的（引擎同步契约），因此这里在 update 内直接跑引擎，
/// 再把事件与侧栏快照包成 Cmd 回投——不在 update 里二次 emit，避免重入。
pub fn update(
  model : @ui.UiModel,
  msg : @ui.UiMsg,
  emit : @cmd.Emit[@ui.UiMsg],
) -> (@ui.UiModel, @cmd.Cmd) {
  // 后台心跳：不是命令，不进 apply（它不改变模型），只把「新判离线」回灌成事件。
  if msg is @ui.UiMsg::HeartbeatTick {
    let events = heartbeat_tick()
    if events.is_empty() {
      return (model, @cmd.none)
    }
    return (model, emit(@ui.UiMsg::EngineEventReceived(events)))
  }
  // 预取完成：这时引擎里已有（或没有）解析结果，任务可以真正跑起来了。
  // 注意这里不再经过 apply——「已提交」那行在 Submit 时已写入，重复走会加两遍。
  if msg is @ui.UiMsg::TaskReady(text) {
    @js.prefetch_stat("ready")
    // T066：同步通道在界面路径上应该**一次都不被用**。这里用前后计数差做事实记账：
    // 增加了就记一次 `sync`，smoke 探针据此断言（读数比文案可靠——文案是承诺）。
    let before = engine().sync_llm_calls()
    let events = run_command(text)
    if engine().sync_llm_calls() > before {
      @js.prefetch_stat("sync")
    }
    return (
      model,
      @cmd.batch([
        emit(@ui.UiMsg::EngineEventReceived(events)),
        emit(@ui.UiMsg::PanelsRefreshed(sidebar_snapshot())),
        emit(@ui.UiMsg::AwaitingSynced(awaiting_now())),
      ]),
    )
  }
  let (next, commands) = model.apply(msg)
  if commands.length() == 0 {
    return (next, @cmd.none)
  }
  let cmds : Array[@cmd.Cmd] = []
  for command in commands {
    // T038：任务文本先异步预取解析结果（不占主线程），取回后再进引擎。
    // 斜杠命令、以及没有真实端点可省的情况，照旧直接跑。
    if is_task_text(command) {
      match prefetch_plan(command) {
        Some(plan) if plan.request.is_ready() => {
          cmds.push(prefetch_cmd(plan, command, emit))
          continue
        }
        _ => ()
      }
    }
    let events = run_command(command)
    cmds.push(emit(@ui.UiMsg::EngineEventReceived(events)))
  }
  cmds.push(emit(@ui.UiMsg::PanelsRefreshed(sidebar_snapshot())))
  // T076：每轮命令之后把「还在等谁」按引擎现状重灌一次——`/approve` 推进完任务
  // 之后横幅会自己消失，而不再等下一次提交把它顺手抹掉。
  cmds.push(emit(@ui.UiMsg::AwaitingSynced(awaiting_now())))
  (next, @cmd.batch(cmds))
}

///|
/// 挂载应用：注入样式 → 启动装配 → 把启动事件灌进初始模型 → elmish 挂载。
pub fn mount(app_id : String) -> Unit {
  @js.inject_style("apo-style", @ui.app_css())
  let engine = @engine.Engine::new(@js.now_ms())
  engine.attach_storage(@js.IdbStorage::new())
  let starting = @ui.UiModel::new().absorb_events(bootstrap(engine))
  // T076：恢复出来的任务可能正卡在「等待人工」上，而事件流里没有那条 WAIT_HUMAN
  // （它发生在上一进程、上一个页面）。首屏就把横幅按引擎现状灌进去，
  // 否则「刷新一下，等着你的事就消失了」。
  let model0 = {
    ..starting,
    panels: sidebar_snapshot(),
    awaiting: awaiting_now(),
  }
  let app = @rabbita.elmish(
    model=model0,
    view=@ui.view,
    update~,
    subscriptions~,
  )
  app.mount(app_id)
}
