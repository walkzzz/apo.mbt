#!/usr/bin/env bash
# 源码指纹（T083）：让产物自己记「我是用哪一份源码打的」。
#
# 为什么需要它（D117）：G14 判「产物是否落后于源码」用的是 mtime——一个不知道内容的
# 代理指标。T082 的负向实验（改一行 → 验 → git checkout 改回来）把它触发成了
# `EVIDENCE: cond=stale-artifact`：内容与 HEAD 完全一致，产物也确实是同一份源码打的，
# 但文件被碰过、mtime 变新了。代理指标错在**方向**上：它无法区分「改了内容」与
# 「只碰了文件」。
#
# 判据换成内容：打包时对源码集合整体算一个 sha256 写进产物目录，门禁再算一次比。
# 集合与 check_desktop_runtime.sh 的 mtime 回退判据同源（dist / shell / desktop/app / core
# 下的 *.mbt 与 *.js），所以抽成一个文件、两处 source 它——不复制算法，
# 否则「打包时算的」和「门禁时算的」迟早不是同一个东西。
#
# 用法：
#   . scripts/proton/source_fingerprint.sh
#   apo_source_fingerprint .                 # → 64 位 hex
#   apo_source_file_count .                  # → 参与计算的文件数
#   apo_fingerprint_write . 输出文件           # → 写 "files= / sha256=" 两行
#   apo_fingerprint_of 输出文件                # → 只打印 sha256 值（读不到返回 1）

APO_FP_PATHS="dist shell desktop/app core"

apo_source_file_count() {
  local root="${1:-.}"
  ( cd "$root" && find $APO_FP_PATHS -type f \( -name '*.mbt' -o -name '*.js' \) 2>/dev/null | wc -l | tr -d ' ' )
}

# 指纹 = 「每个文件的内容 hash + 其相对路径」按路径排序后再总体 hash。
# 路径要进哈希：否则「a.mbt 的内容挪到 b.mbt」这种换位会被算成没变。
#
# 行尾先归一（D121）。唯一放宽的东西是 CR：`core.autocrlf=true` 的仓库里，
# 一次 `git checkout` / `git stash pop` 就会把工作区写成 CRLF——字节变了，
# `git diff` 认为没变、编译器认为没变，只有指纹认为变了。于是「用 git 恢复源码」
# 这个最常见的负向实验动作，每次都会把产物判成陈旧，逼人重打包（约 2 分钟）+
# 重跑全量门禁（约 13 分钟）——T083 刚免掉的那笔附加费，会从这里原样回来。
# **只归一 CR，其余任何字节都算变**：这里放宽的是行尾，不是「差不多就算一样」。
apo_source_fingerprint() {
  local root="${1:-.}"
  ( cd "$root" && find $APO_FP_PATHS -type f \( -name '*.mbt' -o -name '*.js' \) 2>/dev/null \
    | LC_ALL=C sort \
    | while IFS= read -r f; do
        printf '%s  %s\n' "$(tr -d '\r' < "$f" | sha256sum | cut -d' ' -f1)" "$f"
      done \
    | sha256sum | cut -d' ' -f1 )
}

apo_fingerprint_write() {
  local root="${1:-.}" out="$2"
  local sha n
  sha=$(apo_source_fingerprint "$root")
  n=$(apo_source_file_count "$root")
  {
    echo "# 产物指纹（T083）：这一版产物是用哪一份源码打的——判「陈旧」用内容，不用 mtime"
    echo "files=${n}"
    echo "sha256=${sha}"
  } > "$out"
}

# 读不到就返回非零，不返回空串冒充成功：缺字段与「值为空」必须能分开，
# 否则一个写坏的文件会让比对变成 "" = "" 而判成一致。
apo_fingerprint_of() {
  [ -f "$1" ] || return 1
  local v
  v=$(sed -n 's/^sha256=//p' "$1" | head -1)
  [ -n "$v" ] || return 1
  printf '%s\n' "$v"
}
