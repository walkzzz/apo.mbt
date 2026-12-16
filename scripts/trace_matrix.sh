#!/usr/bin/env bash
# APO 需求—实现—用例三点对齐门禁（TESTING.md §4 / 测试系统理论 L3 决策层）。
#
# 理论依据：测试系统的失效模式之一是「用例很绿，但它验的不是规范要求的东西」。
# 光看覆盖率只能回答「代码有没有被执行」，回答不了「每条需求有没有人守着」。
# 本脚本把 spec.md 里的 FR/SC 编号当作锚点，检查三件事是否对齐：
#
#   规范编号 → 代码引用（core/**/*.mbt 非测试文件）→ 用例引用（*_test.mbt / *_wbtest.mbt）
#
# 判定：
#   ✅ closed   代码有锚点、用例有锚点
#   ⚠  untested 代码有锚点、用例没有（需求没人守）
#   ⚠  orphaned 用例有锚点、代码没有（用例验的东西不在实现里）
#   ❌ missing  两边都没有（规范写了、没人做）
#
# 白名单（SPEC_PENDING）：规范已定义但实现排期在后续阶段的需求，
# 必须显式列出并写原因——不静默通过，这是「不做假绿」的底线。
#
# 用法：bash scripts/trace_matrix.sh [--enforce]
#   --enforce 存在非白名单缺口时 exit 1（默认只报告）
set -euo pipefail

cd "$(dirname "$0")/.."

SPEC="spec/apo-orchestrator/spec.md"
OUT="_build/trace-matrix.txt"
ENFORCE=0
for arg in "$@"; do
  case "$arg" in
    --enforce) ENFORCE=1 ;;
    *) echo "未知参数: $arg" >&2; exit 2 ;;
  esac
done

[ -f "$SPEC" ] || { echo "规范文件不存在：$SPEC" >&2; exit 2; }

# 规范已定义、实现排期在后续阶段（US-8 示例 Agent / US-9 前端与部署）的需求。
# 键=编号，值=原因。补完实现后必须从白名单移除，否则门禁失去意义。
declare -A SPEC_PENDING=(
  # 目前为空：T045 起 FR-027 / SC-009 改由「显式验证器」形态闭环（见下方 VERIFIERS）。
  # 机制保留——将来若再出现「规范已定义、实现排期在后续阶段」的需求，仍必须在这里显式列出并写原因。
)

# 显式验证器（T045）：某些需求的验收形态注定不是单元测试——没有哪个 *_test.mbt 能证明
# 「Pages 打开能跑」或「桌面 exe 能起窗口」。这类编号可以声明一个验证器脚本，但必须同时满足四条，
# 否则仍按 untested 处理（防「写个脚本就算闭环」的捷径）：
#   ① 脚本存在且非空；② 脚本内出现该编号锚点（可追溯）；③ 脚本被 quality_gate.sh 真正调用（进门槛，不是搁货架）；
#   ④ 脚本在 TESTING.md 里被登记为证据形态（读者能顺着规范找到它）。
# 键=编号，值="脚本路径|它证明什么"。
declare -A VERIFIERS=(
  [FR-027]="scripts/check_distribution.sh|Pages 产物完整可静态托管、桌面工程配置齐备、native 入口与 CDP 验收脚本在位"
  [SC-009]="scripts/check_distribution.sh|三形态交付契约：本地/Pages 由 dist 产物证明，桌面由 proton 工程 + 产物（在则校验、不在则如实跳过）证明"
)
IDS=$(grep -oE '\b(FR|SC)-[0-9]{3}\b' "$SPEC" | sort -u)

mkdir -p _build
: > "$OUT"
{
  echo "需求—实现—用例三点对齐矩阵（$(date '+%Y-%m-%d %H:%M')）"
  echo "规范：$SPEC"
  echo ""
  printf '%-9s %-6s %-6s %-10s %s\n' "编号" "代码" "用例" "判定" "说明"
} >> "$OUT"

MISSING=0
UNTESTED=0
ORPHANED=0
CLOSED=0
CLOSED_V=0
GAPS=""

for id in $IDS; do
  # 代码引用：核心与外壳/门禁实现（排除测试文件；CI 与脚本也是实现的一部分）
  code=$(grep -rho "$id" core shell cmd scripts .github \
    --include='*.mbt' --include='*.sh' --include='*.yml' --include='*.mjs' \
    --include='*.css' --include='*.html' \
    --exclude='*_test.mbt' --exclude='*_wbtest.mbt' 2>/dev/null | wc -l | tr -d ' ') || true
  # 用例引用：所有测试文件（含 shell/cmd 包内的测试）
  test_ref=$(grep -rho "$id" --include='*_test.mbt' --include='*_wbtest.mbt' . 2>/dev/null | wc -l | tr -d ' ') || true

  if [ -n "${VERIFIERS[$id]:-}" ]; then
    vpath="${VERIFIERS[$id]%%|*}"
    vwhy="${VERIFIERS[$id]#*|}"
    if [ -f "$vpath" ] && [ -s "$vpath" ] \
       && grep -q "$id" "$vpath" \
       && grep -q "$vpath" scripts/quality_gate.sh \
       && grep -q "$(basename "$vpath")" TESTING.md; then
      verdict="✅ closed(v)"; CLOSED=$((CLOSED+1)); CLOSED_V=$((CLOSED_V+1))
      note="验证器 ${vpath}：$vwhy"
    else
      verdict="⚠ untested"; UNTESTED=$((UNTESTED+1))
      note="验证器未满足四条件（存在/含编号锚点/进 quality_gate/进 TESTING）：$vpath"
      GAPS="$GAPS $id(verifier-invalid)"
    fi
  elif [ -n "${SPEC_PENDING[$id]:-}" ]; then
    # 白名单优先：已明确排期在后续阶段的需求，不参与对齐判定
    verdict="⏳ pending"; note="白名单：${SPEC_PENDING[$id]}"
  elif [ "$code" -gt 0 ] && [ "$test_ref" -gt 0 ]; then
    verdict="✅ closed"; CLOSED=$((CLOSED+1)); note="代码与用例均有锚点"
  elif [ "$code" -gt 0 ]; then
    verdict="⚠ untested"; UNTESTED=$((UNTESTED+1)); note="有实现、无验收用例"
    GAPS="$GAPS $id(untested)"
  elif [ "$test_ref" -gt 0 ]; then
    verdict="⚠ orphaned"; ORPHANED=$((ORPHANED+1)); note="有用例、实现无锚点"
    GAPS="$GAPS $id(orphaned)"
  else
    verdict="❌ missing"; MISSING=$((MISSING+1)); note="规范已写、无实现无用例"
    GAPS="$GAPS $id(missing)"
  fi
  printf '%-9s %-6s %-6s %-10s %s\n' "$id" "$code" "$test_ref" "$verdict" "$note" >> "$OUT"
done

{
  echo ""
  echo "汇总：closed=${CLOSED}（含验证器形态 ${CLOSED_V}）untested=$UNTESTED orphaned=$ORPHANED missing=$MISSING pending=${#SPEC_PENDING[@]}"
  echo "缺口：${GAPS:-无}"
} >> "$OUT"

cat "$OUT"

if [ "$MISSING" -gt 0 ] || [ "$ORPHANED" -gt 0 ] || { [ "$ENFORCE" -eq 1 ] && [ "$UNTESTED" -gt 0 ]; }; then
  echo "" >&2
  echo "三点对齐未通过：见 $OUT" >&2
  exit 1
fi

echo ""
echo "三点对齐通过：无 missing / orphaned 缺口（untested 仅告警）。"


