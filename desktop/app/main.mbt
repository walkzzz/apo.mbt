///|
/// T028 · APO 桌面入口（Proton / CEF，native）。
///
/// 设计取舍：这里**只有窗口与资源加载**，没有第二套业务逻辑。
/// 窗口加载的是 `scripts/build_web.sh` 产出的同一份 `index.html` + `main.js`
///（Pages 发布的是同一份文件），IndexedDB 持久化、LLM 调用、审计链全部复用 Web 实现。
///
/// 为什么用 `asset(...)` 而不是 `file(...)`：
/// - `file` 用 `file://` 源，Chromium 对 `file://` 源的 IndexedDB 有限制，SC-007 恢复路径会残；
/// - `asset` 走 Proton 的 `https://proton.localhost/` 自定义源 + 资源目录做 base，
///   相对引用的 `./main.js` 能正常取到，且拿到的是可用的安全源。
///
/// 为什么路径是 `dist/index.html`：`proton_cli package` 会把前端产物整目录复制到
/// `Resources/dist/`，dev 下资源根是工程根目录（也有 `dist/`）——两处同一相对路径，
/// 因此不需要额外的 staging 目录，也不会出现「桌面和 Pages 两份前端」。
///
/// 为什么必须 `single_instance()`：Proton 只在应用自己拥有单实例路由时，才把浏览器
/// 数据目录指到 `<UserData>/browser`（见 `resolve_browser_data_dir`）；多实例运行时
/// 拿到的是原生临时 profile，表现为「页面刷新能恢复、进程重开就清空」，SC-007 会残。
async fn main {
  let config = @proton.load_config()
  let app = @proton.asset(
      "APO 编排台",
      "dist/index.html",
      width=1280,
      height=900,
    )
    ..config(config)
    ..debug(enabled=false)
  app.single_instance(enabled=true)
  app.run_or_abort()
}
