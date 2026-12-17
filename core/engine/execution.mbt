///|
// T017 执行链（US-3/US-1）：受理后的任务驱动——状态机推进（PLANNING →
// CREATE_GROUP → WORKING → … → COMPLETED）、四类拓扑分发（流水线/主从/
// 自由研讨/嵌套编组）、Agent 行为注入（set_runner，无注入走虚拟执行）、
// 失败逐级上报（escalate_to_human → WAIT_HUMAN + AwaitHuman 事件）。

///|
/// 注入 Agent 真实行为（T024/cmd 层接线；未注入走虚拟执行）。
pub fn Engine::set_runner(
  self : Engine,
  agent_id : @types.AgentId,
  runner : (String) -> Result[String, @types.CollabError],
) -> Unit {
  self.runners.set(agent_id.text(), runner)
}

///|
/// 虚拟执行（未注入行为的默认 Agent）：产出结构化交付物。
fn virtual_runner(
  agent_id : @types.AgentId,
) -> (String) -> Result[String, @types.CollabError] {
  fn run(input : String) -> Result[String, @types.CollabError] {
    Ok(
      "已虚拟执行「" +
      input +
      "」→ 产出交付物（由 " +
      agent_id.text() +
      " 完成）",
    )
  }
  run
}

///|
/// 取 Agent 行为：注入优先，未注入走虚拟执行。
fn Engine::runner_of(
  self : Engine,
  agent_id : @types.AgentId,
) -> (String) -> Result[String, @types.CollabError] {
  match self.runners.get(agent_id.text()) {
    Some(runner) => runner
    None => virtual_runner(agent_id)
  }
}

///|
/// 规则式任务分解（V1.0 关键词兜底，T023 起单源委托 @llm.RuleAdapter）：
/// 研讨/评审/校验 → 交叉校验（研讨）；并行/汇总/各自 → 并行汇总（主从）；
/// 混合/复杂 → 混合（嵌套）；其余 → 强顺序（流水线）；
/// 规则永不失败；防御性兜底 = 顺序拓扑 + 全文单步。
fn rule_breakdown(text : String) -> @orchestration.TaskBreakdown {
  let rule : &@llm.LlmAdapter = @llm.RuleAdapter::new()
  match @orchestration.llm_task_breakdown(rule, text) {
    Some(breakdown) => breakdown
    None =>
      // 防御性兜底（RuleAdapter 永不失败，理论上不可达）
      @orchestration.TaskBreakdown::make(
        text,
        @orchestration.TopologyHint::Sequential,
        [@orchestration.StepSpec::make("执行任务", @types.Capability(text))],
      )
  }
}

///|
/// 协同错误转文案（CollabError 无 Show，按变体展开）。
fn collab_error_text(e : @types.CollabError) -> String {
  match e {
    RoundLimitExceeded(msg) => "超轮次：" + msg
    Deadlock(msg) => "僵局：" + msg
    Timeout(msg) => "超时：" + msg
  }
}

///|
/// 状态推进并压入事件（非法迁移返回 false，调用方忽略）。
fn Engine::advance_push(
  self : Engine,
  events : Array[@types.EngineEvent],
  task_id : @types.TaskId,
  to : @types.TaskStatus,
) -> Bool {
  let moved : Result[@types.TaskNode, Error] = Ok(
    self.tasks.transition(task_id, to),
  ) catch {
    e => Err(e)
  }
  match moved {
    Ok(_) => {
      events.push(@types.EngineEvent::TaskStatusChanged(task_id, to))
      self.audit_log(
        "TASK_STATUS",
        task_id.text(),
        "状态流转 → " + status_text(to),
      )
      true
    }
    Err(_) => false
  }
}

///|
/// 执行链入口：挂载方案 → PLANNING → CREATE_GROUP → WORKING →
/// 按拓扑执行 → 成功收尾（finish_task）/ 失败逐级上报（escalate_to_human）。
fn Engine::start_execution(
  self : Engine,
  events : Array[@types.EngineEvent],
  root : @types.TaskNode,
  plan : @types.CollabPlan,
) -> Unit {
  let attached : Result[@types.TaskNode, Error] = Ok(
    self.tasks.attach_plan(root.task_id, plan),
  ) catch {
    e => Err(e)
  }
  match attached {
    Ok(_) => ()
    Err(_) => ()
  }
  ignore(self.advance_push(events, root.task_id, @types.TaskStatus::PLANNING))
  ignore(
    self.advance_push(events, root.task_id, @types.TaskStatus::CREATE_GROUP),
  )
  ignore(self.advance_push(events, root.task_id, @types.TaskStatus::WORKING))
  let executed : Result[String, String] = self.execute_plan(events, root, plan)
  match executed {
    Ok(output) => self.finish_task(events, root, plan, output)
    Err(reason) => self.escalate_to_human(events, root, reason)
  }
}

///|
/// 受控执行入口（流程控制）：套件策略与凭证准入前置，再按拓扑分发。
fn Engine::execute_plan(
  self : Engine,
  events : Array[@types.EngineEvent],
  root : @types.TaskNode,
  plan : @types.CollabPlan,
) -> Result[String, String] {
  // D2 契约接线（FR-009）：嵌套深度上限此前只在单测里被调用，
  // 生产执行路径从不校验——把它放到唯一执行入口，超深计划直接拒绝。
  match @orchestration.check_nested_depth(plan) {
    Err(e) => return Err(collab_error_text(e))
    Ok(_) => ()
  }
  // D2 契约接线（SC-006）：凭据状态此前只在单测里被调用。
  // 冻结/吊销的 Agent 仍在线于注册表，若不在此拦截，吊销只是一条审计记录。
  match self.schedulable_issue(plan) {
    Some(reason) => return Err(reason)
    None => ()
  }
  match plan.collab_type {
    Pipeline => self.execute_pipeline(events, root, plan)
    LeaderSlave => self.execute_leader_slave(events, root, plan)
    FreeDiscuss => self.execute_discussion(events, root, plan)
    NestedGroup =>
      if plan.sub_plans.length() == 0 {
        self.execute_pipeline(events, root, plan)
      } else {
        self.execute_nested(events, root, plan)
      }
  }
}

///|
/// 流水线执行（FR-008）：强顺序链式——前序输出为后序输入；
/// 每个参与者建子任务（/task 树可见），失败立即终止并上报。
fn Engine::execute_pipeline(
  self : Engine,
  events : Array[@types.EngineEvent],
  root : @types.TaskNode,
  plan : @types.CollabPlan,
) -> Result[String, String] {
  let mut input = root.request
  for participant in plan.participants {
    let child_made : Result[@types.TaskNode, Error] = Ok(
      self.tasks.create_child(root.task_id, "步骤：" + participant.text()),
    ) catch {
      e => Err(e)
    }
    match child_made {
      Err(e) => return Err("子任务创建失败：" + error_text(e))
      Ok(child) => {
        ignore(
          self.advance_push(events, child.task_id, @types.TaskStatus::PLANNING),
        )
        ignore(
          self.advance_push(
            events,
            child.task_id,
            @types.TaskStatus::CREATE_GROUP,
          ),
        )
        ignore(
          self.advance_push(events, child.task_id, @types.TaskStatus::WORKING),
        )
        let runner = self.runner_of(participant)
        match runner(input) {
          Ok(output) => {
            events.push(
              @types.EngineEvent::MessageShown(
                @types.MsgRole::BusinessAgent,
                "【" + participant.text() + "】" + output,
              ),
            )
            let recorded : Result[Unit, Error] = Ok(
              self.tasks.add_deliverable_ref(
                child.task_id,
                "交付：" + output,
              ),
            ) catch {
              e => Err(e)
            }
            match recorded {
              Ok(_) => ()
              Err(_) => ()
            }
            self.complete_child(events, child.task_id)
            input = output
          }
          Err(e) => {
            events.push(
              @types.EngineEvent::MessageShown(
                @types.MsgRole::Alert,
                "Agent 执行失败：" +
                participant.text() +
                "——" +
                collab_error_text(e),
              ),
            )
            return Err(
              "Agent 执行失败：" +
              participant.text() +
              "——" +
              collab_error_text(e),
            )
          }
        }
      }
    }
  }
  Ok(input)
}

///|
/// 主从执行（FR-008）：Leader [分发] → 各从属并行执行 → [仲裁] 拼接；
/// 从属失败记录告警；全员失败强制上报（ESCALATE，不伪造结果）。
fn Engine::execute_leader_slave(
  self : Engine,
  events : Array[@types.EngineEvent],
  root : @types.TaskNode,
  plan : @types.CollabPlan,
) -> Result[String, String] {
  if plan.participants.length() == 0 {
    return Err("主从协同需要至少 1 个参与者")
  }
  let leader : @types.AgentId = match plan.leader {
    Some(l) => l
    None => plan.participants[0]
  }
  let workers = plan.participants.filter(a => a != leader)
  if workers.length() == 0 {
    return Err("主从协同需要至少 2 个 Agent（主控与从属）")
  }
  events.push(
    @types.EngineEvent::MessageShown(
      @types.MsgRole::BusinessAgent,
      "【" + leader.text() + "】[分发] " + root.request,
    ),
  )
  let steps : Array[@collab.CollabStep] = []
  let children : Array[@types.TaskNode] = []
  for worker in workers {
    let child_made : Result[@types.TaskNode, Error] = Ok(
      self.tasks.create_child(root.task_id, "执行：" + worker.text()),
    ) catch {
      e => Err(e)
    }
    match child_made {
      Err(e) => return Err("子任务创建失败：" + error_text(e))
      Ok(child) => {
        ignore(
          self.advance_push(events, child.task_id, @types.TaskStatus::PLANNING),
        )
        ignore(
          self.advance_push(
            events,
            child.task_id,
            @types.TaskStatus::CREATE_GROUP,
          ),
        )
        ignore(
          self.advance_push(events, child.task_id, @types.TaskStatus::WORKING),
        )
        children.push(child)
        steps.push(@collab.CollabStep::make(worker, self.runner_of(worker)))
      }
    }
  }
  let result = @collab.run_leader_slave(leader, steps, root.request)
  let outcome_count = result.outcomes.length()
  for i in 0..<outcome_count {
    let outcome = result.outcomes[i]
    let child = children[i]
    if outcome.failed {
      events.push(
        @types.EngineEvent::MessageShown(
          @types.MsgRole::Alert,
          "Agent 执行失败：" +
          outcome.agent_id.text() +
          "（从属执行失败，等待主控仲裁）",
        ),
      )
      ignore(
        self.advance_push(events, child.task_id, @types.TaskStatus::ABORTED),
      )
    } else {
      events.push(
        @types.EngineEvent::MessageShown(
          @types.MsgRole::BusinessAgent,
          "【" + outcome.agent_id.text() + "】" + outcome.output,
        ),
      )
      let recorded : Result[Unit, Error] = Ok(
        self.tasks.add_deliverable_ref(
          child.task_id,
          "交付：" + outcome.output,
        ),
      ) catch {
        e => Err(e)
      }
      match recorded {
        Ok(_) => ()
        Err(_) => ()
      }
      self.complete_child(events, child.task_id)
    }
  }
  if result.all_failed {
    return Err(
      "全部从属 Agent 执行失败（主控 " +
      leader.text() +
      " 无法仲裁）",
    )
  }
  events.push(
    @types.EngineEvent::MessageShown(
      @types.MsgRole::BusinessAgent,
      "【" + leader.text() + "】[仲裁] " + result.arbitration,
    ),
  )
  Ok(result.arbitration)
}

///|
/// 自由研讨执行（FR-008）：建协同组（g-N）→ 挂载任务 → 轮次推进发言
/// （输出含「不同意」记反对票）→ 收敛判定（AGREED 汇总 / DEADLOCK 与
/// 轮次超限上报）；会话留档（/group 可查）。
fn Engine::execute_discussion(
  self : Engine,
  events : Array[@types.EngineEvent],
  root : @types.TaskNode,
  plan : @types.CollabPlan,
) -> Result[String, String] {
  // 全员离线保护（Edge）：研讨组全员离线/被卸载 → 按失败上报处理，
  // 不挂死等待（复执路径 /approve 后同样生效）。
  let mut any_online = false
  for participant in plan.participants {
    if self.agent_online(participant) {
      any_online = true
    }
  }
  if !any_online {
    return Err(
      "研讨组全员离线（" +
      plan.participants.map(a => a.text()).join(",") +
      "）：按失败上报处理，不挂死等待",
    )
  }
  self.group_seq = self.group_seq + 1
  let group_id = @types.GroupId("g-" + self.group_seq.to_string())
  let session = @collab.GroupSession::new(
    group_id,
    plan.participants,
    plan.speaking_policy,
    plan.max_rounds,
    plan.timeout_ms,
    plan.disagreement_threshold,
    self.now_ms,
  )
  self.groups.set(group_id.text(), session)
  let grouped : Result[@types.TaskNode, Error] = Ok(
    self.tasks.attach_group(root.task_id, group_id),
  ) catch {
    e => Err(e)
  }
  match grouped {
    Ok(_) => ()
    Err(_) => ()
  }
  events.push(
    @types.EngineEvent::MessageShown(
      @types.MsgRole::Orchestrator,
      "协同组已建立：" +
      group_id.text() +
      "（成员 " +
      plan.participants.map(a => a.text()).join(",") +
      "，策略 " +
      policy_text(plan.speaking_policy) +
      "）",
    ),
  )
  let max_rounds = plan.max_rounds
  let mut round_count = 0
  while round_count < max_rounds {
    round_count = round_count + 1
    for speaker in plan.participants {
      let runner = self.runner_of(speaker)
      match runner(root.request) {
        Ok(text) => {
          let agree = !text.contains("不同意")
          // D8：会话层在「进入下一轮超过上限」时也会抛 RoundLimitExceeded，
          // 若直接取 Error 的 Show 文本，用户会看到
          // 「walkzzz/apo/core/types.CollabError.RoundLimitExceeded」这类枚举名。
          // 这里按变体翻译成与循环兜底一致的中文（L2 观测可用性）。
          let spoken : Result[Unit, @types.CollabError] = Ok(
            session.speak(speaker, text, agree, self.now_ms),
          ) catch {
            e => Err(e)
          }
          match spoken {
            Ok(_) =>
              events.push(
                @types.EngineEvent::MessageShown(
                  @types.MsgRole::Discussion,
                  "【" + speaker.text() + "】" + text,
                ),
              )
            Err(e) =>
              return Err(
                "协同组 " +
                group_id.text() +
                " " +
                (match e {
                  @types.CollabError::RoundLimitExceeded(_) =>
                    "达到轮次上限 " +
                    max_rounds.to_string() +
                    " 未收敛"
                  other => "发言失败：" + collab_error_text(other)
                }),
              )
          }
        }
        Err(e) =>
          return Err(
            "Agent 发言失败：" +
            speaker.text() +
            "——" +
            collab_error_text(e),
          )
      }
    }
    // T023 LLM 收敛判断辅助（FR-026）：LLM 判「已收敛」→ 提前汇总出结果
    // （正向辅助，仅收敛不阻断）；降级链落到规则尾巴或直挂规则适配器 →
    // 跳过 LLM 裁决走会话自身判定（保守基线语义不变，SC-008 不中断研讨）；
    // LLM 判「未收敛」不阻断——是否继续由会话自身收敛规则决定。
    // T068：这条任务已经被判定「别再等 LLM」（预取超时/确定失败），抑制要延续到
    // 研讨轮次里——否则解析按规则走了，讨论却在轮次中间再调一次同步 XHR，
    // 用户看到的就是「按规则解析」之后界面又冻住。收敛判断退回会话自身规则
    // （保守基线，SC-008 不中断研讨）。
    let llm_verdict : Bool? = if self.llm_suppressed_for != "" {
      None
    } else {
      match self.llm {
        Some(adapter) => {
          // T067：这是引擎里**第二处**同步 LLM 调用（协同收敛判断），此前不在
          // `sync_llm_calls` 的账上——于是「界面路径 sync=0」只证明了提交任务那条路，
          // 没证明协同轮次里不会被同步 XHR 拖住。这里补上记账：读数要覆盖所有出口，
          // 只盯着一处，等于给「不该发生」开了个后门。
          self.sync_llm_calls = self.sync_llm_calls + 1
          // 先取裁决（更新降级链来源），再读 last_source 判降级
          @orchestration.llm_converged(
            adapter,
            session.history().map(u => u.text),
          )
        }
        None => None
      }
    }
    let rule : &@llm.LlmAdapter = @llm.RuleAdapter::new()
    let degraded_to_rule = match self.llm_chain {
      Some(chain) => chain.last_source() == rule.name()
      None => false
    }
    if llm_verdict is Some(true) && !degraded_to_rule {
      let history = session.history()
      return Ok(
        history.map(u => "【" + u.agent_id.text() + "】" + u.text).join("\n"),
      )
    }
    match session.judge() {
      AGREED => {
        let history = session.history()
        return Ok(
          history
          .map(u => "【" + u.agent_id.text() + "】" + u.text)
          .join("\n"),
        )
      }
      DEADLOCK =>
        return Err(
          "协同组 " +
          group_id.text() +
          " 检测到僵局（异议 " +
          session.disagreements().to_string() +
          " 次）",
        )
      DISCUSSING => continue
    }
  }
  Err(
    "协同组 " +
    group_id.text() +
    " 达到轮次上限 " +
    max_rounds.to_string() +
    " 未收敛",
  )
}

///|
/// 嵌套编组执行（FR-008）：子计划顺序执行，产出拼接。
fn Engine::execute_nested(
  self : Engine,
  events : Array[@types.EngineEvent],
  root : @types.TaskNode,
  plan : @types.CollabPlan,
) -> Result[String, String] {
  let pieces : Array[String] = []
  for sub_plan in plan.sub_plans {
    match self.execute_plan(events, root, sub_plan) {
      Ok(piece) => pieces.push(piece)
      Err(reason) => return Err(reason)
    }
  }
  Ok(pieces.join("\n"))
}

///|
/// 子任务收尾：WORKING → CONVERGED → AGGREGATE → COMPLETED
/// （状态机不允许 WORKING → COMPLETED 直迁）。
fn Engine::complete_child(
  self : Engine,
  events : Array[@types.EngineEvent],
  task_id : @types.TaskId,
) -> Unit {
  ignore(self.advance_push(events, task_id, @types.TaskStatus::CONVERGED))
  ignore(self.advance_push(events, task_id, @types.TaskStatus::AGGREGATE))
  ignore(self.advance_push(events, task_id, @types.TaskStatus::COMPLETED))
}

///|
/// 任务收尾：CONVERGED → AGGREGATE → COMPLETED + 结果聚合 + 交付留档。
fn Engine::finish_task(
  self : Engine,
  events : Array[@types.EngineEvent],
  root : @types.TaskNode,
  plan : @types.CollabPlan,
  output : String,
) -> Unit {
  ignore(self.advance_push(events, root.task_id, @types.TaskStatus::CONVERGED))
  ignore(self.advance_push(events, root.task_id, @types.TaskStatus::AGGREGATE))
  ignore(self.advance_push(events, root.task_id, @types.TaskStatus::COMPLETED))
  let aggregate = @orchestration.aggregate_results(plan.collab_type, [output])
  let recorded : Result[Unit, Error] = Ok(
    self.tasks.add_deliverable_ref(root.task_id, "聚合交付：" + aggregate),
  ) catch {
    e => Err(e)
  }
  match recorded {
    Ok(_) => ()
    Err(_) => ()
  }
  events.push(
    @types.EngineEvent::MessageShown(
      @types.MsgRole::Orchestrator,
      "任务完成：" +
      root.task_id.text() +
      " 聚合交付（" +
      @types.collab_type_symbol(plan.collab_type) +
      "）：\n" +
      aggregate,
    ),
  )
}

///|
/// 失败逐级上报（FR-011/Edge）：CONFLICT_ESCALATE → ESCALATE_TO_TOP →
/// WAIT_HUMAN + AwaitHuman 事件（人工闭环由 T019 /approve 接续）。
fn Engine::escalate_to_human(
  self : Engine,
  events : Array[@types.EngineEvent],
  root : @types.TaskNode,
  reason : String,
) -> Unit {
  self.audit_log(
    "ESCALATE",
    root.task_id.text(),
    "协同失败逐级上报：" + reason,
  )
  ignore(
    self.advance_push(
      events,
      root.task_id,
      @types.TaskStatus::CONFLICT_ESCALATE,
    ),
  )
  ignore(
    self.advance_push(events, root.task_id, @types.TaskStatus::ESCALATE_TO_TOP),
  )
  ignore(self.advance_push(events, root.task_id, @types.TaskStatus::WAIT_HUMAN))
  events.push(
    @types.EngineEvent::MessageShown(
      @types.MsgRole::Alert,
      "协同失败：" +
      reason +
      "——已逐级上报，等待人工介入（/approve <task-id> 批准，/retry <task-id> 重试）",
    ),
  )
  events.push(
    @types.EngineEvent::AwaitHuman(
      root.task_id,
      "任务 " +
      root.task_id.text() +
      " 协同失败：" +
      reason +
      "，请人工裁决",
    ),
  )
}

///|
/// Agent 在线判定（Edge 全员离线保护）：注册表可查且状态在线。
fn Engine::agent_online(self : Engine, agent_id : @types.AgentId) -> Bool {
  let found : Result[@registry.RegistryEntry, Error] = Ok(
    self.registry.find(agent_id),
  ) catch {
    e => Err(e)
  }
  match found {
    Ok(entry) => entry.summary.online is @types.OnlineStatus::Online
    Err(_) => false
  }
}
