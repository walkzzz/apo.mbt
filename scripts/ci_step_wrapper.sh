#!/usr/bin/env bash
# 把 `ci_test_targets.sh` 包一层：日志留文件、实时透传、失败时把证据压成**一条**注解。
#
# 为什么要有这一层（T052）：macOS 的 job 反复出现「进程直接消失」——
#   #19：第一次 js 测试 257/257 全过后退出，脚本自己的 ::error:: 一句没出；
#   #24：trace 停在 `+ failed=0`，连下一条 `if` 的 trace 都不出现（job 1m42s）；
#   #28：check 四目标全过之后 2 秒退出，rc=1，日志 69 行，**仍没有 fail() 的注解**。
# 原来这套诊断内联在 workflow 的一个 step 里；一旦把 macOS 拆成多段（每段一个 step），
# 同一段逻辑要复制三份，三份必然分叉。所以规则只写一次，放在这里。
#
# 本脚本只负责「把失败翻译成证据」，不负责判定。判定在 ci_test_targets.sh 里
# （解析 Total tests、断言下限、退出码）。
#
# 用法：
#   bash scripts/ci_step_wrapper.sh                     # 等价 ci_test_targets.sh（auto）
#   bash scripts/ci_step_wrapper.sh --targets js --no-check
#
# 环境变量：
#   CI_LOG           日志文件名（默认 ci-test.log；多段时每段给不同名字，否则互相覆盖）
#   CI_TARGET_SCRIPT 被包装的脚本（默认 scripts/ci_test_targets.sh）。只在做负向取证时改它：
#                    换成一个「跑两条命令就自杀」的假脚本，就能验证 D53 那种形态下
#                    wrapper 到底能不能把「最后一条命令」变成公开可读的证据。
set -uo pipefail
cd "$(dirname "$0")/.." 2>/dev/null || true

# trace 里的中文：bash 在 LANG 未设时会把 `echo 中文` 打成 `$'\344\270\255\346\226\207'`。
# 本机实测：LANG 为空时如此；`LANG=C.UTF-8` 后 trace 正常显示中文。
# 这不让判定出错，但会把「最后一条命令是什么」变成一串八进制——而那恰恰是
# 「进程静默消失」唯一能用的证据。只在 LANG 未设时兜底，不覆盖 runner 的既有设置。
if [ -z "${LANG:-}" ] && [ -z "${LC_ALL:-}" ]; then
  export LANG=C.UTF-8
fi

LOG="${CI_LOG:-ci-test.log}"
TARGET_SCRIPT="${CI_TARGET_SCRIPT:-scripts/ci_test_targets.sh}"
START=$(date +%s)

# 用 tee 而不是纯重定向（#28 之后改的）：
#   纯 `> "$LOG"` 会把子脚本的全部输出吞进文件，GitHub 的 step 日志里只剩
#   脚本结束后的几行——「跑的时候在做什么」在这条链路上是看不到的。
#   tee 让输出一边实时进日志、一边落盘；rc 用 PIPESTATUS 取子脚本自己的，
#   避免把 tee 的退出状态当成被测脚本的（bash 3.2 也支持 PIPESTATUS）。
bash -x "$TARGET_SCRIPT" "$@" 2>&1 | tee "$LOG"
rc=${PIPESTATUS[0]}
END=$(date +%s)
LINES=$(wc -l < "$LOG" 2>/dev/null | tr -d ' ')
SECS=$((END - START))

# 每段（不论成败）都把「哪一段、多久、多少行」打成一条 notice。
# notice 不占 error 配额，正好用来回答「最后完成的是哪一段」。
if [ -n "${GITHUB_ACTIONS:-}" ]; then
  printf '::notice::step 结束 %s：rc=%s 耗时=%ss 日志=%s 行\n' \
    "${*:-auto}" "$rc" "$SECS" "${LINES:-0}"
fi

# 把换行变成 %0A、把 % 本身转义成 %25——BSD/GNU 两套 sed 语义一致，不用八进制。
one_line() {
  tr '\n' '\002' | sed 's/%/%25/g' | awk 'BEGIN { RS = "\002"; ORS = "%0A" } { print }'
}

if [ "$rc" -ne 0 ]; then
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    # 只打**一条** error 注解，把全部证据串在一起。
    # 理由：#28 的 job 上有「10 errors」——GitHub 单 job 的 error 注解上限就是 10，
    # 而当时 7 条被零碎的 trace 行占掉，真正要看的「rc=1 但没有 fail() 注解」
    # 被挤到后面。证据不该互相挤占，应该一条里按顺序排好。
    BODY=$(
      printf 'ci_test_targets.sh（%s）\n' "${*:-auto}"
      printf '退出码 %s；耗时 %ss；日志 %s 行；bash %s\n' "$rc" "$SECS" "${LINES:-0}" "$BASH_VERSION"
      printf '%s\n' '== 关键字 =='
      grep -inE 'command not found|unbound variable|syntax error|No such file|Permission denied|未捕获|✗|cann?o|Killed|Terminated|Out of memory|signal|error:' "$LOG" 2>/dev/null | head -6 || true
      printf '%s\n' '== trace 末尾 3 条 =='
      grep -E '^\+' "$LOG" 2>/dev/null | tail -3 || true
      printf '%s\n' '== 日志末尾 12 行 =='
      tail -n 12 "$LOG" 2>/dev/null || true
    )
    printf '::error::%s\n' "$(printf '%s' "$BODY" | one_line)"
  fi
  # step summary 是公开可读的第二块阵地，放长一点的尾巴（注解另有长度限制）。
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
      printf '### ci step 失败：%s\n\n' "${*:-auto}"
      printf '```\n'
      tail -n 60 "$LOG" 2>/dev/null || true
      printf '```\n\n'
    } >> "$GITHUB_STEP_SUMMARY" 2>/dev/null || true
  fi
  exit "$rc"
fi

tail -n 12 "$LOG" 2>/dev/null || true
