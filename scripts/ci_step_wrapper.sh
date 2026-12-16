#!/usr/bin/env bash
# 把 `ci_test_targets.sh` 包一层：日志留文件，失败时把「可公开读的证据」打出来。
#
# 为什么要有这一层（T052）：macOS 的 job 两次出现「进程直接消失」——
#   #19：第一次 js 测试 257/257 全过后退出，脚本自己的 ::error:: 一句没出；
#   #24：trace 停在 `+ failed=0`，连下一条 `if` 的 trace 都没出现（job 仅 1m42s）。
# 这两种都不是脚本的判定在起作用，而是**外部把进程收走了**。原来那套诊断把
# 「set +e + 日志 + annotation」内联写在 workflow 的一个 step 里，一旦要把
# macOS 拆成多段（每段一个 step），同一段逻辑就要复制三份——三份必然分叉。
# 所以规则只写一次，放在这里；workflow 三个 step 都调用它。
#
# 与本脚本的关系：它只负责「把失败翻译成证据」，不负责判定。判定在
# ci_test_targets.sh 里（解析 Total tests、断言下限、退出码）。
#
# 用法：
#   bash scripts/ci_step_wrapper.sh                     # 等价 ci_test_targets.sh（auto）
#   bash scripts/ci_step_wrapper.sh --targets js --no-check
#
# 环境变量：
#   CI_LOG          日志文件名（默认 ci-test.log；多段时每段给不同名字，否则互相覆盖）
#   CI_TARGET_SCRIPT 被包装的脚本（默认 scripts/ci_test_targets.sh）。只在做负向取证时改它：
#                    换成一个「跑两条命令就自杀」的假脚本，就能验证 D53 那种形态下
#                    wrapper 到底能不能把「最后一条命令」变成公开可读的证据。
set -uo pipefail
cd "$(dirname "$0")/.." 2>/dev/null || true

# trace 里的中文：bash 在 LANG 未设时会把 `echo 中文` 打成 `$'\344\270\255\346\226\207'`。
# 本机实测：LANG 为空时如此；`LANG=C.UTF-8` 后 trace 正常显示中文。
# 这不让判定出错，但会把「最后一条命令是什么」变成一串八进制——而那恰恰是
# D53（进程静默消失）唯一能用的证据。只在 LANG 未设时兜底，不覆盖 runner 的既有设置。
if [ -z "${LANG:-}" ] && [ -z "${LC_ALL:-}" ]; then
  export LANG=C.UTF-8
fi

LOG="${CI_LOG:-ci-test.log}"
TARGET_SCRIPT="${CI_TARGET_SCRIPT:-scripts/ci_test_targets.sh}"
START=$(date +%s)

bash -x "$TARGET_SCRIPT" "$@" > "$LOG" 2>&1
rc=$?
END=$(date +%s)
LINES=$(wc -l < "$LOG" 2>/dev/null | tr -d ' ')
SECS=$((END - START))

# 每段（不论成败）都把「哪一段、多久、多少行」打成公开可读的一条。
# 这条的价值只在进程被杀时才显出来：那时它是「最后完成的是哪一段」的唯一答案。
if [ -n "${GITHUB_ACTIONS:-}" ]; then
  printf '::notice::step 结束 %s：rc=%s 耗时=%ss 日志=%s 行\n' \
    "${*:-auto}" "$rc" "$SECS" "${LINES:-0}"
fi

if [ "$rc" -ne 0 ]; then
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    printf '::error::ci_test_targets.sh（%s）退出码 %s；耗时 %ss；日志 %s 行；bash %s\n' \
      "${*:-auto}" "$rc" "$SECS" "${LINES:-0}" "${BASH_VERSION}"
    # trace 的最后几条命令行 = 「进程消失前最后在做的事」。
    # 这是 #24 里唯一没被拿出来用的证据：trace 停在 `+ failed=0`，说明下一条
    # 语句还没开始；把最后 3 条 `+` 行打出来，就能从「某处」缩到「这一条之后」。
    grep -E '^\+' "$LOG" 2>/dev/null | tail -3 | while IFS= read -r line; do
      printf '::error::trace 末尾 %s\n' "$(printf '%s' "$line" | sed 's/%/%25/g')"
    done
    grep -inE 'command not found|unbound variable|syntax error|No such file|Permission denied|未捕获|✗|cann?o|Killed|Terminated|Out of memory|signal' "$LOG" \
      | head -6 | while IFS= read -r line; do
          printf '::error::%s\n' "$(printf '%s' "$line" | sed 's/%/%25/g')"
        done
    tail -n 8 "$LOG" | while IFS= read -r line; do
      printf '::error::%s\n' "$(printf '%s' "$line" | sed 's/%/%25/g')"
    done
  fi
  tail -n 20 "$LOG" 2>/dev/null || true
  exit "$rc"
fi

tail -n 12 "$LOG" 2>/dev/null || true
