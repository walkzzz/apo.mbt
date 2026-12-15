#!/usr/bin/env bash
# T048 在「没有 CEF」的环境里跑得动的测试目标（CI 用；本地有 CEF 时可用 --all-targets）。
#
# 为什么需要这份脚本：远端 CI 的红不是一处，是两处，而第二处不是坏，是**依赖图太长**。
#   `moon test --target all` 会构建模块里的每个包，其中 desktop/app 依赖 proton，
#   proton 的 native 后端要编 C（`#include "include/capi/cef_browser_capi.h"`），
#   而 CEF 只在本机（打过 desktop 包）存在。于是同一份代码：本机四目标全绿，
#   CI 三平台全红——红在「没有 CEF」，不在「代码不对」。
#
# 判定依据（在本机 WSL Ubuntu 24.04 干净 clone 上逐条实测）：
#   moon check --target all          ✓ 239 tasks（check 不编 C，不需要 CEF）
#   moon test  --target js           ✓ 257/257
#   moon test  --target wasm         ✓ 245/245
#   moon test  --target wasm-gc      ✓ 245/245
#   moon test  --target native       ✗ cef_browser_capi.h: No such file or directory
#   moon test  --target native -p core/engine  ✓ 80/80（按包限定即可绕开 desktop/app）
#   moon build --target js --release ✓（但必须先 moon update，否则 registry 未初始化）
#
# 所以：native 不是不能跑，是不能「整模块」跑。本脚本按包限定，把 desktop/app 排除，
# 并把被排除的部分**打印出来**——不打印就等于假装全测过。
#
# 假绿防御：moon 在包名拼错时只打 Warning + `Total tests: 0` 并**返回 0**。
# 本脚本对每次测试都解析 `Total tests:` 并断言 >0，0 条按失败处理。
set -euo pipefail
cd "$(dirname "$0")/.." 2>/dev/null || true

MODE="${1:-auto}"
case "$MODE" in
  auto | --all-targets | --print-native-pkgs) ;;
  -h | --help)
    sed -n '2,26p' "$0"
    exit 0
    ;;
  *)
    echo "✗ 未知参数：$MODE（可用 auto / --all-targets / --print-native-pkgs）" >&2
    exit 2
    ;;
esac

step() { echo ""; echo "▶ $1"; }

# 依赖未解析时，moon check/test 会以 0.004 秒的 "module was not found in the registry" 失败，
# 看起来像代码错，其实是 runner 还没有 .mooncakes。这里提前说清楚。
# （--print-native-pkgs 只读文件系统、不碰 moon，所以不做这个前置检查。）
ensure_deps() {
  [ -d .mooncakes ] && return 0
  echo "✗ 依赖未解析（没有 .mooncakes）：先执行 moon update（需要访问 https://mooncakes.io）" >&2
  echo "  这一步和代码无关；CI 里由 workflow 的 moon update 步骤完成。" >&2
  [ -n "${GITHUB_ACTIONS:-}" ] && printf '::error::没有 .mooncakes：依赖未解析（需要 moon update）\n'
  exit 1
}

# 把关键输出写进 GitHub 的 step summary 与 annotation。
# 为什么需要这条通道：Actions 的日志正文（/commit/<sha>/checks/<job>/logs/<n>）对未登录返回 404，
# 于是「远端为什么红」长期只有嫌疑（D41 就是这么来的）。而 step summary 与 job annotation
# 都是公开可读的（`<job-annotations>` 区块未登录也能取到，实测）。
# 所以失败时的原始输出要落到这里，而不是只留在需要登录才看得到的地方。
# 本地跑没有这些变量，函数自动变成空操作。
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

# ::error:: 会渲染成 job 页面上的 annotation（公开可读）。
# 转义规则：`%` → `%25`，换行 → `%0A`。多行上限 10 条 / 64KB，所以只带最后 12 行。
annotate_error() {
  [ -n "${GITHUB_ACTIONS:-}" ] || return 0
  local msg
  msg=$(printf '%s' "$2" | tail -12 | tr '\n' '\001' | sed 's/%/%25/g; s/\001/%0A/g')
  printf '::error::%s：%s\n' "$1" "${msg:0:3000}"
}

# 运行一次 moon test，解析并断言「真的跑了测试」。
# 用法：run_tests <最少用例数> <moon test 的其余参数...>
run_tests() {
  local floor="$1"
  shift
  local out total failed
  if ! out=$(moon test "$@" 2>&1); then
    echo "$out" | tail -30
    echo "✗ moon test $* 失败" >&2
    summary_block "失败：moon test $*（退出码非 0）" "$out"
    annotate_error "moon test $* 退出码非 0" "$out"
    return 1
  fi
  total=$(echo "$out" | grep -oE 'Total tests: [0-9]+' | tail -1 | grep -oE '[0-9]+' || true)
  failed=$(echo "$out" | grep -oE 'failed: [0-9]+' | tail -1 | grep -oE '[0-9]+' || true)
  if [ -z "${total:-}" ]; then
    echo "$out" | tail -20
    echo "✗ moon test $* 没有输出 Total tests，判定为没跑到" >&2
    summary_block "失败：moon test $*（没有 Total tests 输出）" "$out"
    annotate_error "moon test $* 没有 Total tests 输出" "$out"
    return 1
  fi
  if [ "$total" -le 0 ]; then
    echo "$out" | grep -iE 'warning|not found' | head -5 || true
    echo "✗ moon test $* 跑了 0 条用例（不是通过，是没跑到——包名或过滤器写错了）" >&2
    summary_block "失败：moon test $*（0 条用例）" "$out"
    annotate_error "moon test $* 跑了 0 条用例" "$out"
    return 1
  fi
  if [ "$total" -lt "$floor" ]; then
    echo "$out" | grep -iE 'warning' | head -5 || true
    echo "✗ moon test $* 只跑了 $total 条，低于下限 $floor（疑似漏包）" >&2
    return 1
  fi
  if [ "${failed:-0}" -gt 0 ]; then
    echo "$out" | grep -E '^\[.*failed|FAILED' | head -10 || true
    echo "✗ moon test $* 有 $failed 条失败" >&2
    summary_block "失败：moon test $*（$failed 条用例失败）" "$out"
    annotate_error "moon test $* 有 $failed 条失败" "$out"
    return 1
  fi
  echo "  ✓ $total/$total（moon test $*）"
}

# 包列表：排除 .mooncakes / _build / .repos（依赖 clone 缓存）/ desktop（依赖 proton→CEF），
# 再按 moon.pkg 里的 `supported_targets` 声明过滤掉 native 下不参与的包。
#
# 为什么必须读声明：`moon test --target native -p <js-only 包>` 不是「跳过」，是**整条命令失败**——
#   Selected package(s) do not support target backend 'native': walkzzz/apo/cmd/main ([js]) …
# 于是「列白名单」这个做法本身会随包增多而变红。这里按声明自动推导，加包不用改脚本。
# 只匹配行首声明，避免被注释里的字样（如有包注释写着 "native/wasm 检查时整包跳过"）误导。
#
# 用 `xargs dirname` 而不是 `find -printf`：后者在 macOS runner 上不存在，
# 而 CI 矩阵里就有 macos——同一个脚本要在三平台跑得通，这是硬约束。
pkgs_for_native() {
  find . -name moon.pkg \
    ! -path './.mooncakes/*' \
    ! -path './.repos/*' \
    ! -path './_build/*' \
    ! -path './desktop/*' \
    ! -path './node_modules/*' \
    -print 2>/dev/null \
    | xargs -n1 dirname \
    | sed 's#^\./##' \
    | sort -u \
    | while IFS= read -r p; do
        f="$p/moon.pkg"
        [ "$p" = "." ] && f="moon.pkg"
        decl=$(grep -E '^[[:space:]]*supported_targets[[:space:]]*=' "$f" 2>/dev/null | head -1 || true)
        if [ -n "$decl" ] && ! printf '%s' "$decl" | grep -q 'native'; then
          continue
        fi
        printf '%s\n' "$p"
      done
}

# 被排除的包（打印出来，避免「没跑」被误读成「跑过了」）。
skipped_pkgs() {
  find . -name moon.pkg \
    ! -path './.mooncakes/*' \
    ! -path './.repos/*' \
    ! -path './_build/*' \
    ! -path './node_modules/*' \
    -print 2>/dev/null \
    | xargs -n1 dirname \
    | sed 's#^\./##' \
    | sort -u \
    | while IFS= read -r p; do
        case "$p" in desktop/*) printf '%s (CEF)\n' "$p"; continue ;; esac
        f="$p/moon.pkg"
        [ "$p" = "." ] && f="moon.pkg"
        decl=$(grep -E '^[[:space:]]*supported_targets[[:space:]]*=' "$f" 2>/dev/null | head -1 || true)
        if [ -n "$decl" ] && ! printf '%s' "$decl" | grep -q 'native'; then
          printf '%s (js-only)\n' "$p"
        fi
      done
}

if [ "$MODE" = "--print-native-pkgs" ]; then
  # 给 workflow 复用同一份包筛选规则（覆盖率 job 要用它，但不需要跑测试）。
  # 规则只写一次，避免「脚本里排除了 desktop，workflow 里忘了排除」这种分叉。
  pkgs_for_native | tr '\n' ' '
  echo ""
  exit 0
fi

if [ "$MODE" = "--all-targets" ]; then
  ensure_deps
  # 本机（有 CEF）：全模块四目标，和 quality_gate.sh 的 G4 一致。
  step "全模块四目标测试（--all-targets：要求本机已有 CEF）"
  run_tests 245 --target all
  step "全模块四目标发布态测试"
  run_tests 245 --target all --release
  echo ""
  echo "✓ 四目标（含 desktop/app 的 native）全部通过"
  exit 0
fi

ensure_deps

# 先把「远端用的到底是哪个 moon、什么系统、哪个 bash」写进 summary 与 notice：
# 版本差曾是本轮的头号嫌疑，而它本该是开局就能读到的事实，不该靠猜。
ENV_TEXT="$(moon version --all 2>&1 | head -4; uname -srm 2>/dev/null; echo "bash ${BASH_VERSION}")"
summary_block "环境" "$ENV_TEXT"
if [ -n "${GITHUB_ACTIONS:-}" ]; then
  printf '::notice::apo ci env: %s\n' "$(printf '%s' "$ENV_TEXT" | tr '\n' ';')"
fi
echo "  moon: $(moon version 2>&1 | head -1)"

step "静态检查（四目标；check 不编 C，不需要 CEF）"
for tgt in native js wasm wasm-gc; do
  if ! out=$(moon check --target "$tgt" --deny-warn 2>&1); then
    echo "$out" | tail -25
    summary_block "失败：moon check --target $tgt --deny-warn" "$out"
    annotate_error "moon check --target $tgt 失败" "$out"
    exit 1
  fi
done
echo "  ✓ 四目标 check 通过（--deny-warn）"

step "测试（js / wasm / wasm-gc；不需要 CEF）"
run_tests 250 --target js
run_tests 240 --target wasm
run_tests 240 --target wasm-gc

step "发布态测试（js / wasm / wasm-gc）"
run_tests 250 --target js --release
run_tests 240 --target wasm --release
run_tests 240 --target wasm-gc --release

PKGS=$(pkgs_for_native | tr '\n' ' ')
if [ -z "${PKGS// /}" ]; then
  echo "✗ 没找到任何 native 包（moon.pkg 缺失？）" >&2
  exit 1
fi
PKG_COUNT=$(pkgs_for_native | wc -l | tr -d ' ')

step "测试（native，按包限定：排除 desktop/app 与 js-only 包）"
echo "  参测包：$PKG_COUNT 个"
echo "  已排除：$(skipped_pkgs | tr '\n' ' ')"
# shellcheck disable=SC2086 # 需要按空格拆成多个 -p 参数
run_tests 240 --target native -p $PKGS

step "发布态测试（native，同样按包限定）"
# shellcheck disable=SC2086
run_tests 240 --target native --release -p $PKGS

echo ""
echo "判定：CI 可判定项全部成立"
echo "- 未覆盖：desktop/app 的 native 编译（proton 的 C FFI 要 CEF 头文件，runner 上没有）。"
echo "  它由本地 G4（有 CEF 的机器）与 G11（桌面打包产物）覆盖，CI 不假装覆盖它。"
echo "- 该包目前 0 条用例；排除它不减用例数，只减「能不能编」。"
