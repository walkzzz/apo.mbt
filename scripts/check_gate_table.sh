#!/usr/bin/env bash
# G23（T094）：门禁清单被写了四遍，四遍四个数——从来没有人对过。
#
# 起因：前几轮一直在读门禁读数（T091 对过命令表、T092/T093 对过远端与工具链），
# 于是顺手问了一句从没问过的话——「我们一共几道门禁？」四处答案：
#   · `scripts/quality_gate.sh` 真正会打印的 `step "G…"` 行：**22 道**；
#   · 同一个脚本头部那份「门禁清单」注释：**21 道**（缺 G16——它在脚本里、每轮都跑，却不在自家目录里）；
#   · `README.md` §5 表格：**20 行**（缺 G12、G13；且 G22 那一行被插在 G7 与 G8 之间）；
#   · `dev-workflow.md` §2 表格：**13 行**，§1 的散文还写着「十一道门禁一次跑完（G1–G11）」。
# 四份拷贝各自演进，没有任何一道门禁读过它们。代价很具体：**照着 `dev-workflow.md` 做的人
# 会以为 G12 之后就没有门禁了**——他会停在 G11 收工，还会以为自己跑完了。
#
# 判据（五件事，只判「清单与脚本是不是同一份」，不判文风）：
#   ① 头部注释的清单集合 == 脚本里真实存在的 step 集合：头部是这份脚本的目录，
#      目录漏一条，读目录的人就少跑一条；
#   ② 脚本里同一道门禁不许有两个 `step` 行（编号重复会让「数了几道」这件事本身失真）；
#   ③ `README.md` §5 表格 == 真值，且**按编号升序**、无重复（G22 插在 G7 与 G8 之间就是 T090 同族的错：
#      判据只问「在不在」，没人问「在第几个」）；
#   ④ `dev-workflow.md` §2 表格 == 真值，**且散文里自称的条数 == 真值条数**——那句「十一道」
#      正是这一轮最直接的错；写成中文数字（「十一道」这类）判红并说明为什么：这条判据要读它。
#   ⑤ `TESTING.md` §5 表格 ⊆ 真值（那张表的自我定位是「本地有、CI 也要有对应」的**子集**，
#      所以不要求全量——拿「必须全量」判它，就是拿判据去否定文档自己写明的用途），
#      但**不许出现脚本里没有的门禁号**，也不许空。
#
# 另判一条同族的形状问题（⑥）：「一张表被空行劈成两张」——Markdown 里一个空行就会截断表格，
# 渲染出来是两张表，而读 Markdown 源码的人看不出来。`TESTING.md` §5 现在就有这么一行空行
# （G21 那行被劈到了第二张表里），本轮把它修掉，判据留着。**空行后面跟 `| --- |` 分隔行
# 就是另起一张表**，那不是劈开——TESTING §5 本来就有两张表。
#
# 不判什么（边界，写在这里也写进 quality-log）：
#   - 不判每行的「阻断条件」文字：那是描述，不是清单，逐字对会把人逼成复读机；
#   - 不判 `quality-log.md` / 报告 HTML / `tasks.md` 里出现的历史读数：它们记的是「当时几道」，
#     让历史跟着现在变，等于把账改掉；
#   - 不判 `--fast` / `--no-coverage` / `UI_GATE=0` 下**实际跑了几道**：清单是「能跑什么」，
#     开关是「这次跑不跑」，两者混判会把每一次关开关都变成红；
#   - 不判编号是否连续：G16 存在但曾长期缺席于清单，连续性是历史事实，不是承诺；
#   - 条数判据只有一句：`N 道门禁` 这个**句式**里的数字。所以引用历史错话时要避开这个句式
#     ——本轮自己就撞了一次：说明段里原样抄了「十一道门禁」，判据把它当成现行声明（D146）。
#
# 用法：
#   bash scripts/check_gate_table.sh             # 正跑
#   bash scripts/check_gate_table.sh --selftest  # 自检十一条
set -uo pipefail

ROOT=${APO_GATE_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$ROOT" 2>/dev/null || true

QG="scripts/quality_gate.sh"
README="README.md"
DEVW="dev-workflow.md"
TEST="TESTING.md"

SELFTEST=0
for arg in "$@"; do
  case "$arg" in
    --selftest) SELFTEST=1 ;;
    *) echo "未知参数: $arg" >&2; exit 2 ;;
  esac
done

STATUS=0
ok() { echo "  ✓ $*"; }
bad() { echo "  ✗ $*" >&2; STATUS=1; }

# 一串 G 编号按编号升序去重（不用 sort -V：BSD sort 没有它，G18 之外不该再引入平台差异）
gate_sort() {
  grep -oE 'G[0-9]+' | sed -E 's/^G//' | sort -n -u | sed -E 's/^/G/'
}

# 集合差 A − B（A 有、B 没有）；参数顺序就是「谁减谁」
set_diff() {
  awk 'NR==FNR{ b[$0] = 1; next } !($0 in b)' <(printf '%s\n' "$2") <(printf '%s\n' "$1")
}

# 真值：脚本里会打印出来的门禁标题行。
# **必须吃任意缩进**——G7 长在 `if` 里、G10 长在函数里，`^step` 顶格正则会把这两道数丢，
# 于是「22 道」被读成「20 道」（D141；与 D122/D130 同族：判据的取样形状决定了它能看见什么）。
gate_steps() {
  grep -nE '^[[:space:]]*step[[:space:]]+"G[0-9]+' "$1" 2>/dev/null \
    | sed -nE 's/^[0-9]+:[[:space:]]*step[[:space:]]+"(G[0-9]+).*/\1/p'
}

# 头部「门禁清单」那一块：从 `# 门禁清单：` 行开始，到连续以 `#   / ` 开头的续行为止。
# **只认这块**，不扫整个头部——头部别处的散文也会提到门禁号（比如「T094 之前漏了 G16」），
# 拿「这个号在头部出现过」当判据，等于给每个号发一张免责通行证（D147：第一版就是这么放行的）。
header_ids() {
  awk '
    /^# 门禁清单：/ { f = 1; print; next }
    f && /^#   \/ / { print; next }
    f { exit }
  ' "$1" 2>/dev/null | gate_sort
}

# 第一列就是门禁号的行（README / dev-workflow 的表格形态）：输出「行号 G<n>」
col1_rows() {
  grep -nE '^\|' "$1" 2>/dev/null | awk -F'|' '
    {
      ln = $1; sub(/:[[:space:]]*$/, "", ln)
      cell = $2; gsub(/[[:space:]]/, "", cell)
      if (cell ~ /^G[0-9]+$/) print ln, cell
    }'
}

# 第二列带门禁号的行（TESTING §5 的表格形态）：输出「行号 G<n> G<n>…」
# 只取给定行区间——`TESTING.md` §6 的缺陷登记表里也会提到门禁号，那不是清单。
col2_rows() {
  local f=$1 a=${2:-1} b=${3:-0}
  [[ "$b" -eq 0 ]] && b=$(wc -l < "$f")
  awk -v a="$a" -v b="$b" 'NR >= a && NR <= b' "$f" | grep -nE '^\|' \
    | awk -v off="$a" -F'|' '
    {
      ln = $1; sub(/:[[:space:]]*$/, "", ln); ln = ln + off - 1
      cell = $3; out = ""
      while (match(cell, /G[0-9]+/)) {
        out = out " " substr(cell, RSTART, RLENGTH)
        cell = substr(cell, RSTART + RLENGTH)
      }
      if (out != "") print ln out
    }'
}

# TESTING.md 的 §5 一节：`## 5.` 行号到下一个 `## ` 行号
section_range() {
  local a b
  a=$(grep -nE '^## 5\.' "$1" 2>/dev/null | head -1 | cut -d: -f1)
  [[ -n "$a" ]] || return 0
  b=$(awk -v a="$a" 'NR > a && /^## /{ print NR; exit }' "$1")
  [[ -n "$b" ]] || b=$(wc -l < "$1")
  printf '%s %s\n' "$a" "$b"
}

# 一段表格中间夹着空行 → Markdown 会把表劈成两张（⑥）。
# 但「上一张表结束、下一张表开始」也长这样，所以判据是**空行后面跟的是不是新的表头分隔行**：
# 跟了 `| --- |` 就是另起一张表（TESTING §5 本来就有两张表，门禁号两边都出现是合法的）；
# 没跟就是同一张表被劈开——渲染成两张，读源码看不出来（D143）。
blank_inside() {
  local f=$1 first=$2 last=$3 n bad=""
  for n in $(awk -v a="$first" -v b="$last" 'NR >= a && NR <= b && /^[[:space:]]*$/ { print NR }' "$f"); do
    if sed -n "$((n + 1))p" "$f" | grep -qE '^\|[[:space:]]*-{3}'; then
      continue
    fi
    bad="$bad $n"
  done
  [[ -n "$bad" ]] && printf '%s\n' "$bad"
}

# 一张表（**只带门禁号的那些行**，不带门禁号的行不算——TESTING 里还有「逃逸率外环」这种行）
# 的通用判据：mode=full 要求集合相等且升序；mode=subset 只要求子集。
check_table() {
  local name=$1 file=$2 mode=$3 rows=$4
  local ids n_ids dup blank first last
  if [[ -z "$rows" ]]; then
    bad "${name}：一行门禁号都没读到——判据失效（零输入不能算通过，D130）"
    return
  fi
  ids=$(printf '%s\n' "$rows" | awk '{ for (i = 2; i <= NF; i++) print $i }')
  n_ids=$(printf '%s\n' "$ids" | grep -c .)
  dup=$(printf '%s\n' "$ids" | sort | uniq -d | tr '\n' ' ')
  # 子集模式（TESTING §5）不判重复：那一节有两张表（「门禁项 ↔ CI 对应」与「判据 ↔ 门禁」），
  # 同一道门禁在两张表里各出现一次是它自己的排法，不是「写了两行」。
  if [[ "$mode" == "full" && -n "$dup" ]]; then
    bad "${name}：同一个门禁号写了两行：${dup}"
    return
  fi
  first=$(printf '%s\n' "$rows" | head -1 | awk '{ print $1 }')
  last=$(printf '%s\n' "$rows" | tail -1 | awk '{ print $1 }')
  blank=$(blank_inside "$file" "$first" "$last")
  if [[ -n "$blank" ]]; then
    bad "${name}：第 $(printf '%s' "$blank" | tr '\n' ' ') 行是空行，把一张表劈成了两张（渲染是两张表，读源码看不出来）"
  fi
  local only_doc only_truth
  only_doc=$(set_diff "$(printf '%s\n' "$ids" | gate_sort)" "$truth")
  only_truth=$(set_diff "$truth" "$(printf '%s\n' "$ids" | gate_sort)")
  if [[ -n "$only_doc" ]]; then
    bad "${name}：写了脚本里没有的门禁号「$(printf '%s' "$only_doc" | tr '\n' ' ')」——清单比实现多，读者会去找一道不存在的门"
  fi
  if [[ "$mode" == "full" && -n "$only_truth" ]]; then
    bad "${name}：少了「$(printf '%s' "$only_truth" | tr '\n' ' ')」——脚本在跑，清单没写"
  fi
  if [[ "$mode" == "full" ]]; then
    local sorted_ids
    sorted_ids=$(printf '%s\n' "$ids" | gate_sort)
    if [[ "$(printf '%s\n' "$ids" | tr -d ' ')" != "$(printf '%s\n' "$sorted_ids" | tr -d ' ')" ]]; then
      local first_bad
      first_bad=$(paste <(printf '%s\n' "$ids") <(printf '%s\n' "$sorted_ids") \
        | awk '$1 != $2 { print "第 " NR " 行是 " $1 "，按编号该是 " $2; exit }')
      bad "${name}：门禁号不是升序——${first_bad}（T090 同族：只问「在不在」，没人问「在第几个」）"
    fi
  fi
  if [[ "$STATUS" == "0" ]]; then
    if [[ "$mode" == "full" ]]; then
      ok "${name}：${n_ids} 道，与脚本一致且升序"
    else
      ok "${name}：${n_ids} 道，全部在脚本里（子集，按它自己写明的用途不要求全量）"
    fi
  fi
}

# ------------------------------------------------------------------ 自检
if [[ "$SELFTEST" == "1" ]]; then
  tmp=$(mktemp -d)
  trap '[[ "${BASHPID:-$$}" == "$$" ]] && rm -rf "$tmp"' EXIT

  # 样本必须与真实样本同构（D122）：四份文件全造齐，并且脚本里**特意让 G7 缩进两格**
  # ——顶格正则读不到它，样本就在这一步把 D141 钉住。
  mkfake() {
    rm -rf "${tmp:?}/x"
    mkdir -p "$tmp/x/scripts"
    cat > "$tmp/x/scripts/quality_gate.sh" <<'EOF'
#!/usr/bin/env bash
# 门禁清单：G1 fmt / G2 静态 / G7 覆盖率 / G10 GUI / G16 记账
set -euo pipefail
step "G1 格式门禁"
step "G2 静态门禁"
if [ 1 -eq 1 ]; then
  step "G7 覆盖率观测"
fi
ui_gate() {
  step "G10 GUI 验收"
}
step "G16 同步调用记账"
EOF
    cat > "$tmp/x/README.md" <<'EOF'
## 5. 门禁

| 门 | 脚本 | 阻断条件 |
| --- | --- | --- |
| G1 | `moon fmt --check` | 未格式化 |
| G2 | `moon check` | 告警 |
| G7 | 覆盖率 | 低于阈值 |
| G10 | `ui_story_check.ps1` | 断言失败 |
| G16 | `check_sync_llm_paths.sh` | 未记账 |
EOF
    cat > "$tmp/x/dev-workflow.md" <<'EOF'
## 2. 门禁清单

5 道门禁一次跑完（G1–G16），任何一道红都别往下走。

| 门 | 脚本/命令 | 阻断条件 |
| --- | --- | --- |
| G1 | `moon fmt --check` | 未格式化 |
| G2 | `moon check` | 告警 |
| G7 | 覆盖率 | 低于阈值 |
| G10 | `ui_story_check.ps1` | 断言失败 |
| G16 | `check_sync_llm_paths.sh` | 未记账 |
EOF
    cat > "$tmp/x/TESTING.md" <<'EOF'
## 5. 门禁：quality_gate.sh

| 判据 | 门禁 | CI 侧 |
| --- | --- | --- |
| 分发形态 | G2 `check` | 某 job |
| GUI 验收 | G10 `ui_story_check.ps1` | `ui-stories` job |
| 逃逸率外环 | `scripts/escape_watch.sh` | `escape-watch` job |
| 同步调用记账 | G16 `check_sync_llm_paths.sh` | **不进 CI** |
EOF
  }

  run() { APO_GATE_ROOT="$tmp/x" bash "$0" > "$tmp/out.log" 2>&1; }

  # ① 一致时不报错
  mkfake
  if run; then
    echo "  ✓ 四处一致时不报错"
  else
    echo "  ✗ 一致时报错"
    sed 's/^/      /' "$tmp/out.log"
    exit 1
  fi

  # ② 头部清单漏一条（G16 在脚本里、不在目录里）→ 必须红，且点名 G16
  mkfake
  sed -i 's| / G16 记账||' "$tmp/x/scripts/quality_gate.sh"
  if run; then
    echo "  ✗ 头部漏一条门禁却通过"
    exit 1
  elif grep -q '头部' "$tmp/out.log" && grep -q 'G16' "$tmp/out.log"; then
    echo "  ✓ 头部漏一条会红（点名 G16）"
  else
    echo "  ✗ 红了，但没说清是头部漏了 G16"
    sed 's/^/      /' "$tmp/out.log"
    exit 1
  fi

  # ③ 头部多写一道脚本里没有的门禁 → 必须红（目录比实现长）
  mkfake
  sed -i 's| / G16 记账| / G16 记账 / G99 不存在|' "$tmp/x/scripts/quality_gate.sh"
  if run; then
    echo "  ✗ 头部多写一道不存在的门禁却通过"
    exit 1
  elif grep -q 'G99' "$tmp/out.log"; then
    echo "  ✓ 头部多写一道会红（点名 G99）"
  else
    echo "  ✗ 红了，但没点名 G99"
    sed 's/^/      /' "$tmp/out.log"
    exit 1
  fi

  # ④ README 表格少一行 → 必须红，且说清是 README 少了哪一道
  mkfake
  sed -i '/^| G7 |/d' "$tmp/x/README.md"
  if run; then
    echo "  ✗ README 少一行门禁却通过"
    exit 1
  elif grep -q 'README' "$tmp/out.log" && grep -q 'G7' "$tmp/out.log"; then
    echo "  ✓ README 少一行会红（点名 G7）"
  else
    echo "  ✗ 红了，但理由不是 README 少 G7"
    sed 's/^/      /' "$tmp/out.log"
    exit 1
  fi

  # ⑤ README 顺序乱了（G10 与 G7 对调，集合不变）→ 必须红，且红因是「顺序」
  #    与 ④ 刻意分开：集合相等时只有顺序判据能抓到它（T090 的原形）。
  mkfake
  awk 'BEGIN{ a="" }
    /^\| G7 \|/ { a=$0; next }
    /^\| G10 \|/ { print; print a; next }
    { print }' "$tmp/x/README.md" > "$tmp/x/README.md.new"
  mv "$tmp/x/README.md.new" "$tmp/x/README.md"
  if run; then
    echo "  ✗ README 门禁顺序颠倒却通过（集合没变，只有顺序判据能抓）"
    exit 1
  elif grep -q '升序' "$tmp/out.log"; then
    echo "  ✓ README 顺序颠倒会红（红因是顺序，不是缺行）"
  else
    echo "  ✗ 红了，但红因不是顺序"
    sed 's/^/      /' "$tmp/out.log"
    exit 1
  fi

  # ⑥ README 表格中间插一个空行（渲染成两张表）→ 必须红，且红因是「空行」
  mkfake
  awk '/^\| G7 \|/ { print "" } { print }' "$tmp/x/README.md" > "$tmp/x/README.md.blank"
  mv "$tmp/x/README.md.blank" "$tmp/x/README.md"
  if run; then
    echo "  ✗ 表格被空行劈成两张却通过"
    exit 1
  elif grep -q '空行' "$tmp/out.log"; then
    echo "  ✓ 表格中间插空行会红（渲染成两张表）"
  else
    echo "  ✗ 红了，但红因不是空行"
    sed 's/^/      /' "$tmp/out.log"
    exit 1
  fi

  # ⑦ dev-workflow 表格少一行 → 必须红
  mkfake
  sed -i '/^| G16 |/d' "$tmp/x/dev-workflow.md"
  if run; then
    echo "  ✗ dev-workflow 表格少一行却通过"
    exit 1
  elif grep -q 'dev-workflow' "$tmp/out.log"; then
    echo "  ✓ dev-workflow 表格少一行会红"
  else
    echo "  ✗ 红了，但理由不是 dev-workflow"
    sed 's/^/      /' "$tmp/out.log"
    exit 1
  fi

  # ⑧ dev-workflow 散文写的条数与真值不符 → 必须红（D 型：真正的错是「十一道」）
  mkfake
  sed -i 's|^5 道门禁|4 道门禁|' "$tmp/x/dev-workflow.md"
  if run; then
    echo "  ✗ 散文条数写错却通过"
    exit 1
  elif grep -q '道门禁' "$tmp/out.log"; then
    echo "  ✓ 散文条数与真值不符会红"
  else
    echo "  ✗ 红了，但红因不是条数"
    sed 's/^/      /' "$tmp/out.log"
    exit 1
  fi

  # ⑨ 散文写成中文数字（「五道门禁」）→ 必须红并说明「读不出」
  #    这条不是咬文嚼字：判据读不出中文数字，静默放过就等于这道门禁从没管过那句声明。
  mkfake
  sed -i 's|^5 道门禁|五道门禁|' "$tmp/x/dev-workflow.md"
  if run; then
    echo "  ✗ 散文写成中文数字却通过（判据读不出，等于没守）"
    exit 1
  elif grep -q '中文数字' "$tmp/out.log"; then
    echo "  ✓ 散文写成中文数字会红（并说明为什么读不出）"
  else
    echo "  ✗ 红了，但没说明是中文数字"
    sed 's/^/      /' "$tmp/out.log"
    exit 1
  fi

  # ⑩ TESTING 写了脚本里没有的门禁号 → 必须红（子集不等于「随便写」）
  mkfake
  sed -i 's|G16 `check_sync_llm_paths.sh`|G99 `check_sync_llm_paths.sh`|' "$tmp/x/TESTING.md"
  if run; then
    echo "  ✗ TESTING 写了不存在的门禁号却通过"
    exit 1
  elif grep -q 'TESTING' "$tmp/out.log" && grep -q 'G99' "$tmp/out.log"; then
    echo "  ✓ TESTING 写了不存在的门禁号会红（点名 G99）"
  else
    echo "  ✗ 红了，但没点名 TESTING 的 G99"
    sed 's/^/      /' "$tmp/out.log"
    exit 1
  fi

  # ⑪ 缩进更深也读得到（D141 的正身）：把 G7 的 step 再缩进两格，集合没变 → 必须仍绿。
  #    这条是「读法」的自证：若读者退回 `^step` 顶格正则，这一条会红在「少了 G7」。
  mkfake
  sed -i 's|^  step "G7 覆盖率观测"|    step "G7 覆盖率观测"|' "$tmp/x/scripts/quality_gate.sh"
  if run; then
    echo "  ✓ 缩进的 step 仍读得到（顶格正则会丢掉 G7/G10，D141）"
  else
    echo "  ✗ 缩进的 step 读不到——取样形状又把门禁数丢了"
    sed 's/^/      /' "$tmp/out.log"
    exit 1
  fi

  # ⑫ 零 step → 必须红（零输入不能算通过，D130）
  mkfake
  grep -v '^[[:space:]]*step ' "$tmp/x/scripts/quality_gate.sh" > "$tmp/x/qg.tmp"
  mv "$tmp/x/qg.tmp" "$tmp/x/scripts/quality_gate.sh"
  if run; then
    echo "  ✗ 脚本里一道门禁都没有却通过（零输入不能算通过）"
    exit 1
  elif grep -q '零输入' "$tmp/out.log"; then
    echo "  ✓ 零 step 会红（零输入不算通过）"
  else
    echo "  ✗ 红了，但没说零输入"
    sed 's/^/      /' "$tmp/out.log"
    exit 1
  fi

  echo "  ✓ 自检十二条：一致不报错/头部漏一条/头部多一条/README 少一行/README 顺序颠倒/表格夹空行/dev-workflow 少一行/条数不符/中文数字/TESTING 编号/缩进仍可读/零输入"
  echo "SELFTEST: gatetable 12"
  exit 0
fi

# ------------------------------------------------------------------ 正跑
[[ -f "$QG" ]] || { bad "找不到门禁脚本 ${QG}"; exit 1; }
[[ -f "$README" ]] || { bad "找不到 ${README}"; exit 1; }
[[ -f "$DEVW" ]] || { bad "找不到 ${DEVW}"; exit 1; }
[[ -f "$TEST" ]] || { bad "找不到 ${TEST}"; exit 1; }

raw=$(gate_steps "$QG")
n_raw=$(printf '%s\n' "$raw" | grep -c . || true)
truth=$(printf '%s\n' "$raw" | gate_sort)
n_truth=$(printf '%s\n' "$truth" | grep -c . || true)
if [[ "$n_truth" -eq 0 ]]; then
  bad "脚本里一道门禁的 step 行都没读到——判据失效（零输入不能算通过，D130）"
  exit 1
fi

# ② 同一道门禁写了两个 step（先把真值本身的形状钉住）
if [[ "$n_raw" -ne "$n_truth" ]]; then
  bad "脚本里同一道门禁有不止一个 step 行：$(printf '%s\n' "$raw" | sort | uniq -d | tr '\n' ' ')"
fi

# ① 头部注释清单 == 真值
hdr=$(header_ids "$QG")
if [[ -z "$hdr" ]]; then
  bad "脚本头部读不到门禁清单注释——判据失效"
else
  miss=$(set_diff "$truth" "$hdr")
  extra=$(set_diff "$hdr" "$truth")
  if [[ -n "$miss" ]]; then
    bad "脚本头部清单少了「$(printf '%s' "$miss" | tr '\n' ' ')」——它在脚本里会跑，却在自家目录里没有"
  fi
  if [[ -n "$extra" ]]; then
    bad "脚本头部清单多写了「$(printf '%s' "$extra" | tr '\n' ' ')」——目录比实现长，读者会去找一道不存在的门"
  fi
  if [[ -z "$miss" && -z "$extra" ]]; then
    ok "脚本头部清单与实跑的 step 一致（${n_truth} 道）"
  fi
fi

# ③ README §5 表格：集合相等、升序、无重复、不夹空行
check_table "README §5 表格" "$README" full "$(col1_rows "$README")"

# ④ dev-workflow §2 表格：集合相等；散文条数 == 真值条数
check_table "dev-workflow §2 表格" "$DEVW" full "$(col1_rows "$DEVW")"

cn=$(grep -oE '[一二三四五六七八九十百]+[[:space:]]*道门禁' "$DEVW" 2>/dev/null | head -1)
if [[ -n "$cn" ]]; then
  bad "dev-workflow 用中文数字数门禁（「${cn}」）——脚本读不出中文数字，等于这道门禁没守过那句声明；改成阿拉伯数字"
else
  claim=$(grep -oE '[0-9]+[[:space:]]*道门禁' "$DEVW" 2>/dev/null | head -1 | grep -oE '[0-9]+')
  if [[ -z "$claim" ]]; then
    bad "dev-workflow 里读不到「N 道门禁」的条数声明——判据失效（要守的正是这个数）"
  elif [[ "$claim" -ne "$n_truth" ]]; then
    bad "dev-workflow 说「${claim} 道门禁」，脚本里实跑 ${n_truth} 道——照着它做的人会以为剩下的不存在"
  else
    ok "dev-workflow 散文条数与实跑一致（${n_truth} 道）"
  fi
fi

# ⑤ TESTING §5 表格：子集（它自己写明「只登记本地有、CI 也要有对应」），但不许编号、不许空
t_range=$(section_range "$TEST")
t_a=${t_range%% *}
t_b=${t_range##* }
if [[ -z "$t_range" ]]; then t_a=1; t_b=0; fi
check_table "TESTING §5 表格" "$TEST" subset "$(col2_rows "$TEST" "$t_a" "$t_b")"

echo ""
if [[ "$STATUS" == "0" ]]; then
  echo "✓ 门禁清单与脚本一致（${n_truth} 道；头部 / README / dev-workflow 全量对，TESTING 按子集对）"
  exit 0
fi
echo "✗ 门禁清单有漂移（上面每行给了文件与真值）"
exit 1
