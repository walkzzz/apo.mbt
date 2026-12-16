#!/usr/bin/env bash
# T048 CI 的测试面：在没有 GUI 系统依赖的 runner 上跑得动的那部分，并把跳过写成声明。
#
# 远端 CI 从第 1 次运行起全红，根因不是代码不对，是**这台机器不是那台机器**。
# 三条都已在本机与公开页面取证（见 spec/apo-orchestrator/quality-log.md 第三十轮）：
#
#   A. 干净检出没有依赖缓存。`moon build` 不会自己解析依赖图，0.006 秒就失败于
#      "Failed to resolve the module dependency graph"；`moon check`/`test` 只吃本地
#      registry 缓存，只有 `moon update` 会真的下载。→ build_web.sh 已补前置。
#
#   B. 必然被编译的桌面壳要 CEF。`desktop/app` 曾是全模块唯一 import
#      `moonbit-community/proton` 的包，其 native 后端要 `include/capi/cef_browser_capi.h`。
#      → **T049 已解决**：桌面壳拆成独立模块 `walkzzz/apo-desktop`（`desktop/moon.mod`），
#        主模块的依赖图里不再有 proton，按包排除的那套逻辑因此退休。
#
#   C. 更麻烦的一层：proton 的 prebuild 要 `pkg-config gtk+-3.0` 与 `x11`。它原是**模块级**
#      依赖，只要主模块 `moon.mod` 里有它，任何含 native 的目标都会触发 prebuild，
#      按包 `-p` 排除也绕不过。→ 同 B，拆模块后一并消失。
#
# 所以 auto 模式的默认目标里**已经包含 native**（T049 之后，native 不再需要 GUI 开发库）。
# 仍然不跑 native 的只有两处，且都是平台决定而不是代码决定：
#   - macOS：稳定性优先，只跑 js 与 wasm/wasm-gc（native 由 Linux job 覆盖）；
#   - Windows：native 需要 MSVC 环境，未在本仓库验证过，暂不纳入。
# 本机 G4（`--target all`）仍是全量兜底。
#
# 用法：
#   auto                  CI 安全集（默认）：四目标 check + js/wasm/wasm-gc 的 debug 与 release
#   --local-native       额外再跑一遍 native（本机用；CI 已默认包含）
#   --all-targets        全模块 `--target all`（等价 G4）
#   --print-native-pkgs  只导出 native 参测包（供需要的人复用同一份规则）
#   --targets <list>     只跑列出的目标（js / wasm / wasm-gc / native，逗号分隔）：
#                        形态是「这些目标的 check + debug + release」。
#                        用途是 T052——macOS 上把 js 与 wasm/wasm-gc 拆成两个 step，
#                        「哪一段消失」由 step 状态直接回答，而不是靠读日志猜。
#   --no-check           跳过脚本内的 check 段（workflow 里已有独立的 check step，
#                        重复跑四目标 check 只会把 step 时间拉长）。
#   --help               打印本注释。
#
# 假绿防御：moon 在包名写错时只打 Warning、报 `Total tests: 0`、**退出码 0**。
# 所以每次测试都解析 `Total tests:` 并断言 >0 且不低于下限——这条是实测踩出来的。
#
# 远端可读性：Actions 日志正文对未登录 404，但 `::error::` annotation 与 step summary
# 是公开的。所以失败时把 moon 输出的尾巴写进这两处，版本信息写成 `::notice::`。
#
# 为什么**不用 `set -e`**（T050）：macOS 的 job 在第一次 js 测试（257/257 全过）之后
# 静默退出——rc=1，但脚本自己的 ::error:: 一句没出，连 ERR trap 也没触发。也就是说
# 退出来自 `set -e` 的隐式行为，而不是我们的判定。这个脚本本来每一步都在显式判定
# （检查返回码、解析用例数、断言下限），`set -e` 只会在这之外再插一刀，且那一刀
# 在不同 bash 版本上落点不同。所以这里只保留 `-u`（防拼写错变量）与 pipefail
# （让管道里的失败不被末尾命令掩盖），退出与否一律由脚本自己决定。
set -uo pipefail
cd "$(dirname "$0")/.." 2>/dev/null || true

# 兜底注解（EXIT trap）：任何**没经过 fail()** 的退出都要留下一条注解。
# 为什么需要它：#28 的 macOS job 是 `rc=1`、日志 69 行、trace 停在「✓ check 通过（…）」，
# 远端**一条我们自己的注解都没有**——既不是 fail()（那会有「失败：…」），
# 也不是被信号杀（那会是 137/143）。说明 run_tests 之外还有别的退出路径，
# 而它此前对远端完全不可见。EXIT trap 覆盖：unbound variable、语法错、别处的 exit。
# 注意它**盖不住 SIGKILL**，也盖不住没装 handler 的 SIGTERM——那类消失只能靠
# 外部（wrapper 的 rc / notice / step summary）判断，两套机制各管一半。
# 安放在参数解析之前：连「参数写错」这种退出也要被看见。
APO_FAILED=""
on_exit() {
  local rc=$?
  if [ "$rc" -eq 0 ] || [ -n "${APO_FAILED:-}" ]; then
    return 0
  fi
  local where="rc=$rc 最后命令=${BASH_COMMAND:-?}"
  if command -v summary_block >/dev/null 2>&1; then
    summary_block "异常退出（未经 fail）" "$where"
  fi
  if command -v annotate_error >/dev/null 2>&1; then
    annotate_error "异常退出（未经 fail）" "$where" || true
  elif [ -n "${GITHUB_ACTIONS:-}" ]; then
    printf '::error::异常退出（未经 fail）：%s\n' "$where"
  fi
  return 0
}
trap on_exit EXIT

# 参数解析（T052 起支持「只跑一部分目标」）：
#   --targets js,wasm       只跑这些目标（js / wasm / wasm-gc / native，逗号分隔）
#   --no-check              跳过脚本内的四目标 check（workflow 里已有独立 check step）
# 为什么需要它：macOS 上进程会在「js 全过之后」直接消失（D53），一整段跑完才能
# 知道死活时，任何失败都只能落到「某处」；把 js 与 wasm/wasm-gc 拆成两个 step 后，
# 「哪一段消失」由 GitHub 的 step 状态直接回答，不依赖日志。
MODE="auto"
TARGETS="js wasm wasm-gc"
DO_CHECK=1
NATIVE_FLOOR=240
while [ $# -gt 0 ]; do
  case "$1" in
    auto | --local-native | --all-targets | --print-native-pkgs) MODE="$1"; shift ;;
    --targets)
      if [ $# -lt 2 ] || [ -z "$2" ]; then
        echo "✗ --targets 需要一个参数，例如 --targets js 或 --targets js,wasm,wasm-gc" >&2
        exit 2
      fi
      TARGETS=$(printf '%s' "$2" | tr ',' ' ')
      shift 2
      ;;
    --no-check) DO_CHECK=0; shift ;;
    -h | --help)
      # 打印文件头注释：到 `set -uo pipefail` 为止（行号会随改动漂移，别写死）。
      awk 'NR>1 && /^set -uo/{exit} NR>1' "$0"
      exit 0
      ;;
    *)
      echo "✗ 未知参数：${1}（可用 auto / --local-native / --all-targets / --print-native-pkgs / --targets <list> / --no-check）" >&2
      exit 2
      ;;
  esac
done

# 目标名必须是我们认识的那四个：拼错时 moon 会当成新目标去解析，错得很远。
for tgt in $TARGETS; do
  case "$tgt" in
    native | js | wasm | wasm-gc) ;;
    *)
      echo "✗ 未知目标：${tgt}（可用 native / js / wasm / wasm-gc）" >&2
      exit 2
      ;;
  esac
done

step() {
  echo ""
  echo "▶ $1"
  # 实时进度：写进 step summary 与 notice。
  # 这是「进程被外部收走」时唯一还留在远端的东西——summary 是逐行追加的，
  # 进程后来死了，之前写的行仍在；::notice:: 不占 error 注解配额。
  # #28 的 macOS job 就是「check 全过之后 2 秒 rc=1、日志 69 行、零 fail 注解」，
  # 有了这行，至少能回答「最后开始的是哪一段」。
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf -- '- `%s` ▶ %s\n' "$(date -u +%H:%M:%S 2>/dev/null || echo '--:--:--')" "$1" >> "$GITHUB_STEP_SUMMARY" 2>/dev/null || true
  fi
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    printf '::notice::▶ %s\n' "$1"
  fi
}

ensure_deps() {
  [ -d .mooncakes ] && return 0
  echo "✗ 依赖未解析（没有 .mooncakes）：先执行 moon update（需要访问 https://mooncakes.io）" >&2
  echo "  这一步和代码无关；CI 里由 workflow 的 moon update 步骤完成。" >&2
  [ -n "${GITHUB_ACTIONS:-}" ] && printf '::error::没有 .mooncakes：依赖未解析（需要 moon update）\n'
  exit 1
}

# 失败诊断落到公开可读处（本地跑是空操作）。
summary_block() {
  [ -n "${GITHUB_STEP_SUMMARY:-}" ] || return 0
  {
    echo "### $1"
    echo '```'
    printf '%s\n' "$2" | tail -60
    echo '```'
    echo ''
  } >> "$GITHUB_STEP_SUMMARY" 2>/dev/null || true
}

annotate_error() {
  [ -n "${GITHUB_ACTIONS:-}" ] || return 0
  local msg
  # 可移植性：BSD sed（macOS）不认 `\001` 这种八进制转义。此前这里用
  # `tr '\n' '\001'` + `sed 's/\001/%0A/g'`，在 macOS 上 sed 直接报错，
  # 于是**任何一次真实失败都会在「报错误」这个动作里二次失败**——job 只留下
  # 一句 "Process completed with exit code 1"，真正的原因被上报通道自己吞掉。
  # 现在换成 tr + awk（ORS 拼 %0A），两个平台语义一致。
  # 取样顺序：先「失败的用例 / 报错行」，再末 8 行。只取尾巴会被正常输出淹掉
  # （#23 的 annotation 里就只剩一串 EVENT>，看不出错在哪）。
  msg=$({
    printf '%s' "$2" | grep -E '^\[.*(failed|FAILED)|^error|Error:|panic' | head -6
    printf '%s' "$2" | tail -8
  } | tr '\n' '\002' | sed 's/%/%25/g' | awk 'BEGIN { RS = "\002"; ORS = "%0A" } { print }')
  # 不做 `${msg:0:N}` 的字节切片：moon 的输出是中文＋多字节符号，按字节切很可能
  # 切在多字节字符中间 → 非法 UTF-8 → GitHub **静默丢弃整条 annotation**。
  # #23 就是这样：脚本明明调了 fail()，远端只看到 workflow 自己那行 rc 诊断，
  # 我们的「失败：moon test …」一句都没出现。长度交给 GitHub 自己处理。
  printf '::error::%s：%s\n' "$1" "$msg"
}

fail() {  # fail <标题> <正文>
  summary_block "$1" "$2"
  annotate_error "$1" "$2" || true
  APO_FAILED=1
  exit 1
}

# 兜底：未经过 fail() 的失败也要留下位置与命令行，否则远端只剩一句通用退出码。
# 注意：不用 `set -e` 之后 ERR trap 不再由隐式退出触发，它只在显式 `||` 之外真正
# 逃出来的失败上生效——留着是保险，不作为判定依据。
on_uncaught_error() {
  local rc=$?
  local where="rc=$rc 行=$LINENO 命令=$BASH_COMMAND"
  echo "✗ 未捕获失败：$where" >&2
  summary_block "未捕获失败" "$where"
  annotate_error "未捕获失败" "$where" || true
  exit "$rc"
}
trap on_uncaught_error ERR

# 运行一次 moon test，解析并断言「真的跑了测试」。用法：run_tests <最少用例数> <moon test 参数...>
run_tests() {
  local floor="$1"
  shift
  local out total failed rc=0
  out=$(moon test "$@" 2>&1) || rc=$?
  if [ "$rc" -ne 0 ]; then
    # 先打「哪条用例失败 / 哪一行报错」，再打尾巴：只看尾巴会被正常输出淹掉
    # （#23 的 annotation 里就只剩一串 EVENT>，看不出错在哪）。
    echo "$out" | grep -E '^\[.*(failed|FAILED)|^error|Error:|panic' | head -10 || true
    echo "$out" | tail -30
    fail "失败：moon test ${*}（退出码 ${rc}）" "$out"
  fi
  total=$(echo "$out" | grep -oE 'Total tests: [0-9]+' | tail -1 | grep -oE '[0-9]+' || true)
  failed=$(echo "$out" | grep -oE 'failed: [0-9]+' | tail -1 | grep -oE '[0-9]+' || true)
  # 解析结果必须是纯数字：否则 `[ -le ]` 会报错并被当成假，等于静默放过。
  case "${total:-}" in
    '' | *[!0-9]*)
      echo "$out" | tail -20
      fail "失败：moon test ${*}（没有解析出 Total tests）" "$out"
      ;;
  esac
  case "${failed:-0}" in
    '' | *[!0-9]*) failed=0 ;;
  esac
  if [ "$total" -le 0 ]; then
    echo "$out" | grep -iE 'warning|not found' | head -5 || true
    fail "失败：moon test ${*}（0 条用例，等于没跑到）" "$out"
  fi
  if [ "$total" -lt "$floor" ]; then
    echo "$out" | grep -iE 'warning' | head -5 || true
    fail "失败：moon test ${*}（只跑 $total 条，低于下限 ${floor}）" "$out"
  fi
  if [ "$failed" -gt 0 ]; then
    echo "$out" | grep -E '^\[.*failed|FAILED' | head -10 || true
    fail "失败：moon test ${*}（$failed 条用例失败）" "$out"
  fi
  echo "  ✓ $total/${total}（moon test ${*}）"
  # 每段完成都打一条公开可读的记录。macOS 上脚本曾在「这段刚过、下一段还没开始」
  # 时直接消失（#24 的 trace 停在 failed=0，连下一条 if 的 trace 都没有），
  # 那种消失没有任何注解可查。这条 notice 让人至少能说清「最后完成的是哪一段」。
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    printf '::notice::ok %s（%s 条）\n' "$*" "$total"
  fi
}

# 包列表：用 `git ls-files` 而不是 `find`。
# 两个理由：① BSD find（macOS）不支持 `-not`，此前在 macOS 上整个列表为空、脚本按设计
# exit 1，成了远端 2 个红 job 之一；② 包列表的语义本来就是「仓库里的包」，git 索引最准，
# 天然不含 .mooncakes / .repos / _build。
# 再按 moon.pkg 里的 `supported_targets` 过滤掉 native 下不参与的包（4 个 js-only）。
# `desktop/*` 排除的理由已变：T049 之后它不属于本模块（`desktop/moon.mod` 另立模块），
# 主模块的 `-p desktop/app` 本来就没有意义。保留这一行是防「有人把包路径写回主模块」。
pkgs_for_native() {
  git ls-files '*/moon.pkg' 'moon.pkg' 2>/dev/null \
    | sed 's#/moon\.pkg$##; s#^moon\.pkg$#.#' \
    | sort -u \
    | while IFS= read -r p; do
        case "$p" in desktop/*) continue ;; esac
        f="$p/moon.pkg"
        [ "$p" = "." ] && f="moon.pkg"
        decl=$(grep -E '^[[:space:]]*supported_targets[[:space:]]*=' "$f" 2>/dev/null | head -1 || true)
        if [ -n "$decl" ] && ! printf '%s' "$decl" | grep -q 'native'; then
          continue
        fi
        printf '%s\n' "$p"
      done
}

skipped_pkgs() {
  git ls-files '*/moon.pkg' 'moon.pkg' 2>/dev/null \
    | sed 's#/moon\.pkg$##; s#^moon\.pkg$#.#' \
    | sort -u \
    | while IFS= read -r p; do
        case "$p" in desktop/*) printf '%s (独立模块 apo-desktop)\n' "$p"; continue ;; esac
        f="$p/moon.pkg"
        [ "$p" = "." ] && f="moon.pkg"
        decl=$(grep -E '^[[:space:]]*supported_targets[[:space:]]*=' "$f" 2>/dev/null | head -1 || true)
        if [ -n "$decl" ] && ! printf '%s' "$decl" | grep -q 'native'; then
          printf '%s (js-only)\n' "$p"
        fi
      done
}

if [ "$MODE" = "--print-native-pkgs" ]; then
  # 规则只写一次：workflow 里需要包列表的地方都从这里取，避免两处各写一份后分叉。
  pkgs_for_native | tr '\n' ' '
  echo ""
  exit 0
fi

if [ "$MODE" = "--all-targets" ]; then
  ensure_deps
  step "全模块四目标测试（--all-targets；T049 之后不再需要 CEF / gtk）"
  run_tests 245 --target all
  step "全模块四目标发布态测试"
  run_tests 245 --target all --release
  echo ""
  echo "✓ 四目标全部通过（桌面壳属独立模块，不在本模块的四目标里）"
  exit 0
fi

ensure_deps

# 开局就把「远端用的是哪个 moon、什么系统、哪个 bash」写成公开可读的事实。
# 版本差曾是头号嫌疑，而它本该一开始就有答案，不该靠猜。
ENV_TEXT="$(moon version --all 2>&1 | head -4; uname -srm 2>/dev/null; echo "bash ${BASH_VERSION}")"
summary_block "环境" "$ENV_TEXT"
if [ -n "${GITHUB_ACTIONS:-}" ]; then
  printf '::notice::apo ci env: %s\n' "$(printf '%s' "$ENV_TEXT" | tr '\n' ';')"
fi
echo "  moon: $(moon version 2>&1 | head -1)"

# check 段固定四目标，**不随 --targets 收缩**：check 不编 C，不需要 CEF/gtk，代价很小，
# 而 native 的静态检查是「这台机器不跑 native 测试」时唯一还留在 CI 里的 native 信号。
# （本轮改 --targets 时一度把它写成遍历 ${TARGETS}，实测日志显示只剩 js/wasm/wasm-gc，
#   native check 被静默丢掉——自己发现的回归，不是远端报的。）
step "静态检查（四目标；check 不编 C，不需要 CEF / gtk）"
if [ "$DO_CHECK" = 1 ]; then
  for tgt in native js wasm wasm-gc; do
    if ! out=$(moon check --target "$tgt" --deny-warn 2>&1); then
      echo "$out" | tail -25
      fail "失败：moon check --target $tgt --deny-warn" "$out"
    fi
  done
  echo "  ✓ check 通过（native js wasm wasm-gc，--deny-warn）"
else
  echo "  跳过 check（--no-check：由 workflow 里独立的 check step 负责）"
fi

# 跑一个可直接 `moon test --target` 的目标。
# T049 之后 native 不再需要 `-p` 限定：桌面壳已拆成独立模块，主模块的 native 编译面
# 只剩纯 MoonBit 代码，`moon test --target native` 就是全量 245 条。
# （原来那套 `pkgs_for_native | -p` 是为了绕 proton 的 CEF/gtk，现在它的存在只会多一个
#   失败面：包列表为空时脚本自己 exit 1。规则保留在 --print-native-pkgs 里备查。）
run_target() {  # run_target <tgt> [--release]
  local tgt="$1"
  shift
  local floor=240
  [ "$tgt" = js ] && floor=250
  run_tests "$floor" --target "$tgt" "$@"
}

step "测试（${TARGETS}；不编桌面壳，不需要 CEF / gtk）"
for tgt in $TARGETS; do run_target "$tgt"; done

step "发布态测试（${TARGETS}）"
for tgt in $TARGETS; do run_target "$tgt" --release; done

if [ "$MODE" = "--local-native" ]; then
  step "测试（native，本机额外一遍）"
  run_tests "$NATIVE_FLOOR" --target native
  step "发布态测试（native，本机额外一遍）"
  run_tests "$NATIVE_FLOOR" --target native --release
  echo ""
  echo "✓ 含 native 的全部目标通过"
  exit 0
fi

echo ""
echo "判定：CI 可判定项全部成立（本段目标：${TARGETS}）"
echo "- native 是否在本段里，由调用方传入的 --targets 决定：Linux job 传了 native，"
echo "  macOS / Windows job 没传。**不要把它读成「首平台差距是代码问题」**——"
echo "  桌面壳已拆成独立模块（T049），主模块的 native 只需要一个 C 编译器。"
echo "- 桌面壳（walkzzz/apo-desktop）不在本模块的测试面里：它要 CEF + gtk，属本机链。"
# 显式收尾：不用 set -e 之后，退出码由这里决定，而不是「最后一条命令碰巧成功」。
exit 0
