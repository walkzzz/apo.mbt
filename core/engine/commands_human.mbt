///|
/// T019 人工操作闭环（FR-017，US4）：
/// /approve 批准复执、/escalate 强制升级、/humanjoin 会话插话；
/// 人工操作以带签名报文落痕（验签通过才生效，FR-020 可追溯）；
/// 高风险操作未审批不执行（受理即挂起，/approve 后才驱动执行）。

///|
/// 高风险标记（规则式）：任务文本含「高风险」→ 强制人工审批点（LLM 细化由 T023 接入）。
fn is_high_risk(text : String) -> Bool {
  text.contains("高风险")
}

///|
/// 人工操作签名种子（确定性派生，测试与 T020 审计链可复现验签）。
fn human_seed() -> Bytes {
  @crypto.sha256(b"apo:human:op-key")
}

///|
/// 构造并签名一条人工操作报文（发送者=human，序列号自增）。
fn Engine::signed_human_op(
  self : Engine,
  msg_type : @types.MsgType,
  group_id : @types.GroupId,
  task_id : @types.TaskId,
  payload : String,
) -> @messaging.Message {
  let seq = self.human_seq
  self.human_seq = seq + 1L
  let unsigned = @messaging.new_message(
    msg_id=@types.MsgId("human-" + seq.to_string()),
    task_id~,
    session_id=@types.SessionId("s-human"),
    group_id~,
    sender_id=@types.AgentId("human"),
    sender_identity_code="G185-HUMAN",
    receiver=@types.AgentId("a-orchestrator"),
    role=@types.MsgRole::Human,
    msg_type~,
    collab_type=@types.CollabType::FreeDiscuss,
    converge_status=@types.ConvergeStatus::DISCUSSING,
    timestamp_ms=self.now_ms,
    seq~,
    payload~,
    session_nonce=HUMAN_SESSION_NONCE,
  )
  @messaging.sign_message(self.op_suite, human_seed(), unsigned)
}

///|
/// 准入 + 留痕人工操作（FR-020/FR-022/SC-006）：
/// 走消息准入链（套件策略 → 凭据状态 → 验签/防重放），通过才存档并写审计；
/// 失败按原因上屏拒绝。此前只做验签——签名正确但 seq 重复的报文（重放）
/// 会被当成有效人工指令执行，这是「函数能工作、路径无防护」的典型缺口。
fn Engine::record_human_op(
  self : Engine,
  events : Array[@types.EngineEvent],
  message : @messaging.Message,
) -> Bool {
  // 验签用公钥由人工操作种子派生（FR-020 接收先验签）
  let public_key = self.op_suite.public_key(human_seed())
  let risk = human_op_risk(message.msg_type)
  match self.admit_message(self.op_suite, public_key, risk, message) {
    Ok(_) => {
      self.human_ops.push(message)
      self.audit_log(
        "HUMAN_OP",
        "human",
        human_op_label(message) + "：" + message.payload,
      )
      events.push(@types.EngineEvent::AuditAppended)
      true
    }
    Err(reject) => {
      let reason = reject.text()
      self.audit_log(
        "ADMISSION_REJECT",
        "human",
        "人工操作准入拒绝：" +
        message.msg_id.text() +
        "｜原因：" +
        reason,
      )
      events.push(
        @types.EngineEvent::MessageShown(
          @types.MsgRole::Alert,
          "人工操作准入拒绝（" +
          reason +
          "），已拒绝：" +
          message.msg_id.text(),
        ),
      )
      false
    }
  }
}

///|
/// 人工操作类型文案（审计链留痕内容前缀）。
fn human_op_label(message : @messaging.Message) -> String {
  match message.msg_type {
    HUMAN_APPROVE => "人工批准"
    ESCALATE => "人工强制升级"
    GROUP_CHAT => "人工插话"
    _ => "人工操作"
  }
}

///|
/// 人工操作签名报文留痕（/approve、/escalate、/humanjoin；T020 并入审计链）。
pub fn Engine::human_operations(self : Engine) -> Array[@messaging.Message] {
  self.human_ops
}

///|
/// 任务归属协同组（无则占位组，仅用于报文路由字段）。
fn group_of_node(node : @types.TaskNode) -> @types.GroupId {
  match node.group_id {
    Some(gid) => gid
    None => @types.GroupId("g-none")
  }
}

///|
/// 反查协同组归属任务（人工插话报文的 task_id 路由字段；无则占位）。
fn Engine::task_of_group(
  self : Engine,
  group_id : @types.GroupId,
) -> @types.TaskId {
  let mut found : @types.TaskId? = None
  for node in self.tasks.all() {
    if found is None &&
      node.group_id is Some(gid) &&
      gid.text() == group_id.text() {
      found = Some(node.task_id)
    }
  }
  match found {
    Some(task_id) => task_id
    None => @types.TaskId("t-none")
  }
}

///|
/// 高风险受理挂起（FR-013/Edge）：挂方案 → PLANNING → CREATE_GROUP →
/// WORKING → 直接上报链到 WAIT_HUMAN——未获 /approve 批准不执行任何动作。
fn Engine::attach_and_hold(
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
  // 直接上报链到 WAIT_HUMAN（高风险属 requires_direct_human 触发，不逐级走组内升级）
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
  self.audit_log(
    "HUMAN_REQUEST",
    root.task_id.text(),
    "高风险挂起：未获人工批准不执行（/approve 后执行）",
  )
  let request = @orchestration.human_request_message(
    root.task_id,
    @orchestration.EscalationTrigger::HighRiskNeedsApproval,
    "高风险操作未获人工批准不执行",
  )
  events.push(@types.EngineEvent::MessageShown(@types.MsgRole::Alert, request))
  events.push(
    @types.EngineEvent::AwaitHuman(
      root.task_id,
      request + "（/approve " + root.task_id.text() + " 批准后执行）",
    ),
  )
}

///|
/// 人工裁决后复执：HUMAN_RESOLVED → WORKING → 重跑方案；
/// 成功 → finish_task；再失败 → 再次逐级上报回 WAIT_HUMAN（人工驱动闭环）。
fn Engine::resume_after_human(
  self : Engine,
  events : Array[@types.EngineEvent],
  root : @types.TaskNode,
) -> Unit {
  ignore(self.advance_push(events, root.task_id, @types.TaskStatus::WORKING))
  match root.plan {
    Some(plan) => {
      let executed : Result[String, String] = self.execute_plan(
        events, root, plan,
      )
      match executed {
        Ok(output) => self.finish_task(events, root, plan, output)
        Err(reason) => self.escalate_to_human(events, root, reason)
      }
    }
    None =>
      // 受理必挂方案（不应发生）：保守上报
      self.escalate_to_human(
        events, root, "编排器无法确定方案（NoPlanAvailable）",
      )
  }
}

///|
/// /approve <task-id>（FR-011/US4）：仅 WAIT_HUMAN 可审批；
/// 签名报文落痕 → HUMAN_RESOLVED → 紫色人工消息 → 复执（resume_after_human）。
fn Engine::cmd_approve(
  self : Engine,
  task_id : @types.TaskId,
) -> Array[@types.EngineEvent] {
  let events : Array[@types.EngineEvent] = []
  let found : Result[@types.TaskNode, Error] = Ok(self.tasks.find(task_id)) catch {
    e => Err(e)
  }
  match found {
    Err(_) =>
      events.push(
        @types.EngineEvent::MessageShown(
          @types.MsgRole::Alert,
          "任务不存在：" + task_id.text(),
        ),
      )
    Ok(node) =>
      if !(node.status is @types.TaskStatus::WAIT_HUMAN) {
        events.push(
          @types.EngineEvent::MessageShown(
            @types.MsgRole::Alert,
            "任务无需审批：" +
            task_id.text() +
            "（当前状态 " +
            status_text(node.status) +
            "，仅等待人工状态可审批）",
          ),
        )
      } else {
        let decision = @orchestration.human_approve_message(
          task_id, "批准，继续执行",
        )
        let op = self.signed_human_op(
          @types.MsgType::HUMAN_APPROVE,
          group_of_node(node),
          task_id,
          decision,
        )
        if self.record_human_op(events, op) {
          ignore(
            self.advance_push(
              events,
              task_id,
              @types.TaskStatus::HUMAN_RESOLVED,
            ),
          )
          events.push(
            @types.EngineEvent::MessageShown(
              @types.MsgRole::Human,
              "【人工】" + decision,
            ),
          )
          self.resume_after_human(events, node)
        }
      }
  }
  events
}

///|
/// /escalate <task-id>（FR-011/US4）：强制升级到人工——
/// 不存在/已结束拒绝；已在等待人工提示无需升级；其余走签名落痕 + 上报链。
fn Engine::cmd_escalate(
  self : Engine,
  task_id : @types.TaskId,
) -> Array[@types.EngineEvent] {
  let events : Array[@types.EngineEvent] = []
  let found : Result[@types.TaskNode, Error] = Ok(self.tasks.find(task_id)) catch {
    e => Err(e)
  }
  match found {
    Err(_) =>
      events.push(
        @types.EngineEvent::MessageShown(
          @types.MsgRole::Alert,
          "任务不存在：" + task_id.text(),
        ),
      )
    Ok(node) =>
      if is_terminal(node.status) {
        events.push(
          @types.EngineEvent::MessageShown(
            @types.MsgRole::Alert,
            "任务已结束：" +
            task_id.text() +
            "（" +
            status_text(node.status) +
            "），无法强制升级",
          ),
        )
      } else if node.status is @types.TaskStatus::WAIT_HUMAN {
        events.push(
          @types.EngineEvent::MessageShown(
            @types.MsgRole::System,
            "任务 " +
            task_id.text() +
            " 已在等待人工：无需强制升级（/approve " +
            task_id.text() +
            " 批准后继续）",
          ),
        )
      } else {
        let op = self.signed_human_op(
          @types.MsgType::ESCALATE,
          group_of_node(node),
          task_id,
          "强制升级：任务 " +
          task_id.text() +
          "（" +
          status_text(node.status) +
          "）",
        )
        if self.record_human_op(events, op) {
          events.push(
            @types.EngineEvent::MessageShown(
              @types.MsgRole::Alert,
              "ESCALATE：人工强制升级——任务 " +
              task_id.text() +
              "（" +
              status_text(node.status) +
              "）",
            ),
          )
          self.escalate_to_human(
            events, node, "人工强制升级（/escalate）",
          )
        }
      }
  }
  events
}

///|
/// /humanjoin [group-id]（FR-012/US4）：人工加入协同组插话——
/// 指定组不存在告警；缺省取最早建立的进行中协同组；
/// 插话以带签名报文落痕 + 紫色人工消息入聊天流（会话发言权由成员校验保护，
/// 人工不抢占 Agent 发言序，仅插话聚焦分歧）。
fn Engine::cmd_humanjoin(
  self : Engine,
  group_id : @types.GroupId?,
) -> Array[@types.EngineEvent] {
  let events : Array[@types.EngineEvent] = []
  let resolved : @types.GroupId? = match group_id {
    Some(gid) =>
      if self.groups.contains(gid.text()) {
        Some(gid)
      } else {
        events.push(
          @types.EngineEvent::MessageShown(
            @types.MsgRole::Alert,
            "协同组不存在或已解散：" + gid.text(),
          ),
        )
        None
      }
    None => {
      // 缺省：取最早建立的进行中协同组
      let mut first : String? = None
      self.groups.each((key, _session) => if first is None { first = Some(key) })
      match first {
        Some(key) => Some(@types.GroupId(key))
        None => {
          events.push(
            @types.EngineEvent::MessageShown(
              @types.MsgRole::Alert,
              "当前无进行中的协同组：先提交研讨任务建立协同组，或 /humanjoin <group-id> 指定组",
            ),
          )
          None
        }
      }
    }
  }
  match resolved {
    None => ()
    Some(gid) => {
      let payload = "已加入协同组 " +
        gid.text() +
        "，插话：请聚焦关键分歧，尽快对齐收敛"
      let task_id = self.task_of_group(gid)
      let op = self.signed_human_op(
        @types.MsgType::GROUP_CHAT,
        gid,
        task_id,
        payload,
      )
      if self.record_human_op(events, op) {
        events.push(
          @types.EngineEvent::MessageShown(
            @types.MsgRole::Human,
            "【人工】" + payload,
          ),
        )
      }
    }
  }
  events
}
