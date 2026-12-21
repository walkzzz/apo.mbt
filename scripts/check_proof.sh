#!/usr/bin/env bash
# G18（T077）：形式化模型与代码的对表 + Lean 证明必须能编过。
#
# 为什么需要它：`proof/` 里的 Lean 证明是对**模型**的证明，模型是
# `core/task/task.mbt` 那张十三态表的抄本。抄本会漂：有人加了一个状态、
# 改了某条出边，Lean 那边一动不动，`lake build` 依旧全绿——于是「已形式化证明」
# 这句话就变成了假话。这个门禁做两件机器能做的事：
#   1) **逐条比对每态的出边集合**（不是只比条数：把 WORKING 的出边从 CONVERGED
#      换成 AGGREGATE，条数一样、语义全变，只数个数会放过它）；
#   2) 若能找到 lake，就把证明编一遍，编不过就红。
# 它做不到的事要写在脸上：它证明不了「Lean 模型 ≡ MoonBit 语义」，
# 那一条靠 proof/README.md 的人工对照表，属于显式公理 A3。
#
# 用法：bash scripts/check_proof.sh [--parity-only|--strict|--selftest]
#   --parity-only  只做对表，不调 lake（自检与无 Lean 环境用）
#   --strict       找不到 lake 也算失败（CI / 想强制时用）
#   默认           对表 + lake build；找不到 lake 时打印 SKIP 但不红
#
# 环境变量：APO_PROOF_ROOT（树根，自检用）、APO_PROOF_EXPECT（状态数，默认 13）

set -uo pipefail

ROOT=${APO_PROOF_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}
MODE=full
for arg in "$@"; do
  case "$arg" in
    --selftest) MODE=selftest ;;
    --parity-only) MODE=parity ;;
    --strict) MODE=strict ;;
    *) echo "未知参数：$arg"; exit 2 ;;
  esac
done

# 逗号列表排序：只比集合，不比书写顺序（顺序没有语义，为它红只是噪音）
AWK_SORT='
function sortcsv(s,  n, a, i, j, t, out) {
  if (s == "") return ""
  n = split(s, a, ",")
  for (i = 1; i <= n; i++)
    for (j = i + 1; j <= n; j++)
      if (a[j] < a[i]) { t = a[i]; a[i] = a[j]; a[j] = t }
  out = a[1]
  for (i = 2; i <= n; i++) out = out "," a[i]
  return out
}'

# ---- 解析：MoonBit 侧的 legal_transitions（输出 STATE:T1,T2） ----
# 只在函数体内扫，不做全文扫描：全文里 TaskStatus:: 出现的地方不止一处，
# 扫全文会得到一个「差不多对」的数字——凑巧对上的读数是这里最怕的东西。
moonbit_counts() {
  awk "$AWK_SORT"'
    function collect(line,  rest, nm, out) {
      rest = line; out = ""
      while (match(rest, /TaskStatus::[A-Z_]+/)) {
        nm = substr(rest, RSTART + 12, RLENGTH - 12)
        out = (out == "" ? nm : out "," nm)
        rest = substr(rest, RSTART + RLENGTH)
      }
      return out
    }
    /pub fn legal_transitions/ { inb = 1; next }
    inb && /^}/ { inb = 0 }
    inb && match($0, /^[[:space:]]*[A-Z_]+[[:space:]]*=>/) {
      if (cur != "") printf "%s:%s\n", cur, sortcsv(tgts)
      s = substr($0, RSTART, RLENGTH)
      gsub(/[[:space:]=>]/, "", s)
      cur = s
      tgts = collect($0)
      next
    }
    inb && cur != "" {
      extra = collect($0)
      if (extra != "") tgts = (tgts == "" ? extra : tgts "," extra)
    }
    END { if (cur != "") printf "%s:%s\n", cur, sortcsv(tgts) }
  ' "$1"
}

# ---- 解析：Lean 侧的 next（输出 STATE:T1,T2） ----
lean_counts() {
  awk "$AWK_SORT"'
    /^def next / { inb = 1; next }
    inb && /^[[:space:]]*\| / {
      line = $0
      match(line, /\| [A-Z_]+/)
      st = substr(line, RSTART + 2, RLENGTH - 2)
      b = index(line, "["); e = index(line, "]")
      inner = (b > 0 && e > b) ? substr(line, b + 1, e - b - 1) : ""
      gsub(/[[:space:]]/, "", inner)
      printf "%s:%s\n", st, sortcsv(inner)
      next
    }
    inb && $0 !~ /^[[:space:]]*\| / && NF > 0 { inb = 0 }
  ' "$1"
}

# ---- 解析：终态集合（T078。D106 就出在这里：两边集合不同） ----
moonbit_terminal() {
  awk '
    /^fn is_terminal/ { inb = 1; next }
    inb && /=> true/ {
      line = $0
      sub(/=>.*/, "", line)
      n = split(line, a, "|")
      for (i = 1; i <= n; i++) {
        s = a[i]; gsub(/[[:space:]]/, "", s)
        if (s != "") print s
      }
      next
    }
    inb && /^}/ { inb = 0 }
  ' "$1"
}

lean_terminal() {
  awk '
    /^def isTerminal / { inb = 1; next }
    inb && /^[[:space:]]*\| [A-Z_]+ => true/ {
      match($0, /\| [A-Z_]+/)
      print substr($0, RSTART + 2, RLENGTH - 2)
      next
    }
    inb && $0 !~ /^[[:space:]]*\| / && NF > 0 { inb = 0 }
  ' "$1"
}

# ---- 解析：spec 侧的过渡表（T085。D122 就出在这里：三份抄本缺了第三份） ----
# spec.md 的「FR-013 附」那张表是给人读的 markdown 表，解析规则要跟着人怎么写：
# 起始锚是那一行 `#### FR-013 附`，行内以 `|` 分列，左侧是「从状态」，右侧是用
# 反引号包起来的构造子。表头（从状态）与分隔行（---）要跳过。
# 「（无出边，终态）」右侧没有构造子，解析出空集——正好与代码侧 `ABORTED:` 同形，
# 不需要为「终态」写特例。
spec_counts() {
  awk "$AWK_SORT"'
    function collect(s,  rest, nm, out) {
      rest = s; out = ""
      while (match(rest, /`[A-Z_]+`/)) {
        nm = substr(rest, RSTART + 1, RLENGTH - 2)
        out = (out == "" ? nm : out "," nm)
        rest = substr(rest, RSTART + RLENGTH)
      }
      return out
    }
    /^#### FR-013 附/ { inb = 1; next }
    inb && /^\|/ {
      n = split($0, a, "|")
      if (n < 3) next
      from = a[2]
      gsub(/[`[:space:]]/, "", from)
      if (from == "" || from == "从状态" || from ~ /^-+$/) next
      printf "%s:%s\n", from, sortcsv(collect(a[3]))
      next
    }
    # 退出条件是「遇到下一个标题」，不是「遇到第一个非表格行」——锚与表之间允许写说明
    # （这张表下面就有两段），把「非表格行」当结束会让人一加注释门禁就瞎（实测踩过：
    # 真实 spec 里解析到 0 条，而自检的临时表里没有说明文字，所以自检绿、正跑红）。
    inb && /^#/ { inb = 0 }
  ' "$1"
}

# ---- 死状态：状态表里有、但生产代码里没人写入的状态 ----
# 「写入」= 出现在 advance_push( / transition( 的实参里。状态表给了边，没人走那条边，
# 这个状态在运行时就是死的；模型那边的 `Reachable` 却会说它可达（T077 边界③的实证）。
dead_states() {
  universe=$(moonbit_counts "$1" | cut -d: -f1 | grep -v '^INIT$' | sort -u)
  written=$(grep -rhA3 --include='*.mbt' --exclude='*_test.mbt' -e 'advance_push(' \
    "$2" 2>/dev/null | grep -oE 'TaskStatus::[A-Z_]+' | sed 's/.*:://' | sort -u)
  comm -23 <(printf '%s\n' "$universe") <(printf '%s\n' "$written")
}

if [[ "$MODE" == "selftest" ]]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  mkdir -p "$tmp/core/task" "$tmp/core/engine" "$tmp/proof/Apo" "$tmp/spec/apo-orchestrator"

  # 基线只在一处定义，每条用例开始前都从这里重置（D120）。
  #
  # 为什么是「重置」而不是「改完再改回来」：第④条曾用一个 `>>` 把删掉的那行补到
  # 文件**末尾**（也就是 isTerminal 之后），于是 next 里再没有 AUDIT_PERSIST——
  # 从那往后每条负向用例都跑在一棵坏树上：它们确实红了，但红的原因是「模型比代码
  # 少一条出边」，不是它们各自想测的那条规则。那些 ✓ 读起来像五条证据，其实只有一条。
  # 负向用例必须从已知正确的起点出发，否则「红」不能归因到被测规则上。
  reset_tree() {
    cat > "$tmp/core/task/task.mbt" <<'MB'
pub fn legal_transitions(from : @types.TaskStatus) -> Array[@types.TaskStatus] {
  match from {
    INIT => [@types.TaskStatus::PLANNING, @types.TaskStatus::ABORTED]
    COMPLETED => [@types.TaskStatus::AUDIT_PERSIST]
    ABORTED => []
    AUDIT_PERSIST => []
  }
}
MB
    cat > "$tmp/core/engine/commands_query.mbt" <<'QB'
fn is_terminal(status : @types.TaskStatus) -> Bool {
  match status {
    COMPLETED | ABORTED | AUDIT_PERSIST => true
    _ => false
  }
}
QB
    cat > "$tmp/core/engine/execution.mbt" <<'EX'
fn demo(self : Engine) -> Unit {
  self.advance_push(events, id, @types.TaskStatus::COMPLETED)
  self.advance_push(events, id, @types.TaskStatus::ABORTED)
  self.advance_push(events, id, @types.TaskStatus::AUDIT_PERSIST)
}
EX
    cat > "$tmp/proof/Apo/Status.lean" <<'LN'
def next : Status → List Status
  | INIT => [PLANNING, ABORTED]
  | COMPLETED => [AUDIT_PERSIST]
  | ABORTED => []
  | AUDIT_PERSIST => []

def isTerminal : Status → Bool
  | COMPLETED => true
  | ABORTED => true
  | AUDIT_PERSIST => true
  | _ => false
LN
    cat > "$tmp/spec/apo-orchestrator/spec.md" <<'SP'
#### FR-013 附：状态过渡表（测试用最小表）

| 从状态 | 合法目标状态 |
| --- | --- |
| `INIT` | `PLANNING`, `ABORTED` |
| `COMPLETED` | `AUDIT_PERSIST` |
| `ABORTED` | （无出边，终态） |
| `AUDIT_PERSIST` | （无出边，终态） |
SP
  }

  # 自检里白名单置空：临时树只有 4 态，写全了就不该有死状态
  probe() {
    APO_PROOF_ROOT="$tmp" APO_PROOF_EXPECT=4 APO_PROOF_KNOWN_DEAD="" \
      bash "$0" --parity-only > /dev/null 2>&1
  }
  probe_dead() {
    APO_PROOF_ROOT="$tmp" APO_PROOF_EXPECT=4 APO_PROOF_KNOWN_DEAD="$1" \
      bash "$0" --parity-only > /dev/null 2>&1
  }

  # 一：两边一致 → 不报错
  reset_tree
  if probe; then echo "  ✓ 一致时不报错"; else echo "  ✗ 一致时报错"; exit 1; fi

  # 二：代码侧多一条出边 → 必须红
  reset_tree
  sed -i 's/COMPLETED => \[@types.TaskStatus::AUDIT_PERSIST\]/COMPLETED => [@types.TaskStatus::AUDIT_PERSIST, @types.TaskStatus::ABORTED]/' \
    "$tmp/core/task/task.mbt"
  if probe; then echo "  ✗ 代码侧多一条出边却通过"; exit 1; else echo "  ✓ 代码侧多一条出边会红"; fi

  # 三：模型侧多一条出边 → 必须红
  reset_tree
  sed -i 's/| ABORTED => \[\]/| ABORTED => [WORKING]/' "$tmp/proof/Apo/Status.lean"
  if probe; then echo "  ✗ 模型侧多一条出边却通过"; exit 1; else echo "  ✓ 模型侧多一条出边会红"; fi

  # 四：模型侧少一个状态 → 必须红（新增状态忘了抄是更常见的漂移）
  reset_tree
  sed -i '/^  | AUDIT_PERSIST => \[\]$/d' "$tmp/proof/Apo/Status.lean"
  if probe; then echo "  ✗ 模型侧少一个状态却通过"; exit 1; else echo "  ✓ 模型侧少一个状态会红"; fi

  # 五：出边条数不变、指向变了 → 必须红（只数条数的门禁会在这里放行）
  reset_tree
  sed -i 's/^  | COMPLETED => \[AUDIT_PERSIST\]$/  | COMPLETED => [ABORTED]/' "$tmp/proof/Apo/Status.lean"
  if probe; then echo "  ✗ 同数异向却通过（只比条数的门禁会在这里放行）"; exit 1; else echo "  ✓ 同数异向会红"; fi

  # 六：模型侧终态集合少一项 → 必须红（T078 新增：D106 就是「两边终态集合不同」）
  reset_tree
  sed -i 's/^  | COMPLETED => true$/  | COMPLETED => false/' "$tmp/proof/Apo/Status.lean"
  if probe; then echo "  ✗ 模型侧终态集合漂了却通过"; exit 1; else echo "  ✓ 模型侧终态集合漂移会红"; fi

  # 七：代码侧终态集合少一项 → 必须红
  reset_tree
  sed -i 's/^    COMPLETED | ABORTED | AUDIT_PERSIST => true$/    COMPLETED | ABORTED => true/' \
    "$tmp/core/engine/commands_query.mbt"
  if probe; then echo "  ✗ 代码侧终态集合漂了却通过"; exit 1; else echo "  ✓ 代码侧终态集合漂移会红"; fi

  # 八：某个状态不再被任何 advance_push 写入（死状态）→ 必须红
  reset_tree
  sed -i 's/@types.TaskStatus::AUDIT_PERSIST)$/@types.TaskStatus::ABORTED)/' "$tmp/core/engine/execution.mbt"
  if probe; then echo "  ✗ 出现没人写入的死状态却通过"; exit 1; else echo "  ✓ 新出现的死状态会红"; fi

  # 九：八里那棵树 + 补回缺失的写入 → 必须绿。
  # 这一条是八的对照组：它证明八的红来自「没人写入 AUDIT_PERSIST」，而不是这棵树
  # 本来就坏（D120 之后加，因为没有对照组时，负向用例的红不构成证据）。
  reset_tree
  cat > "$tmp/core/engine/execution.mbt" <<'EX'
fn demo(self : Engine) -> Unit {
  self.advance_push(events, id, @types.TaskStatus::PLANNING)
  self.advance_push(events, id, @types.TaskStatus::COMPLETED)
  self.advance_push(events, id, @types.TaskStatus::ABORTED)
  self.advance_push(events, id, @types.TaskStatus::AUDIT_PERSIST)
}
EX
  if probe; then echo "  ✓ 补回写入后（无死状态）为绿"; else
    echo "  ✗ 无死状态的树却报错（八的红无法归因到缺写入）"; exit 1
  fi

  # 十：登记的死状态「复活」（有人把它接上线了）→ 必须红（T084/D119）
  # 树与九完全相同，唯一差别是白名单里点了名：若这一条不红，白名单就是一具尸体。
  if probe_dead "AUDIT_PERSIST"; then
    echo "  ✗ 登记的死状态已被写入，门禁却仍绿（账烂了没人发现）"; exit 1
  else
    echo "  ✓ 登记的死状态复活会红"
  fi

  # 十一：spec 侧多一条边 → 必须红（T085：规范也是抄本，也得对表）
  reset_tree
  sed -i 's/^| `ABORTED` | （无出边，终态） |$/| `ABORTED` | `WORKING` |/' "$tmp/spec/apo-orchestrator/spec.md"
  if probe; then echo "  ✗ spec 侧多一条边却通过（规范没人对表）"; exit 1; else echo "  ✓ spec 侧多一条出边会红"; fi

  # 十二：spec 侧少一态 → 必须红（改状态表忘了改规范，比多写一条更常见）
  reset_tree
  sed -i '/^| `AUDIT_PERSIST` | （无出边，终态） |$/d' "$tmp/spec/apo-orchestrator/spec.md"
  if probe; then echo "  ✗ spec 侧少一个状态却通过"; exit 1; else echo "  ✓ spec 侧少一个状态会红"; fi
  exit 0
fi

MOON="$ROOT/core/task/task.mbt"
LEAN="$ROOT/proof/Apo/Status.lean"
QUERY="$ROOT/core/engine/commands_query.mbt"
SPEC="$ROOT/spec/apo-orchestrator/spec.md"
for f in "$MOON" "$LEAN" "$QUERY" "$SPEC"; do
  if [[ ! -f "$f" ]]; then
    echo "✗ 缺少文件：$f"
    exit 1
  fi
done

EXPECT=${APO_PROOF_EXPECT:-13}

fail=0
ok() { echo "  ✓ $1"; }
bad() { echo "  ✗ $1"; fail=1; }

mb=$(moonbit_counts "$MOON" | sort)
ln_=$(lean_counts "$LEAN" | sort)
sp=$(spec_counts "$SPEC" | sort)

mb_n=$(printf '%s\n' "$mb" | grep -c . || true)
ln_n=$(printf '%s\n' "$ln_" | grep -c . || true)
sp_n=$(printf '%s\n' "$sp" | grep -c . || true)
if [[ "$mb_n" -ne "$EXPECT" ]]; then
  bad "代码侧解析到 $mb_n 条状态出边（应为 ${EXPECT}）：解析器或表结构变了（新增状态要先改 EXPECT 与 proof/README.md）"
fi
if [[ "$ln_n" -ne "$EXPECT" ]]; then
  bad "模型侧解析到 $ln_n 条状态出边（应为 ${EXPECT}）：proof/Apo/Status.lean 的 next 与代码不同步"
fi
if [[ "$sp_n" -ne "$EXPECT" ]]; then
  bad "spec 侧解析到 $sp_n 条状态出边（应为 ${EXPECT}）：spec.md 的「FR-013 附」表与代码不同步（或那张表的格式被改动，解析器认不出）"
fi

diffout=$(diff <(printf '%s\n' "$mb") <(printf '%s\n' "$ln_") || true)
if [[ -z "$diffout" ]]; then
  ok "$EXPECT 态出边逐条一致（含指向，不只是条数）"
else
  bad "状态出边不一致（< 代码 / > 模型）："
  printf '%s\n' "$diffout" | sed 's/^/      /'
fi

# ---- 规范侧对表（T085）----
# 为什么要有这一组：G18 从 T077 起守的是「代码 ↔ Lean」，两边都是抄本，抄的是同一份
# 东西——**规范从没参与过**。FR-013 说「覆盖十三态及全部合法迁移」，但「全部」在规范里
# 没有穷举，于是这句话没有可核对的内容：改一条边，规范一动不动也完全说得过去。
# 这一组把规范拉进环里：spec / 代码 / Lean 三方逐条比，任何一方单独改都会红。
specdiff=$(diff <(printf '%s\n' "$sp") <(printf '%s\n' "$mb") || true)
if [[ -z "$specdiff" ]]; then
  ok "规范过渡表与代码逐条一致（$EXPECT 态，spec.md ←→ task.mbt）"
else
  bad "规范过渡表与代码不一致（< spec / > 代码）：改状态表就要改 spec.md 的「FR-013 附」，反之亦然"
  printf '%s\n' "$specdiff" | sed 's/^/      /'
fi

# ---- 终态集合对表（T078）----
# 为什么单独一组：D106 就是从这儿冒出来的——`is_terminal` 说 COMPLETED 是终态，
# 状态表说它还有一条出边。上一轮 G18 只守状态表，这一条完全看不见。
mb_t=$(moonbit_terminal "$QUERY" | sort)
ln_t=$(lean_terminal "$LEAN" | sort)
if [[ -z "$mb_t" ]]; then
  bad "解析不到代码侧的 is_terminal（commands_query.mbt 结构变了？）"
elif [[ -z "$ln_t" ]]; then
  bad "解析不到模型侧的 isTerminal（proof/Apo/Status.lean）"
else
  tdiff=$(diff <(printf '%s\n' "$mb_t") <(printf '%s\n' "$ln_t") || true)
  if [[ -z "$tdiff" ]]; then
    ok "终态集合一致：$(printf '%s' "$mb_t" | tr '\n' ' ')"
  else
    bad "终态集合不一致（< 代码 / > 模型）："
    printf '%s\n' "$tdiff" | sed 's/^/      /'
  fi
fi

# ---- 死状态：表里有、代码里没人写入 ----
# 白名单用 `-`（不是 `:-`）：允许显式设成空，自检就靠这一点。
KNOWN_DEAD=${APO_PROOF_KNOWN_DEAD-AUDIT_PERSIST}
dead=$(dead_states "$MOON" "$ROOT/core" | grep . || true)
if [[ -z "$dead" ]]; then
  ok "死状态扫描：每个状态都有写入点"
else
  new_dead=$(comm -23 <(printf '%s\n' "$dead" | sort) \
    <(printf '%s\n' "$KNOWN_DEAD" | tr ',' '\n' | grep . | sort) || true)
  if [[ -z "$new_dead" ]]; then
    dead_list=$(printf '%s\n' "$dead" | paste -sd, -)
    ok "死状态扫描：$dead_list 从未被写入（已登记，见 D106）"
  else
    bad "出现未登记的死状态（表里给了边，代码里没人走）："
    printf '%s\n' "$new_dead" | sed 's/^/      /'
  fi
fi

# ---- 登记表反向：登记的死状态已经「复活」（T084/D119） ----
# 上面那条只管「新出现的死状态」，管不到「登记过的死状态忽然被写入」。而这个方向
# 恰恰是 D106（AUDIT_PERSIST 是未接线还是该删）会被静默关掉的方式：谁写一行
# advance_push(..., AUDIT_PERSIST)，扫描就从「AUDIT_PERSIST 从未被写入（已登记）」
# 翻成「每个状态都有写入点」——门禁变绿、登记还在说它死着，于是一个**需要规范
# 拍板**的问题被一行代码替规范做了决定，而门禁替这行代码签了字。
# T081 给 G19 定过这条规矩的后半句（登记了但差异消失 → 也红），这里把同一半补上：
# 一张登记表只守一个方向，等于把「腐烂」留给下一次安静的上线。
if [[ -n "$KNOWN_DEAD" ]]; then
  revived=$(comm -23 \
    <(printf '%s\n' "$KNOWN_DEAD" | tr ',' '\n' | grep . | LC_ALL=C sort -u) \
    <(printf '%s\n' "$dead" | grep . | LC_ALL=C sort -u) || true)
  if [[ -n "$revived" ]]; then
    bad "登记的死状态已经被写入：$(printf '%s' "$revived" | tr '\n' ' ')"
    echo "      代码可能没错，错在账：D106 的结论（接线还是删状态）要重写，别让一行 advance_push 替规范拍板。"
  else
    ok "登记的死状态仍然没人写入：$(printf '%s' "$dead" | grep . | tr '\n' ' ')（账没烂）"
  fi
fi

# 定理条数只作读数，不设阈值：定几条是写证明的人的事，门禁不该替他定。
thm=$(grep -h '^theorem' "$ROOT"/proof/Apo/*.lean 2>/dev/null | wc -l | tr -d ' ')
ok "模型侧定理 $thm 条"

# ---- lake build ----
if [[ "$MODE" == "parity" ]]; then
  echo "  · 跳过 lake build（--parity-only）"
else
  LAKE=""
  if command -v lake > /dev/null 2>&1; then
    LAKE=$(command -v lake)
  elif [[ -x "$HOME/.elan/bin/lake.exe" ]]; then
    LAKE="$HOME/.elan/bin/lake.exe"
  elif [[ -x "$HOME/.elan/bin/lake" ]]; then
    LAKE="$HOME/.elan/bin/lake"
  fi
  BL="${APO_PROOF_BUILD_LOG:-/tmp/apo_proof_build.log}"
  if [[ -z "$LAKE" ]]; then
    if [[ "$MODE" == "strict" ]]; then
      bad "找不到 lake（--strict 要求必须编一遍证明）"
    else
      echo "  · SKIP lake build：本机没有 lake/elan（证明未编，不等于证明错了）"
    fi
  else
    if ( cd "$ROOT/proof" && "$LAKE" build ) > "$BL" 2>&1; then
      ok "lake build 通过（$(basename "$LAKE")，proof/ 一次编完）"
    else
      bad "lake build 失败（见 $BL 末尾）"
      tail -5 "$BL" | sed 's/^/      /'
    fi
  fi
fi

if [[ "$fail" -eq 0 ]]; then
  echo "✓ 模型与代码对表一致（$EXPECT 态 / $thm 条定理）"
  exit 0
fi
echo "✗ 形式化模型与代码脱节（改状态表就要改 proof/Apo/Status.lean 的 next，反之亦然）"
exit 1
