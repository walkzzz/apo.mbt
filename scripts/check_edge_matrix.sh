#!/usr/bin/env bash
# T030 Edge Cases 覆盖矩阵校验（L1 规范 ↔ L2 观测的防漂移环）。
#
# 问题：spec.md 的 Edge Cases 清单是「必须处理完的异常清单」，但它管不住自己——
# 新增一条 Edge 没有人写用例，或表格里的用例被重构改名，都不会有人发现。
#
# 做法：
#   1) 数 spec.md 「### Edge Cases」小节的条目数；
#   2) 数 TESTING.md 矩阵区（EDGE-MATRIX 标记之间）的行数，两数必须相等；
#   3) 矩阵里每个用例名必须真实存在于某个 *_test.mbt 的 `test "..."` 声明里。
#
# 用法：bash scripts/check_edge_matrix.sh [--enforce]
set -euo pipefail
cd "$(dirname "$0")/.."

ENFORCE=0
[ "${1:-}" = "--enforce" ] && ENFORCE=1

SPEC="spec/apo-orchestrator/spec.md"
DOC="TESTING.md"

# 1) spec Edge 条目数：从 "### Edge Cases" 到下一个二级标题之间的 "- " 行
SPEC_COUNT=$(awk '
  /^### Edge Cases/ { flag=1; next }
  /^## / { flag=0 }
  flag && /^- / { n++ }
  END { print n+0 }
' "$SPEC")

# 2) 矩阵行数：EDGE-MATRIX 标记之间的表格数据行（以 | 开头且非表头/分隔）
DOC_COUNT=$(awk '
  /EDGE-MATRIX:BEGIN/ { flag=1; next }
  /EDGE-MATRIX:END/ { flag=0 }
  flag && /^\|/ {
    if ($0 ~ /^\| *-+/) next
    if ($0 ~ /^\| *[Ee]dge|^\| *场景|^\| *#/) next
    n++
  }
  END { print n+0 }
' "$DOC")

# 3) 矩阵引用的用例名
# 只取「像用例名」的反引号词：小写开头 + 下划线的标识符。
# 这样矩阵格子里顺手写的 `TASK_REJECT` 之类常量不会误报。
NAMES=$(awk '
  /EDGE-MATRIX:BEGIN/ { flag=1; next }
  /EDGE-MATRIX:END/ { flag=0 }
  flag && /^\|/ { print }
' "$DOC" | grep -o '`[a-z][a-z0-9_]\{5,\}`' | tr -d '`' | sort -u)

MISSING=0
MISSING_LIST=""
for name in $NAMES; do
  # *_test.mbt（黑盒）与 *_wbtest.mbt（白盒）都算
  if ! grep -rqE "^test \"${name}\"" --include='*test.mbt' . 2>/dev/null; then
    MISSING=$((MISSING + 1))
    MISSING_LIST="${MISSING_LIST}    - ${name}\n"
  fi
done

echo "Edge 清单：spec ${SPEC_COUNT} 条｜矩阵 ${DOC_COUNT} 行｜引用用例 $(echo "$NAMES" | grep -c . ) 个"

STATUS=0
if [ "$SPEC_COUNT" -ne "$DOC_COUNT" ]; then
  echo "✗ Edge 条数与矩阵行数不一致：spec=${SPEC_COUNT} 矩阵=${DOC_COUNT}"
  echo "  新增/删除 Edge 时必须同步 TESTING.md 的 §4.2 矩阵。"
  STATUS=1
fi

if [ "$MISSING" -gt 0 ]; then
  echo "✗ 矩阵引用的用例在仓库里不存在："
  printf "%b" "$MISSING_LIST"
  echo "  用例改名后请同步矩阵（矩阵是承诺，不是注释）。"
  STATUS=1
fi

if [ "$STATUS" -eq 0 ]; then
  echo "✓ Edge Cases 矩阵与 spec 对齐、且每个用例真实存在"
fi

if [ "$STATUS" -ne 0 ] && [ "$ENFORCE" -eq 1 ]; then
  exit 1
fi
exit "$STATUS"
