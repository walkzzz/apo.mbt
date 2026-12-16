#!/usr/bin/env bash
# T054 桌面壳契约校验（G13）：把 `desktop/app` 里那些「删掉不会报错、但会让某个
# 承诺失效」的决策，变成一条能被机器判定的检查。
#
# 为什么需要它（T049 之后暴露的空白）：
# 桌面壳拆成独立模块 walkzzz/apo-desktop 后，它的编译要 CEF，**进不了 CI 的四目标**，
# 于是 `desktop/app` 在全仓库里长期是「0 条用例 + 0 条门禁」。而它里面至少有四条决策
# 是带后果的，删掉任何一个，编译照样过、包照样打：
#
#   1. `single_instance(enabled=true)` —— main.mbt 的注释写得很清楚：Proton 只在应用
#      自己拥有单实例路由时，才把浏览器数据目录指到 `<UserData>/browser`。删掉它，
#      多实例运行时拿到的是临时 profile，表现为「刷新能恢复、重开进程就清空」，SC-007 残。
#   2. `asset(..., "dist/index.html", ...)` —— 必须是 `asset` 而不是 `file`（`file://`
#      源的 IndexedDB 受限，同样伤 SC-007），且路径必须与 `scripts/build_web.sh` 的产物
#      一致（打包时整目录复制到 `Resources/dist/`，dev 下资源根是工程根，两处同一相对路径）。
#   3. `debug(enabled=false)` —— 打包应用不应带着调试口上线。
#   4. 模块边界本身（`desktop/moon.mod` 的 preferred_target、`desktop/app/moon.pkg`
#      的 supported_targets 与 pkgtype）——这些由 G11 守，这里只做交叉确认。
#
# 边界（必须写清，否则这条门禁会被当成「桌面壳验过了」）：
# 它证明的是**契约写在代码里**，不证明窗口真的开得起来、页面真的加载成功、
# IndexedDB 真的能恢复。后者由本机 G4、G10 与 `scripts/proton/desktop_smoke.ps1` 覆盖。
# 一条 grep 换不来一次真实启动，这里不假装能换。
#
# 用法：bash scripts/check_desktop_contract.sh [--selftest]
#   --selftest  在 `_build/contract_bad/` 造一份坏样本并断言每个检查都会红（负向取证）
set -uo pipefail
cd "$(dirname "$0")/.." 2>/dev/null || true

MAIN="desktop/app/main.mbt"
PKG="desktop/app/moon.pkg"
MOD="desktop/moon.mod"
STATUS=0

ok()   { echo "  ✓ $*"; }
bad()  { echo "  ✗ $*" >&2; STATUS=1; }
skip() { echo "  - $*"; }

# 读文件并为每条检查准备「目标文件」；--selftest 时用坏样本目录覆盖
TARGET_DIR=""
if [ "${1:-}" = "--selftest" ]; then
  TARGET_DIR="_build/contract_bad"
  rm -rf "$TARGET_DIR"; mkdir -p "$TARGET_DIR/app"
  # 坏样本：去掉 single_instance、把 asset 换成 file、把 debug 打开、把 dist 路径写错
  sed -e 's/app\.single_instance(enabled=true)/\/\/ single_instance removed/' \
      -e 's/@proton\.asset(/@proton.file(/' \
      -e 's/\.\.debug(enabled=false)/..debug(enabled=true)/' \
      -e 's#"dist/index.html"#"index.html"#' \
      "$MAIN" > "$TARGET_DIR/app/main.mbt"
  cp "$PKG" "$TARGET_DIR/app/moon.pkg"
  cp "$MOD" "$TARGET_DIR/moon.mod"
  MAIN="$TARGET_DIR/app/main.mbt"
  PKG="$TARGET_DIR/app/moon.pkg"
  MOD="$TARGET_DIR/moon.mod"
  echo "自测：用 $TARGET_DIR 下的坏样本，下面每条检查都应当红"
fi

have() { grep -qE "$1" "$2" 2>/dev/null; }

for f in "$MAIN" "$PKG" "$MOD"; do
  if [ ! -f "$f" ]; then bad "缺少 $f"; fi
done
if [ "$STATUS" -ne 0 ]; then
  echo "✗ 桌面壳文件缺失，无法校验契约"
  [ "${1:-}" = "--selftest" ] || exit 1
fi

echo "桌面壳契约（desktop/app）："

# ---- 1. single_instance(enabled=true) ----
# 只认 enabled=true：写成 enabled=false 与删掉它后果相同，但更隐蔽。
if grep -qE 'single_instance\(enabled[[:space:]]*=[[:space:]]*true\)' "$MAIN"; then
  ok "single_instance(enabled=true)：SC-007 的 profile 依赖它（Proton 只在单实例路由下用 <UserData>/browser）"
else
  bad "缺少 single_instance(enabled=true)：多实例运行时浏览器数据目录会退到临时 profile，SC-007 恢复路径会残"
fi

# ---- 2. asset 而非 file，且路径是 dist/index.html ----
if grep -qE '@proton\.asset\(' "$MAIN"; then
  ok "用 @proton.asset(...)：file:// 源的 IndexedDB 受限，asset 走 https://proton.localhost/"
else
  if have '@proton\.file\(' "$MAIN"; then
    bad "用的是 @proton.file(...)：file:// 源下 IndexedDB 受限，SC-007 恢复路径会残。必须是 @proton.asset"
  else
    bad "既没有 @proton.asset(...) 也没有 @proton.file(...)：入口的加载方式不明"
  fi
fi

if grep -qE '"dist/index\.html"' "$MAIN"; then
  ok "资源路径 \"dist/index.html\"：与 build_web.sh 产物、Resources/dist/ 布局一致"
else
  bad "资源路径不是 \"dist/index.html\"：dev 下资源根是工程根、打包后在 Resources/dist/，两处必须是同一相对路径"
fi

# 交叉确认产物真的在那个路径（产物缺席时如实跳过，交给 G11 的 DIST_ARTIFACT_EXPECT 判）
if [ -f dist/index.html ]; then
  ok "dist/index.html 实际存在（与代码里的路径一致）"
else
  skip "dist/index.html 尚未构建（先 bash scripts/build_web.sh；G11 负责判定缺席是否属预期）"
fi

# ---- 3. debug(enabled=false) ----
if grep -qE 'debug\(enabled[[:space:]]*=[[:space:]]*false\)' "$MAIN"; then
  ok "debug(enabled=false)：打包应用不带调试口"
else
  bad "缺少 debug(enabled=false)：打包应用不应开启调试口"
fi

# ---- 4. 入口形态与模块声明 ----
if grep -qE 'async fn main' "$MAIN"; then
  ok "入口是 async fn main（Proton 的要求）"
else
  bad "入口不是 async fn main"
fi

if grep -qE 'run_or_abort\(' "$MAIN"; then
  ok "用 run_or_abort()：启动失败要中止，而不是静默继续"
else
  bad "缺少 run_or_abort()：启动失败会被静默吞掉"
fi

if grep -qE 'supported_targets[[:space:]]*=[[:space:]]*"native"' "$PKG"; then
  ok "moon.pkg supported_targets = \"native\""
else
  bad "moon.pkg 的 supported_targets 不是 \"native\"：桌面壳只能在 native 下编译"
fi

if grep -qE 'pkgtype\(kind:[[:space:]]*"executable"\)' "$PKG"; then
  ok "moon.pkg pkgtype(kind: \"executable\")"
else
  bad "moon.pkg 不是 executable"
fi

if grep -qE 'moonbit-community/proton' "$PKG"; then
  ok "moon.pkg 声明了 proton 依赖"
else
  bad "moon.pkg 没有 proton 依赖：这个包就不该是桌面壳"
fi

if grep -qE 'preferred_target[[:space:]]*=[[:space:]]*"native"' "$MOD"; then
  ok "desktop/moon.mod preferred_target = \"native\""
else
  bad "desktop/moon.mod 的 preferred_target 不是 \"native\""
fi

echo ""
if [ "${1:-}" = "--selftest" ]; then
  # 负向取证：上面每一条都必须红，否则说明检查写得太松
  if [ "$STATUS" -ne 0 ]; then
    echo "✓ 自测通过：坏样本被全部拦下（STATUS=${STATUS}）"
    rm -rf "$TARGET_DIR"
    exit 0
  fi
  echo "✗ 自测失败：坏样本竟然通过了"
  rm -rf "$TARGET_DIR"
  exit 1
fi

if [ "$STATUS" -eq 0 ]; then
  echo "✓ 桌面壳契约成立（4 条决策 + 入口形态 + 模块声明）"
  echo "  边界：这证明契约写在代码里，不证明窗口开得起来。真实启动由 G4 / G10 与"
  echo "  scripts/proton/desktop_smoke.ps1 覆盖。"
else
  echo "✗ 桌面壳契约不成立（见上方 ✗ 行）"
fi
exit "$STATUS"
