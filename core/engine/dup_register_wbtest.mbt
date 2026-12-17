///|
// T071 白盒：补充说明只在重复注册时给出。
// 黑盒造不出「非重复」的 RegistryError——`/register` 参数不足走的是用法告警，
// 不进入 cmd_register 的 Err 分支，因此「不加字」这一半必须白盒验。

///|
test "duplicate_register_hint_only_attaches_to_duplicates" {
  let dup : Error = @types.RegistryError::DuplicateRegistration("a-1")
  assert_true(
    duplicate_register_hint(dup).contains("先 /unload 再 /register"),
  )
  assert_true(duplicate_register_hint(dup).contains("不会刷新状态"))
  let not_found : Error = @types.RegistryError::AgentNotFound("a-1")
  assert_eq(duplicate_register_hint(not_found), "")
  let sign : Error = @types.RegistryError::SignFailure("boom")
  assert_eq(duplicate_register_hint(sign), "")
}
