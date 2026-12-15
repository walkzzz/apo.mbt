#!/usr/bin/env bash
# APO 逃逸率外环告警（TESTING.md §4 / quality-log.md「逃逸缺陷回写通道」）。
# 把人工回写表变成机器可判读信号：统计真实逃逸缺陷数 s 与逃逸率 e，
# 当 s 达到阈值（默认 3）时输出外环告警（非阻断，外环 = 迭代级反馈）。
#
# 用法：bash scripts/escape_watch.sh
#   ESCAPE_WARN_THRESHOLD=3   告警阈值（逃逸缺陷条数），默认 3
#   ESCAPE_ENFORCE=1          达到阈值时阻断退出（默认只告警、exit 0）
#   ESCAPE_LOG=<path>         回写日志路径，默认 spec/apo-orchestrator/quality-log.md
set -euo pipefail

cd "$(dirname "$0")/.."

LOG="${ESCAPE_LOG:-spec/apo-orchestrator/quality-log.md}"
WARN="${ESCAPE_WARN_THRESHOLD:-3}"
ENFORCE="${ESCAPE_ENFORCE:-0}"

if [ ! -f "$LOG" ]; then
  printf '逃逸监控：日志不存在 %s（视作 e=0）\n' "$LOG" >&2
  echo "escape_count=0"
  echo "blocked_count=0"
  echo "escape_rate=0"
  exit 0
fi

# 逃逸缺陷：仅统计「逃逸缺陷回写通道」章节内、ID 形如 E-001 的数据行。
# 跳过表头（ID）、分隔行（---）与占位行（—/暂无）。ID 约定见 TESTING.md §4。
ESCAPE_COUNT=$(awk '
  /^## 逃逸缺陷回写通道/ { in_sec=1; next }
  /^## /                { in_sec=0 }
  in_sec && /^\|/ {
    split($0, c, "|")
    id = c[2]
    gsub(/^[ \t]+|[ \t]+$/, "", id)
    if (id ~ /^[Ee]-[0-9]+$/) n++
  }
  END { print n+0 }
' "$LOG")

# 门禁拦截缺陷：轮次记录中「缺陷密度 d」行首个「N 例」的数字之和。
# 只取首个数字串：单元格可能写「1 例阻断（D1）+ 2 例契约缺口（D2）」，
# 若 gsub 掉所有非数字会把 D1/D2 编号也拼进去（曾得 1131 的假值）。
BLOCKED_COUNT=$(awk -F'|' '
  /^\| 缺陷密度 d \|/ {
    v = $3
    sub(/^[^0-9]*/, "", v)
    sub(/[^0-9].*$/, "", v)
    n += (v == "" ? 0 : v+0)
  }
  END { print n+0 }
' "$LOG")

TOTAL=$(( ESCAPE_COUNT + BLOCKED_COUNT ))
if [ "$TOTAL" -gt 0 ]; then
  RATE=$(awk -v s="$ESCAPE_COUNT" -v t="$TOTAL" 'BEGIN { printf "%.3f", s / t }')
else
  RATE="0"
fi

echo "escape_count=$ESCAPE_COUNT"
echo "blocked_count=$BLOCKED_COUNT"
echo "escape_rate=$RATE"

if [ "$ESCAPE_COUNT" -ge "$WARN" ]; then
  printf '\033[33m!\033[0m 外环告警：逃逸缺陷 %s 条 ≥ 阈值 %s，逃逸率 e=%s\n' \
    "$ESCAPE_COUNT" "$WARN" "$RATE" >&2
  printf '  请按 quality-log.md 四步回写：发现即登记 → 归因到层(L1/L2/L3/L4) → 补强才闭环 → 迭代回算 e\n' >&2
  if [ "$ENFORCE" = "1" ]; then
    printf '  逃逸阻断已开启（ESCAPE_ENFORCE=1）\n' >&2
    exit 1
  fi
else
  printf '逃逸监控：%s 条（阈值 %s），e=%s —— 未触发外环告警\n' \
    "$ESCAPE_COUNT" "$WARN" "$RATE"
fi
exit 0
