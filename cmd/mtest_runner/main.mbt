///|
/// T095：mtest 装配入口（`moon run cmd/mtest_runner --target native`）。
///
/// 与 `moon test` 的关系：`moon test` 仍是主回归（`*_test.mbt` 的 `test` 块，
/// 由 G3/G4 守）；这里是 mtest 的独立验收通道，跑 `mtest_suite` 里注册的用例。
/// 判据只看 `summary.gate().exit_code()`——**「跑了 0 个用例」也是 BLOCK**
/// （mtest 0.1.88 的 `QualityPolicy`：空执行不是通过），这正是这一层要的语义。
///
/// `APO_MTEST_EMPTY=1` 是给 G24 的**空执行探针**：注册表留空后必须 BLOCK（退出码 1）。
/// 没有这个开关，「零用例也算通过」这件事就只能靠读代码相信，不能靠一条命令证明。

///|
fn main {
  let registry = @mtest.TestRegistry::new()
  let fixtures = @mtest.FixtureRegistry::new()
  if @env.get_env_var("APO_MTEST_EMPTY") is None {
    @mtest_suite.mtest_register(registry, fixtures)
  }
  let bus = @mtest.PluginBus::new()
  let options = @mtest.RunOptions::new().with_verbose(true)
  let summary = @mtest.run_with_plugins(registry, fixtures, bus, options)
  println(@mtest.render_summary(summary, true))
  @env.exit(summary.gate().exit_code())
}
