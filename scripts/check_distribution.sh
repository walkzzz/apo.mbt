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

# native 入口：桌面窗口跑的是 cmd/main，不是 cmd/cli
test -f cmd/main/main.mbt || fail "缺少 cmd/main/main.mbt（桌面 native 入口）"
grep -q 'fn main' cmd/main/main.mbt || fail "cmd/main/main.mbt 里没有 fn main"
ok "native 入口 cmd/main/main.mbt 存在且有 fn main"

# smoke 脚本：桌面形态的验收手段本身也要在仓库里，否则「验过」只是记忆
test -f scripts/proton/desktop_smoke.ps1 || fail "缺少 scripts/proton/desktop_smoke.ps1（桌面验收脚本）"
grep -q 'remote-debugging-port' scripts/proton/desktop_smoke.ps1 || fail "desktop_smoke.ps1 未走 CDP 端口（无法驱动打包应用）"
ok "桌面验收脚本 scripts/proton/desktop_smoke.ps1 存在且走 CDP 驱动"

# ---- 条件检：本机构建产物（不在仓库里，CI 上必然缺席） ----
EXE="desktop-dist/apo/apo.exe"
if [ -f "$EXE" ]; then
  SIZE=$(wc -c < "$EXE" | tr -d ' ')
  [ "$SIZE" -gt 1000000 ] || fail "桌面产物仅 ${SIZE} bytes，疑似未打入引擎"
  ok "桌面产物 ${EXE}（${SIZE} bytes）"
  COND_CHECKED=1
else
  skip "桌面产物未构建（desktop-dist/apo/apo.exe 不在）——本机按配方可重建，不计入失败"
  COND_CHECKED=0
fi

echo "判定：必检项全部成立；条件检 $([ "$COND_CHECKED" = 1 ] && echo '已校验' || echo '未构建（如实跳过）')"
echo "✓ 分发形态校验通过（FR-027 / SC-009：Pages 链 + 桌面工程 + 产物契约）"
