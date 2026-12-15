///|
// L1 规范补测（FR-009 嵌套封装边界）：
// encapsulate 的「成员已不在注册表 → 跳过」分支此前未覆盖；
// 该分支是虚拟复合 Agent 的边界安全兜底（成员被卸载后仍可封装）。
// 白盒原因：VirtualCompositeAgent 字段为包内私有。

///|
/// 注册一个在线测试 Agent（能力标签可配）。
fn encap_reg_agent(
  registry : @registry.Registry,
  id_text : String,
  caps : Array[@types.Capability],
) -> Unit {
  let summary : @types.AgentSummary = {
    agent_id: @types.AgentId(id_text),
    name: "Agent " + id_text,
    agent_type: "business",
    online: @types.OnlineStatus::Online,
    last_heartbeat_ms: 1_000L,
    capabilities: caps,
    identity_code: "G185-AG-" + id_text,
    credential_id: @types.CredentialId("CRED-" + id_text),
    endpoint: "apo://agent/" + id_text,
  }
  let _ = registry.register(summary, b"pk", 1_000L) catch {
    _ => abort("register failed")
  }
}

///|
test "encapsulate_skips_unregistered_member" {
  let registry = @registry.Registry::new()
  encap_reg_agent(registry, "a-live", [@types.Capability("doc")])
  // 计划里同时含在线成员与已卸载（不存在）成员
  let plan : @types.CollabPlan = {
    task_id: @types.TaskId("t-encap"),
    collab_type: @types.CollabType::Pipeline,
    participants: [
      @types.AgentId("a-live"),
      @types.AgentId("a-gone"),
    ],
    leader: None,
    speaking_policy: @types.SpeakingPolicy::Auto,
    max_rounds: 3,
    timeout_ms: 1_000L,
    disagreement_threshold: 1,
    sub_plans: [],
  }
  let composite = encapsulate(registry, plan, "复合组")
  // 能力只取在线成员（未注册成员的缺席不导致封装失败）
  assert_eq(composite.capabilities.length(), 1)
  assert_eq(composite.capabilities[0].text(), "doc")
  // 对外 ID 稳定派生
  assert_eq(composite.agent_id.text(), "virtual-t-encap")
  // 成员表保留原样（封装不静默改写计划）
  assert_eq(composite.member_ids.length(), 2)
}