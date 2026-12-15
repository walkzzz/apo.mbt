#!/usr/bin/env bash
# T026 Web 产物打包：moon build（js/release）→ dist/（index.html + main.js）
#
# 产出 dist/ 可直接用静态服务器打开（file:// 下 ES module 会被浏览器拦截，
# 本地预览请用 `python -m http.server` 之类起一个静态服务）。
set -euo pipefail
cd "$(dirname "$0")/.."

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
