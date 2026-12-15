///|
// D1 回归用例（已修复）：吊销凭证后同一 agent 不得重新 /register。
// 修复：cmd_register 前置 identity_revoked 校验，按身份码（由 agent_id
// 确定性派生）判定该主体是否已被吊销，避免「注册表认为在线 / 生命周期
// 仍 Revoked」的状态矛盾（SC-006 绕过）。
// 白盒原因：需访问 engine.registry / engine.lifecycle 包内私有字段构造吊销前置态。

///|
/// 注册表是否仍有该 Agent（找不到会 raise）。
fn d1_has(registry : @registry.Registry, aid : @types.AgentId) -> Bool {
  let _ = registry.find(aid) catch { _ => return false }
  true
}

///|
test "D1_revoked_credential_must_not_re_register" {
  let engine = Engine::new(0L)
  let _ = engine.execute(submit("/register a-1 文档Agent doc"))
  let aid = @types.AgentId("a-1")
  let entry = engine.registry.find(aid) catch {
    _ => abort("首次注册应成功")
  }
  let cid = entry.summary.credential_id
  engine.lifecycle.revoke_and_sync(engine.registry, aid, cid, 1_000L)
  // 吊销后重注册：期望被拒绝
  let events = engine.execute(submit("/register a-1 文档Agent doc"))
  let mut rejected = false
  for e in events {
    match e {
      @types.EngineEvent::MessageShown(role, text) =>
        if role == @types.MsgRole::Alert && text.contains("注册失败") {
          rejected = true
        }
      _ => ()
    }
  }
  assert_true(rejected)
  assert_false(d1_has(engine.registry, aid))
}
