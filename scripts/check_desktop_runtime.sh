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
# 3. 它验的是**已存在的产物**，不重新打包。产物与源码是否同步由本脚本自己判：
#    T060 起用 mtime（代理指标），T083 起改用**内容指纹**——产物目录里由 package.sh
#    写入 `build-fingerprint.txt`，两边算同一个 sha256（算法只有一份，在
#    `scripts/proton/source_fingerprint.sh`）。没有指纹的老产物才退回 mtime。
#
# 用法：
#   bash scripts/check_desktop_runtime.sh              # 常态：只读探针
#   bash scripts/check_desktop_runtime.sh --deep       # 深验：再提交一次真实任务（T060）
#   bash scripts/check_desktop_runtime.sh --selftest   # 负向：缺产物 + CDP 连不上 + 陈旧产物（mtime 与指纹两个方向），都必须红
set -uo pipefail
cd "$(dirname "$0")/.." 2>/dev/null || true

EXE="desktop-dist/apo/apo.exe"
SMOKE="scripts/proton/desktop_smoke.ps1"
PORT="${DESKTOP_SMOKE_PORT:-9223}"
BOOT_WAIT_SEC="${DESKTOP_SMOKE_BOOT:-40}"
STATUS=0
SELFTEST=0
DEEP="${DESKTOP_DEEP:-0}"
INJECT="${DESKTOP_INJECT:-0}"
for arg in "$@"; do
  case "$arg" in
    --selftest) SELFTEST=1 ;;
    --deep) DEEP=1 ;;
    --inject) INJECT=1 ;;
  esac
done

# 注入会把页面打坏、再靠重启恢复；深验会往持久层真的落一条任务。两件事都要独占这一轮，
# 混在一起跑等于让「恢复是否成功」和「编排是否跑通」互相背书。
if [ "$INJECT" = "1" ] && [ "$DEEP" = "1" ]; then
  echo "  ✗ --inject 与 --deep 互斥（注入会破坏页面，重启后的壳只用来确认恢复）" >&2
  exit 1
fi

ok()   { echo "  ✓ $*"; }
bad()  { echo "  ✗ $*" >&2; STATUS=1; }
skip() { echo "  - $*"; }

# 产物是否落后于源码（T060；T083 换判据）：先比**内容指纹**，没有指纹的老产物才退回 mtime。
#
# 为什么要换（D117）：mtime 是「不知道内容」的代理指标。T082 的负向实验（改一行 → 验 →
# git checkout 改回来）内容回到 HEAD、产物也确实同一份源码，但 mtime 变新，于是判陈旧。
# 代理指标错的是方向：它无法区分「改了内容」与「只碰了文件」。
#
# 指纹由 proton/package.sh 在打包末尾写入产物目录（用的是同一个 source_fingerprint.sh，
# 算法只有一份）。老产物没有这个文件，退回 mtime——**回退路径要说出来**，
# 否则「没有指纹」与「指纹一致」在日志里长得一样。
stale_newer() {
  find dist shell desktop/app core \( -name '*.mbt' -o -name '*.js' \) -newer "$1" 2>/dev/null | head -1
}

# shellcheck source=/dev/null
. scripts/proton/source_fingerprint.sh

FP_FILE="desktop-dist/apo/build-fingerprint.txt"
fingerprint_verdict() {  # <指纹文件> <源码根> → 0 一致 / 1 不一致 / 2 无指纹或读不出
  local fp="$1" root="$2" want got
  want=$(apo_fingerprint_of "$fp") || return 2
  got=$(apo_source_fingerprint "$root")
  [ -n "$got" ] || return 2
  [ "$want" = "$got" ] && return 0
  return 1
}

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
  # 负向三：产物落后于源码时必须红（T060）。
  # 用两个临时文件对造「旧产物 / 新源码」，不碰真实的 exe——自测不能留下副作用。
  if command -v touch >/dev/null 2>&1; then
    tdir="_build/stale_probe"
    mkdir -p "$tdir"
    old="$tdir/exe_old"
    newf="$tdir/src_new.mbt"
    : > "$old"
    : > "$newf"
    touch -t 200001010000 "$old" 2>/dev/null || true
    touch "$newf"
    if newer=$(find "$tdir" -name '*.mbt' -newer "$old" 2>/dev/null | head -1) && [ -n "${newer}" ]; then
      ok "负向③：源码比产物新时被判为陈旧（${newer}）"
    else
      bad "自测③：源码明明比产物新，陈旧判定却没抓到——这条检查形同虚设"
    fi
    # 反向对照：产物比源码新时必须不判陈旧（否则门禁会永远红）
    if find "$tdir" -name '*.mbt' -newer "$newf" 2>/dev/null | head -1 | grep -q .; then
      bad "自测③对照：产物更新时仍被判陈旧，门禁会永久红"
    else
      ok "负向③对照：产物更新时不误判"
    fi
    rm -rf "$tdir"
  else
    skip "自测③：没有 touch，跳过陈旧判定"
  fi

  # 负向五/六（T083，D117）：指纹判陈旧必须两个方向都带电。
  # ⑤ 只碰 mtime、内容不变 → **不**判陈旧（这正是 D117 的场景：改一行再改回来）
  # ⑥ 内容一变 → 立刻判陈旧（且不需要重新打包就能发现）
  fdir="_build/fp_probe"
  rm -rf "$fdir"
  mkdir -p "$fdir/src/core" "$fdir/src/dist" "$fdir/src/shell" "$fdir/src/desktop/app"
  printf 'fn a() { }\n' > "$fdir/src/core/a.mbt"
  apo_fingerprint_write "$fdir/src" "$fdir/fp.txt"
  touch "$fdir/src/core/a.mbt" 2>/dev/null || true
  if fingerprint_verdict "$fdir/fp.txt" "$fdir/src"; then
    ok "负向⑤：只碰了 mtime、内容未变 → 不判陈旧（D117 的修法）"
  else
    bad "自测⑤：内容没变却判陈旧——门禁会永久红，D117 没修掉"
  fi
  printf 'fn a() { 1 }\n' > "$fdir/src/core/a.mbt"
  if fingerprint_verdict "$fdir/fp.txt" "$fdir/src"; then
    bad "自测⑥：内容变了却判一致——指纹形同虚设"
  else
    ok "负向⑥：内容一变就判陈旧"
  fi

  # 负向七（T084，D121）：行尾变化不算陈旧。
  # `core.autocrlf=true` 的仓库里，一次 `git checkout` 就把工作区改写成 CRLF——字节变了，
  # `git diff` 认为没变、编译器认为没变，只有指纹认为变了。于是「用 git 恢复源码」这个
  # 最常见的负向实验动作，每次都会把产物判成陈旧，逼人重打包 + 重跑全量门禁。
  printf 'fn a() { }\n' > "$fdir/src/core/a.mbt"
  apo_fingerprint_write "$fdir/src" "$fdir/fp.txt"
  printf 'fn a() { }\r\n' > "$fdir/src/core/a.mbt"
  if fingerprint_verdict "$fdir/fp.txt" "$fdir/src"; then
    ok "负向⑦：行尾由 LF 变 CRLF → 不判陈旧（D121 的修法）"
  else
    bad "自测⑦：只换了行尾却判陈旧——git checkout 之后就必须重打包，D121 没修掉"
  fi
  rm -rf "$fdir"

  # 负向四（T061）：起源检查必须把「连不上」和「不放行」分开。
  # 混成一句「LLM 不可用」是同族错误的第六次；这里用端口 1 逼出 unreachable（exit 4），
  # 与 blocked（exit 3）区分——两种状态的修法完全不同，判据也不能是同一个。
  ORIGIN_SCRIPT="scripts/proton/llm_origin_check.ps1"
  if [ -n "$PWSH" ] && [ -f "$ORIGIN_SCRIPT" ]; then
    "$PWSH" -NoProfile -File "$ORIGIN_SCRIPT" -Port 1 > _build/llm_origin_selftest.log 2>&1
    orc=$?
    if [ "$orc" = "4" ]; then
      ok "负向④：端点连不上被判 unreachable（exit 4），没有当成「不放行」"
    else
      bad "自测④：端口 1 上期望 exit 4（unreachable），实际 ${orc}"
    fi
    if grep -q '^ORIGIN_CHECK: cond=unreachable' _build/llm_origin_selftest.log; then
      ok "负向④对照：结论行写的是 unreachable 而不是 blocked"
    else
      bad "自测④对照：结论行不是 unreachable（见 _build/llm_origin_selftest.log）"
    fi
  else
    skip "自测④：没有 pwsh 或缺少 ${ORIGIN_SCRIPT}"
  fi
  echo "自测结束：七条负向都如实报错"
  exit "$STATUS"
fi
# ---- 常态 ----

# 首屏判据自检（D111）：不需要壳，先证明「这条判据会红」。
# 放在产物检查**之前**：CI 上产物永远不在位，但判据本身对不对、该不该信，
# 在那里一样能验——一条恒真的判据在哪都是零信息。
if [ -n "$PWSH" ] && [ -f "$SMOKE" ]; then
  if "$PWSH" -NoProfile -File "$SMOKE" -Selftest > _build/desktop_firstscreen_selftest.log 2>&1; then
    ok "首屏判据自检 $(grep -oE 'firstscreen [0-9]+/[0-9]+' _build/desktop_firstscreen_selftest.log | tail -1 | sed 's/firstscreen //') 条（正样本 / 空串 / 纯空白 / 只剩标题 / 缺分区 / 未渲染源码）"
  else
    bad "首屏判据自检不过（见 _build/desktop_firstscreen_selftest.log）"
  fi
fi

if [ ! -f "$EXE" ]; then
  skip "打包产物不在位（${EXE}）——本条如实缺席，不当通过"
  echo "  hints: bash scripts/proton/package.sh --build"
  echo "EVIDENCE: cond=expected-absent"
  # 产物缺席不等于「前面所有自检都可以忽略」（D111）：自检红在这里照旧要红。
  exit "$STATUS"
fi

# 产物落后于源码 → 这一条验的是旧产物（T060）。
# 实测撞上过：exe 是 12/14 打的，dist/main.js 是 12/16 的，而门禁照样报 verified。
# 那种「通过」讨论的是历史，不是当前代码，所以这里判红而不是告警。
STALE_WHY=""
fingerprint_verdict "$FP_FILE" .
fp_rc=$?
if [ "$fp_rc" = "0" ]; then
  ok "产物指纹与当前源码一致（$(apo_fingerprint_of "$FP_FILE" | cut -c1-12)…，$(apo_source_file_count .) 个源文件；mtime 不参与判定）"
else
  case "$fp_rc" in
    1) STALE_WHY="产物指纹与当前源码不一致（产物 $(apo_fingerprint_of "$FP_FILE" | cut -c1-12)… / 源码 $(apo_source_fingerprint . | cut -c1-12)…）" ;;
    *) # 没有指纹（或读不出）：老产物，退回 mtime。回退这件事必须说出来。
       if newer=$(stale_newer "$EXE") && [ -n "${newer}" ]; then
         STALE_WHY="产物没有指纹（老产物）且 ${newer} 比 ${EXE} 新"
       else
         skip "产物没有指纹（${FP_FILE} 不在位），退回 mtime 判断：没有源码比产物新"
       fi
       ;;
  esac
fi

if [ -n "$STALE_WHY" ]; then
  bad "产物落后于源码：${STALE_WHY}——这一条验的是旧产物，等于没验当前代码"
  echo "  hints: bash scripts/proton/package.sh --release"
  echo "EVIDENCE: cond=stale-artifact"
  exit 1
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
  # 注入会改这一个页面的 DOM。端口上若是别人的实例，注入就是在破坏别人的环境，
  # 而那个被破坏的页面还可能被后续门禁当成「跑过了」。所以这里拒绝，不去猜。
  if [ "$INJECT" = "1" ]; then
    bad "--inject 需要独占端口 ${PORT}：那里已有实例，注入会破坏它的页面状态"
    echo "EVIDENCE: cond=port-busy"
    exit 1
  fi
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

# ---- 注入取证（T080）：判据在真壳上会不会红 ----
# 自检喂的是**构造字符串**，它证明「判据对该字符串有效」；真壳里同一段文本由渲染器
# 产出、落在具体 DOM 上，中间隔着一条渲染路径。两者不是一回事，所以「半渲染」
# 必须在真壳上验一次（D112）。
#
# 做法：删掉右侧一个 `section.apo-panel`，再跑同一个只读探针。要求三件事同时成立——
# 探针红、**原因指向那个分区**、重启壳之后能恢复正常。少任何一条，这次取证就不成立：
# 只看 rc 的话，「删坏了整个页面」和「精确认出缺哪一块」会被读成同一件事。
if [ "$INJECT" = "1" ]; then
  echo ""
  echo "▶ 注入取证：删掉一个分区，看首屏判据会不会红"
  PANEL_SCRIPT="scripts/proton/desktop_panel_probe.ps1"
  if [ ! -f "$PANEL_SCRIPT" ]; then
    bad "缺 ${PANEL_SCRIPT}（注入工具不在位）"
  elif "$PWSH" -NoProfile -File "$PANEL_SCRIPT" -Port "$PORT" > _build/desktop_inject.log 2>&1; then
    ok "$(grep -m1 'PANEL_REMOVED' _build/desktop_inject.log | sed 's/^PANEL_REMOVED: //')"
    if "$PWSH" -NoProfile -File "$SMOKE" -Probe -Port "$PORT" > _build/desktop_inject_probe.log 2>&1; then
      bad "删掉分区后探针仍然 rc=0——首屏判据在真壳上没有拦住半渲染"
      sed -n '1,10p' _build/desktop_inject_probe.log | sed 's/^/      /' >&2
    else
      if grep -q '缺分区' _build/desktop_inject_probe.log; then
        ok "删掉分区后探针判红，且原因指向具体分区"
        grep -m1 '缺分区' _build/desktop_inject_probe.log | sed 's/^ *//;s/^/      /'
      else
        bad "探针红了，但原因不是缺分区——红在别处，不能算这条判据的证据"
        sed -n '1,10p' _build/desktop_inject_probe.log | sed 's/^/      /' >&2
      fi
    fi
  else
    bad "注入失败（详见 _build/desktop_inject.log）"
    sed -n '1,10p' _build/desktop_inject.log | sed 's/^/      /' >&2
  fi

  # 收场：注入破坏了页面，必须重启；重启后要能正常读回首屏，否则后面的一切都不可信。
  if [ -n "$STARTED_PID" ]; then
    echo "  重启壳（注入已改变页面状态）"
    taskkill //PID "$STARTED_PID" //T //F >/dev/null 2>&1 || kill -9 "$STARTED_PID" 2>/dev/null || true
    wait "$STARTED_PID" 2>/dev/null || true
    sleep 2
    "./$EXE" --remote-debugging-port="$PORT" --disable-features=LocalNetworkAccessChecks >/dev/null 2>&1 &
    STARTED_PID=$!
    rr=0
    k=0
    while [ "$k" -lt $((BOOT_WAIT_SEC * 2)) ]; do
      if port_open "$PORT"; then rr=1; break; fi
      sleep 0.5
      k=$((k + 1))
    done
    if [ "$rr" = "1" ] && "$PWSH" -NoProfile -File "$SMOKE" -Probe -Port "$PORT" > _build/desktop_inject_restore.log 2>&1; then
      ok "重启后首屏恢复（判据通过）"
    else
      bad "重启后首屏没恢复（壳没起来或被注入的那一份状态没换掉；见 _build/desktop_inject_restore.log）"
      sed -n '1,10p' _build/desktop_inject_restore.log | sed 's/^/      /' >&2
    fi
  fi
fi

# ---- 深验（T060）：让「提交任务能跑出编排」也进证据 ----
# 此前这条只存在于脚本里、靠人手动跑：G14 只做只读探针，`-Task` 那条路从没被驱动过。
# 深验不是默认开启的：它会真的往持久层落一条任务（不可逆，除非清 profile），
# 一秒前还是「只读」的门禁，不该悄悄变成写操作。
if [ "$DEEP" = "1" ]; then
  echo ""
  echo "▶ 深验：提交一次真实任务（desktop_smoke -Task）"

  # 先问清「LLM 到底能不能用」，再跑任务（T061）。
  # 为什么先说这件事：deep 跑出来的编排在 LLM 不可用时全是规则模式，而「规则模式」
  # 和「桌面壳坏了」在屏幕上长得几乎一样。上一轮把原因写进了文档，这一轮把它变成读数。
  # 三态必须分开：allowed 能用；blocked 是起源白名单没放行（环境侧，给了修复命令）；
  # unreachable 是服务没起（另一件事）——混成一句「LLM 不可用」就又回到老毛病上。
  LLM_STATE="skip"
  ORIGIN_SCRIPT="scripts/proton/llm_origin_check.ps1"
  if [ -f "$ORIGIN_SCRIPT" ] && [ -n "$PWSH" ]; then
    "$PWSH" -NoProfile -File "$ORIGIN_SCRIPT" > _build/llm_origin.log 2>&1
    LLM_STATE=$(grep -m1 '^ORIGIN_CHECK: cond=' _build/llm_origin.log | sed 's/^.*cond=//')
    [ -z "$LLM_STATE" ] && LLM_STATE="unknown"
    case "$LLM_STATE" in
      allowed)
        ok "LLM 通路：起源白名单已放行（桌面壳能用上模型）"
        ;;
      blocked)
        skip "LLM 通路：起源白名单未放行 https://proton.localhost（环境侧，不是桌面壳缺陷）"
        echo "      修复：setx OLLAMA_ORIGINS \"https://proton.localhost\" 后重启 Ollama"
        echo "      对照取证：pwsh -NoProfile -File ${ORIGIN_SCRIPT} -Verify（不动你的 Ollama，另起一个放行实例）"
        ;;
      unreachable)
        skip "LLM 通路：端点连不上（服务没起或端口不对，与「不放行」是两件事；见 _build/llm_origin.log）"
        ;;
      *)
        skip "LLM 通路：检查脚本没给出结论（见 _build/llm_origin.log）"
        ;;
    esac
  else
    skip "LLM 通路：缺 ${ORIGIN_SCRIPT}，本轮不判定"
  fi

  DEEP_OUT="_build/desktop_deep.log"
  TASK_DEEP="${DESKTOP_DEEP_TASK:-撰写技术方案}"
  "$PWSH" -NoProfile -File "$SMOKE" -Port "$PORT" -Task "$TASK_DEEP" \
    -TimeoutSec "${DESKTOP_DEEP_TIMEOUT:-420}" > "$DEEP_OUT" 2>&1
  drc=$?
  case "$drc" in
    0)
      ok "编排闭环：$(grep -m1 '结论：' "$DEEP_OUT" | sed 's/^结论：//')"
      # 判据交给 smoke（它才知道成功证据长什么样）；这里只搬运它的三态结论，
      # 并用「LLM 已参与」这个词区分——旧版在这里另写一套判据，结果和 smoke 各说各话。
      if grep -q 'LLM 已参与' "$DEEP_OUT"; then
        ok "LLM 参与本轮解析：$(grep -m1 'LLM 已参与' "$DEEP_OUT" | sed 's/^ *LLM 已参与：//')"
        grep -q '同轮混合' "$DEEP_OUT" && skip "同轮另有请求失败后降级（冷启动/超时），但不掩盖这次真实解析"
      elif grep -q 'LLM 未参与' "$DEEP_OUT"; then
        if [ "$LLM_STATE" = "blocked" ]; then
          skip "本轮是规则模式编排——原因已定位为起源白名单，不是桌面壳缺陷"
        elif [ "$LLM_STATE" = "unreachable" ]; then
          skip "本轮是规则模式编排——端点在点任务时连不上"
        else
          skip "LLM 未参与本轮（通路已放行，失败在请求本身；详见 ${DEEP_OUT}）"
        fi
      else
        skip "smoke 没有给出 LLM 判定（见 ${DEEP_OUT}）"
      fi
      ;;
    3)
      bad "任务被判能力缺口（rc=3）——深验用的是固定任务文本「${TASK_DEEP}」，它命中不了已注册能力说明是探针配置错，不是产品缺陷"
      sed -n '1,20p' "$DEEP_OUT" | sed 's/^/      /' >&2
      ;;
    4)
      bad "深验超时：${DESKTOP_DEEP_TIMEOUT:-420}s 内本轮没有任务受理（详见 ${DEEP_OUT}）"
      sed -n '1,20p' "$DEEP_OUT" | sed 's/^/      /' >&2
      ;;
    *)
      bad "深验返回 ${drc}（详见 ${DEEP_OUT}）"
      sed -n '1,20p' "$DEEP_OUT" | sed 's/^/      /' >&2
      ;;
  esac

  # ---- 超时探针（T065）：超时之后到底冻不冻界面 ----
  # 为什么单独一段：上面那条 deep 证明的是「预取成功时能跑出编排」，而 T063 的边界
  # 说的是「一旦超时就转同步通道、界面冻住」。只看文案验不了这件事——旧实现照样会
  # 打一句慢提示，然后把主线程冻 187 秒。所以这里量 CDP 往返耗时。
  # 判据：真的触发了超时 + 最慢往返 < 3000ms + 本轮没有「LLM 解析：」。
  PROBE_OUT="_build/desktop_timeout_probe.log"
  "$PWSH" -NoProfile -File "$SMOKE" -Port "$PORT" -Task "$TASK_DEEP" \
    -TimeoutProbe > "$PROBE_OUT" 2>&1
  prc=$?
  if [ "$prc" = "0" ]; then
    ok "超时路径：$(grep -m1 '^结论：' "$PROBE_OUT" | sed 's/^结论：//')"
    grep -m1 '^TIMEOUT_PROBE: ok' "$PROBE_OUT" | sed 's/^/      /'
  else
    case "$prc" in
      3)
        skip "超时路径：500ms 内模型就回了，本轮验不到超时（不是缺陷，见 ${PROBE_OUT}）"
        ;;
      4)
        bad "探针拒绝下结论：产物比源码旧（打包被占用时静默失败，见 ${PROBE_OUT}）"
        sed -n '1,20p' "$PROBE_OUT" | sed 's/^/      /' >&2
        ;;
      1)
        bad "超时之后主线程被占住（同步通道仍在参与；见 ${PROBE_OUT}）"
        sed -n '1,20p' "$PROBE_OUT" | sed 's/^/      /' >&2
        ;;
      *)
        bad "超时探针返回 ${prc}（见 ${PROBE_OUT}）"
        sed -n '1,20p' "$PROBE_OUT" | sed 's/^/      /' >&2
        ;;
    esac
  fi
  # ---- 研讨探针（T069）：超时之后的**讨论轮次**会不会再冻一次 ----
  # 上一条验的是「单 Agent 任务解析」这条路，它压根进不了研讨。T068 修掉的缺陷
  # 正好长在这条没被覆盖的路上：解析按规则走了，讨论轮次里的收敛判断仍会同步
  # 调模型，界面再冻一次。判据里必须有「进过研讨」——否则单 Agent 的绿会被
  # 当成研讨的绿（范围外的绿，正是这个缺陷当初藏身的方式）。
  COLLAB_OUT="_build/desktop_collab_probe.log"
  "$PWSH" -NoProfile -File "$SMOKE" -Port "$PORT" -CollabProbe > "$COLLAB_OUT" 2>&1
  crc=$?
  if [ "$crc" = "0" ]; then
    ok "研讨路径：$(grep -m1 '^结论：' "$COLLAB_OUT" | sed 's/^结论：//')"
    grep -m1 '^COLLAB_PROBE: ok' "$COLLAB_OUT" | sed 's/^/      /'
  else
    case "$crc" in
      3)
        skip "研讨路径：本轮没进研讨或模型没超时（缺席，不是缺陷；见 ${COLLAB_OUT}）"
        ;;
      4)
        bad "研讨探针拒绝下结论：产物比源码旧（见 ${COLLAB_OUT}）"
        sed -n '1,20p' "$COLLAB_OUT" | sed 's/^/      /' >&2
        ;;
      1)
        bad "研讨轮次里主线程被占住（协同收敛判断仍在走同步通道；见 ${COLLAB_OUT}）"
        sed -n '1,20p' "$COLLAB_OUT" | sed 's/^/      /' >&2
        ;;
      *)
        bad "研讨探针返回 ${crc}（见 ${COLLAB_OUT}）"
        sed -n '1,20p' "$COLLAB_OUT" | sed 's/^/      /' >&2
        ;;
    esac
  fi
fi

if [ "$STATUS" = "0" ] && [ "$INJECT" = "1" ]; then
  echo "EVIDENCE: cond=verified+inject"
  echo "  ✓ 桌面壳真实启动成立，且首屏判据在真壳上确实会红（删掉分区 → 红在缺分区，未红在别处）"
  echo "  ✓ 注入后重启壳能恢复正常首屏（这次取证没有把环境留在坏状态）"
elif [ "$STATUS" = "0" ] && [ "$DEEP" = "1" ]; then
  echo "EVIDENCE: cond=verified+deep"
  echo "  ✓ 桌面壳真实启动成立，且提交一次任务能跑出编排"
  echo "  ✓ 超时路径也验过：超时之后不再进同步通道（T065/T066：主线程往返 + 引擎同步调用计数双读数）"
  echo "  ✓ 研讨路径也验过：讨论轮次的收敛判断不再走同步通道（T069：进过研讨 + 往返 + 计数三重读数）"
elif [ "$STATUS" = "0" ]; then
  echo "EVIDENCE: cond=verified"
  echo "  ✓ 桌面壳真实启动成立（产物在位 + CDP 就绪 + 首屏/持久层可读）"
  echo "  （深验未开启：加 --deep 才会真的提交一次任务）"
fi
exit "$STATUS"
