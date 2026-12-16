// APO 桌面壳（Proton / CEF，native）——**独立模块**。
//
// 为什么单独一个模块（T049）：
// 主模块 `walkzzz/apo` 的 native 目标在 CI 上永远跑不起来，根因是 proton 的
// `build.mbtx` prebuild 要 `pkg-config gtk+-3.0 x11` 且后端要 CEF 头文件；
// 而 proton 是**整个模块级**的依赖，只要它在主模块的 `moon.mod` 里，
// 任何含 native 目标的 `moon check` / `moon test` 都会触发它——按包 `-p` 排除也没用。
// 把这个壳拆成独立模块后，主模块的依赖图里不再有 proton，
// CI 的 native 检查与测试因此可以跑真正的全量，而不是「排除桌面壳的子集」。
//
// 代价（写清楚，别让下一个人以为是免费的）：
// - 桌面壳要用自己的依赖缓存（`desktop/.mooncakes`，已 gitignore），首次构建要 `moon update`；
// - 打包命令要在 `desktop/` 目录下跑（`proton.project.json` 的 backend.path 改为 `desktop`）；
// - `scripts/ci_test_targets.sh` 里「排除 desktop/app」的那套逻辑可以退休。

name = "walkzzz/apo-desktop"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://github.com/walkzzz/apo.mbt"

license = "Apache-2.0"

keywords = [ "agent", "orchestration", "desktop", "proton" ]

description = "APO desktop shell: Proton/CEF window that loads the same dist/index.html produced by scripts/build_web.sh. Kept in its own module so the core module's native target does not require CEF/gtk."

preferred_target = "native"

import {
  "moonbit-community/proton@0.11.5",
}
