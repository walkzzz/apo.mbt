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
# ③（T082）第三张表：全仓扫「状态构造子 => "中文文案"」的映射，只允许出现在上面两个函数里。
# 起因是 T081 自留的边界①「将来出现第三个出口不会自动纳入」——取证发现这个「将来」其实
# 已经有形状了：`core/engine/zz_debug_test.mbt` 里另有一张 13 条映射（`status_debug`）。
# 那张是**英文构造子名**，不是文案，所以不拦（它反而是穷尽性守卫：新增第 14 态会编译失败）。
# 但「再有人加一张中文表」这件事没有任何东西拦着。现在拦了。
#
# ④（T101）**扫描本身必须真命中**：两张表共 26 条映射，全仓扫描至少要数出 26 条。
# 起因（D157）：T100 把 G19 搬进 CI 的 `doc-gates` job，ubuntu 上它打出
# 「✓ 全仓没有第三张状态文案表（**0 条**中文映射，全在这两个函数里）」——本机是 26 条。
# 判据写的是 `[一-龥]` 这个**区间**：区间语义依赖 collation，glibc 的 UTF-8 locale 下
# 直接报 `Invalid range end`，而 `2>/dev/null || true` 把错误吞了——于是「网破了」被读成「没有鱼」。
# 现在：区间换字节安全的 `[^ -~]`、`LC_ALL=C` 固定语义、stderr 收进文件、grep 退出码 >1 判红、
# 命中数 < 26 判红。**「扫不到」与「扫到零」必须能区分**，否则驻守 CI 的是一张假网。
#
# 用法：
#   bash scripts/check_status_wording.sh             # 常态
#   bash scripts/check_status_wording.sh --selftest  # 自检 8 条：一致 / 新差异 / 已登记不报 / 允许表腐烂 / 区间内外 / 零命中 / 覆盖率下限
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

# 函数体的行号区间（1-based，含首尾）：anchor 行 → 第一个行首 `}`
# 与 extract_wording 同一套定位规则，只是这里需要行号来判「这行在不在函数里」。
range_of() {
  awk -v a="$2" '
    !f && index($0, a) { f = 1; s = NR }
    f && /^}/ { print s, NR; exit }
  ' "$1"
}

in_range() { [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]; }

# 全仓「状态构造子 => "中文文案"」的映射行（file:line:text）。
# 只抓右侧含中文的：`=> "INIT"` 这类英文标识符映射不是文案（而且它是穷尽性守卫，留着更好）。
# 命中数下限：两张表 13+13=26 条，全仓扫描至少得数出这么多。
# 抽成函数是为了自检能直接判它（否则「下限」这件事只活在常态分支里，测不到）。
MIN_HITS=26
audit_floor() { [ "$1" -ge "$MIN_HITS" ]; }

# 右侧「非 ASCII」用 `[^ -~]`，不用 `[一-龥]`：区间的语义依赖 collation，
# glibc 的 UTF-8 locale 会直接报 `Invalid range end`；错误一旦被重定向掉，
# 这条扫描就会以「0 条命中」的形式假绿（D157）。字节比较在 C/POSIX 下无歧义。
# 也不在这里 `|| true`：退出码交给调用方（1=确实没命中，>1=扫描本身出错）。
third_hits() {
  LC_ALL=C grep -rnE --include='*.mbt' \
    "(INIT|PLANNING|CREATE_GROUP|WORKING|CONVERGED|AGGREGATE|COMPLETED|CONFLICT_ESCALATE|ESCALATE_TO_TOP|WAIT_HUMAN|HUMAN_RESOLVED|ABORTED|AUDIT_PERSIST)[[:space:]]*=>[[:space:]]*\"[^\"]*[^ -~]" \
    "$@" 2>"$HITS_ERR"
}

# 判据：每条命中的行必须落在某个「允许区间」里（spec 形如 path:start:end）。
# 抽成函数是为了自检能直接喂构造数据——第三张表这类检查最容易写成「只测合法输入」。
audit_third() {
  local hits="$1"
  shift
  local line f rest ln okhere viol spec af as ae
  viol=0
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    f="${line%%:*}"
    rest="${line#*:}"
    ln="${rest%%:*}"
    # 只处理「行号是数字」的行：其它形状说明 grep 输出结构变了，交给上游去红，不在这里静默跳过
    case "$ln" in ''|*[!0-9]*) echo "    解析不出的命中：$line"; viol=1; continue ;; esac
    okhere=0
    for spec in "$@"; do
      af="${spec%%:*}"
      as="${spec#*:}"
      as="${as%%:*}"
      ae="${spec##*:}"
      if [ "$f" = "$af" ] && in_range "$ln" "$as" "$ae"; then okhere=1; break; fi
    done
    if [ "$okhere" = "1" ]; then continue; fi
    echo "    未登记的第三处文案：$line"
    viol=1
  done < "$hits"
  return "$viol"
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

  # ⑤⑥ 第三张表：区间内不报、区间外必报。喂的是 grep 的输出形状（path:line:text），
  # 而不是构造好的 TSV——这道检查的输入就是 grep 输出，绕开它等于绕开被测对象。
  mkdir -p "$tmp/proj"
  printf 'fn f(s) {\n  INIT => "初始化"\n}\n' > "$tmp/proj/a.mbt"
  printf '%s:2:  INIT => "初始化"\n' "$tmp/proj/a.mbt" > "$tmp/hits_in.tsv"
  printf '%s:9:  WAIT_HUMAN => "等待人工"\n' "$tmp/proj/a.mbt" > "$tmp/hits_out.tsv"

  if audit_third "$tmp/hits_in.tsv" "$tmp/proj/a.mbt:1:3" >/dev/null 2>&1; then
    n=$((n + 1)); ok "第三张表落在登记函数区间内 → 不报"
  else
    bad "自检⑤：区间内的映射不该报错（区间判错了？）"
  fi

  if audit_third "$tmp/hits_out.tsv" "$tmp/proj/a.mbt:1:3" >/dev/null 2>&1; then
    bad "自检⑥：出现第三处状态文案，必须报错"
  else
    n=$((n + 1)); ok "第三张表落在区间外 → 红"
  fi

  # ⑦⑧ 扫描下限（D157）：零命中必须红——「网破了」不能被读成「没有鱼」
  if audit_floor 0; then
    bad "自检⑦：零命中不该判绿（这就是 T100 在 ubuntu 上抓到的那次假绿）"
  else
    n=$((n + 1)); ok "零命中 → 红（网破了 ≠ 没有鱼）"
  fi
  if audit_floor 26; then
    n=$((n + 1)); ok "26 条命中 → 绿（两张表本身就是 26 条）"
  else
    bad "自检⑧：26 条命中不该判红"
  fi

  echo "SELFTEST: wording ${n}/8"
  if [ "$n" = "8" ]; then exit 0; else exit 1; fi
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
else
  bad "状态文案分叉与登记表不一致（见下）"
  [ -n "$out" ] && printf '%s\n' "$out"
  echo "  hints: 新增或修掉差异后，同步更新 ${ALLOW}" >&2
  exit 1
fi

# ③ 第三张表：除这两个登记函数外，全仓不许再出现「状态 => 中文文案」
cmd_range=$(range_of "$CMD_SRC" "fn status_text(status : @types.TaskStatus)")
ui_range=$(range_of "$UI_SRC" "fn task_status_text(status : @types.TaskStatus)")
if [ -z "$cmd_range" ] || [ -z "$ui_range" ]; then
  bad "定位不到函数体区间（命令层 ${cmd_range:-?} / 界面 ${ui_range:-?}）——先看函数名或缩进是不是变了"
  exit 1
fi
hits=$(mktemp)
HITS_ERR=$(mktemp)
trap 'rm -f "$cmd_tsv" "$ui_tsv" "$hits" "$HITS_ERR"' EXIT
scan_rc=0
third_hits core shell desktop > "$hits" || scan_rc=$?
if [ "$scan_rc" -gt 1 ]; then
  bad "全仓扫描自己出错了（grep rc=${scan_rc}）：$(tr '\n' ' ' < "$HITS_ERR")"
  echo "  hints: 「扫不到」不等于「没有第三张表」——这是 D157 的坑" >&2
  exit 1
fi
hits_n=$(wc -l < "$hits" | tr -d ' ')
# 下限：少一条说明网点不全了（判据本体在 audit_floor，自检也判它）
if ! audit_floor "$hits_n"; then
  bad "全仓扫描只命中 ${hits_n} 条中文映射（两张表本身就有 26 条）——网破了，不是没有第三张表"
  echo "  hints: 先看这条 grep 在当前平台/locale 上还认不认得中文（D157）" >&2
  exit 1
fi
if out=$(audit_third "$hits" "${CMD_SRC}:${cmd_range% *}:${cmd_range#* }" "${UI_SRC}:${ui_range% *}:${ui_range#* }"); then
  ok "全仓没有第三张状态文案表（${hits_n} 条中文映射，全在这两个函数里）"
  exit 0
else
  bad "出现未登记的第三处状态文案出口（见下）"
  [ -n "$out" ] && printf '%s\n' "$out"
  echo "  hints: 新出口要么并进上面两张表，要么在 ${ALLOW} 里写明它为什么是第三个出口" >&2
  exit 1
fi
