#!/usr/bin/env bash
# G24（T095）：mtest 验收套件——把「测试框架真的接上了」变成一条会红会绿的读数。
#
# 为什么需要这道门禁：`moon test` 与 mtest 是两条独立的执行通道。把 walkzzz/mtest
# 加进 moon.mod、写一个导出 `mtest_register` 的包、再写一个 runner，这三步**编译通过
# 就等于「接上了」**——但「接上了」有两种假绿：
#   ① 注册表是空的（签了名忘了注册、或注册函数没被调用）→ 0 个用例，全绿；
#   ② 用例一个都没跑（`-k` 过滤写错、suite 名对不上）→ 同样全绿。
# 所以这里的判据只有一条主线：**跑出来的用例数必须等于脚本里声明的基线**，
# 且 `failed=0`、`passed=total`。数字对不上就红，红因直接写成「少了几个/多了几个」。
#
# 另外每轮都跑一次**空执行探针**：`APO_MTEST_EMPTY=1` 让 runner 不注册任何用例，
# 此时 mtest 的 `RunSummary::gate()` 必须 BLOCK（退出码非 0）。这一条保证
# 「0 用例也算绿」不可能悄悄回来——它不是读代码相信，而是一条命令的读数。
#
# 运行：bash scripts/mtest_suite.sh [--selftest]
#   --selftest  只跑判据自检（样本日志），不编译、不跑用例。

set -uo pipefail
cd "$(dirname "$0")/.."

MOON=${MOON:-moon}
BASE_CASES=12
LOG=_build/mtest_suite.log
EMPTY_LOG=_build/mtest_suite_empty.log
SELFTEST=0
for arg in "$@"; do
  case "$arg" in
    --selftest) SELFTEST=1 ;;
    -h|--help) sed -n '1,26p' "$0"; exit 0 ;;
    *) echo "✗ 未知参数：${arg}（只支持 --selftest）" >&2; exit 2 ;;
  esac
done

pass() { printf '  \033[32m✓\033[0m %s\n' "$1"; }
fail() { printf '  \033[31m✗\033[0m %s\n' "$1" >&2; exit 1; }

# 从 `total=… passed=… failed=…` 这一行里抠一个字段；抠不到就输出空串。
# 空串不是 0：读不到计数与「计数是 0」是两件事（D145 的教训）。
field_of() { # <file> <key>
  local file="$1" key="$2"
  grep -m1 -E '^total=[0-9]+ ' "${file}" 2>/dev/null \
    | tr ' ' '\n' \
    | sed -n "s/^${key}=\([0-9][0-9]*\)$/\1/p"
}

# 判一次跑的结果。失败时把红因写全（哪个数不对、读到的原文是什么）。
judge() { # <log> <rc> <expected_cases>
  local log="$1" rc="$2" expected="$3"
  local total failed passed
  total=$(field_of "${log}" total)
  failed=$(field_of "${log}" failed)
  passed=$(field_of "${log}" passed)
  if [ -z "${total}" ]; then
    echo "读不到 total 行（日志里没有 'total=N …'）" >&2
    return 1
  fi
  if [ "${rc}" -ne 0 ]; then
    echo "runner 退出码 ${rc}（用例失败或 runner 自己报错）" >&2
    return 1
  fi
  if [ "${total}" -le 0 ]; then
    echo "跑了 0 个用例也算通过——零用例不是绿，是「什么都没验」" >&2
    return 1
  fi
  if [ "${total}" -ne "${expected}" ]; then
    echo "用例数 ${total} ≠ 基线 ${expected}（增删用例要同步改本脚本的 BASE_CASES）" >&2
    return 1
  fi
  if [ "${failed}" != "0" ]; then
    echo "有 ${failed} 个用例失败" >&2
    return 1
  fi
  if [ "${passed}" != "${total}" ]; then
    echo "passed=${passed} 但 total=${total}（有 skip/xfail 混在里面）" >&2
    return 1
  fi
  return 0
}

# --- 自检：判据本身要先被证明会红 -------------------------------------------
if [ "${SELFTEST}" -eq 1 ]; then
  dir=_build/mtest_selftest
  rm -rf "${dir}"
  mkdir -p "${dir}"
  printf 'total=12 passed=12 failed=0\n' > "${dir}/good.log"
  printf 'total=0 passed=0 failed=0\n' > "${dir}/zero.log"
  printf 'total=12 passed=11 failed=1\n' > "${dir}/failed.log"
  printf 'total=12 passed=10 failed=0\n' > "${dir}/partial.log"
  printf 'no summary here\n' > "${dir}/nothing.log"

  ok=0
  if judge "${dir}/good.log" 0 12; then
    pass "一致时不报错"
    ok=$((ok + 1))
  else
    echo "  ✗ 一致的正样本被判红" >&2
  fi
  if ! judge "${dir}/zero.log" 0 12 2>/dev/null; then
    pass "零用例会红（空执行不算通过）"
    ok=$((ok + 1))
  else
    echo "  ✗ 零用例被判绿" >&2
  fi
  if ! judge "${dir}/failed.log" 1 12 2>/dev/null; then
    pass "有失败用例会红"
    ok=$((ok + 1))
  else
    echo "  ✗ 有失败用例被判绿" >&2
  fi
  if ! judge "${dir}/partial.log" 0 12 2>/dev/null; then
    pass "passed≠total 会红（跳过混进绿里）"
    ok=$((ok + 1))
  else
    echo "  ✗ passed≠total 被判绿" >&2
  fi
  if ! judge "${dir}/nothing.log" 0 12 2>/dev/null; then
    pass "读不到 total 会红（空读数不算通过）"
    ok=$((ok + 1))
  else
    echo "  ✗ 空读数被判绿" >&2
  fi
  if ! judge "${dir}/good.log" 0 11 2>/dev/null; then
    pass "用例数与基线不符会红"
    ok=$((ok + 1))
  else
    echo "  ✗ 用例数不符被判绿" >&2
  fi
  if [ "${ok}" -eq 6 ]; then
    pass "自检六条：一致 / 零用例 / 有失败 / 跳过混绿 / 空读数 / 基线不符"
    echo "SELFTEST: mtest 6"
    exit 0
  fi
  fail "自检只有 ${ok}/6 条通过"
fi

# --- 正跑：真编译、真跑用例 -------------------------------------------------
mkdir -p _build
${MOON} run cmd/mtest_runner --target native > "${LOG}" 2>&1
rc=$?
if judge "${LOG}" "${rc}" "${BASE_CASES}"; then
  pass "mtest 套件 ${BASE_CASES} 个用例全过（total=${BASE_CASES} failed=0）"
else
  reason=$(judge "${LOG}" "${rc}" "${BASE_CASES}" 2>&1 || true)
  printf '  ---- 运行日志 ----\n' >&2
  tail -20 "${LOG}" >&2
  fail "mtest 套件不通过：${reason}（见 ${LOG}）"
fi

# 用例名必须真的印出来：`[PASSED]` 行数 == total，否则「通过了但没跑」看不出来
listed=$(grep -c '^\[PASSED\]' "${LOG}" || true)
if [ "${listed}" != "${BASE_CASES}" ]; then
  fail "日志里只有 ${listed} 条 [PASSED]，基线是 ${BASE_CASES}"
fi
pass "日志里 [PASSED] 行 ${listed} 条，与计数一致"

# --- 空执行探针：0 个用例必须 BLOCK ----------------------------------------
APO_MTEST_EMPTY=1 ${MOON} run cmd/mtest_runner --target native > "${EMPTY_LOG}" 2>&1
empty_rc=$?
if [ "${empty_rc}" -eq 0 ]; then
  fail "空注册表被判通过（退出码 0）——0 用例必须是 BLOCK"
fi
pass "空注册表被 BLOCK（退出码 ${empty_rc}）——零用例不是绿"

echo ""
echo "✓ mtest 套件与 moontest 并存：${BASE_CASES} 个用例全过，空执行被拦"
