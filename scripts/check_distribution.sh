#!/usr/bin/env bash
# T045 分发形态校验（FR-027 / SC-009 的验证器）。
#
# 为什么需要这份脚本：FR-027（交付与分发）与 SC-009（三形态交付：本地 / Pages / 桌面）
# 的验收天然不是单元测试——没有哪个 *_test.mbt 能证明「Pages 打开能跑」「桌面 exe 能起窗口」。
# 三点对齐矩阵只认 *_test.mbt 里的锚点，于是这两条需求长年挂在白名单里。
# 本脚本把它们的验收形态换成一条能在门禁里跑的检查（G11），并把「能查到什么」与
# 「查不到什么」分开打印——分层是刻意的，不是含糊。
#
# 判据分两档（这是本脚本最重要的设计）：
#   必检：仓库内可判定的事实（Pages 产物完整性、桌面工程配置、smoke 脚本与 native 入口）
#   条件检：依赖本机构建产物（desktop-dist 下的 exe）——在则校验，不在则如实跳过
# 因此「通过」的含义是：可判定的部分全部成立；不可判定的部分被明确点出，而不是沉默放过。
set -euo pipefail
cd "$(dirname "$0")/.." 2>/dev/null || cd "$(dirname "$0")/.."

fail() { echo "✗ $1" >&2; exit 1; }
ok()   { echo "  ✓ $1"; }
skip() { echo "  - $1"; }

# 锚点：FR-027 / SC-009 —— 三点对齐矩阵按编号在这里找到实现锚点（T045 的验证器形态）。
#   FR-027 = 交付与分发（Pages 链 + 桌面链 + 可重建配方）
#   SC-009 = 三形态交付（本地 / Pages / 桌面 apo.exe）

echo "▶ 分发形态校验（FR-027 / SC-009）"

# ---- 必检 1：Pages / 本地静态形态 ----
# 复用 T027 的产物断言，避免两套标准：页面引产物、胶水齐、体积够。
bash scripts/check_pages_bundle.sh > /tmp/apo_pages_check.log 2>&1 \
  || { cat /tmp/apo_pages_check.log >&2; fail "Pages 产物体检未通过（scripts/check_pages_bundle.sh）"; }
ok "$(tail -n 1 /tmp/apo_pages_check.log | sed 's/^✓ //')"

# Pages 是静态托管：产物里不能出现本机绝对路径，否则部署后加载不到
if grep -q '_build/' dist/index.html; then
  fail "dist/index.html 含 _build/ 绝对路径，静态托管会 404"
fi
ok "dist/index.html 无本机绝对路径（Pages 可直接托管）"

# ---- 必检 2：桌面工程配置（可重建性） ----
test -f proton.project.json || fail "缺少 proton.project.json（桌面链配置）"
grep -q '"backend"' proton.project.json || fail "proton.project.json 缺 backend 段"
grep -q '"frontend"' proton.project.json || fail "proton.project.json 缺 frontend 段"
grep -q '"output"' proton.project.json || fail "proton.project.json 缺 output 段（打包落点）"
ok "proton.project.json：backend / frontend / output 三段齐"

# 桌面壳的模块边界（T049）：它必须是独立模块，否则 proton 会重新挂回主模块的
# native 依赖图，CI 的四目标（含 native）立刻退回到「要 CEF + gtk」。
# 这条检查守的不是「文件在不在」，而是「拆分有没有被谁无意撤销」。
test -f desktop/moon.mod || fail "缺少 desktop/moon.mod：桌面壳必须独立成模块，否则 proton 会挂回主模块"
grep -q 'name = "walkzzz/apo-desktop"' desktop/moon.mod || fail "desktop/moon.mod 的模块名不是 walkzzz/apo-desktop"
grep -q 'proton' desktop/moon.mod || fail "desktop/moon.mod 没有声明 proton 依赖"
if grep -q 'proton' moon.mod; then
  fail "主模块 moon.mod 又出现了 proton 依赖——这会让 CI 的 native 目标重新要求 CEF / gtk"
fi
ok "模块边界：desktop/moon.mod 独立声明 proton，主模块 moon.mod 无 proton"

# 桌面 native 入口：窗口跑的是 desktop/app（async fn main），不是 cmd/main
test -f desktop/app/main.mbt || fail "缺少 desktop/app/main.mbt（桌面 native 入口）"
grep -q 'async fn main' desktop/app/main.mbt || fail "desktop/app/main.mbt 里没有 async fn main"
ok "桌面入口 desktop/app/main.mbt 存在且有 async fn main"

# Web 入口（与桌面壳共用同一份前端产物，但编译目标不同）
test -f cmd/main/main.mbt || fail "缺少 cmd/main/main.mbt（Web 入口）"
grep -q 'fn main' cmd/main/main.mbt || fail "cmd/main/main.mbt 里没有 fn main"
ok "Web 入口 cmd/main/main.mbt 存在且有 fn main"

# smoke 脚本：桌面形态的验收手段本身也要在仓库里，否则「验过」只是记忆
test -f scripts/proton/desktop_smoke.ps1 || fail "缺少 scripts/proton/desktop_smoke.ps1（桌面验收脚本）"
grep -q 'remote-debugging-port' scripts/proton/desktop_smoke.ps1 || fail "desktop_smoke.ps1 未走 CDP 端口（无法驱动打包应用）"
ok "桌面验收脚本 scripts/proton/desktop_smoke.ps1 存在且走 CDP 驱动"

# ---- 条件检：桌面打包产物（不在仓库里，CI 上必然缺席） ----
#
# 这里有一个容易被糊过去的地方：「缺席」不等于「验过了」。所以缺席必须按**预期**分类，
# 而不是一律 silence——否则 CI 上少验一项和本地验过一项，输出长得一模一样（T046）。
#
#   DIST_EXE_PATH          产物路径，默认 desktop-dist/apo/apo.exe。
#                          留成可覆盖不是耍花招：只有能指向不存在的路径，「缺席」这条分支才可被测。
#   DIST_ARTIFACT_EXPECT   any（默认，本机开发态）| absent（CI）| present（要求产物必须在）
#     any     : 在则校验，不在则记「未构建（如实跳过）」
#     absent  : 缺席记「预期缺席」——CI 上这是既定事实，写进证据而不是藏起来；意外存在则照常校验
#     present : 缺席即失败——声明了必须有，就不能缺
EXE="${DIST_EXE_PATH:-desktop-dist/apo/apo.exe}"
EXPECT="${DIST_ARTIFACT_EXPECT:-any}"
case "$EXPECT" in
  any | absent | present) ;;
  *) fail "DIST_ARTIFACT_EXPECT 取值非法：${EXPECT}（只接受 any / absent / present）" ;;
esac

if [ -f "$EXE" ]; then
  SIZE=$(wc -c < "$EXE" | tr -d ' ')
  [ "$SIZE" -gt 1000000 ] || fail "桌面产物仅 ${SIZE} bytes，疑似未打入引擎"
  ok "桌面产物 ${EXE}（${SIZE} bytes）"
  COND_STATE=verified
  COND_TEXT="已校验（${EXE}，${SIZE} bytes）"
elif [ "$EXPECT" = "present" ]; then
  fail "声明 DIST_ARTIFACT_EXPECT=present，但产物不存在：${EXE}"
elif [ "$EXPECT" = "absent" ]; then
  skip "桌面产物缺席（${EXE}）——预期如此：CI runner 不跑 desktop-dist 打包，桌面链的可重建性由工程配置保证"
  COND_STATE=expected-absent
  COND_TEXT="预期缺席（DIST_ARTIFACT_EXPECT=absent，非静默跳过）"
else
  skip "桌面产物未构建（${EXE} 不在）——本机按配方可重建，不计入失败"
  COND_STATE=skipped
  COND_TEXT="未构建（如实跳过）"
fi

echo "判定：必检项全部成立；条件检 ${COND_TEXT}"
# 机读证据行：CI 断言它必须是 verified 或 expected-absent，出现 skipped 就说明「预期」没被声明。
echo "EVIDENCE: cond=${COND_STATE}"
echo "✓ 分发形态校验通过（FR-027 / SC-009：Pages 链 + 桌面工程 + 产物契约）"
