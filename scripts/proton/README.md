# T028 · Proton 桌面封装

把 Web 产物装进 Proton（CEF）桌面壳，**零功能分叉**：桌面窗口加载的
`index.html` + `main.js` 与 GitHub Pages 发布的是同一份文件，IndexedDB
持久化、LLM 调用、审计链全部复用 Web 端实现，不存在第二套业务代码。

## 用法

```bash
bash scripts/build_web.sh                     # 出 dist/（index.html + main.js）
bash scripts/proton/package.sh --release      # 出桌面产物：desktop-dist/apo/ + apo.zip
```

打包后启动（Windows）：

```powershell
pwsh -File scripts/proton/run_desktop.ps1 -DebugPort 9222   # 推荐：本地 LLM 可用
Start-Process desktop-dist\apo\apo.exe                      # 直接启动：规则模式，不卡死
```

验收（打包应用已在跑的前提下）：

```powershell
pwsh -File scripts/proton/desktop_smoke.ps1 -Port 9222 -Probe           # 只读：首屏/持久层/Agent 列表
pwsh -File scripts/proton/desktop_smoke.ps1 -Port 9222 -Task "…"        # 提交一条任务并轮询到落账
pwsh -File scripts/proton/desktop_smoke.ps1 -Selftest                    # 首屏判据自检（不需要壳）
pwsh -File scripts/proton/desktop_panel_probe.ps1 -Port 9222 -ShowPanels # 列出右侧四个分区
```

`desktop_smoke.ps1` 退出码：`0` 完成一次编排 / `1` 首屏判据不成立（白屏或半渲染）/ `3` 能力缺口拒绝 / `4` 超时。

**首屏判据（T079/D111）**：只读探针不再「读到页面就数 Agent」。它先判骨架——非空、顶栏「APO 编排台 / 任务 N / 消息 N」、四个分区标题齐全——过了才允许做任何读数。理由是「0 个 Agent」本身是合法读数，白屏与空配置的结论会一模一样。

**注入取证（T080/D112）**：`scripts/check_desktop_runtime.sh --inject` 会删掉右侧一个分区（默认「审计日志」），要求探针**红且原因指向那个分区**，然后重启壳确认恢复。这条会破坏页面状态，所以要求 9223 端口独占、且与 `--deep` 互斥；它不进每轮门禁，按需跑。

```bash
bash scripts/check_desktop_runtime.sh --inject
```

**产物指纹（T083/D117）**：`--release` 打包末尾会把「这一版用的是哪份源码」写进 `desktop-dist/apo/build-fingerprint.txt`（`files=` + `sha256=`）。G14 判「产物落后于源码」时先比这个 sha256——**内容判据**，不再用 mtime。原因：mtime 分不清「改了内容」与「只碰了文件」，一次「改一行→验→改回来」的负向实验会让它误判 `stale-artifact`。老产物没有指纹文件时退回 mtime，并在日志里明说「退回」。

```bash
bash scripts/check_desktop_runtime.sh            # 指纹一致 → 绿；不一致 → cond=stale-artifact
bash scripts/check_desktop_runtime.sh --selftest # 六条负向（含「只碰 mtime 不判陈旧」「内容一变就红」）
```

## 工程结构（本仓库现状）

| 文件 | 作用 |
| --- | --- |
| `desktop/app/main.mbt` | native 入口：`@proton.asset("APO 编排台", "dist/index.html")` + `single_instance` |
| `desktop/app/moon.pkg` | `supported_targets = "native"`、`pkgtype(kind: "executable")` |
| `proton.project.json` | identifier `walkzzz.apo`、backend.package `desktop/app`、frontend.dist `dist`、output `desktop-dist` |
| `scripts/proton/package.sh` | 三档：暂存 / `--build` / `--release`；先 `build_web.sh` + `check_pages_bundle.sh` + `doctor`，`--release` 末尾写产物指纹 |
| `scripts/proton/source_fingerprint.sh` | 源码指纹算法（`dist shell desktop/app core` 下 `*.mbt`/`*.js` 的排序 sha256）；打包与门禁共用这一份 |
| `scripts/proton/run_desktop.ps1` | 启动器，默认带 LNA 开关（见下） |
| `scripts/proton/desktop_smoke.ps1` | CDP 驱动的桌面端冒烟验收（含首屏判据与 `-Selftest`） |
| `scripts/proton/desktop_panel_probe.ps1` | 分区注入取证：删掉一个 `section.apo-panel`，用来验首屏判据在真壳上会红 |

`dist/`、`desktop-dist/` 均已在 `.gitignore` 中：都是可重生成的产物。

## 工具链

```bash
moon install moonbit-community/proton_cli@0.11.5
proton_cli setup      # 准备运行时 + CEF 子进程（首次 doctor 报 cef_process 缺失就是缺这一步）
proton_cli doctor     # 期望：0 errors, 0 warnings, 4 passed
```

## 三条实测踩坑（都已在代码里处理，别再踩）

1. **入口必须是 `dist/index.html`，不是 `desktop/assets/…`**
   `proton_cli package` 把 `frontend.dist` 整目录复制到 `Resources/dist/`；dev 下资源根是工程根目录（也有 `dist/`）。
   两处同一相对路径，所以入口写 `dist/index.html`、脚本写 `./main.js` 即可，无需 staging 目录。

2. **必须 `single_instance`，否则桌面端「刷新能恢复、重启就清空」**
   Proton 只在应用拥有单实例路由时，才把浏览器数据目录指到 `<UserData>/browser`
   （`resolve_browser_data_dir` 的 `instance_identifier is Some` 守卫）；多实例运行时给的是
   原生临时 profile。症状极具迷惑性：页面 reload 能恢复，进程重开恢复成「注册表 0 项｜审计链 1 条」。

3. **CEF 的 Local Network Access 会让 loopback 请求永久悬停**
   页面源是 `https://proton.localhost`，请求目标是 `http://localhost:11434`。Chromium 会拦这类
   「非 loopback 页面 → loopback」的请求：带 UI 的浏览器弹授权框，CEF 里没人能点确认 → 请求永久
   悬停；引擎侧是**同步 XHR**，于是整个渲染进程卡死（CDP 都读不到 DOM，`/api/ps` 却是空的）。
   处置两条：
   - `run_desktop.ps1` 带 `--disable-features=LocalNetworkAccessChecks`，本地 LLM 语义路由可用
     （实测同一条 fetch：悬停 → `200 / 312ms`）；
   - `shell/js` 在启动时异步探一次端点（3s 超时），探测判不可达时同步调用直接失败降级，
     所以**直接双击 apo.exe 不会卡死**，只是走规则模式。

## 为什么桌面端不做单独构建

一旦桌面版另编一份前端，就会出现「Pages 上是新版、桌面还是旧版」的双真值源，
缺陷定位成本翻倍。这里的选择是：**构建产物只有一份，桌面壳只提供窗口与本地资源加载**。

## 已知边界

- 桌面端 LLM 依赖上面的 Chromium 开关；仓库内无法用配置替代。根治方案是把
  `@llm.HttpTransport` 换成原生 HTTP（异步适配器），记在 `TESTING.md §8`。
- `--remote-debugging-port` 是验收手段，不是生产启动方式。
- GUI 无法在 CI 里无人值守执行，`trace_matrix.sh` 对 FR-027 / SC-009 保留白名单，
  理由写明为「缺可自动化断言的 GUI 取证」。
