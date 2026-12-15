///|
// T025（US-9 / FR-001 / FR-003）View：聊天主区 + 侧栏四面板 + 待人工红色提示。
//
// View 只做呈现：所有状态来自 UiModel，所有交互经 emit 回投 UiMsg。

///|
/// 侧栏单个面板（标题 + 预格式化文本）。
fn panel(title : String, lines : Array[String]) -> @html.Html {
  let body = if lines.length() == 0 {
    "（未查询：请输入 /list、/task、/group、/audit）"
  } else {
    lines.join("\n")
  }
  @html.section(class="apo-panel", [@html.h3(title), @html.pre(body)])
}

///|
/// 一条聊天消息：角色标签 + 正文，颜色由角色类决定。
fn line_view(line : UiLine) -> @html.Html {
  @html.div(class="apo-line " + role_class(line.role), [
    @html.span(class="apo-role-tag", "[" + role_label(line.role) + "]"),
    @html.text(line.text),
  ])
}

///|
/// 待人工提示条：只在 awaiting 有值时出现，红色（FR-003 告警红 + 人工兜底语义）。
fn await_banner(awaiting : String?) -> @html.Html {
  match awaiting {
    None => @html.nothing
    Some(reason) =>
      @html.div(
        class="apo-await",
        "⚠ 等待人工裁决：" +
        reason +
        "（可执行 /approve <task-id> 或 /abort <task-id>）",
      )
  }
}

///|
/// 主视图。
pub fn view(model : UiModel, emit : @cmd.Emit[UiMsg]) -> @html.Html {
  let awaiting = match model.awaiting {
    None => @html.nothing
    Some(_) => @html.span(class="apo-chip apo-chip-await", "待人工")
  }
  @html.div(class="apo-app", [
    @html.header(class="apo-head", [
      @html.h1("APO 编排台"),
      @html.span(class="apo-chip", "任务 " + model.tasks.length().to_string()),
      @html.span(class="apo-chip", "消息 " + model.lines.length().to_string()),
      awaiting,
    ]),
    await_banner(model.awaiting),
    @html.div(class="apo-body", [
      @html.div(class="apo-main", [
        @html.div(class="apo-stream", model.lines.map(line_view)),
        @html.div(class="apo-notice", model.notice),
        @html.div(class="apo-input", [
          @html.input(
            value=model.input,
            placeholder="输入任务，或 /help 查看命令",
            on_input=emit.map(s => InputChanged(s)),
          ),
          @html.button(on_click=emit(Submit), "提交"),
        ]),
      ]),
      @html.aside(class="apo-side", [
        panel("Agent 列表（在线状态）", model.panels.agents),
        panel("任务树 / 状态", model.panels.tasks),
        panel("协同组", model.panels.groups),
        panel("审计日志", model.panels.audit),
      ]),
    ]),
  ])
}
