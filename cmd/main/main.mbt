///|
// T026 入口：等存储镜像就绪后装配并挂载，避免「空镜像被当成真实状态」。

///|
fn main {
  @js.idb_open(fn() { @app.mount("app") })
}
