# walkzzz/apo-desktop

APO 编排台的桌面壳（Proton / CEF，native）。

这是 `walkzzz/apo` 的**独立子模块**，只做一件事：开一个窗口，加载
`scripts/build_web.sh` 产出的同一份 `dist/index.html` + `main.js`。业务逻辑（引擎、
审计链、IndexedDB 持久化、LLM 调用）全部在主模块里，这里没有第二套实现。

## 为什么单独一个模块

主模块的 native 目标在 CI 上跑不起来，根因是 `moonbit-community/proton`：

- 它的后端要 CEF 头文件（`include/capi/cef_browser_capi.h`）；
- 它的 `build.mbtx` prebuild 要 `pkg-config gtk+-3.0` 与 `x11`。

而依赖是**模块级**的：只要 proton 写在主模块的 `moon.mod` 里，任何含 native 目标的
`moon check` / `moon test` 都会触发它，按包 `-p` 排除也没用。拆成子模块后，主模块的
依赖图里没有 proton，CI 的 native 检查与测试可以跑全量。

## 构建

```sh
# 先产出前端（仓库根）
bash scripts/build_web.sh

# 再编桌面壳
cd desktop
moon update          # 首次：拉 proton 到 desktop/.mooncakes（已 gitignore）
moon build --target native
moon run app --target native
```

打包走 `scripts/proton/package.sh`（在仓库根执行，`proton.project.json` 的
`backend.path` 指向 `desktop`）。

## 边界

- 桌面壳不参与主模块的 CI 测试面：CEF / gtk 在 runner 上不存在。
- `desktop-dist/` 的产物由本机生成，进 `.gitignore`；可重建性由
  `proton.project.json` 与 `scripts/proton/desktop_smoke.ps1` 保证。
