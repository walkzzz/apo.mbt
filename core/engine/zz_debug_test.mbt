///|
test "zz_debug_deadlock" {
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
  for event in events {
    println("EVENT> " + debug_string(event))
  }
  assert_true(true)
}

///|
fn debug_string(event : @types.EngineEvent) -> String {
  match event {
    @types.EngineEvent::MessageShown(role, text) =>
      "MSG[" + role_debug(role) + "] " + text
    other => "OTHER " + debug_repr(other)
  }
}

///|
fn role_debug(role : @types.MsgRole) -> String {
  match role {
    @types.MsgRole::System => "System"
    @types.MsgRole::Alert => "Alert"
    @types.MsgRole::Orchestrator => "Orchestrator"
    @types.MsgRole::Discussion => "Discussion"
    @types.MsgRole::BusinessAgent => "BusinessAgent"
    @types.MsgRole::Human => "Human"
  }
}

///|
fn debug_repr(event : @types.EngineEvent) -> String {
  match event {
    @types.EngineEvent::TaskStatusChanged(id, status) =>
      "STATUS " + id.text() + " " + status_debug(status)
    @types.EngineEvent::AwaitHuman(id, prompt) =>
      "AWAIT " + id.text() + " " + prompt
    _ => "UNSUPPORTED"
  }
}

///|
fn status_debug(status : @types.TaskStatus) -> String {
  match status {
    @types.TaskStatus::INIT => "INIT"
    @types.TaskStatus::PLANNING => "PLANNING"
    @types.TaskStatus::CREATE_GROUP => "CREATE_GROUP"
    @types.TaskStatus::WORKING => "WORKING"
    @types.TaskStatus::CONVERGED => "CONVERGED"
    @types.TaskStatus::CONFLICT_ESCALATE => "CONFLICT_ESCALATE"
    @types.TaskStatus::ESCALATE_TO_TOP => "ESCALATE_TO_TOP"
    @types.TaskStatus::WAIT_HUMAN => "WAIT_HUMAN"
    @types.TaskStatus::HUMAN_RESOLVED => "HUMAN_RESOLVED"
    @types.TaskStatus::AGGREGATE => "AGGREGATE"
    @types.TaskStatus::COMPLETED => "COMPLETED"
    @types.TaskStatus::ABORTED => "ABORTED"
    @types.TaskStatus::AUDIT_PERSIST => "AUDIT_PERSIST"
  }
}
