#!/usr/bin/env bash
# G17（T073）：文档里说过的数字，必须与代码里的常量一致。
#
# 为什么需要它：这几个数字被复述了很多轮——「命令表（16 条斜杠命令）」、「默认 60 秒」、
# 「轮次上限 10」。每个都只有一个代码真值，但没有任何东西拦着它们漂移：改了常量、
# 忘了改 README，文档就开始撒谎，而其他门禁全都还是绿的。
# 只核对「有唯一真值」的数字，不做全文数字扫描——示例里的一次性读数（比如实测阈值 4s）
# 不是契约，把它们也拦下来只会逼人删掉有用的证据。
#
# 用法：bash scripts/check_doc_constants.sh [--selftest]

set -uo pipefail

ROOT=${APO_DOC_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}

if [[ "${1:-}" == "--selftest" ]]; then
  tmp=$(mktemp -d)
  trap "rm -rf $tmp" EXIT
  mkdir -p "$tmp/core/engine" "$tmp/core/orchestration"
  printf '%s\n' \
    'pub const DEFAULT_HEARTBEAT_TIMEOUT_MS : Int64 = 60_000L' \
    'fn help_text() -> String { "APO 命令表（2）：/help 命令表 | /exit 退出" }' \
    > "$tmp/core/engine/engine.mbt"
  printf '%s\n' 'pub const DEFAULT_MAX_ROUNDS : Int32 = 10' \
    > "$tmp/core/orchestration/orchestrator.mbt"

  # 分支一：三处都一致 → 不报错
  printf '%s\n' \
    '## 3. 命令表（2 条斜杠命令）' \
    '**心跳阈值（`?hb=<秒>`）**：默认 60 秒。' \
    '预期：达到轮次上限 10 未收敛' \
    > "$tmp/README.md"
  if APO_DOC_ROOT="$tmp" bash "$0" > /dev/null 2>&1; then
    echo "  ✓ 一致时不报错"
  else
    echo "  ✗ 一致时报错"
    exit 1
  fi

  # 分支二：文档里的心跳秒数与常量不符 → 必须红
  printf '%s\n' \
    '## 3. 命令表（2 条斜杠命令）' \
    '**心跳阈值（`?hb=<秒>`）**：默认 30 秒。' \
    '预期：达到轮次上限 10 未收敛' \
    > "$tmp/README.md"
  if APO_DOC_ROOT="$tmp" bash "$0" > /dev/null 2>&1; then
    echo "  ✗ 心跳不一致却通过"
    exit 1
  else
    echo "  ✓ 心跳不一致会红"
  fi

  # 分支三：命令表条数与 /help 文案不符 → 必须红
  printf '%s\n' \
    '## 3. 命令表（3 条斜杠命令）' \
    '**心跳阈值（`?hb=<秒>`）**：默认 60 秒。' \
    '预期：达到轮次上限 10 未收敛' \
    > "$tmp/README.md"
  if APO_DOC_ROOT="$tmp" bash "$0" > /dev/null 2>&1; then
    echo "  ✗ 命令数不一致却通过"
    exit 1
  else
    echo "  ✓ 命令数不一致会红"
  fi
  exit 0
fi

ENGINE="$ROOT/core/engine/engine.mbt"
ORCH="$ROOT/core/orchestration/orchestrator.mbt"
README="$ROOT/README.md"

for f in "$ENGINE" "$ORCH" "$README"; do
  if [[ ! -f "$f" ]]; then
    echo "✗ 缺少文件：$f"
    exit 1
  fi
done

fail=0
ok() { echo "  ✓ $1"; }
bad() {
  echo "  ✗ $1"
  fail=1
}

# ---- 代码真值 ----

hb_ms=$(grep -oE 'DEFAULT_HEARTBEAT_TIMEOUT_MS *: *Int64 *= *[0-9_]+' "$ENGINE" 2>/dev/null \
  | head -1 | grep -oE '[0-9_]+$' | tr -d '_' || true)
if [[ -z "$hb_ms" ]]; then
  echo "✗ 找不到 DEFAULT_HEARTBEAT_TIMEOUT_MS 的定义（engine.mbt）"
  exit 1
fi
hb_sec=$((hb_ms / 1000))

rounds=$(grep -oE 'DEFAULT_MAX_ROUNDS *: *Int32 *= *[0-9_]+' "$ORCH" 2>/dev/null \
  | head -1 | grep -oE '[0-9_]+$' | tr -d '_' || true)
if [[ -z "$rounds" ]]; then
  echo "✗ 找不到 DEFAULT_MAX_ROUNDS 的定义（orchestrator.mbt）"
  exit 1
fi

# /help 文案自称的条数 vs 文案里真实列出的命令数：这两者先自洽，再和文档比。
help_claim=$(grep -oE 'APO 命令表（[0-9]+）' "$ENGINE" 2>/dev/null | head -1 \
  | grep -oE '[0-9]+' || true)
# 只在「APO 命令表（N）」那一行里数命令：分隔符是「：/」或「 | /」，中间可能有空格。
# 全文件数会把别的行里的 /xxx 也算进来（第一版就是这么数出的 16，恰好等于真值——
# 一个凑巧对上的读数比错的读数更危险）。
help_line=$(grep -E 'APO 命令表（[0-9]+）' "$ENGINE" 2>/dev/null | head -1 || true)
help_count=$(printf '%s' "$help_line" | grep -oE '[|：][[:space:]]*/[a-z]+' | grep -c '^' || true)
if [[ -z "$help_claim" ]]; then
  echo "✗ 找不到 /help 文案里的「APO 命令表（N）」"
  exit 1
fi
if [[ "$help_claim" != "$help_count" ]]; then
  bad "命令表自相矛盾：/help 自称 $help_claim 条，文案里实际列了 $help_count 条"
else
  ok "命令表自洽：/help 自称 $help_claim 条，实际列出 $help_count 条"
fi

# ---- 文档声明 ----

doc_hb=$(grep -E '心跳' "$README" 2>/dev/null | grep -oE '默认 [0-9]+ 秒' | head -1 \
  | grep -oE '[0-9]+' || true)
doc_rounds=$(grep -oE '轮次上限 [0-9]+' "$README" 2>/dev/null | head -1 \
  | grep -oE '[0-9]+' || true)
doc_cmds=$(grep -oE '命令表（[0-9]+ 条' "$README" 2>/dev/null | head -1 \
  | grep -oE '[0-9]+' || true)

# 文档没写 → 跳过（不强制文档必须复述，只要求「写了就得对」）
if [[ -z "$doc_hb" ]]; then
  ok "README 未复述默认心跳秒数（跳过）"
elif [[ "$doc_hb" == "$hb_sec" ]]; then
  ok "默认心跳：代码 ${hb_sec}s = README ${doc_hb}s"
else
  bad "默认心跳漂移：代码 ${hb_sec}s ≠ README ${doc_hb}s（README.md）"
fi

if [[ -z "$doc_rounds" ]]; then
  ok "README 未复述轮次上限（跳过）"
elif [[ "$doc_rounds" == "$rounds" ]]; then
  ok "轮次上限：代码 $rounds = README $doc_rounds"
else
  bad "轮次上限漂移：代码 $rounds ≠ README ${doc_rounds}（README.md）"
fi

if [[ -z "$doc_cmds" ]]; then
  ok "README 未复述命令表条数（跳过）"
elif [[ "$doc_cmds" == "$help_count" ]]; then
  ok "命令表条数：代码 $help_count = README $doc_cmds"
else
  bad "命令表条数漂移：代码 $help_count ≠ README ${doc_cmds}（README.md）"
fi

if [[ "$fail" -eq 0 ]]; then
  echo "✓ 文档读数与代码常量一致（命令 $help_count 条 / 心跳 ${hb_sec}s / 轮次上限 ${rounds}）"
  exit 0
fi
echo "✗ 文档里有数字与代码常量不一致（改常量就要改文档，或改文档就要改常量）"
exit 1
