// T005 黑盒测试：Node 测试环境无 indexedDB —— idb_open 走 catch 降级为纯内存
// 镜像并同步回调，由此完整验证 IdbStorage 的 StoragePort 行为（含 NS 常量对齐）。
// 浏览器侧 IndexedDB 事务/游标由约 60 行 JS 胶水承担，不在单测范围（T030 端到端覆盖）。

// 测试辅助：可变标志（MoonBit 闭包不能改写捕获变量）。

///|
struct ReadyFlag {
  mut val : Bool
}

///|
test "idb_storage_memory_fallback_roundtrip" {
  let ready : ReadyFlag = { val: false, }
  @js.idb_open(() => ready.val = true)
  assert_true(ready.val)
  let s : &@types.StoragePort = @js.IdbStorage::new()
  // 空 → None / 0 / []
  assert_true(s.load(@types.NS_CONFIG, "k1") is None)
  assert_eq(s.count(@types.NS_CONFIG), 0)
  assert_eq(s.list(@types.NS_CONFIG).length(), 0)
  // save → load 往返（Json Eq 可直接比较）
  s.save(@types.NS_CONFIG, "k1", Json::string("v1"))
  s.save(@types.NS_CONFIG, "k2", Json::number(42))
  assert_eq(s.load(@types.NS_CONFIG, "k1"), Some(Json::string("v1")))
  assert_eq(s.load(@types.NS_CONFIG, "k2"), Some(Json::number(42)))
  assert_eq(s.count(@types.NS_CONFIG), 2)
  // list 全量
  let items = s.list(@types.NS_CONFIG)
  assert_eq(items.length(), 2)
  // delete 生效
  s.delete(@types.NS_CONFIG, "k1")
  assert_true(s.load(@types.NS_CONFIG, "k1") is None)
  assert_eq(s.count(@types.NS_CONFIG), 1)
  // 命名空间隔离
  s.save(@types.NS_REGISTRY, "k2", Json::string("r"))
  assert_eq(s.load(@types.NS_REGISTRY, "k2"), Some(Json::string("r")))
  assert_eq(s.count(@types.NS_REGISTRY), 1)
  assert_eq(s.count(@types.NS_CONFIG), 1)
  // 就绪回调幂等：重复 open 直接回调不再降级
  let ready2 : ReadyFlag = { val: false, }
  @js.idb_open(() => ready2.val = true)
  assert_true(ready2.val)
}

///|
test "now_ms_returns_wall_clock" {
  let t = @js.now_ms()
  // 2026 年之后的墙钟毫秒（宽松下界，防时钟回拨误报）
  assert_true(t > 1_600_000_000_000L)
}
