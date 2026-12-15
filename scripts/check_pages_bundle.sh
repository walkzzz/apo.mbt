#!/usr/bin/env bash
# T027 Pages 产物体检：确认 dist/ 不是「空壳」（页面能开、引擎跑不起来）。
#
# 为什么单独成脚本：CI 与本地必须用同一份断言。写在 workflow 里的 shell 片段
# 本地跑不到，久而久之就会漂成两套标准。
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "✗ $1" >&2; exit 1; }

test -f dist/index.html || fail "缺少 dist/index.html（先跑 scripts/build_web.sh）"
test -f dist/main.js || fail "缺少 dist/main.js（先跑 scripts/build_web.sh）"

# 页面必须引用产物、且走 ES module（否则浏览器拦 file:// 之外的相对加载）
grep -q 'src="./main.js"' dist/index.html || fail "index.html 未引用 ./main.js"

# 宿端 JS 胶水：IndexedDB 持久化、同步 XHR、样式注入，缺一个引擎就跑不起来
grep -q "indexedDB" dist/main.js || fail "main.js 缺少 IndexedDB 胶水"
grep -q "XMLHttpRequest" dist/main.js || fail "main.js 缺少同步 XHR 胶水"
grep -q "apo-style" dist/main.js || fail "main.js 缺少样式注入（app_css）"

# 体积下限：整包（引擎 + 前端 + 胶水）不应低于 200KB
SIZE=$(wc -c < dist/main.js | tr -d ' ')
[ "$SIZE" -gt 200000 ] || fail "main.js 仅 ${SIZE} bytes，疑似未打入引擎"

echo "✓ Pages 产物完整：dist/index.html + dist/main.js（${SIZE} bytes，含 IndexedDB / XHR / 样式胶水）"
