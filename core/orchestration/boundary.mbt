///|
// T012 编排边界与嵌套（FR-009）：
//   注册表为空 / 能力缺口 → 提示注册（不伪造结果）；
//   嵌套组合：子协同组封装虚拟复合 Agent（对外统一接口）；
//   嵌套深度限制（≤ @types.MAX_PLAN_DEPTH，防失控嵌套）。

///|
/// 编排边界判定结果。
pub enum BoundaryOutcome {
  /// 计划就绪，可直接调度。
  Ready(@types.CollabPlan)
  /// 注册表为空：提示先注册 Agent。
  RegistryEmpty
  /// 能力缺口：以下能力暂无在线 Agent，提示注册（不伪造结果）。
  NeedRegistration(Array[@types.Capability])
}

///|
/// 带边界判定的编排入口：空注册表 / 能力缺口不进入调度，
/// 统一转为用户可读的注册提示。
pub fn orchestrate_with_boundary(
  registry : @registry.Registry,
  task_id : @types.TaskId,
  breakdown : TaskBreakdown,
) -> BoundaryOutcome {
  if registry.len() == 0 {
    return RegistryEmpty
  }
  let outcome = orchestrate_plan(registry, task_id, breakdown)
  match outcome.plan {
    Some(plan) => Ready(plan)
    None => NeedRegistration(outcome.missing_capabilities)
  }
}

///|
/// 边界提示文案（聊天流上屏用）。
pub fn boundary_message(outcome : BoundaryOutcome) -> String {
  match outcome {
    Ready(_) => "协同计划就绪"
    RegistryEmpty =>
      "注册表为空：请先注册 Agent（提供能力标签），再提交任务"
    NeedRegistration(missing) =>
      if missing.is_empty() {
        "任务分解为空：请提供可执行的任务步骤"
      } else {
        let names = missing.map(fn(c) { c.text() }).join("、")
        "以下能力暂无在线 Agent：" +
        names +
        "，请注册对应能力的 Agent"
      }
  }
}

///|
/// 边界提示文案（带「能力在、人不在线」这一层，T070）。
///
/// 为什么需要第二版：`boundary_message` 只知道「缺口」这个结论，不知道缺口是
/// 怎么来的。实测踩到的场景——持久层恢复回来的 Agent 心跳已过期、被判离线，
/// 于是页面报「以下能力暂无在线 Agent：评审方案，请注册对应能力的 Agent」，
/// 而 `/list` 里那两个 Agent 就在、能力就是 `[评审方案]`。用户照着提示去注册，
/// 拿到的是 `DuplicateRegistration`——一句文案把人送进了一条必然失败的路。
///
/// 「没人有这个能力」和「有人但不在线」的修法完全相反：前者去注册，后者去看状态、
/// 把它接回来（重新接入要先 `/unload`，否则撞重复注册）。所以这里把两者分开说。
pub fn boundary_message_with_offline(
  outcome : BoundaryOutcome,
  offline : Array[@types.AgentSummary],
) -> String {
  match outcome {
    NeedRegistration(missing) =>
      if missing.is_empty() {
        "任务分解为空：请提供可执行的任务步骤"
      } else if offline.is_empty() {
        boundary_message(outcome)
      } else {
        let caps = missing.map(fn(c) { c.text() }).join("、")
        let names = offline.map(fn(a) { a.agent_id.text() }).join("、")
        "能力「" +
        caps +
        "」已有 " +
        offline.length().to_string() +
        " 个 Agent 注册但都不在线（" +
        names +
        "）——心跳超时即判离线，不代表能力缺失；先 /list 看状态，要重新接入请先 /unload 再 /register（直接 /register 会撞重复注册）"
      }
    _ => boundary_message(outcome)
  }
}

///|
/// 虚拟复合 Agent：嵌套子协同组对外的统一封装（FR-009）——
/// 内部多 Agent 协同，对外呈现为单个 Agent（统一 ID、成员表、能力并集）。
pub struct VirtualCompositeAgent {
  agent_id : @types.AgentId
  display_name : String
  member_ids : Array[@types.AgentId]
  capabilities : Array[@types.Capability]
  plan : @types.CollabPlan
}

///|
/// 封装嵌套计划为虚拟复合 Agent：
/// ID 稳定派生（`virtual-<task-id>`），能力取全部成员能力并集（去重）。
pub fn encapsulate(
  registry : @registry.Registry,
  plan : @types.CollabPlan,
  display_name : String,
) -> VirtualCompositeAgent {
  let caps : Array[@types.Capability] = []
  let seen : Map[String, Bool] = Map([], capacity=8)
  for m in plan.participants {
    let entry = registry.find(m) catch {
      _ => continue // 成员已不在注册表：跳过（边界安全）
    }
    for cap in entry.summary.capabilities {
      let key = cap.text()
      if !seen.contains(key) {
        seen.set(key, true)
        caps.push(cap)
      }
    }
  }
  {
    agent_id: @types.AgentId("virtual-" + plan.task_id.text()),
    display_name,
    member_ids: plan.participants.copy(),
    capabilities: caps,
    plan,
  }
}

///|
/// 嵌套深度校验：深度超过 @types.MAX_PLAN_DEPTH 拒绝（防失控嵌套，FR-009）。
/// Result 为刻意设计：调用方以 `is Ok(_)` 把边界校验结果当作普通数据消费。
#warnings("-result_error_return")
pub fn check_nested_depth(
  plan : @types.CollabPlan,
) -> Result[Unit, @types.CollabError] {
  let depth = plan.depth()
  if depth > @types.MAX_PLAN_DEPTH {
    Err(
      @types.CollabError::Deadlock(
        "nested plan depth " +
        depth.to_string() +
        " exceeds limit " +
        @types.MAX_PLAN_DEPTH.to_string(),
      ),
    )
  } else {
    Ok(())
  }
}
