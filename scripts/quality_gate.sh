#!/usr/bin/env bash
# APO 质量门禁（TESTING.md §5）——四层测试系统的 L3 决策层。
# 编排原则：先快后慢、fail-fast、本地与 CI 同源。
# 用法：bash scripts/quality_gate.sh [--fast] [--no-coverage]
#   --fast        只跑 native check + native test（提交前快速自检）
#   --no-coverage 跳过覆盖率分析（默认执行）
#   --ui-only     只跑 G10 GUI 验收门禁（UI_GATE 自动置 1）
# 门禁清单：G1 fmt / G2 check native / G3 四目标 check / G4 test all / G5 test --release
#   / G6 moon info / G7 覆盖率 / G8 FR-SC 对齐 / G9 Edge 矩阵 / G11 分发形态
#   / G10 GUI 故事（UI_GATE=0 关）/ G12 多字节紧邻变量 / G13 桌面壳契约
#   / G14 桌面壳真实启动（默认含 --deep 真跑一次编排；DESKTOP_DEEP=0 退回只读）
#   / G15 远端归因（对录制判 + 构造用例自检：整 run 服务端故障 / 没派下来 / 真容量 / 局部）
#   / G16 引擎同步 LLM 调用记账（每处 match self.llm 都要记进 sync_llm_calls）
#   / G17 文档读数与代码常量对齐（16 条命令 / 默认 60s / 轮次上限 10）
#   / G18 形式化模型与代码对表 + Lean 证明编译（13 态出边 / lake build）
#   / G19 状态文案对照（13 态 × 两套出口的差异必须登记 + 全仓没有第三张中文文案表）
#   / G20 文档结构（二级标题清单对齐 / 报告 HTML 配平 / 一节一标题；D123 的护栏）
#   / G21 命令表四方对照（help 表 + parse 分支 + README + 规范 FR-002；D132 的护栏）
#   / G22 工具链版本对照（moon-toolchain.txt / 装完即比对 / composite 不许复活 / 本机 moon；D138 的护栏）
#   / G23 门禁清单对照（本文件头部 + README + dev-workflow + TESTING 与实跑 step 对表；D140 的护栏）
#   / G24 mtest 验收套件（moon run cmd/mtest_runner：用例数对基线 12 / 空注册表必须 BLOCK；T095）
#   / G25 收件箱闭环（scripts/inbox_check.sh：issue/PR 每条都要有出口；修好的必须带 fixedIn+verify；T096）
#   / G26 上游与出站账本（scripts/upstream_check.sh：behind=0 / 依赖版本漂移必须登记 / 开着的缺口带 against+repro；T097）
#   / G27 覆盖率棘轮（scripts/coverage_ratchet.sh：数字只许升，掉超过容差即红；涨了要重钉；T098）
#   / G28 覆盖率读数一致（scripts/check_coverage_consistency.sh：两份基线自洽 / CI 跑同一把尺子 / README 只许抄基线；T099）
#   / G29 门禁运行账（scripts/check_ci_gates.sh：assets/ci-gates.json 与本文件 29 道、与 CI 的 step 三方对得上；T100）
#
# 这份清单就是 G23 的「真值」之一：**它必须与下面每个 `step "G…"` 行一一对应**（T094 之前漏了 G16，
# 一个每轮都在跑的门禁不在自家目录里）。`--fast` 的第三步是 G4 的 native 子集，**不占 G 号**——
# 它以前叫「G3 快速测试」，与完整模式的「G3 四目标静态检查」共用一个号，同一地址两个含义（D142）。
set -euo pipefail

cd "$(dirname "$0")/.."

FAST=0
NO_COV=0
UI_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --fast) FAST=1 ;;
    --no-coverage) NO_COV=1 ;;
    --ui-only) UI_ONLY=1 ;;
    *) echo "未知参数: $arg" >&2; exit 2 ;;
  esac
done

pass() {
  # 空读数不许算通过（D145）：`pass "$(grep … | sed …)"` 这种写法在 grep 无命中时
  # 会打出一个**什么都没有的绿勾**——T093 改了 check_toolchain_pin.sh 的收尾文案，
  # quality_gate 还在 grep 旧文案，于是 G22 每轮都「通过」而日志里只剩一个 `✓ `。
  # 判据：绿勾必须带内容；没内容就是「没读到」，不是「没问题」。
  if [ -z "${1:-}" ]; then
    printf '  \033[31m✗\033[0m 空读数：这道门禁说通过了，却一个读数都没打出来（多半是 grep 的文案对不上脚本了）\n' >&2
    exit 1
  fi
  printf '  \033[32m✓\033[0m %s\n' "$1"
}
fail() { printf '  \033[31m✗\033[0m %s\n' "$1"; exit 1; }
warn() { printf '  \033[33m!\033[0m %s\n' "$1"; }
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

# G10 单独成函数：既能在流水线末尾跑，也能被 --ui-only 单独调用。
gate_ui() {
  step "G10 GUI 验收门禁（无人值守：ui_story_check.ps1 -Bootstrap -All）"
  # FR-027 / SC-009 的取证形态一直是缺的：GUI 断言以前要人先起静态服务与带调试端口的浏览器，
  # 于是只能挂白名单。T041 把这两步收进脚本（-Bootstrap 只起缺的那个、-Teardown 收场），
  # 现在它可以像别的门禁一样被机器跑。
  #
  # 一次约 4 分钟，需要本机有浏览器 + python（模型可选，缺了如实记跳过）。默认 auto 就会跑。
  # 跑出红默认只告警——L4 的规矩是「先告警再阻断」，UI_GATE_ENFORCE=1 才让本轮失败。
  # 三态：UI_GATE=0 显式关闭；UI_GATE=1 强制跑（跑不了要告警）；
  # 默认 auto——环境齐就自己跑，缺什么就说清缺什么。
  # 为什么默认改成 auto：摘白名单的条件是「每次都会被跑」，而「默认不跑」永远凑不出这个条件。
  if [ "${UI_GATE:-auto}" = "0" ]; then
    echo "  - 已显式关闭（UI_GATE=0）"
    return 0
  fi
  if [ ! -f dist/index.html ]; then
    echo "  - 跳过：dist/ 未构建（先跑 scripts/build_web.sh）"
    return 0
  fi
  local pwsh_bin
  pwsh_bin=$(command -v pwsh || true)
  if [ -z "$pwsh_bin" ]; then
    echo "  - 跳过：本机没有 pwsh"
    return 0
  fi
  # 环境自检：静态服务要么已在 8790 上，要么有 python 能自启；浏览器同理。
  port_open() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null && { exec 3>&-; return 0; } || return 1; }
  local have_http=0 have_br=0
  if port_open "${UI_PORT:-8790}" || command -v python >/dev/null 2>&1 || command -v python3 >/dev/null 2>&1; then
    have_http=1
  fi
  if port_open "${UI_DEBUG_PORT:-9240}"; then
    have_br=1
  elif command -v msedge >/dev/null 2>&1 \
    || [ -e "/c/Program Files (x86)/Microsoft/Edge/Application/msedge.exe" ] \
    || [ -e "/c/Program Files/Microsoft/Edge/Application/msedge.exe" ]; then
    have_br=1
  fi
  if [ "$have_http" = 0 ] || [ "$have_br" = 0 ]; then
    echo "  - 跳过：环境不具备（静态服务自启能力=${have_http}，浏览器=${have_br}；UI_GATE=1 可强制尝试）"
    return 0
  fi
  if ! port_open 11434; then
    echo "  - 注意：本地模型未在线，依赖语义解析的断言将记为「跳过」（不算通过）"
  fi
  local ui_url="http://localhost:${UI_PORT:-8790}/"
  local ui_rc=0
  set +e
  # -MaxSkip 2：模型离线时 US-7 的两条会记「跳过」，这是环境既定缺席，可以接受；
  # 但接受是有预算的——再多跳过就是别的东西没验，脚本会 exit 4（T046）。
  APO_UI_VIA=gate "$pwsh_bin" -NoProfile -File scripts/ui_story_check.ps1 -Url "$ui_url" -Bootstrap -All -MaxSkip 2 \
    > _build/gate_ui.log 2>&1
  ui_rc=$?
  # 无论断言成功与否都要收场：否则自启的服务会留在后台，下一轮被「复用」成假环境。
  "$pwsh_bin" -NoProfile -File scripts/ui_story_check.ps1 -Teardown >> _build/gate_ui.log 2>&1
  set -e
  local ui_line
  ui_line=$(grep -E '^通过 ' _build/gate_ui.log | tail -n 1 || true)
  if [ "$ui_rc" -eq 0 ]; then
    if echo "$ui_line" | grep -q '跳过'; then
      warn "UI 断言跑绿但证据不完整：${ui_line}（见 _build/gate_ui.log）"
    else
      pass "$ui_line"
    fi
  elif [ "${UI_GATE_ENFORCE:-0}" = "1" ]; then
    fail "UI 断言失败：${ui_line}（见 _build/gate_ui.log）"
  else
    warn "UI 断言失败但不阻断：${ui_line}（UI_GATE_ENFORCE=1 可阻断；见 _build/gate_ui.log）"
  fi
}

# --ui-only：直接跳到最后一道。改 UI 断言时不必等前面九道跑完。
if [ "${UI_ONLY:-0}" = "1" ]; then
  UI_GATE=1
  gate_ui
  exit 0
fi

step "G1 格式门禁：moon fmt --check（只读检查，避免 _build 文件锁）"
run_retry _build/gate_fmt.log moon fmt --check \
  && pass "格式一致" \
  || fail "存在未格式化文件（请运行 moon fmt；见 _build/gate_fmt.log）"

step "G2 静态门禁：moon check native --deny-warn"
run_retry _build/check_native.log moon check --target native --deny-warn \
  && pass "native check 0 error / 0 warning" \
  || fail "native check --deny-warn 未通过（见 _build/check_native.log）"

if [ "$FAST" -eq 1 ]; then
  # 不占 G 号：这是 G4 的 native 子集，不是一道独立判据。以前它写「G3 快速测试」，
  # 而 G3 在完整模式里是「四目标静态检查」——同一编号两个含义，读 `--fast` 日志的人
  # 会把 G3 记成「测试」（D142，T094 改）。
  step "快速模式：moon test native（G4 的 native 子集，不占 G 号）"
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
      printf '  \033[33m!\033[0m 覆盖率 %s%% 低于告警线 %s%%（真正的判据是 G27 的棘轮基线 assets/coverage-baseline.json）\n' \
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

  # G27（T098）：上面那段只**告警**——93.3% 掉到 87.5% 时它打一行黄字，全量门禁照样 rc=0
  # （T095/D150 的证据）。判据要有牙：基线落盘 `assets/coverage-baseline.json`，只许升不许降，
  # 涨了也必须重钉（否则基线腐烂成低值）。判据写在 scripts/coverage_ratchet.sh 头部。
  step "G27 覆盖率棘轮（coverage_ratchet.sh：数字只许升，掉超过容差即红，涨了要重钉基线）"
  bash scripts/coverage_ratchet.sh --selftest > _build/gate_coverage_selftest.log 2>&1 \
    && pass "覆盖率棘轮判据自检 $(grep -m1 '^SELFTEST: coverage' _build/gate_coverage_selftest.log | sed 's/^SELFTEST: coverage //')条" \
    || fail "覆盖率棘轮判据自检不过（见 _build/gate_coverage_selftest.log）"
  bash scripts/coverage_ratchet.sh > _build/gate_coverage.log 2>&1 \
    && pass "$(grep -m1 '^  ✓ 覆盖率' _build/gate_coverage.log | sed 's/^  ✓ //')" \
    || fail "覆盖率棘轮不通过（见 _build/gate_coverage.log）：掉了先补测试，涨了用 --update --reason 重钉"
fi

# G28（T099）：G27 给本机 native 那份基线装了牙，可 CI 里那段覆盖率还站着老样子——
# 步名写死「基线 86.9%」、代码里只有一个 85% 告警线、`COV_ENFORCE: "0"`。实测早就是
# 2501/2897 = 86.33%（stable_check #124 的日志），差 0.57 点没人发现，因为它只打黄字。
# 登记 D155：**同一个常量抄了两份，两份都烂了**。G28 不新增判据实现，它只判三件事：
#   1. 两份基线各自自洽（pct 与 covered/all 对得上、有理由）；
#   2. CI 的 coverage job 真的在跑**同一把尺子**（G27 的脚本 + js 基线 + 本 job 摘要），
#      且 `COV_ENFORCE` 不再复活（覆盖率在 CI 不再是「可关的告警」）；
#   3. README 里的覆盖率读数**只许从基线文件来**（正面页抄数字 = 抄了一份会腐烂的账）。
step "G28 覆盖率读数一致（check_coverage_consistency.sh：两份基线自洽 / CI 跑同一把尺子 / README 只抄基线）"
bash scripts/check_coverage_consistency.sh --selftest > _build/gate_covconsistency_selftest.log 2>&1 \
  && pass "覆盖率读数判据自检 $(grep -m1 '^SELFTEST: coverage-consistency' _build/gate_covconsistency_selftest.log | sed 's/^SELFTEST: coverage-consistency //')条" \
  || fail "覆盖率读数判据自检不过（见 _build/gate_covconsistency_selftest.log）"
bash scripts/check_coverage_consistency.sh > _build/gate_covconsistency.log 2>&1 \
  && pass "覆盖率读数一致（native/js 两份基线自洽、CI 跑同一把尺子、README 只抄基线；判据在同一形状上能判假）" \
  || fail "覆盖率读数不一致（见 _build/gate_covconsistency.log）：读数只许从基线文件来"

# G29（T100）：G23 管住了「28 道门禁都在四份清单里」，可它管的是**本地那一次**。
# CI 上到底跑了几道？此前没人算过：`stable_check.yml` 里 11 道、另 17 道只在本地跑——
# 而「只在本地跑」的实际含义是**没有人必须跑**（本机可以忘，忘了也没人红）。
# 登记 D156。G29 把这件事变成账：`assets/ci-gates.json` 逐道写明在不在 CI、凭什么，
# 两边不许对不上——说进 CI 的在 workflow 里要找到 needle，说不进的 needle 不许出现
# （防「偷偷进了 CI 而账没改」）。
step "G29 门禁运行账（check_ci_gates.sh：assets/ci-gates.json 与本文件 29 道、与 CI 的 step 三方对得上）"
bash scripts/check_ci_gates.sh --selftest > _build/gate_cigates_selftest.log 2>&1 \
  && pass "门禁运行账判据自检 $(grep -m1 '^SELFTEST: ci-gates' _build/gate_cigates_selftest.log | sed 's/^SELFTEST: ci-gates //')条" \
  || fail "门禁运行账判据自检不过（见 _build/gate_cigates_selftest.log）"
bash scripts/check_ci_gates.sh > _build/gate_cigates.log 2>&1 \
  && pass "$(grep -m1 '^  ✓ 账说得对' _build/gate_cigates.log | sed 's/^  ✓ //')；本地独有那几道都写了为什么" \
  || fail "门禁运行账对不上（见 _build/gate_cigates.log）：说的与 CI 里做的必须一致"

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

step "G11 分发形态校验（check_distribution.sh：FR-027 / SC-009 的验证器）"
# 分发类需求（Pages / 桌面三形态）的验收天然不是单元测试，G8 只认 *_test.mbt 会有两个结果：
# 一直挂白名单，或者被顺手摘掉后变成「有实现、无验收用例」。G11 是它们真正的证据形态：
# 必检项（Pages 产物 / proton 工程 / native 入口 / CDP 验收脚本）在仓库内可判定，
# 条件检项（本机构建出的 desktop exe）在则校验、不在则如实跳过——「通过」的含义被写在脚本头部。
# 本机按 any 跑（有产物就验）；CI 用 DIST_ARTIFACT_EXPECT=absent 把「缺席」写成预期，见 ui_gate.yml。
bash scripts/check_distribution.sh > _build/gate_distribution.log 2>&1 \
  && pass "$(tail -n 1 _build/gate_distribution.log | sed 's/^✓ //')" \
  || fail "分发形态校验未通过（见 _build/gate_distribution.log）"

gate_ui

step "G12 多字节字符紧邻变量展开（check_multibyte_var.sh）"
# 为什么值得单独立一道门禁（第三十四轮）：macOS 的 job 从 #19 起一直「静默消失」，
# 先后被归因为 set -e、进程被杀，直到 #29 拿到原文 `line 308: TARGETS: unbound variable`。
# 真相是 bash 3.2 把紧跟 `$var` 的多字节字符首字节并进了变量名，`set -u` 下直接退出。
# 这类缺陷在 bash 5 上完全不出现（本机、Linux、Windows 全绿），只能靠静态检查拦住。
bash scripts/check_multibyte_var.sh > _build/gate_multibyte.log 2>&1 \
  && pass "$(tail -n 1 _build/gate_multibyte.log | sed 's/^✓ //')" \
  || fail "多字节字符紧邻变量展开（bash 3.2 下会 unbound 退出；见 _build/gate_multibyte.log）"

step "G13 桌面壳契约（check_desktop_contract.sh：desktop/app 的四条带后果的决策）"
# 为什么需要它（T054）：桌面壳拆成独立模块后要 CEF，进不了 CI 的四目标，于是
# `desktop/app` 在全仓库里长期是「0 条用例 + 0 条门禁」。而它里面至少有四条决策
# 删掉不会报错、编译照样过、包照样打，但会让某个承诺失效：
# single_instance（SC-007 的 profile）、asset 而非 file（file:// 的 IndexedDB 限制）、
# 资源路径 dist/index.html（dev 与打包两处必须一致）、debug(enabled=false)。
# 它只证明契约写在代码里，不证明窗口开得起来——后者归 G4 / G10。
bash scripts/check_desktop_contract.sh > _build/gate_desktop_contract.log 2>&1 \
  && pass "$(grep -m1 '^✓ 桌面壳契约成立' _build/gate_desktop_contract.log | sed 's/^✓ //')" \
  || fail "桌面壳契约不成立（见 _build/gate_desktop_contract.log）"

step "G14 桌面壳真实启动（check_desktop_runtime.sh：产物 + CDP + 一次真实编排）"
# 为什么需要它（T059）：G13 只证明契约写在代码里，G11 只验 desktop_smoke.ps1 在位。
# 全仓库唯一能证明「窗口真能开、首屏真能读、IndexedDB 真能恢复」的脚本，此前从未被
# 任何门禁驱动过——它要人先手动启动应用，于是「它还能跑」只是记忆而不是证据。
# T060 再加两条：① 产物比源码旧就判红（否则验的是两天前那个 exe）；
# ② 默认开深验（--deep）：真的提交一次任务，让「编排能跑出来」也进证据。
# 深验会往持久层落一条任务且耗时约 10s，DESKTOP_DEEP=0 可关（只跑只读探针）。
# 产物不在时如实缺席（EVIDENCE: cond=expected-absent），**不当通过**——CI 上它永远不在。
DEEP_FLAG="--deep"
[ "${DESKTOP_DEEP:-1}" = "0" ] && DEEP_FLAG=""
# shellcheck disable=SC2086
if bash scripts/check_desktop_runtime.sh ${DEEP_FLAG} > _build/gate_desktop_runtime.log 2>&1; then
  # T083：把「陈旧判据用的是内容指纹而不是 mtime」放进摘要——判据换了却只在明细里可见，
  # 读摘要的人会以为还在用 mtime（那正是上一轮误判的判据）。
  FP_SHORT=$(grep -oE '产物指纹与当前源码一致（[0-9a-f]{12}' _build/gate_desktop_runtime.log 2>/dev/null | sed 's/.*（//' || true)
  FP_NOTE=""
  if [ -n "${FP_SHORT}" ]; then
    FP_NOTE="；产物指纹 ${FP_SHORT}…（内容判据，不用 mtime）"
  fi
  if grep -q 'EVIDENCE: cond=verified+deep' _build/gate_desktop_runtime.log; then
    # 三态而非两态：T061 实测「LLM 参与了」和「LLM 未参与」会在同一轮里同时成立
    # （一条请求失败降级 + 另一条解析成功），所以先认「已参与」，再看「未参与」。
    if grep -q 'LLM 参与本轮解析' _build/gate_desktop_runtime.log; then
      pass "桌面壳真实启动 + 一次编排（LLM 真参与：$(grep -m1 'LLM 参与本轮解析' _build/gate_desktop_runtime.log | sed 's/^ *✓ *//; s/^LLM 参与本轮解析：//')）${FP_NOTE}"
    elif grep -q 'LLM 未参与' _build/gate_desktop_runtime.log; then
      pass "桌面壳真实启动 + 一次规则模式编排（LLM 未参与，原因见 _build/desktop_deep.log）${FP_NOTE}"
    else
      pass "桌面壳真实启动 + 一次编排（LLM 判定缺席，见 _build/desktop_deep.log）${FP_NOTE}"
    fi
  elif grep -q 'EVIDENCE: cond=verified' _build/gate_desktop_runtime.log; then
    pass "桌面壳真实启动成立（只读探针；深验被 DESKTOP_DEEP=0 关闭）${FP_NOTE}"
  else
    warn "桌面壳真实启动如实缺席（产物不在或没有 pwsh；见 _build/gate_desktop_runtime.log）"
  fi
else
  fail "桌面壳真实启动失败（产物陈旧也算失败；见 _build/gate_desktop_runtime.log）"
fi

step "G15 远端归因（ci_status.sh --replay 对录制判 + --selftest 构造用例：整 run 服务端故障 / 没派下来 / 真容量 / 局部）"
# 为什么需要它（T064）：退出码 3 原来只有一句「平台侧」，而 #39/#40/#55/#56 这四次红的
# run 里 6 个 job 全都报 Internal server error——连 4 个 ubuntu job 一起挂了。把它读成
# 「macOS arm64 拿不到机器」，处置方向就变成换 macos-15-intel 或降级 macOS job，白费功夫；
# 反过来，真容量被读成整 run 故障，就会一直等一个不会自己好的队列。
# 这种误读不会让任何命令报错，只能靠用例钉住。自检纯本地：不联网、不依赖 Actions 状态。
bash scripts/ci_status.sh --replay assets/ci-runs/stable-131-attempt1.json > _build/gate_ci_classify.log 2>&1 \
  && bash scripts/ci_status.sh --selftest >> _build/gate_ci_classify.log 2>&1 \
  && pass "远端归因分类器自检 $(grep -m1 '^自检：' _build/gate_ci_classify.log | sed 's/^自检：//')（$(grep -c '^  ✓' _build/gate_ci_classify.log) 条）" \
  || fail "远端归因分类器自检不过（见 _build/gate_ci_classify.log）"

# G16（T067）：引擎里每一处同步 LLM 调用都必须记进 sync_llm_calls。
# 为什么需要它：T066 的判据是「同步调用计数差值必须为 0」，而那个计数当时只记了
# send 路径一处——execution.mbt 的协同收敛判断是第二处，读数漏了出口却仍报 0。
# 只盯着一处，等于给「不该发生」开后门。判据挂在 `match self.llm {` 这个必然出现的
# 形状上（新增调用点的人不会记得改门禁），并要求窗口内是**有效赋值语句**而不是
# 注释里出现的同一个词（第一版正是被注释骗过去的）。
step "G16 引擎同步 LLM 调用记账（check_sync_llm_paths.sh：每处 match self.llm 都要记账）"
bash scripts/check_sync_llm_paths.sh --selftest > _build/gate_sync_llm_selftest.log 2>&1 \
  && pass "同步调用记账自检 $(grep -c '^  ✓' _build/gate_sync_llm_selftest.log) 条（记账 / 未记账 / 无调用点）" \
  || fail "同步调用记账自检不过（见 _build/gate_sync_llm_selftest.log）"
bash scripts/check_sync_llm_paths.sh > _build/gate_sync_llm.log 2>&1 \
  && pass "$(grep -m1 '^✓ ' _build/gate_sync_llm.log | sed 's/^✓ //')" \
  || fail "有同步 LLM 调用没记账（见 _build/gate_sync_llm.log）"

# G17（T073）：文档里说过的数字，必须与代码里的常量一致。
# 为什么需要它：「16 条命令」「默认 60 秒」「轮次上限 10」被复述了很多轮，每个都只有
# 一个代码真值，却没有任何东西拦着它们漂移——改了常量忘了改 README，文档就开始撒谎，
# 而其他门禁全都还是绿的。只核对有唯一真值的数字，不做全文数字扫描。
step "G17 文档读数与代码常量对齐（check_doc_constants.sh：命令条数 / 默认心跳 / 轮次上限）"
bash scripts/check_doc_constants.sh --selftest > _build/gate_doc_constants_selftest.log 2>&1 \
  && pass "文档读数自检 $(grep -c '^  ✓' _build/gate_doc_constants_selftest.log) 条（一致 / 心跳漂移 / 命令数漂移）" \
  || fail "文档读数自检不过（见 _build/gate_doc_constants_selftest.log）"
bash scripts/check_doc_constants.sh > _build/gate_doc_constants.log 2>&1 \
  && pass "$(grep -m1 '^✓ ' _build/gate_doc_constants.log | sed 's/^✓ //')" \
  || fail "文档里有数字与代码常量不一致（见 _build/gate_doc_constants.log）"

# G18（T077）：形式化模型与代码对表 + 证明必须能编过。
# 为什么需要它：proof/ 里那套 Lean 证明是对**模型**的证明，而模型是 core/task/task.mbt
# 那张十三态表的抄本。抄本会漂：有人加了一个状态、改了某条出边，Lean 那边一动不动，
# lake build 依旧全绿——于是「已形式化证明」这句话就变成了假话。门禁只做机器能做的
# 两件事：逐条比对出边数、把证明编一遍。它做不到的事写在 proof/README.md 的对照表里：
# 「Lean 模型 ≡ MoonBit 语义」这一条是显式公理 A3，靠人在同一个提交里改两边。
step "G18 形式化模型与代码对表 + Lean 证明编译（check_proof.sh：13 态出边 / 规范过渡表 / 终态集合 / 死状态 / lake build）"
# 自检条目的名字**从日志里取**，不写死在文案里（D110）：上一轮把 5 条写成文案、
# 这一轮加到 8 条，文案却没人改——于是门禁在「8 条全绿」时对外宣称「5 项」。
# 读数与文案不符正是 G17/G18 各自想治的病，门禁自己更不该犯。
bash scripts/check_proof.sh --selftest > _build/gate_proof_selftest.log 2>&1 \
  && pass "证明对表自检 $(grep -c '^  ✓' _build/gate_proof_selftest.log) 条（$(grep '^  ✓' _build/gate_proof_selftest.log | sed -e 's/^  ✓ //' -e 's/会红$//' | paste -sd'/' -)）" \
  || fail "证明对表自检不过（见 _build/gate_proof_selftest.log）"
APO_PROOF_BUILD_LOG=_build/gate_proof_build.log bash scripts/check_proof.sh > _build/gate_proof.log 2>&1 \
  && pass "$(grep -m1 '^✓ ' _build/gate_proof.log | sed 's/^✓ //')" \
  || fail "形式化模型与代码脱节，或证明编不过（见 _build/gate_proof.log）"

# G19（T081）：同一个状态在两个出口叫两个名字，得有人记账。
# 不要求两套文案一致（文本出口与界面出口风格本就允许不同），只要求**差异被登记**：
# 新差异没人知道 → 红；登记了但差异消失 → 也红（allowlist 不许腐烂）。
# T082 加第三张表扫描：除两个登记函数外，全仓不许出现「状态 => 中文文案」。
# 条目名同样从日志取——本条文案在 T082 又犯过一次 D110（自检 4→6 条，文案还写 4 项）。
step "G19 状态文案对照（check_status_wording.sh：13 态 × 命令层/界面 + 第三张表扫描）"
bash scripts/check_status_wording.sh --selftest > _build/gate_wording_selftest.log 2>&1 \
  && pass "文案对照自检 $(grep -m1 '^SELFTEST:' _build/gate_wording_selftest.log | sed 's/^SELFTEST: wording //;s/$/ 条/')（$(grep '^  ✓' _build/gate_wording_selftest.log | sed 's/^  ✓ //' | paste -sd'/' -)）" \
  || fail "文案对照自检不过（见 _build/gate_wording_selftest.log）"
bash scripts/check_status_wording.sh > _build/gate_wording.log 2>&1 \
  && pass "$(grep -m1 '差异与登记表一致' _build/gate_wording.log | sed 's/^ *✓ //')；$(grep -m1 '没有第三张状态文案表' _build/gate_wording.log | sed 's/^ *✓ //')" \
  || fail "状态文案分叉与登记表不一致（见 _build/gate_wording.log）"

# G20（T086）：文档结构检查——标题不许无声消失，标签不许无声不闭合。
# 为什么需要它（D123）：用一行标题当编辑锚点、替换时没把它带回去，标题就被吃掉、
# 正文还在。文件语法正确、渲染正常、其它门禁一律绿，只在下一次有人导航时露出来。
# T085 一轮里这个手法连撞三次，三次都靠「恰好又写到附近」发现——不是判据。
# 本条只问结构不问内容：二级标题清单与基线逐条对齐（顺序也算）、报告 HTML 的
# 19 类成对标签开闭相等、<section> 数 == <h2> 数。
# 它挡「无声消失」，不挡「有声变更」：真加了/删了一节要跑 --update 重新登记，
# 并在提交信息里说明原因——这条边界写在脚本头注释里，不假装它管得更多。
step "G20 文档结构检查（check_doc_structure.sh：二级标题清单对齐 / 报告 HTML 配平 / 一节一标题 / 小节编号递增 / 轮次台账 / 报告编号连续）"
bash scripts/check_doc_structure.sh --selftest > _build/gate_docstruct_selftest.log 2>&1 \
  && pass "文档结构自检 $(grep -m1 '^SELFTEST:' _build/gate_docstruct_selftest.log | sed 's/^SELFTEST: docstruct //;s/$/ 条/')（$(grep '^  ✓' _build/gate_docstruct_selftest.log | sed 's/^  ✓ //' | grep -v '自检七条' | paste -sd'/' -)）" \
  || fail "文档结构自检不过（见 _build/gate_docstruct_selftest.log）"
bash scripts/check_doc_structure.sh > _build/gate_docstruct.log 2>&1 \
  && pass "$(grep -m1 '^✓ 文档结构完好' _build/gate_docstruct.log | sed 's/^✓ //')；$(grep -m1 '二级标题清单与基线逐条一致' _build/gate_docstruct.log | sed 's/^ *✓ //')" \
  || fail "文档结构有损（见 _build/gate_docstruct.log；结构确实变了就跑 bash scripts/check_doc_structure.sh --update）"

# G21（T091）：16 条命令在四个地方写着（help 文案 / parse 分支 / README 表格 / 规范 FR-002），
# 从来没人对过。取证时规范正文写着 `/escalate <group-id>`、`/humanjoin <session-id>`——
# 照着文档敲会敲到别人身上。判「集合 + 表格逐字 + 散文里的参数名」，不判中文描述。
step "G21 命令表四方对照（check_command_table.sh：help 表 / parse 分支 / README / FR-002）"
bash scripts/check_command_table.sh --selftest > _build/gate_cmdtable_selftest.log 2>&1 \
  && pass "命令表自检 $(grep -m1 '^SELFTEST:' _build/gate_cmdtable_selftest.log | sed 's/^SELFTEST: cmdtable //;s/$/ 条/')" \
  || fail "命令表自检不过（见 _build/gate_cmdtable_selftest.log）"
bash scripts/check_command_table.sh > _build/gate_cmdtable.log 2>&1 \
  && pass "$(grep -m1 '^✓ 命令表四方一致' _build/gate_cmdtable.log | sed 's/^✓ //')" \
  || fail "命令表有漂移（见 _build/gate_cmdtable.log；help 文案确实变了就跑 bash scripts/check_command_table.sh --update）"

# G22（T093）：CI 与本机的 formatter 不是同一版时，`moon fmt` 结果就不同——远端三个平台
# 同时红在第一步 `format diff`（#106，7 个文件），而本机 `moon fmt --check` 是绿的。
# 版本真值源是 moon-toolchain.txt，CI 用 setup-moonbit 装完紧跟 `--ci` 比对（composite 装不出
# 版本号，D139 已删）；本机与文件不一致就红，否则「本机绿」永远推不出「远端绿」。
step "G22 工具链版本对照（check_toolchain_pin.sh：moon-toolchain.txt / 装完即比对 / composite 不许复活 / 本机 moon）"
bash scripts/check_toolchain_pin.sh --selftest > _build/gate_toolchain_selftest.log 2>&1 \
  && pass "工具链自检 $(grep -m1 '^自检六条' _build/gate_toolchain_selftest.log | sed 's/^自检六条：//')" \
  || fail "工具链自检不过（见 _build/gate_toolchain_selftest.log）"
bash scripts/check_toolchain_pin.sh > _build/gate_toolchain.log 2>&1 \
  && pass "$(grep -m1 '^✓ 工具链对齐' _build/gate_toolchain.log | sed 's/^✓ //')" \
  || fail "工具链版本不一致（见 _build/gate_toolchain.log）"

# G23（T094）：门禁清单被写了四遍，四遍四个数——脚本实跑 22 道，头部注释 21 道（缺 G16），
# README §5 表格 20 行（缺 G12/G13，且 G22 插在 G7 与 G8 之间），dev-workflow §2 表格 13 行而
# 散文写「十一道门禁一次跑完」。四份拷贝各自演进，没有一道门禁读过它们：照着 dev-workflow
# 做的人会停在 G11 收工并以为自己跑完了。判据与边界写在 check_gate_table.sh 头部。
step "G23 门禁清单对照（check_gate_table.sh：头部 / README / dev-workflow / TESTING 与实跑 step 对表）"
bash scripts/check_gate_table.sh --selftest > _build/gate_gatetable_selftest.log 2>&1 \
  && pass "门禁清单自检 $(grep -m1 '^SELFTEST: gatetable' _build/gate_gatetable_selftest.log | sed 's/^SELFTEST: gatetable //')条" \
  || fail "门禁清单自检不过（见 _build/gate_gatetable_selftest.log）"
bash scripts/check_gate_table.sh > _build/gate_gatetable.log 2>&1 \
  && pass "$(grep -m1 '^✓ 门禁清单与脚本一致' _build/gate_gatetable.log | sed 's/^✓ //')" \
  || fail "门禁清单有漂移（见 _build/gate_gatetable.log；清单确实变了要同步改四处，别只改一处）"

# G24（T095）：把 mtest 接进来之后，「接上了」是个假绿——注册表空了、过滤写错，
# 都是 0 个用例全绿。判据与边界写在 scripts/mtest_suite.sh 头部。
step "G24 mtest 验收套件（mtest_suite.sh：真编译真跑 cmd/mtest_runner / 用例数对基线 / 空执行必须 BLOCK）"
bash scripts/mtest_suite.sh --selftest > _build/gate_mtest_selftest.log 2>&1 \
  && pass "mtest 套件自检 $(grep -m1 '^SELFTEST: mtest' _build/gate_mtest_selftest.log | sed 's/^SELFTEST: mtest //')条" \
  || fail "mtest 套件自检不过（见 _build/gate_mtest_selftest.log）"
bash scripts/mtest_suite.sh > _build/gate_mtest.log 2>&1 \
  && pass "$(grep -m1 '^✓ mtest 套件与 moontest 并存' _build/gate_mtest.log | sed 's/^✓ //')" \
  || fail "mtest 套件不通过（见 _build/gate_mtest.log 与 _build/mtest_suite.log）"

# G25（T096）：别人报给本项目的 issue/PR，一条也不许悬着。
# 判据（有没有出口 / 修了有没有 fixedIn+verify / 快照是否过期）写在 scripts/inbox_check.sh 头部。
# 注意：**门禁本身不联网**，只判快照；拉数据是开工第一步的 `--refresh`（见 dev-workflow §1）。
step "G25 收件箱闭环（inbox_check.sh：每条 issue/PR 都有出口；修好的必须带 fixedIn+verify；快照不许过期）"
bash scripts/inbox_check.sh --selftest > _build/gate_inbox_selftest.log 2>&1 \
  && pass "收件箱判据自检 $(grep -m1 '^SELFTEST: inbox' _build/gate_inbox_selftest.log | sed 's/^SELFTEST: inbox //')条" \
  || fail "收件箱判据自检不过（见 _build/gate_inbox_selftest.log）"
bash scripts/inbox_check.sh > _build/gate_inbox.log 2>&1 \
  && pass "$(grep -m1 '^  ✓ 收件箱' _build/gate_inbox.log | sed 's/^  ✓ //')" \
  || fail "收件箱里有悬着的条目（见 _build/gate_inbox.log）：没出口就分诊，修好了就 --reply 带上 fixedIn 与 verify"

# G26（T097）：G25 管入站，这条管另一半——上游前进了没有、交出去的缺口还开着吗。
# 判据（behind=0 / 空配置不是全部最新 / 版本漂移必须登记 / 开着的缺口带 against+repro）写在
# scripts/upstream_check.sh 头部。同样**不联网**：拉数据是开工第一步的 `--refresh`。
step "G26 上游与出站账本（upstream_check.sh：behind=0 / 版本漂移有登记 / 开着的缺口带 against+repro）"
bash scripts/upstream_check.sh --selftest > _build/gate_upstream_selftest.log 2>&1 \
  && pass "上游账本判据自检 $(grep -m1 '^SELFTEST: upstream' _build/gate_upstream_selftest.log | sed 's/^SELFTEST: upstream //')条" \
  || fail "上游账本判据自检不过（见 _build/gate_upstream_selftest.log）"
bash scripts/upstream_check.sh > _build/gate_upstream.log 2>&1 \
  && pass "$(grep -m1 '^  ✓ 上游' _build/gate_upstream.log | sed 's/^  ✓ //')" \
  || fail "上游/出站账本不通过（见 _build/gate_upstream.log）：落后先 sync，版本漂移写进 assets/upstream.json 的 drift"

echo ""
echo "============================================"
echo "  全部质量门禁通过（TESTING.md §3）"
echo "============================================"