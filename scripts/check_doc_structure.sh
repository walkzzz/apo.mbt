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
#   三、<section> 数 == <h2> 数（每节恰好一个标题）。
#   四、TESTING.md 的 `### 6.N` 严格递增、无重复，且**跳号区间与基线一致**（D127）。
#   五、quality-log.md 的「第 N 轮」**首次出现顺序**必须严格递增，且与基线序列一致（D128）。
#       只认顺序不认次数：小节标题里重复轮次名是合法的（如「### 门禁读数（第七十一轮）」），
#       若按「重复即红」判，这份文档从头到尾都在违例——判据第一天就得关掉。
#
# 边界（写在前面，因为它决定了这道门禁能声称什么）：
#   ① 它挡「无声消失」，不挡「有声变更」。每加一节（比如每轮往 quality-log 加一节）
#      都要 --update 重新登记，这会让人习惯性跑 --update——习惯性 update 之后，
#      「有人偷偷删了一节」仍然会被挡住（因为删除不会有人去 update），
#      但「加了又删」这种一轮内的往返它看不见。
#   ② 只查二级标题的**清单**。三级及以下标题不查（本期事故里有一处是三级「### 边界」，见下）。
#      三级标题层只被第五节按「序列」管（`### 6.N` 的编号、quality-log 的轮次顺序），
#      不按「清单」管——三级标题在本仓大量重复（`### 边界`、`### 取证`），做清单会全是假红。
#   ③ 只数标签个数，不验证嵌套。`<div><p></div></p>` 这种顺序错误它看不出来。
#   ④ 开标签的匹配要求 `<tag` 后面紧跟空格或 `>`，所以 `<p` 后直接换行的写法不算——本仓没有这种写法。
#   ⑤ 第五节的「轮次顺序」只认标题行里的轮次名。正文里提到「第三十二轮」不算（那一轮
#      内容在，只是没有独立标题——这是已登记的事实，不是错误）。
#
# 用法：
#   bash scripts/check_doc_structure.sh             # 正跑（CI/门禁）
#   bash scripts/check_doc_structure.sh --selftest   # 十五条自检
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

# 中文数字 → 阿拉伯数字（本项目轮次最多三位，覆盖 1–999 足够）。
# 为什么不能用 grep 的字符类来判「第N轮」里的 N：git-bash 的 grep 在字节层面处理
# 多字节字符，`[一二三…]` 这种字符类会把任何含对应字节的行都算命中（本轮取证时
# 试过一次，六份文档里几乎所有标题行都被误报）。所以只做「整段匹配 + 逐字翻译」。
cn2num() {
  local s=$1
  local -A D=([零]=0 [一]=1 [二]=2 [三]=3 [四]=4 [五]=5 [六]=6 [七]=7 [八]=8 [九]=9)
  if [[ "$s" == *百* ]]; then
    local l=${s%%百*} r=${s#*百} h=1 t=0 u=0
    [[ -n "$l" ]] && h=${D[$l]}
    if [[ -n "$r" ]]; then
      if [[ "$r" == *十* ]]; then
        local rt=${r%%十*} ru=${r#*十}
        t=${D[$rt]:-1}
        if [[ -n "$ru" ]]; then
          local ru2=${ru#零}
          u=${D[$ru2]}
        fi
      else
        local r2=${r#零}
        u=${D[$r2]}
      fi
    fi
    echo $((h * 100 + t * 10 + u))
    return
  fi
  if [[ "$s" == *十* ]]; then
    local l=${s%%十*} r=${s#*十} t=1 u=0
    [[ -n "$l" ]] && t=${D[$l]}
    [[ -n "$r" ]] && u=${D[$r]}
    echo $((t * 10 + u))
    return
  fi
  echo "${D[$s]}"
}

# quality-log.md 的轮次序号序列：抽标题行里的「第N轮」，转数字，**只保留首次出现**。
# 去连续重复是有意的：`### 门禁读数（第七十一轮）` 这类小节标题会让同一轮次出现多次，
# 而它完全合法。判据要的是「轮的顺序」，不是「轮被提到几次」。
rounds_seq() {
  local f=$1
  [[ -f "$f" ]] || return 0
  grep -E '^#{1,4} ' "$f" 2>/dev/null | tr -d '\r' \
    | grep -oE '第[一二三四五六七八九十百零]+轮' \
    | sed 's/^第//; s/轮$//' \
    | while IFS= read -r cs; do cn2num "$cs"; done \
    | awk 'NR == 1 { printf "%d", $1; prev = $1; next }
           $1 != prev { printf " %d", $1; prev = $1 }
           END { if (NR) print "" }'
}

# ---------------------------------------------------------------- 自检
if [[ "${1:-}" == "--selftest" ]]; then
  tmp=$(mktemp -d)
  # EXIT trap 会**在命令替换的子 shell 里也被触发**（bash 的行为），于是 `$(count_open …)`
  # 每执行一次就会删一次 $tmp——几百次 rm -rf，在 Windows 上能把一次正跑拖到 19 秒
  # （D129：门禁慢到没人愿意跑，等于没有门禁）。所以只让主 shell 删。
  trap '[[ "${BASHPID:-$$}" == "$$" ]] && rm -rf "$tmp"' EXIT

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
    # quality-log.md 额外带上轮次标题（第五节「轮次顺序」只认它）。同样**必须在 --update
    # 之前写**：基线要按「有三个轮次」登记，正跑读到的也必须是三个（D122 的老坑）。
    # 写成 ### 级，避免改变二级标题清单——②③④ 三条用例操作的是 README，不受影响。
    printf '%s\n' '### 第二轮（T002）— 甲' '正文' '### 第三轮（T003）— 乙' '正文' '### 第四轮（T004）— 丙' '正文' \
      >> "$tmp/spec/apo-orchestrator/quality-log.md"
    APO_DOC_ROOT="$tmp" bash "$0" --update > /dev/null 2>&1
    # 报告样本：两节，每节带 <span class="n">N</span>——D131 的小节编号判据只认这种形状。
    # 单节样本验不出「顺序颠倒」，所以两节起步（自检样本必须与真实样本同构，D122）。
    printf '%s\n' \
      '<html><body>' \
      '<section>' \
      '<h2><span class="n">1</span>甲</h2>' \
      '<p class="callout">只有这一种段落：开标签带 class</p>' \
      '<div><pre><code>x</code></pre></div>' \
      '</section>' \
      '<section>' \
      '<h2><span class="n">2</span>乙</h2>' \
      '<p class="callout">第二节</p>' \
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
  if [[ "$p_open" == "2" && "$p_close" == "2" ]]; then
    echo "  ✓ <p class=\"…\"> 被算成一个开标签（p 开 ${p_open} / p 闭 ${p_close}；正则不是精确的 '<p>'）"
  else
    echo "  ✗ p 计数不对（开 ${p_open} / 闭 ${p_close}，应为 2/2）——正则退回了精确匹配（D124）"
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

  # ⑫ 删掉中间一轮的标题 → 必须红（轮次序列与基线不再一致）
  mkdocs
  grep -v '^### 第三轮（T003）' "$tmp/spec/apo-orchestrator/quality-log.md" > "$tmp/ql1" || true
  mv "$tmp/ql1" "$tmp/spec/apo-orchestrator/quality-log.md"
  if APO_DOC_ROOT="$tmp" bash "$0" > "$tmp/rd1.log" 2>&1; then
    echo "  ✗ 删掉一轮的标题却通过（轮次台账从这里漏过去）"
    exit 1
  else
    if grep -q '轮次序列变了' "$tmp/rd1.log"; then
      echo "  ✓ 删掉一轮的标题会红（轮次序列与基线不一致）"
    else
      echo "  ✗ 红了，但原因不是轮次序列变化——红在别处，不能算这条判据的证据"
      sed 's/^/      /' "$tmp/rd1.log"
      exit 1
    fi
  fi

  # ⑬ 把两个轮次标题对调 → 必须红，且红因是「没有递增」，不是「序列不一致」
  #    两条红因必须分开断言：若 ⑬ 也只断言「序列变了」，它和 ⑫ 就是同一个检查（D120）。
  mkdocs
  awk '/^### 第三轮（T003）/ { print "### 第六轮（T006）— 乙"; next }
       /^### 第四轮（T004）/ { print "### 第三轮（T003）— 丙"; next }
       { print }' "$tmp/spec/apo-orchestrator/quality-log.md" > "$tmp/ql2" || true
  mv "$tmp/ql2" "$tmp/spec/apo-orchestrator/quality-log.md"
  if APO_DOC_ROOT="$tmp" bash "$0" > "$tmp/rd2.log" 2>&1; then
    echo "  ✗ 轮次倒序却通过（2 → 6 → 3 被当成正常）"
    exit 1
  else
    if grep -q '轮次序号没有递增' "$tmp/rd2.log"; then
      echo "  ✓ 轮次倒序会红（2 → 6 → 3）"
    else
      echo "  ✗ 红了，但原因不是轮次未递增——红在别处，不能算这条判据的证据"
      sed 's/^/      /' "$tmp/rd2.log"
      exit 1
    fi
  fi

  # ⑭ 把报告两节的顺序对调 → 必须红（编号变成 2 1）
  mkdocs
  awk '
    /<h2><span class="n">1<\/span>甲<\/h2>/ { hold = $0; next }
    /<h2><span class="n">2<\/span>乙<\/h2>/ { print; print hold; next }
    { print }
  ' "$tmp/测试系统落地报告-apo.html" > "$tmp/rp1" || true
  mv "$tmp/rp1" "$tmp/测试系统落地报告-apo.html"
  if APO_DOC_ROOT="$tmp" bash "$0" > "$tmp/sl1.log" 2>&1; then
    echo "  ✗ 报告小节顺序颠倒了却通过"
    exit 1
  else
    if grep -q '报告小节编号不连续' "$tmp/sl1.log"; then
      echo "  ✓ 报告小节顺序颠倒会红（2 → 1）"
    else
      echo "  ✗ 红了，但原因不是小节编号不连续——红在别处，不能算这条判据的证据"
      sed 's/^/      /' "$tmp/sl1.log"
      exit 1
    fi
  fi

  # ⑮ 把第二节的 <span class="n">2</span> 抠掉（标题本身留着）→ 必须红（编号 1 个 != <h2> 2 个）
  #    这条与 ⑭ 红因不同：⑭ 是「顺序错」，⑮ 是「编号缺失」。
  #    注意只能抠 span、不能整行删——整行删会让「section 2 / h2 1」先红，红因就换人了（D120）。
  mkdocs
  sed 's|<span class="n">2</span>||' "$tmp/测试系统落地报告-apo.html" > "$tmp/rp2" || true
  mv "$tmp/rp2" "$tmp/测试系统落地报告-apo.html"
  if APO_DOC_ROOT="$tmp" bash "$0" > "$tmp/sl2.log" 2>&1; then
    echo "  ✗ 有标题没编号却通过"
    exit 1
  else
    if grep -q '有标题没编号' "$tmp/sl2.log"; then
      echo "  ✓ 有一节没编号会红（编号个数与 <h2> 数不等）"
    else
      echo "  ✗ 红了，但原因不是编号缺失——红在别处，不能算这条判据的证据"
      sed 's/^/      /' "$tmp/sl2.log"
      exit 1
    fi
  fi

  echo "  ✓ 自检十五条：一致不报错/删节/改名/插节/少闭合/class 开标签/补回为绿/编号重复/编号倒序/跳号变化/跳号登记后为绿/删一轮标题/轮次倒序/报告顺序颠倒/报告漏编号"
  echo "SELFTEST: docstruct 15"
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
    # quality-log 的轮次序号序列也进基线（D128）：轮次标题被删、被合并、被移动 → 台账变了。
    # 只登记「首次出现的顺序」，不登记出现次数（同轮次的小节标题是合法的）。
    if [[ -f "$ROOT/spec/apo-orchestrator/quality-log.md" ]]; then
      echo "# @quality-log-rounds"
      rounds_seq "$ROOT/spec/apo-orchestrator/quality-log.md"
      echo ""
    fi
  } > "$REG"
  n=$(grep -cE '^## ' "$REG")
  echo "✓ 已重写 ${REG_REL}（$(echo $FILES | wc -w | tr -d ' ') 个文件 / ${n} 个二级标题）"
  exit 0
fi

# ---------------------------------------------------------------- 正跑
tmpd=$(mktemp -d)
# 同上（D129）：命令替换的子 shell 也会跑 EXIT trap，只让主 shell 删。
trap '[[ "${BASHPID:-$$}" == "$$" ]] && rm -rf "$tmpd"' EXIT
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

  # 逐条比，只报第一处差异：一处错位之后全错，报满屏没有额外信息。
  # D129：原先是 `while` + 每行两次 `sed -n`，68 行就是 136 个进程——在 Windows 上
  # 一次正跑被拖到 12 秒，13 条自检要跑 13 遍全程 = 4 分钟。门禁慢到没人愿意跑，
  # 等于没有门禁。改成一次 `cmp`（相同就一次进程都不多花）+ 只在红时跑一次 `diff`。
  if ! cmp -s "$tmp_base" "$tmp_act"; then
    diff "$tmp_base" "$tmp_act" > "$tmpd/d.txt" 2>/dev/null || true
    b_line=$(grep -m1 '^< ' "$tmpd/d.txt" | sed 's/^< //')
    a_line=$(grep -m1 '^> ' "$tmpd/d.txt" | sed 's/^> //')
    ln=$(grep -m1 -E '^[0-9]' "$tmpd/d.txt" | sed 's/^\([0-9]*\).*/\1/')
    bad "${rel}：二级标题与基线不一致（首个差异在第 ${ln:-?} 处）"
    echo "      基线：${b_line:-（基线在这一行没有内容）}"
    echo "      实际：${a_line:-（实际在这一行没有内容）}"
  fi
done
rm -f "$tmp_base" "$tmp_act"

if [[ "$fail" -eq 0 ]]; then
  ok "二级标题清单与基线逐条一致（${total_md} 条，$(echo $FILES | wc -w | tr -d ' ') 个文件）"
fi

# ---- 报告 HTML 配平 ----
# D129：原先是 19 个标签 × 2 次 `grep` + `wc` + `tr` = 76 个进程，报告 390KB 时约 5 秒。
# 第一版改成「一次 awk 扫描 + 每行 38 次 match」——更慢（8 秒），因为 awk 的 match 是
# 逐位置回溯。最终改成：**一次 grep 把 19 类标签全部抠出来** → sort|uniq 计数 → 一次 awk 排版。
# 开标签的判据不变（`<tag` 后必须紧跟空格或 '>'，D124）；闭标签 `</tag>` 天然满足。
grep -oE "<(/?)(section|div|table|tr|td|th|ul|ol|li|pre|code|p|h1|h2|h3|h4|strong|em|span)[ >]" "$REPORT" 2>/dev/null \
  | sed 's/[ >]$//' | sort | uniq -c > "$tmpd/cnt.txt" || true

awk -v tags="$TAGS" '
  BEGIN { n = split(tags, T, " ") }
  {
    cnt = $1
    key = $2
    if (key ~ /^<\//) cl[substr(key, 3)] = cnt
    else open[substr(key, 2)] = cnt
  }
  END {
    for (i = 1; i <= n; i++) printf "%s\t%d\t%d\n", T[i], open[T[i]] + 0, cl[T[i]] + 0
  }
' "$tmpd/cnt.txt" > "$tmpd/tags.tsv" 2>/dev/null || true

# D130：这套统计一旦挂了（第一版把数组写成 `close`——awk 的内置函数名，语法错误），
# tsv 会是空的，下面的循环一次都不进，`html_bad` 停 0，于是打印「配平」——**零输入被读成通过**。
# 所以先要求「统计出来的类数 == 要统计的类数」。读数没到齐，不许判绿。
n_tags=$(echo $TAGS | wc -w | tr -d ' ')
n_rows=$(wc -l < "$tmpd/tags.tsv" 2>/dev/null | tr -d ' ' || echo 0)
n_rows=${n_rows:-0}
if [[ "$n_rows" -ne "$n_tags" ]]; then
  bad "报告标签统计只拿到 ${n_rows}/${n_tags} 类——统计本身挂了，此时「配平」不成立"
fi

html_bad=0
sec=0
h2=0
while IFS=$'\t' read -r t o c; do
  [[ -n "${t:-}" ]] || continue
  if [[ "$t" == "section" ]]; then sec=$o; fi
  if [[ "$t" == "h2" ]]; then h2=$o; fi
  if [[ "$o" -ne "$c" ]]; then
    bad "报告 HTML 标签不配平：<$t> ${o} 个 / </$t> ${c} 个（差 $((o - c))）"
    html_bad=$((html_bad + 1))
  fi
done < "$tmpd/tags.tsv"
if [[ "$html_bad" -eq 0 && "$n_rows" -eq "$n_tags" ]]; then
  ok "报告 HTML 标签配平（${n_tags} 类标签开闭相等）"
fi

# 一节一个 <h2>：这条不变量比「配平」更严——它能抓出「段尾被截断、整节丢了一半」
# sec / h2 已在上面的同一次扫描里取到（D129：不再为两个数各开一次 grep）。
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

# ---- 轮次台账（D128）：quality-log 的轮次顺序必须递增，且与基线一致 ----
# 为什么加这条：上一轮（D127）给 TESTING.md 的 `### 6.N` 加了编号判据，但在边界①里
# 明写「quality-log 的轮次标题格式前后不统一，本轮不做」——那就是这条的来历。
#
# 取证：68 个标题带轮次名，序列是 二 三 … 三十一 三十三 三十四 三十七 … 七十一，
# 缺 1（第一轮没写「第一轮」字样）、缺 32、缺 36。逐个查过：
#   第三十二轮 —— 内容在，以 `**第三十二轮续（#23–#25）…**` 的加粗行挂在第三十一轮节里，
#                 没有自己的标题（与 TESTING 的 6.11 吞三十轮同族）；
#   第三十五~三十六轮 —— 标题里明写「（第三十五~三十六轮）」，是显式合并。
# 都是**已登记的事实**，不是错误。所以判据不要求「每轮都有标题」。
#
# 那判什么？判「顺序」：
#   a. 去掉同一轮次的连续重复之后，序列必须严格递增（倒序/回退 = 标题被移动或复制）；
#   b. 整个序列必须与基线逐项一致（任何一轮的标题被删、被合并、被改写轮次号 = 台账变了）。
# 不判「重复」：`### 门禁读数（第七十一轮）` 这类小节标题重复轮次名完全合法，
# 按「重复即红」判，这份文档从第一轮起就在违例。
QLOG="$ROOT/spec/apo-orchestrator/quality-log.md"
if [[ -f "$QLOG" ]]; then
  ROUNDS=$(rounds_seq "$QLOG")
  if [[ -z "$ROUNDS" ]]; then
    bad "quality-log.md 里一个轮次标题（第N轮）都没读到——判据失效或标题写法变了"
  else
    rd_n=$(echo "$ROUNDS" | wc -w | tr -d ' ')
    rd_max=$(echo "$ROUNDS" | tr ' ' '\n' | sort -n | tail -1)
    mono=""
    prev=0
    for v in $ROUNDS; do
      if [[ "$v" -le "$prev" ]]; then
        mono="${prev}→${v}"
        break
      fi
      prev=$v
    done
    # 读数：1..max 里没在标题层出现的轮次（不判红，只打印 + 进基线由序列本身承担）
    miss=$(echo "$ROUNDS" | tr ' ' '\n' \
      | awk -v m="$rd_max" '{ seen[$1] = 1 } END {
          out = ""
          for (i = 1; i <= m; i++) if (!(i in seen)) out = out (out == "" ? "" : " ") i
          print out
        }')
    if [[ -n "$mono" ]]; then
      bad "quality-log.md 的轮次序号没有递增（${mono}）——轮次标题被移动或复制了"
    else
      ok "quality-log.md 轮次序号严格递增（${rd_n} 个轮次标题，最大第 ${rd_max} 轮）；标题层未出现：${miss:-无}"
    fi
    if ! grep -q '^# @quality-log-rounds' "$REG" 2>/dev/null; then
      bad "基线里没有登记 quality-log 的轮次序号序列（跑 --update 登记）"
    else
      base_rounds=$(awk '/^# @quality-log-rounds/ { getline; print; exit }' "$REG" 2>/dev/null | tr -d '\r')
      if [[ "$base_rounds" != "$ROUNDS" ]]; then
        bad "quality-log.md 的轮次序列变了：基线「${base_rounds}」/ 实际「${ROUNDS}」——有一轮的标题被删、被加或被合并"
      else
        ok "轮次序列与基线一致（${rd_n} 项）"
      fi
    fi
  fi
fi

# ---- 报告小节编号（D131）：<span class="n">N</span> 必须 1..N 连续、严格递增 ----
# 为什么加：74 个小节是**手工编号**的。取证时发现 §23 被插在 §22 前面——读者按顺序读，
# 会先遇到「定时器接上去，心跳才从碰巧被扫到变成自己会报」，再遇到它的前因「时钟不走，
# 超时永远不成立」。而当时三条判据全绿：标签配平、section 数 == h2 数、编号也都在，
# **没有一条会问「顺序」**。
#
# 判据取「连续」而不是「递增」：这份报告的编号是 1..N 的流水号（不像 TESTING 的 6.N
# 那样跨主题跳号），少一个号就说明有一节被删或编号被改。
grep -oE '<span class="n">[0-9]+</span>' "$REPORT" 2>/dev/null | grep -oE '[0-9]+' > "$tmpd/secln.txt" || true
n_secln=$(wc -l < "$tmpd/secln.txt" 2>/dev/null | tr -d ' ' || echo 0)
n_secln=${n_secln:-0}
if [[ "$n_secln" -eq 0 ]]; then
  bad '报告里一个小节编号（<span class="n">N</span>）都没读到——判据失效或编号写法变了'
elif [[ "$n_secln" -ne "${h2:-0}" ]]; then
  bad "报告小节编号 ${n_secln} 个 / <h2> ${h2:-0} 个——有标题没编号，或编号多于标题"
else
  secln_bad=$(awk '
    NR == 1 { if ($1 != 1) { printf "第 1 个是 %d（应当从 1 开始）", $1; exit } prev = $1; next }
    { if ($1 != prev + 1) { printf "第 %d 个是 %d，前一个是 %d", NR, $1, prev; exit } prev = $1 }
  ' "$tmpd/secln.txt")
  if [[ -n "$secln_bad" ]]; then
    bad "报告小节编号不连续：${secln_bad}——有一节被插错位置或编号被改"
  else
    ok "报告小节编号 1..${n_secln} 连续且严格递增"
  fi
fi

if [[ "$fail" -eq 0 ]]; then
  echo "✓ 文档结构完好（标题清单对齐 + HTML 配平 + 一节一标题 + 小节编号递增 + 轮次台账 + 报告编号连续）"
  exit 0
fi
echo "✗ 文档结构有损（结构确实变了就跑 --update，并在提交信息里说明原因）"
exit 1
