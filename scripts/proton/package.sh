#!/usr/bin/env bash
# T028 Proton 桌面封装（FR-027 桌面半边）：Web 产物 + CEF 内嵌，零功能分叉。
#
# 用法：
#   bash scripts/proton/package.sh            # 构建 Web 产物 → 暂存到 desktop/assets → 报工具链状态
#   bash scripts/proton/package.sh --build    # 暂存后 proton_cli build（native 可执行）
#   bash scripts/proton/package.sh --release  # 暂存后 build --release + package --release（分发产物）
#
# 为什么不需要 staging 目录：`proton_cli package` 会把前端产物整目录复制到
# `Resources/dist/`，dev 下资源根是工程根目录（也有 `dist/`）。native 入口
# `desktop/app/main.mbt` 用 `@proton.asset("dist/index.html")`——两处同一相对路径，
# 因此不存在「桌面和 Pages 两份前端」。
# CI 不产桌面安装包（plan.md R7 决议）。
set -euo pipefail
cd "$(dirname "$0")/../.."

MODE="stage"
for arg in "$@"; do
  case "$arg" in
    --build) MODE="build" ;;
    --release) MODE="release" ;;
    *) echo "未知参数：${arg}（可用：--build / --release）" >&2; exit 2 ;;
  esac
done

echo "▶ 构建 Web 产物（Pages 与桌面同一份）"
bash scripts/build_web.sh

echo "▶ 校验产物完整度"
bash scripts/check_pages_bundle.sh
echo "✓ dist/index.html + dist/main.js（桌面入口直接读这一份）"

CLI=""
for cand in proton_cli proton protoneer; do
  if command -v "$cand" >/dev/null 2>&1; then CLI="$cand"; break; fi
done

if [ -z "$CLI" ]; then
  echo "⚠ 未找到 Proton 工具链。安装：moon install moonbit-community/proton_cli@0.11.5 && proton_cli setup" >&2
  [ "$MODE" = "stage" ] || exit 3
else
  echo "✓ 工具链：$("$CLI" --version 2>/dev/null || echo "$CLI")"
  if [ "$CLI" = "proton_cli" ]; then
    "$CLI" doctor 2>&1 | sed 's/^/  /' || true
  fi
fi

if [ ! -f "proton.project.json" ]; then
  echo "✗ 缺 proton.project.json：Proton 工程配置不在位。" >&2
  exit 4
fi

case "$MODE" in
  stage)
    echo "暂存完成。构建桌面可执行：bash scripts/proton/package.sh --build"
    ;;
  build)
    echo "▶ proton_cli build"
    "$CLI" build
    echo "✓ 桌面可执行已生成（_build/native/debug/build/desktop/app/app.exe）"
    ;;
  release)
    # D77：apo.exe 还在跑的时候，`package` 要 rename 旧产物目录，会 Access is denied，
    # 而那条报错埋在中段、rc=1 又容易被后面的命令覆盖——结果就是"以为打包成功，
    # 实际跑的是上一版"。判定一个探针时踩过一次，绕了很久。把话说在前面。
    # 注意：git-bash 会把 `/FI` 当路径转成 `C:/Program Files/Git/FI`，tasklist 直接报
    # "Invalid argument/option" ——所以不传过滤参数，整表 grep 进程名。
    if command -v tasklist >/dev/null 2>&1 &&
      tasklist 2>/dev/null | grep -qi '^apo\.exe'; then
      echo "✗ 有 apo.exe 正在运行：先关掉再打包（package 需要 rename desktop-dist/apo）" >&2
      echo "  PowerShell: Get-Process -Name apo | Stop-Process -Force" >&2
      exit 5
    fi
    echo "▶ proton_cli build -- --release"
    "$CLI" build -- --release
    echo "▶ proton_cli package（dry-run 计划）"
    "$CLI" package --dry-run
    echo "▶ proton_cli package --release"
    "$CLI" package --release
    echo "✓ 分发产物已生成（见 proton.project.json 的 package.output）"
    # T083：把「用哪一份源码打的」写进产物目录，供 G14 判陈旧（内容判据，取代 mtime 代理）。
    # 放在 package 之后：产物目录是这一步才确定的，写早了会写进上一版目录。
    if [ -d "desktop-dist/apo" ]; then
      # shellcheck source=/dev/null
      . scripts/proton/source_fingerprint.sh
      apo_fingerprint_write . "desktop-dist/apo/build-fingerprint.txt"
      echo "✓ 产物指纹已写入 desktop-dist/apo/build-fingerprint.txt（$(apo_fingerprint_of desktop-dist/apo/build-fingerprint.txt | cut -c1-12)…，$(apo_source_file_count .) 个源文件）"
    fi
    ;;
esac
