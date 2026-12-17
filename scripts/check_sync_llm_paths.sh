#!/usr/bin/env bash
# G16（T067）：引擎里每一处「同步 LLM 调用」都必须落在 sync_llm_calls 的账上。
#
# 为什么需要这道门禁：
#   T066 把界面路径上的同步通道关掉了，判据是「sync_llm_calls 差值必须为 0」。
#   但那个计数当时只记了 `run_task_text` 一处——引擎里还有第二处同步调用
#   （`execution.mbt` 的协同收敛判断，`llm_converged(adapter, …)`）。
#   于是「sync=0」只证明了提交任务那条路，没证明协同轮次里不会被同步 XHR 拖住。
#   读数只要漏一个出口，就等于给「不该发生」开了个后门。
#
# 判据：引擎源码里每个 `match self.llm {` 之后的固定窗口内必须出现
# `sync_llm_calls`。为什么按「调用形状」而不是按函数名：新增调用点的人不会
# 记得也要改门禁，但他一定会写 `match self.llm`——把判据挂在必然出现的形状上。
#
# 为什么窗口是 6 行而不是 1 行：两种调用点的写法不同（一处先记账再 match，
# 一处 match 之后在块里记账），留出注释与缩进的空间，但**不允许跑到别处去**。
#
# 为什么 total=0 也判红：扫不到任何调用点，说明扫描本身失效了（路径改了、
# 缩进改了、函数签名改了）——「没找到」不是「没问题」。
set -euo pipefail
cd "$(dirname "$0")/.."

WINDOW=6
TARGET="core/engine"

# 扫一个目录，输出 "<总调用点数> <未记账数>"；未记账的逐条打到 stderr。
scan_dir() {
  local dir="$1" total=0 bad=0 nums ln f
  for f in "$dir"/*.mbt; do
    [ -e "$f" ] || continue
    case "$f" in *_test.mbt|*_wbtest.mbt) continue ;; esac
    nums=$(grep -n 'match self\.llm[[:space:]]*{' "$f" 2>/dev/null | cut -d: -f1 || true)
    for ln in $nums; do
      total=$((total + 1))
      # 认「有效语句」而不是「出现这个词」：第一版用 `grep -q sync_llm_calls`，
      # 结果把**注释掉的**那一行也算成记账（负向取证时原样放行）——
      # 又是「关键词判据把否定句也算命中」（D67 同族）。所以要求行首是赋值。
      if ! sed -n "${ln},$((ln + WINDOW))p" "$f" |
        grep -Eq '^[[:space:]]*self\.sync_llm_calls[[:space:]]*='; then
        bad=$((bad + 1))
        echo "UNACCOUNTED ${f}:${ln}" >&2
      fi
    done
  done
  echo "$total $bad"
}

run_selftest() {
  local tmp rc=0
  tmp=$(mktemp -d)
  # 用双引号立即展开路径：`set -u` 下 `$tmp` 是函数局部变量，
  # 单引号的 trap 会在进程退出时才发现它已经不在了（unbound variable）。
  trap "rm -rf '$tmp'" EXIT

  mkdir -p "$tmp/good" "$tmp/bad" "$tmp/empty"
  cat >"$tmp/good/a.mbt" <<'MOON'
let v = match self.llm {
  Some(adapter) => {
    self.sync_llm_calls = self.sync_llm_calls + 1
    adapter.parse()
  }
  None => None
}
MOON
  cat >"$tmp/bad/a.mbt" <<'MOON'
let v = match self.llm {
  Some(adapter) => adapter.parse()
  None => None
}
MOON
  cat >"$tmp/empty/a.mbt" <<'MOON'
let v = 1
MOON

  local got
  got=$(scan_dir "$tmp/good" 2>/dev/null)
  if [ "$got" = "1 0" ]; then
    echo "  ✓ 记账了就通过（1 处、0 未记账）"
  else
    echo "  ✗ 记账了却被判不通过：$got" >&2
    rc=1
  fi

  got=$(scan_dir "$tmp/bad" 2>/dev/null)
  if [ "$got" = "1 1" ]; then
    echo "  ✓ 没记账就抓住（1 处、1 未记账）"
  else
    echo "  ✗ 没记账却没抓住：$got" >&2
    rc=1
  fi

  got=$(scan_dir "$tmp/empty" 2>/dev/null)
  if [ "$got" = "0 0" ]; then
    echo "  ✓ 没有调用点就报 0 处（由主流程判红，不当通过）"
  else
    echo "  ✗ 空目录读数不对：$got" >&2
    rc=1
  fi

  return "$rc"
}

if [ "${1:-}" = "--selftest" ]; then
  echo "▶ G16 自检（记账/未记账/无调用点三种样本）"
  run_selftest
  rc=$?
  if [ "$rc" = "0" ]; then
    echo "自检：全部通过"
  else
    echo "自检：失败" >&2
  fi
  exit "$rc"
fi

echo "▶ 引擎同步 LLM 调用记账（${TARGET}：每处 match self.llm 都必须在 ${WINDOW} 行内记账）"
read -r total bad <<<"$(scan_dir "$TARGET" 2>/dev/null)"
if [ "${total:-0}" = "0" ]; then
  echo "✗ 没扫到任何调用点：扫描规则失效了（不是「没有问题」）" >&2
  exit 1
fi
if [ "${bad:-0}" != "0" ]; then
  scan_dir "$TARGET" >/dev/null
  echo "✗ ${bad}/${total} 处同步 LLM 调用没有记进 sync_llm_calls" >&2
  exit 1
fi
echo "✓ 引擎里 ${total} 处同步 LLM 调用全部记账（读数不漏出口）"
