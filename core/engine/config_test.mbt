///|
// T023 LLM 配置与编排决策接入黑盒测试（US-7/FR-026/SC-008）：
// 配置持久化往返、enable_llm 降级链组装、模糊任务语义解析、
// 端点断开自动降级并提示（SC-008 流程不中断）、裸适配器解析失败回退、
// 研讨 LLM 收敛正向辅助（提前收敛/判未收敛不阻断基线）、
// 旧版快照兼容（缺 llm 键容忍，group_seq 照常恢复）。

///|
/// 请求感知伪传输：离线模式 → Unreachable；在线模式按请求内容路由——
/// 收敛判断请求（提示词含「收敛判断器」）返回预设收敛裁决 JSON，
/// 任务解析请求返回预设解析 JSON 文本（远程/本地适配器共用 chat 协议）。
struct StubTransport {
  offline : Bool
  parse_reply : String
  converged : Bool
}

///|
fn StubTransport::make(
  offline~ : Bool = false,
  parse_reply~ : String = "{}",
  converged~ : Bool = true,
) -> StubTransport {
  { offline, parse_reply, converged, }
}

///|
/// 构造 chat/completions 响应：content 为模型文本。
fn stub_chat_response(content : String) -> @json.Json {
  @json.Json::object(
    Map([
      (
        "choices",
        @json.Json::array([
          @json.Json::object(
            Map([
              (
                "message",
                @json.Json::object(
                  Map([("content", @json.Json::string(content))]),
                ),
              ),
            ]),
          ),
        ]),
      ),
    ]),
  )
}

///|
/// 请求首条消息内容（chat 协议：messages[0].content = 提示词）；
/// 缺字段/非字符串 → 空串（走解析路由，预设回复需自洽）。
fn stub_first_message(body : @json.Json) -> String {
  match body {
    @json.Json::Object(fields) =>
      match fields.get("messages") {
        Some(@json.Json::Array(items)) =>
          if items.length() > 0 {
            match items[0] {
              @json.Json::Object(message) =>
                match message.get("content") {
                  Some(@json.Json::String(s)) => s
                  _ => ""
                }
              _ => ""
            }
          } else {
            ""
          }
        _ => ""
      }
    _ => ""
  }
}

///|
impl @llm.HttpTransport for StubTransport with fn post_json(
  self,
  _url,
  _headers,
  body,
) {
  if self.offline {
    return Err(@llm.LlmError::Unreachable("测试端点断开"))
  }
  let prompt = stub_first_message(body)
  if prompt.contains("收敛判断器") {
    Ok(
      stub_chat_response(
        "{\"converged\": " +
        (if self.converged { "true" } else { "false" }) +
        "}",
      ),
    )
  } else {
    Ok(stub_chat_response(self.parse_reply))
  }
}

///|
/// 空配置判定：全空 = 未配置（纯规则运行）；
/// 远程或本地任一端点配置即视为已配置。
test "llm_config_empty_and_is_configured" {
  let empty = @engine.LlmConfig::empty()
  assert_false(empty.is_configured())
  assert_false(@engine.LlmConfig::make("", "", "", "", "").is_configured())
  assert_true(
    @engine.LlmConfig::make("https://api.test/v1", "k", "m", "", "").is_configured(),
  )
  assert_true(
    @engine.LlmConfig::make("", "", "", "http://localhost:11434", "qwen").is_configured(),
  )
}

///|
/// LLM 配置随引擎配置快照持久化（SC-007 页面关闭不丢配置）：
/// save_llm_config 落盘 → 新引擎实例恢复后配置 0 丢失回填。
test "llm_config_persist_roundtrip" {
  let mem = @types.MemStorage::new()
  let engine = @engine.Engine::new(1_000L)
  engine.attach_storage(mem)
  engine.save_llm_config(
    @engine.LlmConfig::make(
      "https://api.test/v1", "sk-test", "gpt-test", "http://localhost:11434", "qwen-test",
    ),
  )
  // 重启：新引擎实例挂接同一存储 → 恢复后 LLM 配置逐字段回填
  let engine2 = @engine.Engine::new(2_000L)
  engine2.attach_storage(mem)
  let _ = engine2.restore()
  let config = engine2.load_llm_config()
  assert_eq(config.endpoint, "https://api.test/v1")
  assert_eq(config.api_key, "sk-test")
  assert_eq(config.model, "gpt-test")
  assert_eq(config.local_endpoint, "http://localhost:11434")
  assert_eq(config.local_model, "qwen-test")
  assert_true(config.is_configured())
}

///|
/// 未配置端点：enable_llm 不接入（返回 false，纯规则运行）。
test "enable_llm_unconfigured_returns_false" {
  let engine = @engine.Engine::new(1_000L)
  assert_false(engine.enable_llm(StubTransport::make()))
  assert_false(engine.llm_enabled())
}

///|
/// 已配置远程端点：enable_llm 组装「远程 → 规则」降级链并接入。
test "enable_llm_configured_assembles_chain" {
  let engine = @engine.Engine::new(1_000L)
  engine.save_llm_config(
    @engine.LlmConfig::make("https://api.test/v1", "k", "m-test", "", ""),
  )
  let stub = StubTransport::make(
    parse_reply="{\"description\": \"任意\", \"hint\": \"sequential\", \"capabilities\": []}",
  )
  assert_true(engine.enable_llm(stub))
  assert_true(engine.llm_enabled())
}

///|
/// 旧版（T023 前）引擎配置快照兼容：缺 llm 键时配置快照照常解码，
/// group_seq 恢复生效（后续协同组编号 g-8 证明），LLM 配置保持空。
test "old_shape_snapshot_without_llm_key_tolerated" {
  let mem = @types.MemStorage::new()
  // 手工构造旧版引擎配置快照：无 llm 键，group_seq = 7
  let port : &@types.StoragePort = mem
  port.save(
    @types.NS_CONFIG,
    "snapshot",
    @json.Json::object(
      Map([
        ("group_seq", @json.Json::number(7)),
        // Int64 在 MoonBit JSON 中编码为字符串（避免精度丢失），
        // 旧快照手工构造必须用 string 而非 number，否则 from_json 失败。
        ("human_seq", @json.Json::string("0")),
        ("human_ops", @json.Json::array([])),
      ]),
    ),
  )
  let engine = @engine.Engine::new(1_000L)
  engine.attach_storage(mem)
  let _ = engine.restore()
  // 缺 llm 键 → LLM 配置保持空（视作未配置）
  assert_false(engine.load_llm_config().is_configured())
  // group_seq 已恢复：新协同组编号 g-8（7+1）证明旧版快照被完整采纳
  let _ = engine.execute(
    @engine.submit("/register a-1 评审Agent 评审方案"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 评审Agent 评审方案"),
  )
  let events = engine.execute(@engine.submit("评审方案"))
  assert_true(
    has_shown(events, @types.MsgRole::Orchestrator, "协同组已建立：g-8"),
  )
}

///|
/// 模糊任务语义解析（FR-026）：无关键词任务文本经 LLM 解析为
/// 交叉校验拓扑 + 能力标签步骤；解析来源在受理消息中可见；
/// 研讨 LLM 判收敛 → 提前汇总完成。
test "fuzzy_task_llm_semantic_parse" {
  let engine = @engine.Engine::new(1_000L)
  let _ = engine.execute(@engine.submit("/register a-1 报告Agent 报告"))
  let _ = engine.execute(@engine.submit("/register a-2 评审Agent 评审"))
  engine.save_llm_config(
    @engine.LlmConfig::make("https://api.test/v1", "k", "m-test", "", ""),
  )
  let stub = StubTransport::make(
    parse_reply="{\"description\": \"整理并交叉评审季度报告\", \"hint\": \"crosscheck\", \"capabilities\": [\"报告\", \"评审\"]}",
  )
  assert_true(engine.enable_llm(stub))
  // 无关键词模糊任务：LLM 语义解析给出交叉校验研讨拓扑
  let events = engine.execute(@engine.submit("把这批东西过一遍"))
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Orchestrator,
      "任务已受理：把这批东西过一遍",
    ),
  )
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Orchestrator,
      "（LLM 解析：远程 LLM（m-test））",
    ),
  )
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "拓扑 |"))
  assert_true(
    has_shown(events, @types.MsgRole::Orchestrator, "协同组已建立：g-1"),
  )
  assert_true(has_shown(events, @types.MsgRole::Discussion, "【a-1】"))
  assert_true(has_shown(events, @types.MsgRole::Discussion, "【a-2】"))
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "任务完成"))
}

///|
/// SC-008：LLM 端点断开流程不中断——远程失败自动降级规则解析，
/// 受理消息明示降级来源，任务照常受理、研讨照常完成。
test "llm_offline_degrades_with_notice" {
  let engine = @engine.Engine::new(1_000L)
  let _ = engine.execute(
    @engine.submit("/register a-1 评审Agent 评审方案"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 评审Agent 评审方案"),
  )
  engine.save_llm_config(
    @engine.LlmConfig::make("https://api.test/v1", "k", "m-test", "", ""),
  )
  let stub = StubTransport::make(offline=true)
  assert_true(engine.enable_llm(stub))
  let events = engine.execute(@engine.submit("评审方案"))
  // 受理消息附降级提示（SC-008：不可见中断不允许）
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Orchestrator,
      "（LLM 不可用，已自动降级：规则降级适配器）",
    ),
  )
  // 流程不中断：规则语义照常受理（评审 → 交叉校验研讨）并完成
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "拓扑 |"))
  assert_true(has_shown(events, @types.MsgRole::Discussion, "【a-1】"))
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "任务完成"))
}

///|
/// 裸适配器（无降级链）解析失败回退规则解析并提示；
/// 能力精确匹配的顺序任务照常完成（流程不中断）。
test "bare_adapter_parse_failure_falls_back_rule" {
  let engine = @engine.Engine::new(1_000L)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档Agent 写技术文档"),
  )
  let offline_stub = StubTransport::make(offline=true)
  let adapter : &@llm.LlmAdapter = @llm.OpenAiAdapter::new(
    offline_stub, "https://api.test/v1", "k", "m-test",
  )
  engine.set_llm(adapter)
  assert_true(engine.llm_enabled())
  let events = engine.execute(@engine.submit("写技术文档"))
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Orchestrator,
      "（LLM 解析失败，已回退规则解析）",
    ),
  )
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "任务完成"))
}

///|
/// LLM 收敛正向辅助：远程判「已收敛」→ 研讨提前汇总出结果，
/// 即便会话自身规则仍会继续轮次（反对意见照常上屏，不触发僵局上报）。
test "llm_convergence_positive_override" {
  let engine = @engine.Engine::new(1_000L)
  let _ = engine.execute(
    @engine.submit("/register a-1 研讨Agent 研讨方案"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 研讨Agent 研讨方案"),
  )
  engine.set_runner(
    @types.AgentId("a-1"),
    fixed_runner("我不同意这个方案"),
  )
  engine.set_runner(
    @types.AgentId("a-2"),
    fixed_runner("我不同意这个方案"),
  )
  let mock = @llm.MockAdapter::new(
    "Conv-Mock",
    Ok(@llm.TaskParse::make("研讨方案", @llm.TopologyHint::CrossCheck, [])),
    Ok(true),
  )
  let adapter : &@llm.LlmAdapter = mock
  engine.set_llm(adapter)
  let events = engine.execute(@engine.submit("研讨方案"))
  // 反对意见照常上屏
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Discussion,
      "【a-1】我不同意这个方案",
    ),
  )
  // LLM 判收敛 → 提前汇总成功（不触发僵局上报）
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "任务完成"))
  assert_false(has_shown(events, @types.MsgRole::Alert, "协同失败"))
}

///|
/// LLM 判「未收敛」不阻断：是否继续仍由会话自身收敛规则决定
/// （收敛失败/上报基线语义不变）。
/// 注：2 成员研讨每轮各记 1 反对票、轮末归零，达不到 DEFAULT_DISAGREEMENT_THRESHOLD=3，
/// 故基线走 RoundLimitExceeded 上报而非 DEADLOCK；LLM=false 不得提前判完成。
test "llm_convergence_false_keeps_baseline_deadlock" {
  let engine = @engine.Engine::new(1_000L)
  let _ = engine.execute(
    @engine.submit("/register a-1 研讨Agent 研讨方案"),
  )
  let _ = engine.execute(
    @engine.submit("/register a-2 研讨Agent 研讨方案"),
  )
  engine.set_runner(
    @types.AgentId("a-1"),
    fixed_runner("我不同意这个方案"),
  )
  engine.set_runner(
    @types.AgentId("a-2"),
    fixed_runner("我不同意这个方案"),
  )
  let mock = @llm.MockAdapter::new(
    "Conv-Mock",
    Ok(@llm.TaskParse::make("研讨方案", @llm.TopologyHint::CrossCheck, [])),
    Ok(false),
  )
  let adapter : &@llm.LlmAdapter = mock
  engine.set_llm(adapter)
  let events = engine.execute(@engine.submit("研讨方案"))
  // 会话自身收敛失败照常上报（LLM 仅正向辅助，不覆盖失败判定）
  assert_true(has_shown(events, @types.MsgRole::Alert, "协同失败"))
  // LLM=false 不得提前判完成：基线走到轮次上限失败上报
  assert_false(has_shown(events, @types.MsgRole::Orchestrator, "任务完成"))
  // D8：上屏文案必须是中文结论，不得漏出 CollabError.RoundLimitExceeded 枚举名
  assert_true(has_shown(events, @types.MsgRole::Alert, "达到轮次上限"))
  assert_false(has_shown(events, @types.MsgRole::Alert, "CollabError"))
}

///|
/// D10：LLM 给出「词表外的能力标签」导致能力缺口时，用规则分解兜底重试，
/// 命中后照常执行，并在受理提示里如实声明回退——不能把任务丢成孤儿。
test "llm_vocab_miss_falls_back_to_rule_breakdown" {
  let engine = @engine.Engine::new(5_000L)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档Agent 撰写技术方案"),
  )
  let mock = @llm.MockAdapter::new(
    "Vocab-Mock",
    Ok(
      @llm.TaskParse::make(
        "撰写技术方案",
        @llm.TopologyHint::Sequential,
        ["方案设计", "技术分析"],
      ),
    ),
    Ok(true),
  )
  let adapter : &@llm.LlmAdapter = mock
  engine.set_llm(adapter)
  let events = engine.execute(@engine.submit("撰写技术方案"))
  // 规则兜底命中 → 受理并完成
  assert_true(
    has_shown(
      events,
      @types.MsgRole::Orchestrator,
      "LLM 能力标签未命中已注册能力，已回退规则解析",
    ),
  )
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "任务完成"))
  // 不得退化成「能力缺口」提示
  assert_false(
    has_shown(events, @types.MsgRole::Orchestrator, "暂无在线 Agent"),
  )
}

///|
/// D10：词表命中时不触发回退（正常语义路由路径）。
test "llm_vocab_hit_runs_without_fallback_note" {
  let engine = @engine.Engine::new(6_000L)
  let _ = engine.execute(
    @engine.submit("/register a-1 文档Agent 撰写技术方案"),
  )
  let mock = @llm.MockAdapter::new(
    "Vocab-Mock",
    Ok(
      @llm.TaskParse::make(
        "撰写技术方案",
        @llm.TopologyHint::Sequential,
        ["撰写技术方案"],
      ),
    ),
    Ok(true),
  )
  let adapter : &@llm.LlmAdapter = mock
  engine.set_llm(adapter)
  let events = engine.execute(@engine.submit("撰写技术方案"))
  assert_true(has_shown(events, @types.MsgRole::Orchestrator, "任务完成"))
  assert_false(
    has_shown(events, @types.MsgRole::Orchestrator, "已回退规则解析"),
  )
}
