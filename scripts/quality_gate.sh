#!/usr/bin/env bash
# APO 质量门禁（TESTING.md §5）——四层测试系统的 L3 决策层。
# 编排原则：先快后慢、fail-fast、本地与 CI 同源。
# 用法：bash scripts/quality_gate.sh [--fast] [--no-coverage]
#   --fast        只跑 native check + native test（提交前快速自检）
#   --no-coverage 跳过覆盖率分析（默认执行）
set -euo pipefail

cd "$(dirname "$0")/.."

FAST=0
NO_COV=0
for arg in "$@"; do
  case "$arg" in
    --fast) FAST=1 ;;
    --no-coverage) NO_COV=1 ;;
    *) echo "未知参数: $arg" >&2; exit 2 ;;
  esac
done

pass() { printf '  \033[32m✓\033[0m %s\n' "$1"; }
fail() { printf '  \033[31m✗\033[0m %s\n' "$1"; exit 1; }
step() { printf '\n\033[1m▶ %s\033[0m\n' "$1"; }

# Windows 上连续构建残留文件锁有两种表现：
#   1) moonc 的 `.ast/.core: Permission denied`
#   2) MSVC 链接器的 `LNK1104: 无法打开 ... .exe/.exp`
# 仅对这两类环境性错误清理 native 测试缓存并重试，不掩盖真实代码错误。
run_retry() {
  local log="$1"
  shift
  for attempt in 1 2 3; do
    if "$@" > "$log" 2>&1; then
      return 0
    fi
    if grep -qE "Permission denied|LNK1104" "$log"; then
      rm -rf _build/native/debug/test 2>/dev/null || true
      sleep 1
      continue
    fi
    return 1
  done
  return 1
}

step "G1 格式门禁：moon fmt --check（只读检查，避免 _build 文件锁）"
run_retry _build/gate_fmt.log moon fmt --check \
  && pass "格式一致" \
  || fail "存在未格式化文件（请运行 moon fmt；见 _build/gate_fmt.log）"

step "G2 静态门禁：moon check native --deny-warn"
run_retry _build/check_native.log moon check --target native --deny-warn \
  && pass "native check 0 error / 0 warning" \
  || fail "native check --deny-warn 未通过（见 _build/check_native.log）"

if [ "$FAST" -eq 1 ]; then
  step "G3 快速测试：moon test native"
  if run_retry _build/test_native.log moon test --target native; then
    grep -E "Total tests" _build/test_native.log | tail -1 || true
    grep -qE "failed: 0" _build/test_native.log \
      && pass "native 测试失败数 = 0" \
      || fail "native 测试存在失败"
  else
    fail "native 测试命令失败（见 _build/test_native.log）"
  fi
  echo ""
  echo "快速门禁全部通过。完整门禁请运行: bash scripts/quality_gate.sh"
  exit 0
fi

step "G3 四目标静态门禁：native / js / wasm / wasm-gc"
for t in native js wasm wasm-gc; do
  run_retry "_build/check_${t}.log" moon check --target "$t" --deny-warn \
    && pass "check $t" \
    || fail "check $t 未通过（见 _build/check_${t}.log）"
done

step "G4 四目标测试：moon test --target all"
if run_retry _build/test_all.log moon test --target all; then
  grep -E "Total tests" _build/test_all.log | tail -5 || true
  grep -qE "failed: 0" _build/test_all.log \
    && pass "全目标测试失败数 = 0" \
    || fail "全目标测试存在失败"
else
  fail "全目标测试命令失败（见 _build/test_all.log）"
fi

step "G5 发布态测试：moon test --target all --release"
if run_retry _build/test_release.log moon test --target all --release; then
  grep -E "Total tests" _build/test_release.log | tail -5 || true
  grep -qE "failed: 0" _build/test_release.log \
    && pass "release 测试失败数 = 0" \
    || fail "release 测试存在失败"
else
  fail "release 测试命令失败（见 _build/test_release.log）"
fi

step "G6 接口门禁：moon info"
moon info > /dev/null 2>&1 \
  && pass "接口文件已更新（请人工审阅 .mbti diff）" \
  || fail "moon info 失败"

if [ "$NO_COV" -eq 0 ]; then
  step "G7 覆盖率观测：清旧 trace → 采集 → 摘要 → 阈值检查 → 未覆盖清单"
  # MoonBit 把每次 --enable-coverage 的 trace 写为 _build/moonbit_coverage_*.txt；
  # 代码行增减后旧 trace 的 counter 长度与新编译产物不符，report 会报
  # "counter length mismatch ... remove stale coverage outputs" 假失败。
  # 采集前清理（纯构建产物，不动源码），确保 report 只读本次 trace。
  rm -f _build/moonbit_coverage_*.txt
  run_retry _build/cov_test.log moon test --enable-coverage \
    && pass "覆盖率数据已采集" \
    || fail "覆盖率采集失败（见 _build/cov_test.log）"
  moon coverage report -f summary > _build/coverage-summary.txt 2>&1 \
    && pass "覆盖率摘要已写入 _build/coverage-summary.txt" \
    || fail "覆盖率摘要生成失败"

  # 数字化阈值（TESTING.md §3/§4）：默认只告警；COV_ENFORCE=1 才阻断。
  # 基线 2026-12-07：1956/2084 = 93.9%（补测用例 + D1/D2 修复后）。告警线 90%。
  COV_LINE=$(grep -E "^Total:" _build/coverage-summary.txt | tail -1)
  COV_FRAC=$(printf '%s' "$COV_LINE" | grep -oE '[0-9]+/[0-9]+' | head -1)
  COV_WARN=${COV_WARN_THRESHOLD:-90}
  if [ -n "$COV_FRAC" ]; then
    COV_PCT=$(awk -F/ '{ printf "%.1f", $1 * 100 / $2; exit }' <<< "$COV_FRAC")
    if awk "BEGIN { exit !($COV_PCT < $COV_WARN) }"; then
      printf '  \033[33m!\033[0m 覆盖率 %s%% 低于告警线 %s%%（基线 93.9%%，见 quality-log.md）\n' \
        "$COV_PCT" "$COV_WARN"
      if [ "${COV_ENFORCE:-0}" = "1" ]; then
        fail "覆盖率阻断已开启（COV_ENFORCE=1）"
      fi
    else
      pass "覆盖率 ${COV_PCT}% ≥ 告警线 ${COV_WARN}%"
    fi
  else
    fail "无法从覆盖率摘要解析 Total 行"
  fi

  moon coverage report -f caret > _build/coverage-uncovered.log 2>&1 \
    && pass "未覆盖行清单已写入 _build/coverage-uncovered.log（观测项）" \
    || fail "未覆盖行清单生成失败"
fi

step "G8 需求—实现—用例三点对齐（trace_matrix.sh --enforce）"
# 覆盖率回答「代码有没有被执行」，回答不了「每条 FR/SC 有没有人守着」。
# 此门禁按 spec.md 编号核对：代码有锚点、用例也有锚点；白名单须显式声明。
bash scripts/trace_matrix.sh --enforce > _build/gate_trace.log 2>&1 \
  && pass "无 missing / orphaned / untested 缺口（见 _build/trace-matrix.txt）" \
  || fail "三点对齐存在缺口（见 _build/gate_trace.log）"

step "G9 Edge Cases 覆盖矩阵（check_edge_matrix.sh --enforce）"
# G8 守 FR/SC；Edge Cases 是另一份规范承诺，同样需要「spec 条目 ↔ 真实用例」对齐，
# 否则清单会随迭代腐化成一段没人核对的说明文字。
bash scripts/check_edge_matrix.sh --enforce > _build/gate_edge.log 2>&1 \
  && pass "$(tail -n 1 _build/gate_edge.log | sed 's/^✓[[:space:]]*//')" \
  || fail "Edge 矩阵与 spec 不一致或引用了不存在的用例（见 _build/gate_edge.log）"

echo ""
echo "============================================"
echo "  全部质量门禁通过（TESTING.md §3）"
echo "============================================"
