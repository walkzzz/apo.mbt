#!/usr/bin/env bash
# G12：多字节字符紧邻变量展开的写法检查。
#
# 为什么要有这条门禁（第三十四轮）：macOS 的 job 从 #19 起就一直「静默消失」——
# js 257/257 全过之后直接退出，脚本自己的 ::error:: 一句不出，ERR trap 也不触发。
# D51 归因到 `set -e`、「进程被杀」，都被后续证据推翻。#28/#29 终于拿到原文：
#
#     scripts/ci_test_targets.sh: line 308: TARGETS: unbound variable
#
# 而 line 308 是 `step "测试（${TARGETS}；…）"`。也就是说：**bash 3.2 在多字节字符
# 紧邻 `$var` 时，会把多字节字符的首字节并入变量名**，于是 `$TARGETS` 被当成
# `TARGETS<某字节>`，`set -u` 下报 unbound variable 并立刻退出（退出码 1，
# 不经过任何显式判定）。Linux/Windows 的 bash 5 没有这个行为，所以缺陷只在 macOS 暴露。
#
# 更狠的是它伪装成「进程被杀」：语句是自己退出的，rc=1，没有信号，也没有栈。
# 这类缺陷的共同点是**只在另一个 bash 版本上出现**，所以必须在机器无关的层面拦住它。
#
# 判定：`$var`、`$1`、`$*` 等展开形式后面紧跟非 ASCII 字节，且没有用 `${...}` 界定 → 报错。
# 正确写法：`"${var}；…"`，花括号让变量名边界明确，任何 bash 版本都不会读串。
#
# 用法：
#   bash scripts/check_multibyte_var.sh            # 检查 scripts/*.sh
#   bash scripts/check_multibyte_var.sh <dir>...   # 只检查指定目录（负向取证用）
set -uo pipefail
cd "$(dirname "$0")/.." 2>/dev/null || true

# 只接受 python3。**不要回退到 python**：macOS runner 上的 `python` 是 Python 2.7，
# stdout 编码为 ASCII，脚本里任何一个中文 print 都会抛 `codecs.charmap_encode` 并退出 1；
# #34 的 macOS job 就是这么红的——一道防「静默退出」的门禁，自己静默退出了。
# 判断版本而不是只看有没有 `python`，是因为「有 python」和「能用 python 处理 UTF-8」
# 在 macOS 上是两件不同的事。
PY=""
if command -v python3 >/dev/null 2>&1; then
  PY=python3
elif command -v python >/dev/null 2>&1; then
  if [ "$(python -c 'import sys; sys.stdout.write(str(sys.version_info[0]))' 2>/dev/null)" = "3" ]; then
    PY=python
  fi
fi
if [ -z "$PY" ]; then
  echo "跳过：没有 python3（只有 Python 2.x 或都没有）。"
  echo "  理由：Python 2 的 stdout 是 ASCII，打印中文会抛 codecs.charmap_encode，"
  echo "  跑起来只会红在「门禁自己」上，不会给出任何有效结论。"
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    printf '::notice::G12 跳过：没有 python3（Python 2 不能用于本检查）\n'
  fi
  exit 0
fi

OUT=$("$PY" - "$@" <<'PY' 2>&1
import pathlib
import re
import sys
import traceback

try:
    # `$name` / `$1` / `$*` … 后面紧跟非 ASCII 字节，且没有 `{}` 界定。
    PAT = re.compile(r"\$(\{[^}]*\}|[A-Za-z_][A-Za-z0-9_]*|[0-9@*#?$!])([^\x00-\x7f])")

    roots = sys.argv[1:] or ["scripts"]
    bad = []
    for root in roots:
        for p in sorted(pathlib.Path(root).rglob("*.sh")):
            text = p.read_text(encoding="utf-8", errors="replace")
            for i, line in enumerate(text.splitlines(), 1):
                if line.lstrip().startswith("#"):
                    continue
                for m in PAT.finditer(line):
                    if m.group(1).startswith("{"):
                        continue
                    bad.append(f"{p}:{i}: {m.group(0)!r}  ← 多字节字符紧邻变量展开，改用 ${{}} 界定")

    if bad:
        print("✗ 发现多字节字符紧邻变量展开（bash 3.2 会读串变量名，set -u 下直接退出）：")
        for b in bad:
            print("  " + b)
        print("")
        print("  写法：`" + "$" + "total（`  →  错误；  `${total}（`  →  正确")
        print("  这条缺陷在 Linux/Windows 的 bash 5 上不会出现，只有 macOS 的 bash 3.2 暴露。")
        raise SystemExit(1)

    print(f"✓ 多字节字符紧邻变量展开：0 处（检查了 {', '.join(roots)}）")
except SystemExit:
    raise
except BaseException:  # noqa: BLE001
    # 检查脚本自己出错也必须看得见：否则「静默 exit 1」会重演它正在防的那种失败。
    print("✗ 检查脚本自身异常：")
    traceback.print_exc()
    raise SystemExit(1)
PY
)
rc=$?
printf '%s\n' "$OUT"
if [ "$rc" -ne 0 ] && [ -n "${GITHUB_ACTIONS:-}" ]; then
  printf '::error::%s\n' "$(printf '%s' "$OUT" | tail -n 3 | tr '\n' ' ' | cut -c1-1500)"
fi
exit "$rc"
