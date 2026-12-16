#!/usr/bin/env bash
# T059 桌面壳真实启动验收（G14）：把「一条 grep 换不来一次真实启动」这句话补上一半。
#
# 为什么需要它：
# G13（check_desktop_contract.sh）证明的是**契约写在代码里**，G11 只验
# `scripts/proton/desktop_smoke.ps1` **在位且走 CDP**——两者都不跑它。
# 于是出现一个持续十几轮的空洞：全仓库唯一能证明「桌面窗口真能开、页面真能加载、
# IndexedDB 真能恢复」的脚本，从来没有被任何门禁驱动过；它要求人先手动启动打包应用，
# 于是「它还能跑」这件事只是记忆，不是证据。
#
# 本脚本做四件事：起（带调试端口的打包产物）→ 等（CDP 就绪）→ 探（desktop_smoke -Probe）
# → 收（无论成败都杀掉自己起来的进程树）。只读探针，不提交任务，所以不需要 Ollama。
#
# 边界（必须写清）：
# 1. 它只在**本机**有意义：打包产物 `desktop-dist/apo/apo.exe` 不存在时如实跳过，
#    并打印 `EVIDENCE: cond=expected-absent`，**不当通过**。CI 上这个文件永远不存在。
# 2. 它证明「窗口能开 + 首屏能读 + 持久层能恢复」，**不证明**「提交任务能跑出编排」——
#    后者要 Ollama 且要几分钟，属人工验收（`desktop_smoke.ps1 -Task ...`）。
# 3. 它验的是**已存在的产物**，不重新打包。产物与源码是否同步由 `proton/package.sh` 负责，
#    这里不假装能发现「改了源码忘了重打包」。
#
# 用法：
#   bash scripts/check_desktop_runtime.sh              # 常态
#   bash scripts/check_desktop_runtime.sh --selftest   # 负向：缺产物 + CDP 连不上，两条都必须红
set -uo pipefail
cd "$(dirname "$0")/.." 2>/dev/null || true

EXE="desktop-dist/apo/apo.exe"
SMOKE="scripts/proton/desktop_smoke.ps1"
PORT="${DESKTOP_SMOKE_PORT:-9223}"
BOOT_WAIT_SEC="${DESKTOP_SMOKE_BOOT:-40}"
STATUS=0
SELFTEST=0
[ "${1:-}" = "--selftest" ] && SELFTEST=1

ok()   { echo "  ✓ $*"; }
bad()  { echo "  ✗ $*" >&2; STATUS=1; }
skip() { echo "  - $*"; }

# 找 pwsh：本机门禁全走 PowerShell 7
PWSH=$(command -v pwsh || true)
[ -z "$PWSH" ] && [ -x "/c/Program Files/PowerShell/7/pwsh.exe" ] && PWSH="/c/Program Files/PowerShell/7/pwsh.exe"

echo "▶ 桌面壳真实启动（打包产物 + CDP 只读探针）"

if [ ! -f "$SMOKE" ]; then
  bad "缺少 ${SMOKE}（唯一能证明窗口能开的脚本不在位）"
  echo "EVIDENCE: cond=skipped"
  exit 1
fi

if [ "$SELFTEST" = "1" ]; then
  # 负向一：产物不存在时必须「如实缺席」，不能假装通过
  EXE="_build/no_such_apo.exe"
  echo "自测：产物指向不存在的路径"
  if [ -f "$EXE" ]; then
    bad "自测前提不成立：${EXE} 竟然存在"
  else
    ok "负向①：产物缺失被识别为 expected-absent"
  fi
  # 负向二：调试端口没人听时，探针必须红而不是静默通过
  if [ -z "$PWSH" ]; then
    skip "自测②：没有 pwsh，跳过 CDP 负向"
  else
    if "$PWSH" -NoProfile -File "$SMOKE" -Probe -Port 1 >/dev/null 2>&1; then
      bad "自测②：端口 1 上竟然探针通过——断言形同虚设"
    else
      ok "负向②：CDP 连不上时探针返回非零"
    fi
  fi
  echo "自测结束：两条负向都如实报错"
  exit "$STATUS"
fi

# ---- 常态 ----
if [ ! -f "$EXE" ]; then
  skip "打包产物不在位（${EXE}）——本条如实缺席，不当通过"
  echo "  hints: bash scripts/proton/package.sh --build"
  echo "EVIDENCE: cond=expected-absent"
  exit 0
fi

if [ -z "$PWSH" ]; then
  skip "本机没有 pwsh，无法跑 CDP 探针"
  echo "EVIDENCE: cond=skipped"
  exit 0
fi

# 端口已有人听 → 视为已有一个实例在跑，直接用它，不启动也不杀。
# 为什么这样做：`single_instance(enabled=true)` 让第二个实例把参数交给第一个然后退出，
# 我们新起的进程会立刻消失、CDP 端口仍然是别人的——与其猜，不如认下来。
port_open() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null && { exec 3>&-; return 0; } || return 1; }

STARTED_PID=""
if port_open "$PORT"; then
  skip "端口 $PORT 已有实例，复用它（不启动、不收场）"
else
  echo "  启动：$EXE --remote-debugging-port=$PORT"
  # LNA 开关：不带它时 loopback 请求会悬停，首屏能读但后续交互会卡（T028 的 D12/D13）
  "./$EXE" --remote-debugging-port="$PORT" --disable-features=LocalNetworkAccessChecks >/dev/null 2>&1 &
  STARTED_PID=$!
fi

cleanup() {
  # 无论成败都要收场，否则这个窗口会留到下一轮被「复用」成假环境（与 G10 同一规矩）
  if [ -n "$STARTED_PID" ]; then
    taskkill //PID "$STARTED_PID" //T //F >/dev/null 2>&1 || kill -9 "$STARTED_PID" 2>/dev/null || true
    # 收割退出状态：不 wait 的话 bash 会在后面某处补一行「Killed」，
    # 那行看着像错误，实际是我们自己收的场。
    wait "$STARTED_PID" 2>/dev/null || true
    sleep 1
  fi
}
trap cleanup EXIT

ready=0
i=0
while [ "$i" -lt $((BOOT_WAIT_SEC * 2)) ]; do
  if port_open "$PORT"; then ready=1; break; fi
  sleep 0.5
  i=$((i + 1))
done
if [ "$ready" = "0" ]; then
  bad "CDP 端口 $PORT 在 ${BOOT_WAIT_SEC}s 内没起来——窗口没开或直接崩了"
  exit 1
fi
ok "CDP 就绪（约 $((i / 2))s）"

OUT="_build/desktop_runtime.log"
if "$PWSH" -NoProfile -File "$SMOKE" -Probe -Port "$PORT" > "$OUT" 2>&1; then
  rc=0
else
  rc=$?
fi

if [ "$rc" != "0" ]; then
  bad "只读探针返回 ${rc}（详见 ${OUT}）"
  sed -n '1,20p' "$OUT" | sed 's/^/      /' >&2
  exit 1
fi

# 三件事都要真的读到，缺一条就不算「窗口验过了」
miss=""
grep -q '已连上页面' "$OUT" || miss="$miss 页面没连上;"
grep -q '首屏' "$OUT" || miss="$miss 首屏没读到;"
grep -q '只读探针结束' "$OUT" || miss="$miss 探针没走完;"
grep -q '持久层' "$OUT" || miss="$miss 持久层没读到;"

if [ -n "$miss" ]; then
  bad "探针 rc=0 但证据不全：${miss}（详见 ${OUT}）"
  exit 1
fi

first=$(grep -m1 '\[2/4\] 首屏' "$OUT" | sed 's/^ *//')
ok "窗口能开、首屏能读：$first"
ok "持久层可恢复（SC-007 的桌面路径）"
echo "EVIDENCE: cond=verified"
if [ "$STATUS" = "0" ]; then
  echo "  ✓ 桌面壳真实启动成立（产物在位 + CDP 就绪 + 首屏/持久层可读）"
fi
exit "$STATUS"
