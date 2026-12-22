#!/usr/bin/env bash
# G21（T091）：命令表有四份拷贝，从来没有人对过一次。
#
# 起因：清待办时顺手问了一句「16 条命令在几个地方写着？」答案四处：
#   ① `core/engine/engine.mbt` 的 `help_event()` —— `/help` 打出来的那张表（实现里的原文）；
#   ② 同一个文件里的 `parse` 分支 —— 真正决定哪条命令被认出来的地方；
#   ③ `README.md` §3 的表格 —— 给人看的那份；
#   ④ `spec/apo-orchestrator/spec.md` 的 FR-002 清单 + 正文里的用法示例。
#
# 取证结果是**真的漂了**（D132）：spec 正文写着 `/escalate <group-id>`、`/humanjoin <session-id>`、
# `/task <task-id>`，而实现是 `/escalate <task-id>`、`/humanjoin [group-id]`、`/task [task-id]`。
# 三处都不影响编译、不影响测试、不影响任何既有门禁——它们只影响「照着文档敲命令的人」。
# `<x>` 与 `[x]` 在这套约定里不是排版差异：`<>` 是必填、`[]` 是可选。`/task` 不带参数是合法的
# （打整棵树），写成 `<task-id>` 就是在说「必须带」——读者会以为不带是错的。
#
# 判据（四件事，全在实现与文档之间对表，不判风格）：
#   ① help 表 == 基线：help 文案被人改了一个字也要 --update 并说明（与 G20 的基线同思路）；
#   ② parse 分支集合 == help 表集合：有命令能打出来却敲不出来（或反之）→ 红；
#   ③ README §3 表格 == help 表（命令、占位符、顺序三项）；
#   ④ spec 的 FR-002 命令集合 == help 表集合；且两份活文档里**任何带占位符的命令出现**
#      都必须与 help 表的占位符一致（这条抓的就是 D132 那三处）。
#
# 不判什么（边界）：
#   - 不判中文描述文案（「人工插话」改成「人工介入」不算错，风格由人定）；
#   - 不判历史快照文档（`APO-智能体可信协同框架-开发文档-v1.0.md` 记的是 v1.0 当时的形态，
#     让它跟着实现改会把「历史」改成「现状」）；
#   - 不判裸命令出现（`/approve` 后面不带参数时，无法区分「省略了」和「写漏了」）。
#
# 用法：
#   bash scripts/check_command_table.sh             # 正跑
#   bash scripts/check_command_table.sh --selftest  # 九条自检
#   bash scripts/check_command_table.sh --update    # help 表确实变了：重新登记基线
set -uo pipefail

ROOT=${APO_CMD_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$ROOT" 2>/dev/null || true

ENGINE="core/engine/engine.mbt"
README="README.md"
SPEC="spec/apo-orchestrator/spec.md"
BASE="spec/apo-orchestrator/command-table.tsv"

SELFTEST=0
UPDATE=0
for arg in "$@"; do
  case "$arg" in
    --selftest) SELFTEST=1 ;;
    --update) UPDATE=1 ;;
  esac
done

STATUS=0
ok() { echo "  ✓ $*"; }
bad() { echo "  ✗ $*" >&2; STATUS=1; }

# 占位符链：`<a>` / `[a]` 可以有多个（`/register <agent-id> <name> <caps>`）
TOK='/[a-z]+( (<[a-z-]+>|\[[a-z-]+\]))*'

# help 表的 16 行：只在「APO 命令表（N）」那一行里取，不扫整个文件——
# 整个文件扫会把 parse 分支的 `"/help"` 也当成表项（第一次取证就这么错过，D133）。
# 括号里的 N 不写死 16：样本（自检）只有 3 条命令，判据要能吃两种形状（D122）；
# 写死的 N 反而要单独校验——见正跑里「声明的条数与实际条数」那条。
help_rows() {
  local f=$1
  local ln
  ln=$(grep -nE 'APO 命令表（[0-9]+）' "$f" 2>/dev/null | head -1 | cut -d: -f1)
  [[ -n "$ln" ]] || return 0
  sed -n "${ln}p" "$f" | grep -oE "$TOK"
}

# help 文案里自称的条数（「命令表（16）」的 16）
help_claim() {
  grep -oE 'APO 命令表（[0-9]+）' "$1" 2>/dev/null | head -1 | grep -oE '[0-9]+'
}

# parse 分支里的命令字面量（`"/help" =>`），去重排序
parse_cmds() {
  grep -oE '"/[a-z]+"' "$1" 2>/dev/null | tr -d '"' | sort -u
}

# README §3 表格的命令行（只取「行首是 | + 反引号 + 斜杠」的行）
readme_rows() {
  grep -E '^\| `/' "$1" 2>/dev/null | sed -E 's/^\| `([^`]*)`.*/\1/'
}

# 某文档里 FR-002 那一行列出的命令（反引号包着的裸命令名）
spec_fr002() {
  grep -E '\*\*FR-002\*\*' "$1" 2>/dev/null | grep -oE '`/[a-z]+`' | tr -d '`' | sort -u
}

# 某文档里所有「命令 + 占位符」的出现，带行号：`行号:命令 占位符…`
scan_ph() {
  grep -onE "$TOK" "$1" 2>/dev/null
}

# 把 `cmd<TAB>占位符` 行读进关联数组：PH[cmd]=占位符
declare -A PH=()
load_help() {
  local f=$1 line cmd rest
  PH=()
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    cmd=${line%% *}
    if [[ "$line" == *" "* ]]; then rest=${line#* }; else rest=""; fi
    PH["$cmd"]=$rest
  done < <(help_rows "$f")
}

# ------------------------------------------------------------------ 自检
if [[ "$SELFTEST" == "1" ]]; then
  tmp=$(mktemp -d)
  trap '[[ "${BASHPID:-$$}" == "$$" ]] && rm -rf "$tmp"' EXIT

  # 六份假文件造齐：自检样本必须与真实样本同构（D122）——只造 README 会让
  # 「spec 缺失」先红，红因与要验的那条无关。
  mkfake() {
    mkdir -p "$tmp/core/engine" "$tmp/spec/apo-orchestrator"
    cat > "$tmp/core/engine/engine.mbt" <<'EOF'
///|
pub fn help_event() -> String {
  "APO 命令表（3）：/help 命令表 | /task [task-id] 任务树 | /audit [limit] 审计日志"
}
///|
fn parse(x : String) -> Int {
  match x {
    "/help" => 1
    "/task" => 2
    "/audit" => 3
    _ => 0
  }
}
EOF
    cat > "$tmp/README.md" <<'EOF'
## 3. 命令表（3 条斜杠命令）

| 命令 | 作用 |
| --- | --- |
| `/help` | 命令表 |
| `/task [task-id]` | 任务树 |
| `/audit [limit]` | 审计日志 |
EOF
    cat > "$tmp/spec/apo-orchestrator/spec.md" <<'EOF'
### 需求

- **FR-002**: 系统 MUST 实现全部斜杠命令：`/help`、`/task`、`/audit`

用户可执行 `/task [task-id]` 看任务树，`/audit [limit]` 看日志。
EOF
    APO_CMD_ROOT="$tmp" bash "$0" --update > /dev/null 2>&1
  }

  # ① 一致时不报错
  mkfake
  if APO_CMD_ROOT="$tmp" bash "$0" > /dev/null 2>&1; then
    echo "  ✓ 四处一致时不报错"
  else
    echo "  ✗ 一致时报错"
    exit 1
  fi

  # ② README 里多一条命令 → 必须红（集合不同）
  mkfake
  printf '%s\n' '| `/status` | 系统状态 |' >> "$tmp/README.md"
  if APO_CMD_ROOT="$tmp" bash "$0" > "$tmp/o2.log" 2>&1; then
    echo "  ✗ README 多一条命令却通过"
    exit 1
  else
    if grep -q 'README' "$tmp/o2.log"; then
      echo "  ✓ README 多一条命令会红（集合与 help 表不同）"
    else
      echo "  ✗ 红了，但原因不在 README——红在别处，不能算这条判据的证据"
      sed 's/^/      /' "$tmp/o2.log"
      exit 1
    fi
  fi

  # ③ README 把可选项写成必填 → 必须红（占位符不同，与 ② 红因不同）
  mkfake
  sed -i 's|`/audit \[limit\]`|`/audit <limit>`|' "$tmp/README.md"
  if APO_CMD_ROOT="$tmp" bash "$0" > "$tmp/o3.log" 2>&1; then
    echo "  ✗ README 把 [limit] 写成 <limit> 却通过"
    exit 1
  else
    if grep -q '占位符' "$tmp/o3.log"; then
      echo "  ✓ README 把可选项写成必填会红（占位符与 help 表不同）"
    else
      echo "  ✗ 红了，但原因不是占位符——红在别处"
      sed 's/^/      /' "$tmp/o3.log"
      exit 1
    fi
  fi

  # ④ spec 正文把参数名写错（`/audit [limit]` → `/audit [count]`）→ 必须红（D132 的缩小样本）
  mkfake
  sed -i 's|`/audit \[limit\]` 看日志|`/audit [count]` 看日志|' "$tmp/spec/apo-orchestrator/spec.md"
  if APO_CMD_ROOT="$tmp" bash "$0" > "$tmp/o4.log" 2>&1; then
    echo "  ✗ spec 正文参数名写错却通过"
    exit 1
  else
    if grep -q 'spec' "$tmp/o4.log" && grep -q '参数名' "$tmp/o4.log"; then
      echo "  ✓ spec 正文参数名写错会红（指出文件与真值）"
    else
      echo "  ✗ 红了，但没说清是 spec 的参数名——理由不够"
      sed 's/^/      /' "$tmp/o4.log"
      exit 1
    fi
  fi

  # ⑤ help 表少一条、parse 还有 → 必须红（能敲出来但打不出来的反向）
  mkfake
  sed -i 's|/audit \[limit\] 审计日志|/audit 审计日志|' "$tmp/core/engine/engine.mbt"
  if APO_CMD_ROOT="$tmp" bash "$0" > "$tmp/o5.log" 2>&1; then
    echo "  ✗ help 表少了一条命令却通过"
    exit 1
  else
    if grep -q '基线' "$tmp/o5.log" || grep -q 'help 表' "$tmp/o5.log"; then
      echo "  ✓ help 表被改会红（与登记基线不一致）"
    else
      echo "  ✗ 红了，但理由不是 help 表——红在别处"
      sed 's/^/      /' "$tmp/o5.log"
      exit 1
    fi
  fi

  # ⑥ parse 少一条 → 必须红（命令打得出来但敲不出来）
  mkfake
  sed -i '/"\/audit" => 3/d' "$tmp/core/engine/engine.mbt"
  if APO_CMD_ROOT="$tmp" bash "$0" > "$tmp/o6.log" 2>&1; then
    echo "  ✗ parse 少一条分支却通过"
    exit 1
  else
    if grep -q 'parse' "$tmp/o6.log"; then
      echo "  ✓ parse 少一条分支会红（能读出来却敲不出来）"
    else
      echo "  ✗ 红了，但理由不是 parse——红在别处"
      sed 's/^/      /' "$tmp/o6.log"
      exit 1
    fi
  fi

  # ⑦ FR-002 漏一条 → 必须红（规范清单不全）
  mkfake
  sed -i 's|、`/audit`||' "$tmp/spec/apo-orchestrator/spec.md"
  if APO_CMD_ROOT="$tmp" bash "$0" > "$tmp/o7.log" 2>&1; then
    echo "  ✗ FR-002 漏一条命令却通过"
    exit 1
  else
    if grep -q 'FR-002' "$tmp/o7.log"; then
      echo "  ✓ FR-002 漏一条会红（规范清单与 help 表不等）"
    else
      echo "  ✗ 红了，但理由不是 FR-002——红在别处"
      sed 's/^/      /' "$tmp/o7.log"
      exit 1
    fi
  fi

  # ⑧ 恢复后为绿（⑤ 的对照组：不是「一直红」）
  mkfake
  if APO_CMD_ROOT="$tmp" bash "$0" > /dev/null 2>&1; then
    echo "  ✓ 重建样本后为绿（⑤⑥⑦ 的对照组）"
  else
    echo "  ✗ 重建样本后仍红"
    exit 1
  fi

  # ⑨ 基线缺失 → 必须红（没有基线就没有对表的另一半，不能默认通过）
  mkfake
  rm -f "$tmp/$BASE"
  if APO_CMD_ROOT="$tmp" bash "$0" > "$tmp/o9.log" 2>&1; then
    echo "  ✗ 基线缺失却通过（零输入不能算通过，D130）"
    exit 1
  else
    if grep -q '基线' "$tmp/o9.log"; then
      echo "  ✓ 基线缺失会红（零输入不算通过）"
    else
      echo "  ✗ 红了，但没说基线缺失——红因不对"
      sed 's/^/      /' "$tmp/o9.log"
      exit 1
    fi
  fi

  echo "  ✓ 自检九条：一致不报错/README 多命令/README 占位符/规范正文占位符/help 表漂移/parse 少分支/FR-002 漏项/重建为绿/基线缺失"
  echo "SELFTEST: cmdtable 9"
  exit 0
fi

# ------------------------------------------------------------------ --update
if [[ "$UPDATE" == "1" ]]; then
  mkdir -p "$(dirname "$BASE")"
  {
    echo "# 命令表基线。真值来自 core/engine/engine.mbt 的 help_event()。"
    echo "# 由 scripts/check_command_table.sh --update 生成；改 help 文案要重跑并说明原因。"
    echo "# 格式：<命令><TAB><占位符链（可为空）>"
    help_rows "$ENGINE" | while IFS= read -r line; do
      local_cmd=${line%% *}
      if [[ "$line" == *" "* ]]; then printf '%s\t%s\n' "$local_cmd" "${line#* }"; else printf '%s\t\n' "$local_cmd"; fi
    done
  } > "$BASE"
  echo "已登记命令表基线：$BASE"
  exit 0
fi

# ------------------------------------------------------------------ 正跑
[[ -f "$ENGINE" ]] || { bad "找不到实现文件 $ENGINE"; exit 1; }
[[ -f "$README" ]] || { bad "找不到 $README"; exit 1; }
[[ -f "$SPEC" ]] || { bad "找不到 $SPEC"; exit 1; }

load_help "$ENGINE"
n_cmds=${#PH[@]}
if [[ "$n_cmds" -eq 0 ]]; then
  bad "help 表里一条命令都没读到——判据失效（零输入不能算通过）"
  exit 1
fi

# ① help 表 == 基线，且「自称 16 条」必须真的是 16 条
claim=$(help_claim "$ENGINE")
if [[ -n "$claim" && "$claim" != "$n_cmds" ]]; then
  bad "help 文案自称「命令表（${claim}）」，实际读到 ${n_cmds} 条——加/删命令时忘了改自称的条数"
fi
if [[ ! -f "$BASE" ]]; then
  bad "没有命令表基线（${BASE}）——跑 --update 登记；零输入不能算通过"
else
  base_rows=$(grep -vE '^#|^$' "$BASE" | tr -d '\r')
  cur_rows=$(help_rows "$ENGINE" | while IFS= read -r line; do
    if [[ "$line" == *" "* ]]; then printf '%s\t%s\n' "${line%% *}" "${line#* }"; else printf '%s\t\n' "$line"; fi
  done)
  if [[ "$base_rows" == "$cur_rows" ]]; then
    ok "help 表与登记基线一致（${n_cmds} 条命令）"
  else
    bad "help 表和登记基线不一样了——compare：基线 $(wc -l <<< "$base_rows") 行 / 实际 $(wc -l <<< "$cur_rows") 行；改了 help 文案就跑 --update 并在提交信息里说明"
  fi
fi

# ② parse 分支集合 == help 表集合
parse_cmds "$ENGINE" > /tmp/.apo_parse_cmds.$$
awk -F'\t' '{print $1}' <<< "$(grep -vE '^#|^$' "$BASE" 2>/dev/null)" | LC_ALL=C sort -u > /tmp/.apo_help_cmds.$$
if diff -q /tmp/.apo_parse_cmds.$$ /tmp/.apo_help_cmds.$$ > /dev/null 2>&1; then
  ok "parse 分支与 help 表命令集合一致（$(wc -l < /tmp/.apo_parse_cmds.$$ | tr -d ' ') 条）"
else
  only_p=$(LC_ALL=C comm -23 /tmp/.apo_parse_cmds.$$ /tmp/.apo_help_cmds.$$ | tr '\n' ' ')
  only_h=$(LC_ALL=C comm -13 /tmp/.apo_parse_cmds.$$ /tmp/.apo_help_cmds.$$ | tr '\n' ' ')
  bad "parse 分支与 help 表不等：只出现在 parse「${only_p:-无}」/ 只出现在 help「${only_h:-无}」——命令能敲出来却打不出来（或反之）"
fi
rm -f /tmp/.apo_parse_cmds.$$ /tmp/.apo_help_cmds.$$

# ③ README §3 表格 == help 表（命令、占位符、顺序）
readme_rows "$README" > /tmp/.apo_readme_rows.$$
n_readme=$(wc -l < /tmp/.apo_readme_rows.$$ | tr -d ' ')
if [[ "$n_readme" -eq 0 ]]; then
  bad "README 里一个命令行都没读到——判据失效"
else
  help_order=$(grep -vE '^#|^$' "$BASE" | awk -F'\t' '{ if ($2 == "") print $1; else print $1 " " $2 }')
  readme_bad=""
  i=0
  while IFS= read -r row; do
    i=$((i + 1))
    want=$(sed -n "${i}p" <<< "$help_order")
    if [[ "$row" != "$want" ]]; then
      readme_bad="第 ${i} 行：README「${row}」/ help 表「${want}」"
      break
    fi
  done < /tmp/.apo_readme_rows.$$
  if [[ -n "$readme_bad" ]]; then
    bad "README 命令表与 help 表不一致——${readme_bad}"
  elif [[ "$n_readme" -ne "$n_cmds" ]]; then
    bad "README 命令表 ${n_readme} 条 / help 表 ${n_cmds} 条——有条目只在一边"
  else
    ok "README §3 命令表与 help 表逐行一致（${n_readme} 条）"
  fi
fi
rm -f /tmp/.apo_readme_rows.$$

# ④ FR-002 命令集合
spec_cmds=$(spec_fr002 "$SPEC")
if [[ -z "$spec_cmds" ]]; then
  bad "spec 里读不到 FR-002 的命令清单——判据失效"
else
  awk -F'\t' '{print $1}' <<< "$(grep -vE '^#|^$' "$BASE")" | LC_ALL=C sort -u > /tmp/.apo_help2.$$
  if diff -q <(echo "$spec_cmds") /tmp/.apo_help2.$$ > /dev/null 2>&1; then
    ok "spec FR-002 命令清单与 help 表一致（$(echo "$spec_cmds" | wc -l | tr -d ' ') 条）"
  else
    bad "spec FR-002 与 help 表不等：$(LC_ALL=C comm -3 <(echo "$spec_cmds") /tmp/.apo_help2.$$ | tr -d '\t' | tr '\n' ' ')"
  fi
  rm -f /tmp/.apo_help2.$$
fi

# ⑤ 活文档里任何「命令 + 占位符」都要与 help 表一致（D132 的两处就在这里）
#
# 判「参数名」，不判 `<>` 与 `[]`：行文里「用户执行 `/task <task-id>`」这种写法只是拿尖括号
# 当占位符，说不上「声明参数必填」；拿它判红就是拿排版当语义（第一版判了逐字，spec 里
# 4 处 `<task-id>` 与 `[task-id]` 全红，而那 4 处不影响任何读者）。表格里是逐字对的（③），
# 散文里只对「参数到底叫什么」——`/escalate <group-id>`、`/humanjoin <session-id>` 才是
# 真的会把人指错地方的那种错。
ph_bad=""
for f in "$README" "$SPEC"; do
  while IFS= read -r hit; do
    [[ -n "$hit" ]] || continue
    ln=${hit%%:*}
    tok=${hit#*:}
    cmd=${tok%% *}
    rest=${tok#"$cmd"}
    rest=${rest# }
    # 只判**带占位符**的出现：裸命令（`/approve` 后面接着中文）分不清「省略了」和「写漏了」，
    # 判它就是假红——第一版没加这行，一次跑出 52 条「/audit 」的红，全是裸命令。
    [[ -n "$rest" ]] || continue
    if [[ -v "PH[$cmd]" ]]; then
      want=${PH[$cmd]}
      [[ -n "$want" ]] || continue
      got_words=$(printf '%s' "$rest" | tr -d '<>[]')
      want_words=$(printf '%s' "$want" | tr -d '<>[]')
      if [[ "$got_words" != "$want_words" ]]; then
        ph_bad="${ph_bad}${f}:${ln} 参数名写的是「${cmd} ${rest}」，help 表是「${cmd} ${want}」"$'\n'
      fi
    fi
  done < <(scan_ph "$f")
done
if [[ -n "$ph_bad" ]]; then
  while IFS= read -r l; do [[ -n "$l" ]] && bad "参数名与实现不一致——$l"; done <<< "$ph_bad"
else
  ok "活文档里带占位符的命令，参数名都与 help 表一致"
fi

echo ""
if [[ "$STATUS" == "0" ]]; then
  echo "✓ 命令表四方一致（help 表 + parse 分支 + README + 规范 FR-002；表格逐字对，散文对参数名）"
  exit 0
fi
echo "✗ 命令表有漂移（上面每行给了文件与真值）"
exit 1
