#!/usr/bin/env bash
# G22 工具链版本对照（T093/D138，修法定稿见 D139）。
#
# 起因是一轮真实的红：CI 的 stable_check 在 ubuntu/macos/windows 三个平台同时红在**第一步**
# `format diff`（`moon fmt` 之后 `git diff --exit-code` 不干净，7 个文件），而本机
# `moon fmt --check` 是绿的，本机在 LF 检出上跑同一版也是零 diff。把两边对上之后根因很朴素：
# CI 装的是 `latest`（当时 0.1.20261218），本机停在 0.1.20261126——两个 formatter，两种排法。
#
# 钉版本试过、走不通（D139 的实测）：官方 CDN 只发通道别名，不发版本号路径——
#   binaries/0.1.20261218/moonbit-linux-x86_64.tar.gz      403
#   cores/core-0.1.20261218.tar.gz                          403
#   binaries/latest/moonbit-linux-x86_64.tar.gz             200
# 所以 `MOONBIT_INSTALL_VERSION=<ver>` 装不出指定版本（Windows 脚本会退回通道，Linux/macOS 直接 403 失败），
# 这也正是 `setup-moonbit` 的 version 输入只有 latest|nightly|pre-release 的原因。硬钉一个装不出来的版本，
# 只会把「fmt 漂移」换成「装不上」——T093 第一版的 composite 就是这么把 pages-deploy / ui_gate 弄红的。
#
# 因此改成**盯漂移**而不是假装能钉：
#   ① 仓库根 `moon-toolchain.txt` 记录「本地与 CI 共同验证过的那一版」（真值源，一行版本号）；
#   ② workflow 照旧用 setup-moonbit 装通道，但**紧跟一步** `check_toolchain_pin.sh --ci`：
#      runner 上装出来的版本与文件不一致就红，并打印「升这一行 + 跑 moon fmt 看 diff」；
#      于是上游发新版时，红在一条说得清的比对步上，而不是红在 7 个文件的 fmt 里；
#   ③ 本机 `moon version` 必须等于文件——否则「本机绿」又推不出「远端绿」。
#
# 退出码：0 全过 / 1 有问题 / 2 用法错误。
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${HERE}/.." && pwd)"
MODE=local
for arg in "$@"; do
  case "${arg}" in
    --selftest) SELFTEST=1 ;;
    --ci)       MODE=ci ;;
    --update)   echo "✗ G22 没有 --update：版本是判断，不是抄写（要改就改 moon-toolchain.txt）" >&2; exit 2 ;;
    *) echo "✗ 未知参数：${arg}" >&2; exit 2 ;;
  esac
done
SELFTEST="${SELFTEST:-0}"

PIN_RE='^0\.1\.[0-9]{8}$'
INSTALL_ACTION='setup-moonbit'
COMPARE_CMD='check_toolchain_pin.sh --ci'

pin_of() {
  # 取第一行非注释、非空的内容；注释可以写原因，不许混版本号。
  [ -f "$1/moon-toolchain.txt" ] || return 1
  sed -e 's/\r$//' "$1/moon-toolchain.txt" | grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' | head -1
}

moon_ver() {
  # `moon version --all` 第一行形如 `moon 0.1.20261218 (6ec65ea 2026-12-18) ...`。
  # 允许用环境变量顶掉，只为自检能造假（真跑永远读本机 / runner 上的 moon）。
  if [ -n "${APO_MOON_VER:-}" ]; then printf '%s\n' "${APO_MOON_VER}"; return 0; fi
  local line
  line="$(moon version --all 2>/dev/null | head -1 || true)"
  printf '%s\n' "$(printf '%s' "${line}" | awk '{print $2}')"
}

drift_hint() {
  # 版本不一致时的修法：不猜、不自动改文件，只给两步。
  echo "  上游发了新版就升这一行：moon-toolchain.txt=${2} → ${1}" >&2
  echo "  顺手验一次排版漂移：moon fmt 之后看 git diff（有 diff 说明新版改了排法，一起提交）" >&2
}

check_version() {
  # $1=root $2=期望版本 $3=实际版本 → 只判这一件事，两个模式共用。
  local root="$1" want="$2" got="$3"
  if [ -z "${got}" ]; then
    echo "✗ 读不到 moon 版本（moon version --all 第一行）" >&2
    return 1
  fi
  if [ "${got}" != "${want}" ]; then
    echo "✗ moon ${got} ≠ moon-toolchain.txt 的 ${want}" >&2
    drift_hint "${got}" "${want}"
    return 1
  fi
  return 0
}

check_ci() {
  # CI 用：runner 上装出来的版本必须等于文件。别的一概不管（workflow 结构由本机 G22 管）。
  local root="$1" pin ver
  pin="$(pin_of "${root}")" || { echo "✗ 没有 moon-toolchain.txt（版本真值源）" >&2; return 1; }
  printf '%s' "${pin}" | grep -Eq "${PIN_RE}" || {
    echo "✗ moon-toolchain.txt 的版本行不像版本号：[$pin]（期望 0.1.YYYYMMDD）" >&2
    return 1
  }
  ver="$(moon_ver)"
  check_version "${root}" "${pin}" "${ver}" || return 1
  echo "✓ runner 上的 moon=${ver} 与 moon-toolchain.txt 一致（fmt 两边同一版）"
  return 0
}

check_all() {
  local root="$1" bad=0 pin ver wf body

  pin="$(pin_of "${root}")" || { echo "✗ 没有 moon-toolchain.txt（版本真值源）" >&2; return 1; }
  if ! printf '%s' "${pin}" | grep -Eq "${PIN_RE}"; then
    echo "✗ moon-toolchain.txt 的版本行不像版本号：[$pin]（期望 0.1.YYYYMMDD）" >&2
    bad=1
  fi

  # ② 那条装不出指定版本的 composite 必须清零（它让 CI 红在装不上，而不是红在漂移）。
  if [ -e "${root}/.github/actions/moonbit/action.yml" ]; then
    echo "✗ .github/actions/moonbit 还在：官方 CDN 不供版本号路径，硬钉只会装不上（D139）" >&2
    bad=1
  fi
  local stale
  stale="$(grep -rl '\./\.github/actions/moonbit' "${root}/.github/workflows" 2>/dev/null | sed -e "s#${root}/##" || true)"
  if [ -n "${stale}" ]; then
    echo "✗ 还有 workflow 引用 ./.github/actions/moonbit：${stale}" >&2
    bad=1
  fi

  # ③ 装了工具链的 workflow，必须在装完之后紧跟一步比对（否则就是「装了但不查漂移」）。
  for wf in "${root}"/.github/workflows/*.yml; do
    [ -f "${wf}" ] || continue
    grep -q "${INSTALL_ACTION}" "${wf}" || continue
    if ! grep -q "${COMPARE_CMD}" "${wf}"; then
      echo "✗ $(basename "${wf}") 装了 ${INSTALL_ACTION} 却没有紧跟 \`${COMPARE_CMD}\`——漂移会红在 fmt 里而不是红在比对里" >&2
      bad=1
      continue
    fi
    # 顺序也要对：比对步必须排在安装步之后。
    body="$(grep -n -e "${INSTALL_ACTION}" -e "${COMPARE_CMD}" "${wf}" | head -2 | awk -F: '{print $1}' | tr '\n' ' ')"
    set -- ${body}
    if [ "$#" -eq 2 ] && [ "$1" -gt "$2" ]; then
      echo "✗ $(basename "${wf}") 的比对步排在安装步之前" >&2
      bad=1
    fi
  done

  # ④ 本机与文件一致。
  ver="$(moon_ver)"
  check_version "${root}" "${pin}" "${ver}" || bad=1

  if [ "${bad}" -eq 0 ]; then
    echo "✓ 工具链对齐：moon-toolchain.txt=${pin} / workflow 装完即比对 / 本机 moon=${ver}"
  fi
  return "${bad}"
}

if [ "${SELFTEST}" -eq 1 ]; then
  bad=0
  ok() { if [ "$1" -eq 0 ]; then echo "  ✓ $2"; else echo "  ✗ $2"; bad=$((bad + 1)); fi; }
  T="$(mktemp -d)"
  trap 'rm -rf "${T}"' EXIT
  mkdir -p "${T}/.github/workflows"

  # $1=版本行 $2=用不用 setup-moonbit $3=有没有比对步 $4=有没有 composite 目录
  seed() {
    printf '# 注释\n%s\n' "$1" > "${T}/moon-toolchain.txt"
    rm -rf "${T}/.github/actions"
    {
      printf 'jobs:\n  b:\n    steps:\n      - uses: actions/checkout@v4\n'
      [ "$2" = 'use' ]  && printf '      - uses: moonbit-community/setup-moonbit@deadbeef\n'
      [ "$3" = 'cmp' ]  && printf '      - shell: bash\n        run: bash scripts/check_toolchain_pin.sh --ci\n'
    } > "${T}/.github/workflows/w.yml"
    [ "$4" = 'composite' ] && { mkdir -p "${T}/.github/actions/moonbit"; printf 'runs:\n' > "${T}/.github/actions/moonbit/action.yml"; }
  }

  seed '0.1.20261218' use cmp none
  APO_MOON_VER=0.1.20261218 check_all "${T}" >/dev/null 2>&1
  ok $? '一致时为绿（装通道 + 紧跟比对 + 本机同一版）'

  seed 'latest' use cmp none
  APO_MOON_VER=latest check_all "${T}" >/dev/null 2>&1
  [ $? -ne 0 ] && r=0 || r=1
  ok "${r}" '版本行写成 latest 会红（通道名不是版本）'

  seed '0.1.20261218' use nocmp none
  APO_MOON_VER=0.1.20261218 check_all "${T}" >/dev/null 2>&1
  [ $? -ne 0 ] && r=0 || r=1
  ok "${r}" '装了工具链却没紧跟比对步会红（漂移无人管）'

  seed '0.1.20261218' none none composite
  APO_MOON_VER=0.1.20261218 check_all "${T}" >/dev/null 2>&1
  [ $? -ne 0 ] && r=0 || r=1
  ok "${r}" 'composite 目录复活会红（D139：装不出指定版本）'

  seed '0.1.20261218' use cmp none
  APO_MOON_VER=0.1.20261126 check_all "${T}" >/dev/null 2>&1
  [ $? -ne 0 ] && r=0 || r=1
  ok "${r}" '本机 0.1.20261126 ≠ 0.1.20261218 会红（D138 的正身）'

  rm -f "${T}/moon-toolchain.txt"
  APO_MOON_VER=0.1.20261218 check_all "${T}" >/dev/null 2>&1
  [ $? -ne 0 ] && r=0 || r=1
  ok "${r}" '没有版本文件会红（零输入不算通过）'

  echo "自检六条：$([ "${bad}" -eq 0 ] && echo 全部通过 || echo "${bad} 条未过")"
  [ "${bad}" -eq 0 ] || exit 1
  exit 0
fi

if [ "${MODE}" = 'ci' ]; then
  check_ci "${ROOT}"
  exit $?
fi

check_all "${ROOT}"
