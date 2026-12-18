#!/usr/bin/env bash
# G19（T081）：同一个任务状态在两个出口叫两个名字——不是错，但得有人记账。
#
# 为什么需要它：
# `TaskStatus` 的十三态有两套对外文案：命令层的 `status_text`（`/task` 这类文本输出）
# 与界面的 `task_status_text`（面板里的状态 chip）。两套各自演进，谁也不知道另一套改没改。
# 实测已经有 5 处不一样，其中 `AUDIT_PERSIST` 一处说「审计存证」、一处说「审计落盘」——
# 而 D106 正在问「这个状态到底是什么」，两个名字会让讨论更难（D114）。
#
# 但它**不要求两套一致**：文本出口与界面出口本来就允许风格不同（「待接收」比「初始化」
# 更像给人看的）。硬凑一致会把产品文案决定权塞进门禁。
#
# 所以这条门禁守的是「差异必须被登记」：
#   ① 出现一处**没登记**的差异 → 红（新差异没人知道）
#   ② 登记了但差异已经消失 → 也红（allowlist 不许腐烂，否则它会变成一张过期的谎话）
#
# 用法：
#   bash scripts/check_status_wording.sh             # 常态
#   bash scripts/check_status_wording.sh --selftest  # 自检：一致 / 新差异 / 允许表腐烂
set -uo pipefail
cd "$(dirname "$0")/.." 2>/dev/null || true

CMD_SRC="core/engine/commands_query.mbt"
UI_SRC="shell/ui/ui.mbt"
ALLOW="spec/apo-orchestrator/status-wording.tsv"

SELFTEST=0
for arg in "$@"; do
  case "$arg" in
    --selftest) SELFTEST=1 ;;
  esac
done

STATUS=0
ok() { echo "  ✓ $*"; }
bad() { echo "  ✗ $*" >&2; STATUS=1; }

# 从一个函数体里抽出 `状态<TAB>文案`，函数范围由 anchor 行到第一个行首 `}` 界定。
# 不用行号：行号会随无关改动漂移，而漂移之后这条门禁会安静地比错两段文本。
extract_wording() {
  local file="$1" anchor="$2"
  awk -v a="$anchor" '
    index($0, a) { f = 1 }
    f && /^}/ { f = 0 }
    f' "$file" | sed -nE 's/^    ([A-Z_]+) => "(.*)"$/\1\t\2/p'
}

# 两套文案的差异行：状态<TAB>命令层<TAB>界面层（只输出真正不同的）
diff_rows() {
  local cmd="$1" ui="$2"
  LC_ALL=C join -t "$(printf '\t')" -j 1 \
    <(LC_ALL=C sort "$cmd") <(LC_ALL=C sort "$ui") \
    | awk -F'\t' 'NF == 3 && $2 != $3 { print $1 "\t" $2 "\t" $3 }'
}

# 核心判据：返回 0 表示「差异集合与登记表完全一致」。打印原因由调用方决定。
audit_pair() {
  local cmd_tsv="$1" ui_tsv="$2" allow_tsv="$3"
  local diff_file new_file gone_file
  diff_file=$(mktemp) || return 2
  new_file=$(mktemp) || return 2
  gone_file=$(mktemp) || return 2
  { grep -v '^#' "$allow_tsv" 2>/dev/null || true; } | sed '/^$/d' | LC_ALL=C sort > "$diff_file.allow"
  diff_rows "$cmd_tsv" "$ui_tsv" | LC_ALL=C sort > "$diff_file"
  LC_ALL=C comm -23 "$diff_file" "$diff_file.allow" > "$new_file"
  LC_ALL=C comm -13 "$diff_file" "$diff_file.allow" > "$gone_file"
  local rc=0
  if [ -s "$new_file" ]; then rc=1; fi
  if [ -s "$gone_file" ]; then rc=1; fi
  if [ "$rc" = "1" ]; then
    if [ -s "$new_file" ]; then
      echo "    未登记的差异（新出现的文案分叉）："
      sed 's/^/      /' "$new_file"
    fi
    if [ -s "$gone_file" ]; then
      echo "    登记表里的差异已经不存在（allowlist 过期）："
      sed 's/^/      /' "$gone_file"
    fi
  fi
  rm -f "$diff_file" "$diff_file.allow" "$new_file" "$gone_file"
  return "$rc"
}

# ---- 自检：四条，证明这条门禁两个方向都会红 ----
if [ "$SELFTEST" = "1" ]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "'"$tmp"'"' EXIT
  printf 'INIT\t初始化\nCOMPLETED\t已完成\n' > "$tmp/cmd.tsv"
  printf 'INIT\t初始化\nCOMPLETED\t已完成\n' > "$tmp/ui_same.tsv"
  printf 'INIT\t待接收\nCOMPLETED\t已完成\n' > "$tmp/ui_diff.tsv"
  printf '# 空登记表\n' > "$tmp/allow_empty.tsv"
  printf 'INIT\t初始化\t待接收\n' > "$tmp/allow_ok.tsv"

  n=0
  if audit_pair "$tmp/cmd.tsv" "$tmp/ui_same.tsv" "$tmp/allow_empty.tsv" >/dev/null 2>&1; then
    n=$((n + 1)); ok "一致时不报错"
  else
    bad "自检①：两套文案一致时不该报错"
  fi

  if audit_pair "$tmp/cmd.tsv" "$tmp/ui_diff.tsv" "$tmp/allow_empty.tsv" >/dev/null 2>&1; then
    bad "自检②：出现未登记的差异，必须报错"
  else
    n=$((n + 1)); ok "未登记的差异会红"
  fi

  if audit_pair "$tmp/cmd.tsv" "$tmp/ui_diff.tsv" "$tmp/allow_ok.tsv" >/dev/null 2>&1; then
    n=$((n + 1)); ok "差异已登记时不报错"
  else
    bad "自检③：差异已登记时不该报错"
  fi

  if audit_pair "$tmp/cmd.tsv" "$tmp/ui_same.tsv" "$tmp/allow_ok.tsv" >/dev/null 2>&1; then
    bad "自检④：登记表里那条差异已经不存在，必须报错（allowlist 腐烂）"
  else
    n=$((n + 1)); ok "登记表腐烂（差异已消失）会红"
  fi

  echo "SELFTEST: wording ${n}/4"
  if [ "$n" = "4" ]; then exit 0; else exit 1; fi
fi

# ---- 常态 ----
[ -f "$CMD_SRC" ] || { bad "缺 ${CMD_SRC}"; exit 1; }
[ -f "$UI_SRC" ] || { bad "缺 ${UI_SRC}"; exit 1; }
[ -f "$ALLOW" ] || { bad "缺登记表 ${ALLOW}（差异必须有地方记，否则这条门禁没有基准）"; exit 1; }

cmd_tsv=$(mktemp)
ui_tsv=$(mktemp)
trap 'rm -f "$cmd_tsv" "$ui_tsv"' EXIT
extract_wording "$CMD_SRC" "fn status_text(status : @types.TaskStatus)" > "$cmd_tsv"
extract_wording "$UI_SRC" "fn task_status_text(status : @types.TaskStatus)" > "$ui_tsv"

cmd_n=$(wc -l < "$cmd_tsv" | tr -d ' ')
ui_n=$(wc -l < "$ui_tsv" | tr -d ' ')
if [ "$cmd_n" != "13" ] || [ "$ui_n" != "13" ]; then
  bad "状态文案表条数不对：命令层 ${cmd_n} 条 / 界面 ${ui_n} 条（都应是 13——先看函数是不是被改名或换了缩进）"
  exit 1
fi
ok "两套文案表各 13 条（命令层 ${cmd_n} / 界面 ${ui_n}）"

if out=$(audit_pair "$cmd_tsv" "$ui_tsv" "$ALLOW"); then
  ok "差异与登记表一致（已登记 $(grep -vc '^#' "$ALLOW" | tr -d ' ') 条，没有未登记的分叉）"
  exit 0
else
  bad "状态文案分叉与登记表不一致（见下）"
  [ -n "$out" ] && printf '%s\n' "$out"
  echo "  hints: 新增或修掉差异后，同步更新 ${ALLOW}" >&2
  exit 1
fi
