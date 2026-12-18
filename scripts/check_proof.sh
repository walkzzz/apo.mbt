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

if [[ "$MODE" == "selftest" ]]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  mkdir -p "$tmp/core/task" "$tmp/proof/Apo"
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
  cat > "$tmp/proof/Apo/Status.lean" <<'LN'
def next : Status → List Status
  | INIT => [PLANNING, ABORTED]
  | COMPLETED => [AUDIT_PERSIST]
  | ABORTED => []
  | AUDIT_PERSIST => []
LN
  probe() { APO_PROOF_ROOT="$tmp" APO_PROOF_EXPECT=4 bash "$0" --parity-only > /dev/null 2>&1; }

  # 一：两边一致 → 不报错
  if probe; then echo "  ✓ 一致时不报错"; else echo "  ✗ 一致时报错"; exit 1; fi

  # 二：代码侧多一条出边 → 必须红
  sed -i 's/COMPLETED => \[@types.TaskStatus::AUDIT_PERSIST\]/COMPLETED => [@types.TaskStatus::AUDIT_PERSIST, @types.TaskStatus::ABORTED]/' \
    "$tmp/core/task/task.mbt"
  if probe; then echo "  ✗ 代码侧多一条出边却通过"; exit 1; else echo "  ✓ 代码侧多一条出边会红"; fi
  sed -i 's/COMPLETED => \[@types.TaskStatus::AUDIT_PERSIST, @types.TaskStatus::ABORTED\]/COMPLETED => [@types.TaskStatus::AUDIT_PERSIST]/' \
    "$tmp/core/task/task.mbt"

  # 三：模型侧多一条出边 → 必须红
  sed -i 's/| ABORTED => \[\]/| ABORTED => [WORKING]/' "$tmp/proof/Apo/Status.lean"
  if probe; then echo "  ✗ 模型侧多一条出边却通过"; exit 1; else echo "  ✓ 模型侧多一条出边会红"; fi
  sed -i 's/| ABORTED => \[WORKING\]/| ABORTED => []/' "$tmp/proof/Apo/Status.lean"

  # 四：模型侧少一个状态 → 必须红（新增状态忘了抄是更常见的漂移）
  sed -i '/| AUDIT_PERSIST => \[\]/d' "$tmp/proof/Apo/Status.lean"
  if probe; then echo "  ✗ 模型侧少一个状态却通过"; exit 1; else echo "  ✓ 模型侧少一个状态会红"; fi
  printf '%s\n' '  | AUDIT_PERSIST => []' >> "$tmp/proof/Apo/Status.lean"

  # 五：出边条数不变、指向变了 → 必须红（只数条数的门禁会在这里放行）
  sed -i 's/| COMPLETED => \[AUDIT_PERSIST\]/| COMPLETED => [ABORTED]/' "$tmp/proof/Apo/Status.lean"
  if probe; then echo "  ✗ 同数异向却通过（只比条数的门禁会在这里放行）"; exit 1; else echo "  ✓ 同数异向会红"; fi
  exit 0
fi

MOON="$ROOT/core/task/task.mbt"
LEAN="$ROOT/proof/Apo/Status.lean"
for f in "$MOON" "$LEAN"; do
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

mb_n=$(printf '%s\n' "$mb" | grep -c . || true)
ln_n=$(printf '%s\n' "$ln_" | grep -c . || true)
if [[ "$mb_n" -ne "$EXPECT" ]]; then
  bad "代码侧解析到 $mb_n 条状态出边（应为 ${EXPECT}）：解析器或表结构变了（新增状态要先改 EXPECT 与 proof/README.md）"
fi
if [[ "$ln_n" -ne "$EXPECT" ]]; then
  bad "模型侧解析到 $ln_n 条状态出边（应为 ${EXPECT}）：proof/Apo/Status.lean 的 next 与代码不同步"
fi

diffout=$(diff <(printf '%s\n' "$mb") <(printf '%s\n' "$ln_") || true)
if [[ -z "$diffout" ]]; then
  ok "$EXPECT 态出边逐条一致（含指向，不只是条数）"
else
  bad "状态出边不一致（< 代码 / > 模型）："
  printf '%s\n' "$diffout" | sed 's/^/      /'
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
