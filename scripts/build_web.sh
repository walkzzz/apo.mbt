#!/usr/bin/env bash
# T026 Web 产物打包：moon build（js/release）→ dist/（index.html + main.js）
#
# 产出 dist/ 可直接用静态服务器打开（file:// 下 ES module 会被浏览器拦截，
# 本地预览请用 `python -m http.server` 之类起一个静态服务）。
set -euo pipefail
cd "$(dirname "$0")/.."

# T048：干净检出（无 .mooncakes）时 `moon build` 不会自己解析依赖图，0.006 秒即失败：
#   Failed to resolve the module dependency graph / module was not found in the registry
# 只有 `moon update` 会真的去下载依赖；`moon check` / `moon test` 只吃本地 registry 缓存，
# 冷缓存下同样是 0.004 秒失败（已实测）。这就是「本机一切正常、CI 的 build 步骤从第 1 次
# 运行起就红」的原因：本机有 .mooncakes，runner 没有。
#
# 只在缺 .mooncakes 时跑，已解析的机器不受影响。失败时把原因说清楚——
# 不是「构建挂了」，而是「runner 到 registry 不通」，两种红不该长得一样。
if [ ! -d .mooncakes ]; then
  echo "▶ 依赖未解析（干净检出）：moon update"
  if ! moon update; then
    echo "" >&2
    echo "✗ 依赖解析失败：需要能访问 https://mooncakes.io（registry 索引）" >&2
    echo "  若本机离线，请先在有网环境执行 moon update，再带着 .mooncakes 使用本脚本。" >&2
    exit 1
  fi
fi

echo "▶ 构建 js/release"
moon build --target js --release

SRC="_build/js/release/build/cmd/main/main.js"
OUT="dist"
mkdir -p "$OUT"
cp assets/index.html "$OUT/index.html"
cp "$SRC" "$OUT/main.js"
# GitHub Pages 用 artifact 直传，不需要 Jekyll；留 .nojekyll 只为兼容
# 分支发布模式，避免以下划线开头的资源被过滤。
touch "$OUT/.nojekyll"

SIZE_JS=$(wc -c < "$OUT/main.js" | tr -d ' ')
echo "✓ dist/index.html"
echo "✓ dist/main.js (${SIZE_JS} bytes)"
echo "本地预览：python -m http.server 8787 --directory dist"
