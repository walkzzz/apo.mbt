///|
// T023 LLM 配置与决策接入（US-7/FR-026/SC-008）：
// 远程（OpenAI 兼容）/本地（Ollama）端点与模型由用户配置
// （浏览器明文 Key 由用户界面填入存本地，V1.0 接受——spec US-7 约定）；
// enable_llm 按配置组装「远程 → 本地 → 规则」自动降级链（FR-026）；
// 已接入时任务提交走 LLM 语义解析、研讨走 LLM 收敛判断辅助；
// 端点断开自动降级规则解析并提示，流程不中断（SC-008）；
// 配置随引擎配置命名空间整体快照持久化（T021 单键覆盖写）。

///|
/// LLM 接入配置：远程（OpenAI 兼容）+ 本地（Ollama）双端点。
#derive(@json.FromJson, @json.ToJson)
pub(all) struct LlmConfig {
  endpoint : String // 远程端点（OpenAI 兼容 /chat/completions）
  api_key : String // 远程鉴权 Key（V1.0 明文存本地，不上传）
  model : String // 远程模型名
  local_endpoint : String // 本地 Ollama 端点（OpenAI 兼容层）
  local_model : String // 本地模型名
}

///|
/// 空配置（未配置任何端点：纯规则运行）。
pub fn LlmConfig::empty() -> LlmConfig {
  { endpoint: "", api_key: "", model: "", local_endpoint: "", local_model: "", }
}

///|
/// 构造 LLM 接入配置。
pub fn LlmConfig::make(
  endpoint : String,
  api_key : String,
  model : String,
  local_endpoint : String,
  local_model : String,
) -> LlmConfig {
  { endpoint, api_key, model, local_endpoint, local_model, }
}

///|
/// 是否配置了任一真实端点（远程或本地）。
pub fn LlmConfig::is_configured(self : LlmConfig) -> Bool {
  self.endpoint != "" || self.local_endpoint != ""
}

///|
/// 读取 LLM 配置（shell/ui 配置表单回填）。
pub fn Engine::load_llm_config(self : Engine) -> LlmConfig {
  self.llm_config
}

///|
/// 保存 LLM 配置并落盘（挂接存储端口时；SC-007 页面关闭不丢配置）。
pub fn Engine::save_llm_config(self : Engine, config : LlmConfig) -> Unit {
  self.llm_config = config
  self.persist_snapshot()
}

///|
/// 直挂 LLM 适配器（测试/扩展点）：清除降级链引用（裸适配器无降级语义）。
pub fn Engine::set_llm(self : Engine, adapter : &@llm.LlmAdapter) -> Unit {
  self.llm = Some(adapter)
  self.llm_chain = None
}

///|
/// 直挂 LLM 降级链（enable_llm 组装产物）：同时记录链本体与上转型适配器
/// （二者共享同一对象，last_source/is_degraded 同步可见），供降级来源判定。
pub fn Engine::set_llm_chain(self : Engine, chain : @llm.LlmChain) -> Unit {
  let adapter : &@llm.LlmAdapter = chain
  self.llm = Some(adapter)
  self.llm_chain = Some(chain)
}

///|
/// LLM 是否已接入（配置降级链或直挂适配器）。
pub fn Engine::llm_enabled(self : Engine) -> Bool {
  self.llm is Some(_)
}

///|
/// 按配置组装「远程 → 本地 → 规则」降级链并接入（FR-026）：
/// 远程（endpoint 非空）→ 本地（local_endpoint 非空）→ 规则兜底；
/// 任一真实端点配置成功即接入返回 true；全未配置返回 false（不接入，纯规则运行）。
pub fn Engine::enable_llm(
  self : Engine,
  transport : &@llm.HttpTransport,
) -> Bool {
  let config = self.llm_config
  let adapters : Array[&@llm.LlmAdapter] = []
  if config.endpoint != "" {
    let remote : &@llm.LlmAdapter = @llm.OpenAiAdapter::new(
      transport,
      config.endpoint,
      config.api_key,
      config.model,
    )
    adapters.push(remote)
  }
  if config.local_endpoint != "" {
    let local_adapter : &@llm.LlmAdapter = @llm.OllamaAdapter::new(
      transport,
      endpoint=config.local_endpoint,
      model=config.local_model,
    )
    adapters.push(local_adapter)
  }
  if adapters.is_empty() {
    return false
  }
  let rule : &@llm.LlmAdapter = @llm.RuleAdapter::new()
  adapters.push(rule)
  let chain : @llm.LlmChain = @llm.LlmChain::new(adapters)
  self.set_llm_chain(chain)
  true
}

///|
/// LLM 解析来源提示（SC-008 降级可见）：
/// 降级链非降级 → 命名真实来源；降级到规则 → 不可用提示（自动降级）；
/// 直挂裸适配器 → 泛提示（无降级链语义）。
fn Engine::llm_parse_note(self : Engine) -> String {
  match self.llm_chain {
    Some(chain) =>
      if chain.is_degraded() {
        "（LLM 不可用，已自动降级：" + chain.last_source() + "）"
      } else {
        "（LLM 解析：" + chain.last_source() + "）"
      }
    None => "（LLM 解析）"
  }
}
