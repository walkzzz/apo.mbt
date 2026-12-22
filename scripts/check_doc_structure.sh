#!/usr/bin/env bash
# G20（T086）：提交前的文档结构检查——标题不许无声消失，标签不许无声不闭合。
#
# 为什么需要它（D123）：T085 一轮之内，同一个手法连撞三次——用某一行的标题当 Edit 的
# 锚点、new_string 里却没把它带回去，于是标题被删、正文还在。三次分别吃掉了
# TESTING.md 的「## 7. 规范漂移迁移说明」、「## 逃逸缺陷回写通道（L4 外环）」、
# 以及第六十九轮「### 边界」下的第 ① 条。三次都是当场发现、当场修回，
# 而这个「当场发现」靠的是恰好在下一次写到附近——不是判据。
#
# 这类事故的特点：文件语法正确、Markdown 渲染正常、其它门禁一律绿。
# 它只在下一次有人导航时露出来。所以需要一道只问结构、不问内容的检查：
#
#   一、二级标题清单与登记基线逐条对齐（顺序也算）。删一节 → 第 N 个标题变了对不上；
#       改名 → 同位置文本不同；中间插一节 → 后面全部错位。
#   二、报告 HTML 的成对标签开闭数相等（19 个标签），且 <section> 数 == <h2> 数。
#
# 边界（写在前面，因为它决定了这道门禁能声称什么）：
#   ① 它挡「无声消失」，不挡「有声变更」。每加一节（比如每轮往 quality-log 加一节）
#      都要 --update 重新登记，这会让人习惯性跑 --update——习惯性 update 之后，
#      「有人偷偷删了一节」仍然会被挡住（因为删除不会有人去 update），
#      但「加了又删」这种一轮内的往返它看不见。
#   ② 只查二级标题。三级及以下标题不查（本期事故里有一处是三级「### 边界」，见下）。
#   ③ 只数标签个数，不验证嵌套。`<div><p></div></p>` 这种顺序错误它看不出来。
#   ④ 开标签的匹配要求 `<tag` 后面紧跟空格或 `>`，所以 `<p` 后直接换行的写法不算——本仓没有这种写法。
#
# 用法：
#   bash scripts/check_doc_structure.sh             # 正跑（CI/门禁）
#   bash scripts/check_doc_structure.sh --selftest   # 七条自检
#   bash scripts/check_doc_structure.sh --update     # 结构确实变了：重新登记基线

set -uo pipefail

ROOT=${APO_DOC_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}
REG_REL="spec/apo-orchestrator/doc-structure.tsv"
REG="$ROOT/$REG_REL"
REPORT_REL="测试系统落地报告-apo.html"
REPORT="$ROOT/$REPORT_REL"

# 登记在册的文档（顺序无关，但每个都必须存在）
FILES="README.md TESTING.md spec/apo-orchestrator/spec.md spec/apo-orchestrator/plan.md spec/apo-orchestrator/quality-log.md spec/apo-orchestrator/tasks.md"

# 报告 HTML 要检查配平的成对标签。挑的是「一个都不能少」的那批：
# section/div/table/tr/td/th 是骨架，p/code/pre/strong/em/span 是正文高频，
# ul/ol/li 与 h1..h4 数量少但一旦不闭合会吃掉后面一大片。
TAGS="section div table tr td th ul ol li pre code p h1 h2 h3 h4 strong em span"

# 开标签计数：<tag 后面必须紧跟空格或 '>'。
# D124 的教训就在这里：早先统计正文段落用的是精确的 '<p>'，于是 15 个
# '<p class="callout">' 全都漏算，报表每轮都报「p 差 15，为既有基线」——
# 一个从未被解释的读数，被「基线」这个词合法化了三十多轮。
count_open() {
  local t=$1 f=$2
  grep -o "<$t[ >]" "$f" 2>/dev/null | wc -l | tr -d ' '
}
count_close() {
  local t=$1 f=$2
  grep -o "</$t>" "$f" 2>/dev/null | wc -l | tr -d ' '
}

# 抽某个文件在基线里的标题段（基线用 '# @相对路径' 分段）
base_titles() {
  local rel=$1
  awk -v want="$rel" '
    /^# @/ { on = (substr($0, 4) == want); next }
    on && NF > 0 { print }
  ' "$REG"
}

actual_titles() {
  grep -E '^## ' "$1" 2>/dev/null | tr -d '\r'
}

# ---------------------------------------------------------------- 自检
if [[ "${1:-}" == "--selftest" ]]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT

  # 每条用例都从同一处重建，不靠「改完再改回来」（D120：重置比恢复可靠）
  # 六份登记文档全部造出来：自检样本必须与真实样本同构（D122）——只造 README
  # 会让「其它五份缺失」先红，于是第一条用例红的原因与它要验的东西无关。
  mkdocs() {
    rm -rf "$tmp/spec" "$tmp/README.md" "$tmp/TESTING.md" "$tmp/测试系统落地报告-apo.html"
    for rel in $FILES; do
      mkdir -p "$tmp/$(dirname "$rel")"
      printf '%s\n' '# 项目' '' '## 1. 甲' '正文' '## 2. 乙' '正文' '## 3. 丙' '正文' \
        > "$tmp/$rel"
    done
    # TESTING.md 额外带上小节编号（`### 6.N` 那条判据只认它）：三条，连号。
    # 必须在 --update 之前写，否则基线里的「跳号区间」段是照「没有小节」登记的空值，
    # 正跑读到的却是 6.1/6.2/6.3——基线登记与真实形状不同构（D122 的老坑，这里又踩一次）。
    printf '%s\n' '### 6.1 甲' '正文' '### 6.2 乙' '正文' '### 6.3 丙' '正文' >> "$tmp/TESTING.md"
    APO_DOC_ROOT="$tmp" bash "$0" --update > /dev/null 2>&1
    printf '%s\n' \
      '<html><body>' \
      '<section>' \
      '<h2>1</h2>' \
      '<p class="callout">只有这一种段落：开标签带 class</p>' \
      '<div><pre><code>x</code></pre></div>' \
      '</section>' \
      '</body></html>' \
      > "$tmp/测试系统落地报告-apo.html"
  }

  # ① 一致时不报错
  mkdocs
  if APO_DOC_ROOT="$tmp" bash "$0" > /dev/null 2>&1; then
    echo "  ✓ 标题与基线一致、标签配平时不报错"
  else
    echo "  ✗ 一致时报错"
    APO_DOC_ROOT="$tmp" bash "$0" 2>&1 | sed 's/^/      /'
    exit 1
  fi

  # ② 删掉中间一节 → 必须红（D123 的原始症状：标题被吃、正文还在）
  mkdocs
  printf '%s\n' '# 项目' '' '## 1. 甲' '正文' '## 3. 丙' '正文' > "$tmp/README.md"
  if APO_DOC_ROOT="$tmp" bash "$0" > /dev/null 2>&1; then
    echo "  ✗ 删掉一节却通过"
    exit 1
  else
    echo "  ✓ 删掉中间一节会红（第 2 个标题对不上）"
  fi

  # ③ 改掉一个标题的名字 → 必须红
  mkdocs
  printf '%s\n' '# 项目' '' '## 1. 甲' '正文' '## 2. 丁' '正文' '## 3. 丙' '正文' \
    > "$tmp/README.md"
  if APO_DOC_ROOT="$tmp" bash "$0" > /dev/null 2>&1; then
    echo "  ✗ 标题改名却通过"
    exit 1
  else
    echo "  ✓ 标题改名会红"
  fi

  # ④ 中间插入一节 → 必须红（条数变了，且后面全部错位）
  mkdocs
  printf '%s\n' '# 项目' '' '## 1. 甲' '正文' '## 2. 乙' '正文' '## 2.5 空降' '正文' \
    '## 3. 丙' '正文' > "$tmp/README.md"
  if APO_DOC_ROOT="$tmp" bash "$0" > /dev/null 2>&1; then
    echo "  ✗ 插入一节却通过"
    exit 1
  else
    echo "  ✓ 插入一节会红（条数 3 → 4）"
  fi

  # ⑤ HTML 少一个 </div> → 必须红
  mkdocs
  sed -i 's#<div><pre><code>x</code></pre></div>#<div><pre><code>x</code></pre>#' \
    "$tmp/测试系统落地报告-apo.html"
  if APO_DOC_ROOT="$tmp" bash "$0" > /dev/null 2>&1; then
    echo "  ✗ 少一个 </div> 却通过"
    exit 1
  else
    echo "  ✓ 少一个 </div> 会红"
  fi

  # ⑥ D124 的对照组：<p class="…"> 必须被算成一个开标签。
  #   直接断言「计数」而不是「脚本整体退出码」——① 已经在断言后者，若这里也只断言退出码，
  #   两条用例就是同一个红因（D120）。样本里故意不写裸 <p>：若谁把正则退回精确的 '<p>'，
  #   开标签会数成 0，这条立刻红。
  mkdocs
  p_open=$(count_open p "$tmp/测试系统落地报告-apo.html")
  p_close=$(count_close p "$tmp/测试系统落地报告-apo.html")
  if [[ "$p_open" == "1" && "$p_close" == "1" ]]; then
    echo "  ✓ <p class=\"…\"> 被算成一个开标签（p 开 ${p_open} / p 闭 ${p_close}；正则不是精确的 '<p>'）"
  else
    echo "  ✗ p 计数不对（开 ${p_open} / 闭 ${p_close}，应为 1/1）——正则退回了精确匹配（D124）"
    exit 1
  fi

  # ⑦ ⑤ 的对照组：修回后必须绿（证明 ⑤ 的红不是别的原因）
  mkdocs
  if APO_DOC_ROOT="$tmp" bash "$0" > /dev/null 2>&1; then
    echo "  ✓ 把 </div> 补回后为绿（⑤ 的对照组）"
  else
    echo "  ✗ 补回 </div> 后仍然红"
    exit 1
  fi

  # ⑧ 小节编号重复（6.2 写两次）→ 必须红
  mkdocs
  printf '%s\n' '# 项目' '' '## 1. 甲' '正文' '## 2. 乙' '正文' '## 3. 丙' '正文' \
    '### 6.1 甲' '正文' '### 6.2 乙' '正文' '### 6.2 乙又一遍' '正文' > "$tmp/TESTING.md"
  if APO_DOC_ROOT="$tmp" bash "$0" > /dev/null 2>&1; then
    echo "  ✗ 小节编号重复却通过"
    exit 1
  else
    echo "  ✓ 小节编号重复（6.2 两次）会红"
  fi

  # ⑨ 小节编号倒序（6.1 → 6.3 → 6.2）→ 必须红
  mkdocs
  printf '%s\n' '# 项目' '' '## 1. 甲' '正文' '## 2. 乙' '正文' '## 3. 丙' '正文' \
    '### 6.1 甲' '正文' '### 6.3 丙' '正文' '### 6.2 乙' '正文' > "$tmp/TESTING.md"
  if APO_DOC_ROOT="$tmp" bash "$0" > /dev/null 2>&1; then
    echo "  ✗ 小节编号倒序却通过"
    exit 1
  else
    echo "  ✓ 小节编号倒序（6.3 后面跟 6.2）会红"
  fi

  # ⑩ 跳号区间变了 → 必须红（删掉一整节就是这个形状：序列仍递增，只是多了一段跳号）
  mkdocs
  printf '%s\n' '# 项目' '' '## 1. 甲' '正文' '## 2. 乙' '正文' '## 3. 丙' '正文' \
    '### 6.1 甲' '正文' '### 6.4 丁' '正文' > "$tmp/TESTING.md"
  if APO_DOC_ROOT="$tmp" bash "$0" > "$tmp/gap.log" 2>&1; then
    echo "  ✗ 跳号区间变了却通过（删一整节会从这里漏过去）"
    exit 1
  else
    if grep -q '跳号区间变了' "$tmp/gap.log"; then
      echo "  ✓ 跳号区间变了会红（6.1/6.2/6.3 → 6.1/6.4）"
    else
      echo "  ✗ 红了，但原因不是跳号区间变化——红在别处，不能算这条判据的证据"
      sed 's/^/      /' "$tmp/gap.log"
      exit 1
    fi
  fi

  # ⑪ ⑩ 的对照组：跳号**本身**不判红——把区间登记进基线后必须绿。
  #    这条是 D127 的核心：如果跳号也判红，人会去补造编号，而不是承认断口。
  mkdocs
  printf '%s\n' '# 项目' '' '## 1. 甲' '正文' '## 2. 乙' '正文' '## 3. 丙' '正文' \
    '### 6.1 甲' '正文' '### 6.4 丁' '正文' > "$tmp/TESTING.md"
  APO_DOC_ROOT="$tmp" bash "$0" --update > /dev/null 2>&1
  if APO_DOC_ROOT="$tmp" bash "$0" > "$tmp/gap2.log" 2>&1; then
    if grep -q '跳号区间与基线一致' "$tmp/gap2.log"; then
      echo "  ✓ 跳号登记进基线后为绿（⑩ 的对照组：跳号是事实，不是错误）"
    else
      echo "  ✗ 绿了，但没有「跳号区间与基线一致」这条读数——不可判的东西连读数都没留下"
      exit 1
    fi
  else
    echo "  ✗ 跳号登记后仍然红"
    sed 's/^/      /' "$tmp/gap2.log"
    exit 1
  fi

  echo "  ✓ 自检十一条：一致不报错/删节/改名/插节/少闭合/class 开标签/补回为绿/编号重复/编号倒序/跳号变化/跳号登记后为绿"
  echo "SELFTEST: docstruct 11"
  exit 0
fi

# ---------------------------------------------------------------- --update
if [[ "${1:-}" == "--update" ]]; then
  {
    echo "# 文档结构基线（二级标题清单）。由 scripts/check_doc_structure.sh --update 生成。"
    echo "# 结构确实变了才重跑；重跑要在提交信息里说清「加了哪一节/删了哪一节、为什么」。"
    echo "# 格式：'# @相对路径' 分段，段内每行是一个 '## ' 标题的原文（顺序即出现顺序）。"
    for rel in $FILES; do
      f="$ROOT/$rel"
      [[ -f "$f" ]] || continue
      echo "# @$rel"
      actual_titles "$f"
    done
    # TESTING.md 的跳号区间也进基线：跳号本身不判红，但「跳号变了」必须红（D127）。
    # 单独一段、单独一个键，避免与标题段混在一起被当成标题。
    if [[ -f "$ROOT/TESTING.md" ]]; then
      echo "# @TESTING.md-gaps"
      grep -oE '^### 6\.[0-9]+' "$ROOT/TESTING.md" 2>/dev/null \
        | sed 's/^### 6\.//' | tr -d '\r' \
        | awk 'NR==1 { prev=$1; next } {
            if ($1 + 0 > prev + 1) { printf "%s%d-%d", (n++ ? " " : ""), prev + 1, $1 - 1 }
            prev = $1
          }'
      echo ""
    fi
  } > "$REG"
  n=$(grep -cE '^## ' "$REG")
  echo "✓ 已重写 ${REG_REL}（$(echo $FILES | wc -w | tr -d ' ') 个文件 / ${n} 个二级标题）"
  exit 0
fi

# ---------------------------------------------------------------- 正跑
tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT
tmp_base="$tmpd/base.txt"
tmp_act="$tmpd/act.txt"

fail=0
ok() { echo "  ✓ $1"; }
bad() {
  echo "  ✗ $1"
  fail=1
}

for f in "$REG" "$REPORT"; do
  if [[ ! -f "$f" ]]; then
    echo "✗ 缺少文件：$f"
    exit 1
  fi
done

total_md=0
for rel in $FILES; do
  f="$ROOT/$rel"
  if [[ ! -f "$f" ]]; then
    bad "缺少登记过的文档：$rel"
    continue
  fi
  base_titles "$rel" > "$tmp_base" 2>/dev/null || true
  actual_titles "$f" > "$tmp_act" 2>/dev/null || true
  nb=$(wc -l < "$tmp_base" | tr -d ' ')
  na=$(wc -l < "$tmp_act" | tr -d ' ')
  nb=${nb:-0}
  na=${na:-0}
  total_md=$((total_md + na))

  if [[ "$nb" -eq 0 ]]; then
    bad "$rel 在基线里没有登记（结构基线漏了这个文件）"
    continue
  fi

  if [[ "$na" -ne "$nb" ]]; then
    if [[ "$na" -gt "$nb" ]]; then
      bad "${rel}：二级标题多了 $((na - nb)) 条（基线 $nb → 实际 ${na}）；确实新增请跑 --update"
    else
      bad "${rel}：二级标题少了 $((nb - na)) 条（基线 $nb → 实际 ${na}）——标题是不是被吃掉了？"
    fi
  fi

  # 逐条比，只报第一处差异：一处错位之后全错，报满屏没有额外信息
  n=$((na < nb ? na : nb))
  i=1
  while [[ "$i" -le "$n" ]]; do
    a=$(sed -n "${i}p" "$tmp_act" 2>/dev/null || true)
    b=$(sed -n "${i}p" "$tmp_base" 2>/dev/null || true)
    if [[ "$a" != "$b" ]]; then
      bad "${rel}：第 ${i} 个二级标题对不上"
      echo "      基线：$b"
      echo "      实际：$a"
      break
    fi
    i=$((i + 1))
  done
done
rm -f "$tmp_base" "$tmp_act"

if [[ "$fail" -eq 0 ]]; then
  ok "二级标题清单与基线逐条一致（${total_md} 条，$(echo $FILES | wc -w | tr -d ' ') 个文件）"
fi

# ---- 报告 HTML 配平 ----
html_bad=0
for t in $TAGS; do
  o=$(count_open "$t" "$REPORT")
  c=$(count_close "$t" "$REPORT")
  if [[ "$o" -ne "$c" ]]; then
    bad "报告 HTML 标签不配平：<$t> ${o} 个 / </$t> ${c} 个（差 $((o - c))）"
    html_bad=$((html_bad + 1))
  fi
done
if [[ "$html_bad" -eq 0 ]]; then
  ok "报告 HTML 标签配平（$(echo $TAGS | wc -w | tr -d ' ') 类标签开闭相等）"
fi

# 一节一个 <h2>：这条不变量比「配平」更严——它能抓出「段尾被截断、整节丢了一半」
sec=$(count_open "section" "$REPORT")
h2=$(count_open "h2" "$REPORT")
if [[ "$sec" -ne "$h2" ]]; then
  bad "报告小节数与标题数不等：<section> ${sec} 个 / <h2> ${h2} 个（每节应当恰好一个 h2）"
else
  ok "报告小节数 == 标题数（${sec} 节）"
fi

# ---- 小节编号（D127）：### 6.N 必须严格递增、无重复 ----
# 为什么加这条：`### 6.38` 之前的一节是 `### 6.11`——中间 26 个编号从来没存在过，
# 而 G20 上一版只看二级标题，三级标题下的编号完全在视野外。查下去发现真相不是
# 「26 节被删」：6.11 那一节里装着第三十二轮到第六十轮的全部内容（编号停了三十轮，
# 内容还在），T077 恢复编号时按印象续写成 6.38。
#
# 所以这条判据**不要求连号**——连号是期望，不是事实，硬要求它只会逼人去补造编号。
# 只要求「严格递增 + 无重复」，这能抓住两件真事：
#   ① 同一编号写两次；② 编号倒序。
#
# 只做到这一步还不够：**删掉一整节（如 6.47）时序列仍然严格递增**，只是跳号区间多一格。
# 于是加一条更强的：跳号区间本身进基线登记，**变了就红**。
# 这样「跳号」这件事不判红（它已经是历史事实），但「跳号变了」必须红——
# 「删了一节」正是 D123 的第 1、2 类事故，只是发生在三级标题上。
TESTING_MD="$ROOT/TESTING.md"
GAPS=""
if [[ -f "$TESTING_MD" ]]; then
  grep -oE '^### 6\.[0-9]+' "$TESTING_MD" 2>/dev/null | sed 's/^### 6\.//' | tr -d '\r' > "$tmpd/nums.txt" || true
  n_count=$(wc -l < "$tmpd/nums.txt" | tr -d ' ')
  if [[ "$n_count" -eq 0 ]]; then
    bad "TESTING.md 里一个小节编号（### 6.N）都没读到——判据失效或标题写法变了"
  else
    seq_bad=0
    prev=""
    gaps=""
    idx=0
    while IFS= read -r n; do
      idx=$((idx + 1))
      [[ -n "$n" ]] || continue
      if [[ -n "$prev" ]]; then
        if [[ "$n" -le "$prev" ]]; then
          bad "TESTING.md 小节编号不递增：第 ${idx} 个是 6.${n}，前一个是 6.${prev}（重复或倒序）"
          seq_bad=$((seq_bad + 1))
          break
        fi
        if [[ "$n" -gt $((prev + 1)) ]]; then
          gaps="${gaps} $((prev + 1))-$(($n - 1))"
        fi
      fi
      prev="$n"
    done < "$tmpd/nums.txt"
    GAPS="${gaps# }"
    if [[ "$seq_bad" -eq 0 ]]; then
      if [[ -z "$GAPS" ]]; then
        ok "TESTING.md 小节编号严格递增且连号（${n_count} 节）"
      else
        ok "TESTING.md 小节编号严格递增（${n_count} 节）；跳号区间：${GAPS}（跳号不判红，但区间要与基线一致）"
      fi
    fi
  fi

  # 跳号区间与基线比对：区间变了 = 有一节被加/被删，必须显式 --update 并在提交信息里说明。
  # 「有没有登记」用**键在不在**判，不能用「值是否为空」判——空值是一个合法的登记
  # （意思是「没有跳号」），拿空字符串当「未登记」会让修好的仓库永远红。
  if ! grep -q '^# @TESTING.md-gaps' "$REG" 2>/dev/null; then
    bad "基线里没有登记 TESTING.md 的跳号区间（跑 --update 登记）"
  else
    base_gaps=$(awk '/^# @TESTING.md-gaps/ { getline; print; exit }' "$REG" 2>/dev/null | tr -d '\r')
    if [[ "$base_gaps" != "$GAPS" ]]; then
      bad "TESTING.md 的跳号区间变了：基线「${base_gaps}」/ 实际「${GAPS}」——有一节被加或被删"
    else
      ok "跳号区间与基线一致（${GAPS:-无跳号}）"
    fi
  fi
fi

if [[ "$fail" -eq 0 ]]; then
  echo "✓ 文档结构完好（标题清单对齐 + HTML 配平 + 一节一标题 + 小节编号递增）"
  exit 0
fi
echo "✗ 文档结构有损（结构确实变了就跑 --update，并在提交信息里说明原因）"
exit 1
