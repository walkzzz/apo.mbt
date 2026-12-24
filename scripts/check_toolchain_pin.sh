#!/usr/bin/env bash
# G22 工具链版本对照（T093/D138）。
#
# 起因是一轮真实的红：CI 的 stable_check 在 ubuntu/macos/windows 三个平台同时红在**第一步**
# `format diff`（`moon fmt` 之后 `git diff --exit-code` 不干净，7 个文件），而本机
# `moon fmt --check` 是绿的；把本机升到当时的最新 stable 后，在 LF 检出上跑同一个
# `moon fmt` 也是零 diff。也就是说两边跑的**不是同一版 formatter**，而
# `moonbit-community/setup-moonbit` 的 version 输入只认 latest|nightly|pre-release——
# 钉不住具体版本。远端红在第一步，就把后面所有步骤的证据都遮住了。
#
# 修法：版本写进仓库根目录的 `moon-toolchain.txt`，CI 用 `.github/actions/moonbit`
# （composite）按它装。本脚本保证这四件事同时成立：
#   ① `moon-toolchain.txt` 里有一行像版本号的东西；
#   ② 没有任何 workflow 还在用那个钉不住版本的 action；
#   ③ 该装工具链的 workflow 都走 `.github/actions/moonbit`，且 composite 真的读这个文件；
#   ④ 本机 `moon version` 与文件一致——否则「本机绿」又会推不出「远端绿」。
#
# 退出码：0 全过 / 1 有问题 / 2 用法错误。
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${HERE}/.." && pwd)"
SELFTEST=0
for arg in "$@"; do
  case "${arg}" in
    --selftest) SELFTEST=1 ;;
    --update)   echo "✗ G22 没有 --update：版本是判断，不是抄写（要改就改 moon-toolchain.txt）" >&2; exit 2 ;;
    *) echo "✗ 未知参数：${arg}" >&2; exit 2 ;;
  esac
done

PIN_RE='^0\.1\.[0-9]{8}$'
UNPINNED_ACTION='setup-moonbit'

pin_of() {
  # 取第一行非注释、非空的内容；注释可以写原因，不许混版本号。
  [ -f "$1/moon-toolchain.txt" ] || return 1
  sed -e 's/\r$//' "$1/moon-toolchain.txt" | grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' | head -1
}

local_moon_ver() {
  # 本机版本：`moon version --all` 第一行形如 `moon 0.1.20261218 (6ec65ea 2026-12-18) ...`。
  # 允许用环境变量顶掉，只为自检能造假（真跑永远读本机）。
  if [ -n "${APO_MOON_VER:-}" ]; then printf '%s\n' "${APO_MOON_VER}"; return 0; fi
  local line
  line="$(moon version --all 2>/dev/null | head -1 || true)"
  printf '%s\n' "$(printf '%s' "${line}" | awk '{print $2}')"
}

check_all() {
  local root="$1" bad=0 pin ver wf

  pin="$(pin_of "${root}")" || { echo "✗ 没有 moon-toolchain.txt（版本真值源）" >&2; return 1; }
  if ! printf '%s' "${pin}" | grep -Eq "${PIN_RE}"; then
    echo "✗ moon-toolchain.txt 的版本行不像版本号：[$pin]（期望 0.1.YYYYMMDD）" >&2
    bad=1
  fi

  # ② 旧 action 必须清零：它只认通道，钉不住版本，留着就会悄悄漂。
  local stale
  stale="$(grep -rl "${UNPINNED_ACTION}" "${root}/.github/workflows" 2>/dev/null | sed -e "s#${root}/##" || true)"
  if [ -n "${stale}" ]; then
    echo "✗ 还有 workflow 在用 ${UNPINNED_ACTION}（钉不住版本）：${stale}" >&2
    bad=1
  fi

  # ③ 装工具链的地方都得走 composite，且 composite 必须读这个文件。
  for wf in "${root}"/.github/workflows/*.yml; do
    [ -f "${wf}" ] || continue
    if grep -qE '^\s+uses: actions/checkout' "${wf}"; then
      if ! grep -q '\./\.github/actions/moonbit' "${wf}"; then
        echo "✗ $(basename "${wf}") 有 checkout 却没走 ./.github/actions/moonbit" >&2
        bad=1
      fi
    fi
  done
  if ! grep -q 'moon-toolchain.txt' "${root}/.github/actions/moonbit/action.yml" 2>/dev/null; then
    echo "✗ composite action 没有读 moon-toolchain.txt" >&2
    bad=1
  fi

  # ④ 本机与文件一致。
  ver="$(local_moon_ver)"
  if [ -z "${ver}" ]; then
    echo "✗ 读不到本机 moon 版本（moon version --all 第一行）" >&2
    bad=1
  elif [ "${ver}" != "${pin}" ]; then
    echo "✗ 本机 moon ${ver} ≠ 钉住的 ${pin}——两边 formatter 不是同一版时，「本机 fmt 绿」推不出「远端 fmt 绿」" >&2
    echo "  修法：按 moon-toolchain.txt 装同一版（官方安装脚本的 MOONBIT_INSTALL_VERSION / 位置参数），或改那一行并提交" >&2
    bad=1
  fi

  if [ "${bad}" -eq 0 ]; then
    echo "✓ 工具链版本三处一致：moon-toolchain.txt=${pin} / workflow 全走 composite / 本机 moon=${ver}"
  fi
  return "${bad}"
}

if [ "${SELFTEST}" -eq 1 ]; then
  bad=0
  ok() { if [ "$1" -eq 0 ]; then echo "  ✓ $2"; else echo "  ✗ $2"; bad=$((bad + 1)); fi; }
  T="$(mktemp -d)"
  trap 'rm -rf "${T}"' EXIT
  mkdir -p "${T}/.github/workflows" "${T}/.github/actions/moonbit"

  seed() {
    # $1 = 版本行；$2 = workflow 里写什么；$3 = composite 读不读文件
    printf '# 注释\n%s\n' "$1" > "${T}/moon-toolchain.txt"
    printf 'steps:\n      - uses: actions/checkout@v4\n      - uses: %s\n' "$2" > "${T}/.github/workflows/w.yml"
    if [ "$3" = 'read' ]; then
      printf 'run: pin=$(cat moon-toolchain.txt)\n' > "${T}/.github/actions/moonbit/action.yml"
    else
      printf 'run: echo no-pin\n' > "${T}/.github/actions/moonbit/action.yml"
    fi
  }

  # ① 三项都对齐 → 绿
  seed '0.1.20261218' './.github/actions/moonbit' read
  APO_MOON_VER=0.1.20261218 check_all "${T}" >/dev/null 2>&1
  ok $? '一致时为绿（版本 / composite / 本机三处对齐）'

  # ② 版本行不是版本号 → 红
  seed 'latest' './.github/actions/moonbit' read
  APO_MOON_VER=latest check_all "${T}" >/dev/null 2>&1
  [ $? -ne 0 ] && r=0 || r=1
  ok "${r}" '版本行写成 latest 会红（通道不是版本）'

  # ③ workflow 里还在用 setup-moonbit → 红
  seed '0.1.20261218' 'moonbit-community/setup-moonbit@deadbeef' read
  APO_MOON_VER=0.1.20261218 check_all "${T}" >/dev/null 2>&1
  [ $? -ne 0 ] && r=0 || r=1
  ok "${r}" '重新引入 setup-moonbit 会红（钉不住版本）'

  # ④ composite 不读文件 → 红
  seed '0.1.20261218' './.github/actions/moonbit' noread
  APO_MOON_VER=0.1.20261218 check_all "${T}" >/dev/null 2>&1
  [ $? -ne 0 ] && r=0 || r=1
  ok "${r}" 'composite 不读 moon-toolchain.txt 会红'

  # ⑤ 本机版本与文件不一致 → 红（这条是本轮缺陷的正身）
  seed '0.1.20261218' './.github/actions/moonbit' read
  APO_MOON_VER=0.1.20261126 check_all "${T}" >/dev/null 2>&1
  [ $? -ne 0 ] && r=0 || r=1
  ok "${r}" '本机 0.1.20261126 ≠ 钉住的 0.1.20261218 会红（D138 的正身）'

  # ⑥ 没有 moon-toolchain.txt → 红（零输入不算通过）
  rm -f "${T}/moon-toolchain.txt"
  APO_MOON_VER=0.1.20261218 check_all "${T}" >/dev/null 2>&1
  [ $? -ne 0 ] && r=0 || r=1
  ok "${r}" '没有版本文件会红（零输入不算通过）'

  echo "自检六条：$([ "${bad}" -eq 0 ] && echo 全部通过 || echo "${bad} 条未过")"
  [ "${bad}" -eq 0 ] || exit 1
  exit 0
fi

check_all "${ROOT}"
