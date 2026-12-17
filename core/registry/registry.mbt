///|
// T007 注册表：类 MCP 动态注册/卸载/心跳保活/离线标记/能力检索（spec.md US-2，FR-004/FR-005）。
// 框架不内置任何硬编码 Agent（FR-004）；注册表仅由运行时动态维护。
// 总线侧只缓存轻量摘要（FR-006）：ID/名称/类型/状态/最后心跳/能力/身份码/凭证号/端点，
// 不保存完整业务配置——摘要足够检索与调度，业务配置留在 Agent 自己手里。

///|
/// 注册表条目：轻量摘要（AgentSummary）+ 验签公钥。
/// 完整配置归属 Agent 自身，总线只缓存摘要（US-2）。
#derive(Eq, @debug.Debug, @json.FromJson, @json.ToJson)
pub(all) struct RegistryEntry {
  summary : @types.AgentSummary
  public_key : Bytes
}

///|
/// 注册表：agent_id 文本 → 条目。
/// 构造必须经 `Registry::new()`（保证空表启动、无内置 Agent）。
pub struct Registry {
  entries : Map[String, RegistryEntry]
}

///|
/// 空注册表（FR-004：不内置任何 Agent）。
pub fn Registry::new() -> Registry {
  { entries: Map([], capacity=16), }
}

///|
/// 动态注册：ID 冲突拒绝（US-2 AC4）；注册即首次心跳（在线、心跳时间为注册时刻）。
pub fn Registry::register(
  self : Registry,
  summary : @types.AgentSummary,
  public_key : Bytes,
  now_ms : Int64,
) -> @types.AgentSummary raise @types.RegistryError {
  let key = summary.agent_id.text()
  if self.entries.contains(key) {
    raise @types.RegistryError::DuplicateRegistration(
      "agent already registered: " + key,
    )
  }
  let fresh : @types.AgentSummary = {
    ..summary,
    online: @types.OnlineStatus::Online,
    last_heartbeat_ms: now_ms,
  }
  self.entries.set(key, { summary: fresh, public_key, })
  fresh
}

///|
/// 注销/卸载：移除条目并返回之（供审计留痕，US-2 AC3）。
pub fn Registry::unregister(
  self : Registry,
  agent_id : @types.AgentId,
) -> RegistryEntry raise @types.RegistryError {
  let key = agent_id.text()
  match self.entries.remove_and_get(key) {
    Some(entry) => entry
    None =>
      raise @types.RegistryError::AgentNotFound("agent not registered: " + key)
  }
}

///|
/// 心跳保活：刷新最后心跳时间；离线 Agent 心跳即重新上线（重入）。
pub fn Registry::heartbeat(
  self : Registry,
  agent_id : @types.AgentId,
  now_ms : Int64,
) -> @types.AgentSummary raise @types.RegistryError {
  let entry = self.find_entry(agent_id)
  let refreshed : @types.AgentSummary = {
    ..entry.summary,
    online: @types.OnlineStatus::Online,
    last_heartbeat_ms: now_ms,
  }
  self.entries.set(agent_id.text(), { ..entry, summary: refreshed, })
  refreshed
}

///|
/// 标记离线（外部调用；批量扫描见 `sweep_offline`）。
pub fn Registry::mark_offline(
  self : Registry,
  agent_id : @types.AgentId,
) -> @types.AgentSummary raise @types.RegistryError {
  let entry = self.find_entry(agent_id)
  let offline : @types.AgentSummary = {
    ..entry.summary,
    online: @types.OnlineStatus::Offline,
  }
  self.entries.set(agent_id.text(), { ..entry, summary: offline, })
  offline
}

///|
/// 心跳超时批量扫描：对所有"在线"条目，`now_ms - 最后心跳 > timeout_ms` 者标记离线。
/// 返回本次新标记离线的摘要（供上屏/审计）；已离线条目不重复返回。
pub fn Registry::sweep_offline(
  self : Registry,
  now_ms : Int64,
  timeout_ms : Int64,
) -> Array[@types.AgentSummary] {
  let marked : Array[@types.AgentSummary] = []
  for key, entry in self.entries {
    if entry.summary.online is @types.OnlineStatus::Online {
      if now_ms - entry.summary.last_heartbeat_ms > timeout_ms {
        let offline : @types.AgentSummary = {
          ..entry.summary,
          online: @types.OnlineStatus::Offline,
        }
        self.entries.set(key, { ..entry, summary: offline, })
        marked.push(offline)
      }
    }
  }
  marked
}

///|
/// 查找条目：未找到抛 `AgentNotFound`。
pub fn Registry::find(
  self : Registry,
  agent_id : @types.AgentId,
) -> RegistryEntry raise @types.RegistryError {
  self.find_entry(agent_id)
}

///|
/// 是否已注册（非失败语义查询）。
pub fn Registry::contains(self : Registry, agent_id : @types.AgentId) -> Bool {
  self.entries.contains(agent_id.text())
}

///|
/// 条目数（/list 摘要计数）。
pub fn Registry::len(self : Registry) -> Int32 {
  self.entries.length()
}

///|
/// 全量轻量摘要（/list、侧边面板数据源；含在线/离线全部状态）。
pub fn Registry::summaries(self : Registry) -> Array[@types.AgentSummary] {
  let out : Array[@types.AgentSummary] = []
  for _, entry in self.entries {
    out.push(entry.summary)
  }
  out
}

///|
/// 能力标签检索：仅返回在线 Agent（US-2 AC2：离线 Agent 编排组队时跳过）。
/// 匹配语义与 `@types.capabilities_match` 一致（任一标签相交即命中）。
pub fn Registry::find_by_capability(
  self : Registry,
  required : Array[@types.Capability],
) -> Array[@types.AgentSummary] {
  let out : Array[@types.AgentSummary] = []
  for _, entry in self.entries {
    if entry.summary.online is @types.OnlineStatus::Online {
      if @types.capabilities_match(entry.summary.capabilities, required) {
        out.push(entry.summary)
      }
    }
  }
  out
}

///|
/// 能力标签检索的「离线侧」版本（T070）：诊断用。
///
/// `find_by_capability` 只返回在线 Agent（组队口径），于是「找不到」这一个结果
/// 背后其实是两件事：**没有这个能力** 和 **有这个能力但都不在线**。前者的处置是
/// 去注册，后者是去看状态、把 Agent 接回来——提示语混成一句，用户按提示去注册
/// 只会撞重复注册。这个函数不改组队口径，只给文案提供「离线侧有没有人」这个事实。
pub fn Registry::find_offline_by_capability(
  self : Registry,
  required : Array[@types.Capability],
) -> Array[@types.AgentSummary] {
  let out : Array[@types.AgentSummary] = []
  for _, entry in self.entries {
    if entry.summary.online is @types.OnlineStatus::Offline {
      if @types.capabilities_match(entry.summary.capabilities, required) {
        out.push(entry.summary)
      }
    }
  }
  out
}

///|
/// 持久化恢复（T021/SC-007）：按留痕条目整体重建注册表（清空后原样回填）。
/// 与 `register` 的"注册即在线"语义不同：在线状态/最后心跳时间原样保留，
/// 保证恢复后注册表与持久层 0 差异。
pub fn Registry::restore(
  self : Registry,
  entries : Array[RegistryEntry],
) -> Unit {
  self.entries.clear()
  for entry in entries {
    self.entries.set(entry.summary.agent_id.text(), entry)
  }
}

///|
/// 内部：按键取条目，未找到抛 `AgentNotFound`。
fn Registry::find_entry(
  self : Registry,
  agent_id : @types.AgentId,
) -> RegistryEntry raise @types.RegistryError {
  match self.entries.get(agent_id.text()) {
    Some(entry) => entry
    None =>
      raise @types.RegistryError::AgentNotFound(
        "agent not registered: " + agent_id.text(),
      )
  }
}
