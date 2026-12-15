///|
// T017 查询/任务操作命令（US-3，FR-014）：
//   /task（任务树+状态机态）、/collab（协同拓扑与方案）、
//   /group（协同组成员/策略/收敛状态）、/abort（中止+子树+组解散）、
//   /retry（失败任务以原请求重入规划——新任务受理执行链）。

///|
/// 任务状态机态中文文案（13 态，TaskStatus 无 Show）。
fn status_text(status : @types.TaskStatus) -> String {
  match status {
    INIT => "初始化"
    PLANNING => "规划中"
    CREATE_GROUP => "建组中"
    WORKING => "执行中"
    CONVERGED => "已收敛"
    AGGREGATE => "聚合中"
    COMPLETED => "已完成"
    CONFLICT_ESCALATE => "冲突升级"
    ESCALATE_TO_TOP => "逐级上报"
    WAIT_HUMAN => "等待人工"
    HUMAN_RESOLVED => "人工已决"
    ABORTED => "已中止"
    AUDIT_PERSIST => "审计存证"
  }
}

///|
/// 发言策略文案。
fn policy_text(policy : @types.SpeakingPolicy) -> String {
  match policy {
    Auto => "自动发言"
    RoundRobin => "轮流发言"
  }
}

///|
/// 收敛状态文案。
fn converge_text(status : @types.ConvergeStatus) -> String {
  match status {
    DISCUSSING => "讨论中"
    AGREED => "已收敛"
    DEADLOCK => "僵局"
  }
}

///|
/// 拓扑类型名（展示用）。
fn collab_type_name(t : @types.CollabType) -> String {
  match t {
    Pipeline => "流水线"
    LeaderSlave => "主从"
    FreeDiscuss => "自由研讨"
    NestedGroup => "嵌套编组"
  }
}

///|
/// 任务是否已挂载协同方案。
fn has_plan(node : @types.TaskNode) -> Bool {
  match node.plan {
    Some(_) => true
    None => false
  }
}

///|
/// 终态判定（不可再变更）。
fn is_terminal(status : @types.TaskStatus) -> Bool {
  match status {
    COMPLETED | ABORTED | AUDIT_PERSIST => true
    _ => false
  }
}

///|
/// 可重试状态判定（/retry 仅接受失败/等待态）。
fn is_retryable(status : @types.TaskStatus) -> Bool {
  match status {
    ABORTED | WAIT_HUMAN | ESCALATE_TO_TOP | CONFLICT_ESCALATE => true
    _ => false
  }
}

///|
/// 任务树递归渲染：「请求」（task-id）[状态机态]（组 g-N）+ 缩进子树。
fn Engine::render_task_tree(
  self : Engine,
  lines : Array[String],
  node : @types.TaskNode,
  depth : Int32,
) -> Unit {
  let mut indent = ""
  for _ in 0..<depth {
    indent = indent + "  "
  }
  let mut line = indent +
    "「" +
    node.request +
    "」（" +
    node.task_id.text() +
    "）[" +
    status_text(node.status) +
    "]"
  match node.group_id {
    Some(g) => line = line + "（组 " + g.text() + "）"
    None => ()
  }
  lines.push(line)
  for child in self.tasks.children_of(node.task_id) {
    self.render_task_tree(lines, child, depth + 1)
  }
}

///|
/// /task [task-id]：无参 → 根任务树；带参 → 任务详情。
fn Engine::cmd_task(
  self : Engine,
  id : @types.TaskId?,
) -> Array[@types.EngineEvent] {
  match id {
    None => {
      let roots = self.tasks.all().filter(n => n.parent_id is None)
      if roots.is_empty() {
        return [
          @types.EngineEvent::MessageShown(
            @types.MsgRole::System,
            "暂无任务：直接输入任务文本提交任务，或 /help 查看命令表",
          ),
        ]
      }
      let lines : Array[String] = []
      for root in roots {
        self.render_task_tree(lines, root, 0)
      }
      [
        @types.EngineEvent::MessageShown(
          @types.MsgRole::System,
          "任务列表（" +
          roots.length().to_string() +
          " 个根任务）：\n" +
          lines.join("\n"),
        ),
      ]
    }
    Some(task_id) => {
      let found : Result[@types.TaskNode, Error] = Ok(self.tasks.find(task_id)) catch {
        e => Err(e)
      }
      match found {
        Err(_) =>
          [
            @types.EngineEvent::MessageShown(
              @types.MsgRole::Alert,
              "任务不存在：" +
              task_id.text() +
              "（/task 查看任务树）",
            ),
          ]
        Ok(node) => {
          let mut detail = "「" +
            node.request +
            "」[" +
            status_text(node.status) +
            "]（任务 " +
            node.task_id.text() +
            "）"
          match node.parent_id {
            Some(p) => detail = detail + "｜父任务 " + p.text()
            None => ()
          }
          match node.group_id {
            Some(g) => detail = detail + "｜协同组 " + g.text()
            None => ()
          }
          detail = detail +
            "\n决策链：" +
            (if node.decision_refs.is_empty() {
              "暂无"
            } else {
              node.decision_refs.join("；")
            }) +
            "\n交付物：" +
            (if node.deliverable_refs.is_empty() {
              "暂无"
            } else {
              node.deliverable_refs.join("；")
            })
          let lines : Array[String] = []
          self.render_task_tree(lines, node, 0)
          detail = detail + "\n任务树：\n" + lines.join("\n")
          [@types.EngineEvent::MessageShown(@types.MsgRole::System, detail)]
        }
      }
    }
  }
}

///|
/// 协同方案递归渲染（拓扑+符号+参与+主控+策略参数+子计划）。
fn plan_detail(
  lines : Array[String],
  plan : @types.CollabPlan,
  depth : Int32,
) -> Unit {
  let mut indent = ""
  for _ in 0..<depth {
    indent = indent + "  "
  }
  lines.push(
    indent +
    "拓扑 " +
    collab_type_name(plan.collab_type) +
    "（" +
    @types.collab_type_symbol(plan.collab_type) +
    "）｜参与 " +
    plan.participants.map(a => a.text()).join(","),
  )
  match plan.leader {
    Some(l) => lines.push(indent + "主控 " + l.text())
    None => ()
  }
  lines.push(
    indent +
    "发言策略 " +
    policy_text(plan.speaking_policy) +
    "｜最多 " +
    plan.max_rounds.to_string() +
    " 轮｜超时 " +
    plan.timeout_ms.to_string() +
    "ms｜分歧阈值 " +
    plan.disagreement_threshold.to_string(),
  )
  for sub in plan.sub_plans {
    plan_detail(lines, sub, depth + 1)
  }
}

///|
/// /collab [task-id]：无参 → 全部协同方案概览；带参 → 方案详情。
fn Engine::cmd_collab(
  self : Engine,
  id : @types.TaskId?,
) -> Array[@types.EngineEvent] {
  match id {
    None => {
      let planned = self.tasks.all().filter(n => has_plan(n))
      if planned.is_empty() {
        return [
          @types.EngineEvent::MessageShown(
            @types.MsgRole::System,
            "暂无协同方案：提交任务文本后由编排器生成（/collab <task-id> 查看详情）",
          ),
        ]
      }
      let lines = planned.map(n => {
        match n.plan {
          Some(p) =>
            "任务 " +
            n.task_id.text() +
            "：拓扑 " +
            collab_type_name(p.collab_type) +
            "（" +
            @types.collab_type_symbol(p.collab_type) +
            "）｜参与 " +
            p.participants.map(a => a.text()).join(",")
          None => "任务 " + n.task_id.text() + "：无方案"
        }
      })
      [
        @types.EngineEvent::MessageShown(
          @types.MsgRole::System,
          "协同方案（" +
          planned.length().to_string() +
          "）：\n" +
          lines.join("\n"),
        ),
      ]
    }
    Some(task_id) => {
      let found : Result[@types.TaskNode, Error] = Ok(self.tasks.find(task_id)) catch {
        e => Err(e)
      }
      match found {
        Err(_) =>
          [
            @types.EngineEvent::MessageShown(
              @types.MsgRole::Alert,
              "任务不存在：" +
              task_id.text() +
              "（/task 查看任务树）",
            ),
          ]
        Ok(node) =>
          match node.plan {
            None =>
              [
                @types.EngineEvent::MessageShown(
                  @types.MsgRole::System,
                  "任务 " +
                  task_id.text() +
                  " 尚无协同方案（提交任务文本触发编排）",
                ),
              ]
            Some(plan) => {
              let lines : Array[String] = []
              plan_detail(lines, plan, 0)
              [
                @types.EngineEvent::MessageShown(
                  @types.MsgRole::System,
                  "任务 " +
                  task_id.text() +
                  " 协同方案：\n" +
                  lines.join("\n"),
                ),
              ]
            }
          }
      }
    }
  }
}

///|
/// /group [group-id]：无参 → 全部协同组概览；带参 → 组详情（成员/策略/
/// 轮次/收敛/异议/最近发言）。
fn Engine::cmd_group(
  self : Engine,
  id : @types.GroupId?,
) -> Array[@types.EngineEvent] {
  match id {
    None => {
      if self.groups.is_empty() {
        return [
          @types.EngineEvent::MessageShown(
            @types.MsgRole::System,
            "当前无进行中的协同组（研讨拓扑任务执行时建立协同组）",
          ),
        ]
      }
      let lines : Array[String] = []
      self.groups.each(fn(gid, session) {
        lines.push(
          gid +
          "：成员 " +
          session.members.map(a => a.text()).join(",") +
          "｜第 " +
          session.round().to_string() +
          " 轮｜" +
          converge_text(session.judge()) +
          "｜异议 " +
          session.disagreements().to_string(),
        )
      })
      [
        @types.EngineEvent::MessageShown(
          @types.MsgRole::System,
          "协同组（" +
          lines.length().to_string() +
          "）：\n" +
          lines.join("\n"),
        ),
      ]
    }
    Some(group_id) =>
      match self.groups.get(group_id.text()) {
        None =>
          [
            @types.EngineEvent::MessageShown(
              @types.MsgRole::Alert,
              "协同组不存在或已解散：" + group_id.text(),
            ),
          ]
        Some(session) => {
          let history = session.history()
          let total = history.length()
          let spoken_text = if total == 0 {
            "发言记录：暂无"
          } else {
            let start = if total > 5 { total - 5 } else { 0 }
            let spoken : Array[String] = []
            for i in start..<total {
              let u = history[i]
              spoken.push(
                "【" +
                u.agent_id.text() +
                "】" +
                u.text +
                "（第 " +
                u.round.to_string() +
                " 轮）",
              )
            }
            "发言记录（最近 " +
            spoken.length().to_string() +
            " 条）：\n" +
            spoken.join("\n")
          }
          [
            @types.EngineEvent::MessageShown(
              @types.MsgRole::System,
              "协同组 " +
              group_id.text() +
              "：成员 " +
              session.members.map(a => a.text()).join(",") +
              "｜策略 " +
              policy_text(session.speaking_policy) +
              "｜第 " +
              session.round().to_string() +
              " 轮｜" +
              converge_text(session.judge()) +
              "｜异议 " +
              session.disagreements().to_string() +
              "\n" +
              spoken_text,
            ),
          ]
        }
      }
  }
}

///|
/// 递归中止子树（跳过终态节点）。
fn Engine::abort_subtree(
  self : Engine,
  events : Array[@types.EngineEvent],
  task_id : @types.TaskId,
) -> Unit {
  for child in self.tasks.children_of(task_id) {
    if !is_terminal(child.status) {
      ignore(
        self.advance_push(events, child.task_id, @types.TaskStatus::ABORTED),
      )
    }
    self.abort_subtree(events, child.task_id)
  }
}

///|
/// /abort <task-id>：中止根任务 + 子树 + 解散关联协同组；
/// 终态任务拒绝（Edge：中止已结束任务）。
fn Engine::cmd_abort(
  self : Engine,
  id : @types.TaskId,
) -> Array[@types.EngineEvent] {
  let found : Result[@types.TaskNode, Error] = Ok(self.tasks.find(id)) catch {
    e => Err(e)
  }
  match found {
    Err(_) =>
      [
        @types.EngineEvent::MessageShown(
          @types.MsgRole::Alert,
          "任务不存在：" + id.text() + "（/task 查看任务树）",
        ),
      ]
    Ok(node) => {
      if is_terminal(node.status) {
        return [
          @types.EngineEvent::MessageShown(
            @types.MsgRole::Alert,
            "任务已结束：" +
            id.text() +
            "（" +
            status_text(node.status) +
            "），无法中止",
          ),
        ]
      }
      let events : Array[@types.EngineEvent] = []
      ignore(self.advance_push(events, id, @types.TaskStatus::ABORTED))
      self.audit_log(
        "TASK_ABORT",
        id.text(),
        "人工中止任务：" + node.request,
      )
      self.abort_subtree(events, id)
      match node.group_id {
        Some(g) =>
          if self.groups.contains(g.text()) {
            ignore(self.groups.remove(g.text()))
            events.push(
              @types.EngineEvent::MessageShown(
                @types.MsgRole::System,
                "协同组 " + g.text() + " 已解散",
              ),
            )
          }
        None => ()
      }
      events.push(
        @types.EngineEvent::MessageShown(
          @types.MsgRole::System,
          "任务已中止：" + id.text(),
        ),
      )
      events
    }
  }
}

///|
/// /retry <task-id>：失败/等待态任务以原请求重新提交（新根任务走完整
/// 受理→执行链）；不可重试状态拒绝。
fn Engine::cmd_retry(
  self : Engine,
  id : @types.TaskId,
) -> Array[@types.EngineEvent] {
  let found : Result[@types.TaskNode, Error] = Ok(self.tasks.find(id)) catch {
    e => Err(e)
  }
  match found {
    Err(_) =>
      [
        @types.EngineEvent::MessageShown(
          @types.MsgRole::Alert,
          "任务不存在：" + id.text() + "（/task 查看任务树）",
        ),
      ]
    Ok(node) => {
      if !is_retryable(node.status) {
        return [
          @types.EngineEvent::MessageShown(
            @types.MsgRole::Alert,
            "任务不可重试：" +
            id.text() +
            "（状态 " +
            status_text(node.status) +
            "，仅已中止/等待人工/上报中/冲突升级状态可重试）",
          ),
        ]
      }
      let events : Array[@types.EngineEvent] = [
        @types.EngineEvent::MessageShown(
          @types.MsgRole::System,
          "任务重试：" +
          id.text() +
          "——以原请求重新提交（新任务）",
        ),
      ]
      self.audit_log(
        "TASK_RETRY",
        id.text(),
        "人工重试任务：" + node.request,
      )
      let more = self.run_task_text(node.request)
      for event in more {
        events.push(event)
      }
      events
    }
  }
}
