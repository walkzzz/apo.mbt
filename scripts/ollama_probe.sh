#!/usr/bin/env bash
# APO 本地 Ollama 环境探测（D9 配套，非门禁项：依赖本机服务与模型）。
#
# 用途：在把引擎接到本地模型之前，先确认三件事——
#   1) Ollama 的 OpenAI 兼容端点可达（/v1/models）
#   2) 目标模型已拉取（默认 qwen3:8b，可用 OLLAMA_MODEL 覆盖）
#   3) 按适配器真实请求体（含 reasoning_effort=none）能拿到非空 content
#
# 为什么单独有这一步：本机实测 qwen3:8b 不关思考时，全部输出落在
# message.reasoning，message.content 为空——只看 HTTP 200 会误判「接口通了」。
#
# 用法：
#   bash scripts/ollama_probe.sh                 # 默认 http://localhost:11434 + qwen3:8b
#   OLLAMA_MODEL=qwen3:0.6b bash scripts/ollama_probe.sh
#   OLLAMA_URL=http://127.0.0.1:11434 bash scripts/ollama_probe.sh
set -uo pipefail

BASE="${OLLAMA_URL:-http://localhost:11434}"
MODEL="${OLLAMA_MODEL:-qwen3:8b}"
FAIL=0

echo "▶ 1/3 端点可达：$BASE/v1/models"
MODELS="$(curl -s --max-time 8 "$BASE/v1/models" || true)"
if [ -z "$MODELS" ]; then
  echo "  ✗ 无法访问 ${BASE}（Ollama 未启动？）"
  exit 2
fi
echo "  ✓ 端点响应正常"

echo "▶ 2/3 模型已就绪：$MODEL"
if printf '%s' "$MODELS" | grep -q "\"$MODEL\""; then
  echo "  ✓ 已找到 $MODEL"
else
  echo "  ✗ 未找到 ${MODEL}（可 ollama pull ${MODEL}，或用 OLLAMA_MODEL 指定已拉取的模型）"
  echo "    当前可用：$(printf '%s' "$MODELS" | grep -o '"id":"[^"]*"' | sed 's/"id":"//;s/"//' | paste -sd, - 2>/dev/null || true)"
  FAIL=1
fi

echo "▶ 3/3 适配器请求体（reasoning_effort=none）能拿到非空 content"
BODY=$(cat <<JSON
{"model":"$MODEL","messages":[{"role":"user","content":"只输出一个 JSON 对象：{\"ok\": true}"}],"temperature":0,"response_format":{"type":"json_object"},"reasoning_effort":"none","stream":false,"max_tokens":128}
JSON
)
RESP="$(curl -s --max-time 120 -H 'Content-Type: application/json' -d "$BODY" "$BASE/v1/chat/completions" || true)"
# content 可能含转义引号（如 {\"ok\": true}），只判「首字符不是结束引号」即视为非空
if printf '%s' "$RESP" | grep -q '"content":"[^"]'; then
  echo "  ✓ content 非空（片段：$(printf '%s' "$RESP" | grep -o '"content":".\{0,80\}' | head -n 1)）"
else
  echo "  ✗ content 为空或请求失败（看是否 thinking 模型仍在思考、token 预算是否过小）"
  printf '%s\n' "$RESP" | head -c 300
  echo
  FAIL=1
fi

if [ "$FAIL" -eq 0 ]; then
  echo "结论：本地 Ollama 可用于 APO"
  echo "  引擎配置 local_endpoint 需填完整地址：$BASE/v1/chat/completions"
  echo "  引擎配置 local_model 填：$MODEL"
else
  echo "结论：暂不可用，见上方 ✗ 项"
fi
exit "$FAIL"
