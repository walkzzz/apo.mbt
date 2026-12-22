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

  echo "  ✓ 自检七条：一致不报错/删节/改名/插节/少闭合/class 开标签/补回为绿"
  echo "SELFTEST: docstruct 7"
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

if [[ "$fail" -eq 0 ]]; then
  echo "✓ 文档结构完好（标题清单对齐 + HTML 配平 + 一节一标题）"
  exit 0
fi
echo "✗ 文档结构有损（结构确实变了就跑 --update，并在提交信息里说明原因）"
exit 1
