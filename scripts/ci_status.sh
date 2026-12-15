#!/usr/bin/env bash
# T047 远端 CI 状态核查：不依赖 gh token，用公开的 Actions 页面读结论。
#
# 为什么需要这份脚本：本地十一道门禁全绿，但「远端到底绿不绿」长期是空白——
# `gh` 的 keyring token 失效（401）、匿名 api.github.com 被拦（403），于是「远端绿」
# 既没有被证实，也没有被证伪，报告里那句「38 条全闭环」实际上只覆盖本机。
# 公共仓库的 Actions 页面是公开可读的（页面内嵌 react-app.embeddedData 的 JSON），
# 所以这件事不需要任何凭据——只需要有人真的去看。本脚本把「去看」变成一条命令。
#
# 三种退出码，刻意分开：
#   0  全部 workflow 最近一次都是 success
#   1  有 workflow 最近一次不是 success（红 / 进行中 / 已取消）
#   2  读不到（网络、仓库私有、页面结构变了）——「读不到」不是「绿」，也不是「红」
set -euo pipefail
cd "$(dirname "$0")/.." 2>/dev/null || true

LIMIT=3
REQUIRE_GREEN=0
EXPECT_SHA=""
STEPS=0
WFS=()

while [ $# -gt 0 ]; do
  case "$1" in
    --limit)
      LIMIT="${2:-3}"
      [[ "$LIMIT" =~ ^[0-9]+$ ]] || { echo "✗ --limit 需要正整数" >&2; exit 2; }
      shift 2
      ;;
    --require-green)
      REQUIRE_GREEN=1
      shift
      ;;
    --steps)
      STEPS=1
      shift
      ;;
    --expect-sha)
      EXPECT_SHA="${2:-}"
      [ -n "$EXPECT_SHA" ] || { echo "✗ --expect-sha 需要一个提交号" >&2; exit 2; }
      shift 2
      ;;
    --workflow)
      WFS+=("${2:-}")
      shift 2
      ;;
    -h | --help)
      sed -n '2,24p' "$0"
      exit 0
      ;;
    *)
      echo "✗ 未知参数：$1" >&2
      exit 2
      ;;
  esac
done

# 仓库从 origin 推，避免在这里写死一次、后来又漂移。
# 先剥掉 `.git` 再取 owner/repo：origin 是 SSH 形态（git@github.com:walkzzz/apo.mbt.git），
# 若把 `.git` 交给同一个正则去可选匹配，非贪婪那一段会把它一起吞进 repo 名（实测踩过）。
ORIGIN=$(git remote get-url origin 2>/dev/null || true)
REPO=$(printf '%s' "$ORIGIN" | sed -E 's#\.git$##' | sed -E 's#.*github\.com[:/]([^/]+/[^/]+)$#\1#')
if [ -z "$REPO" ] || [ "$REPO" = "$ORIGIN" ]; then
  echo "✗ 无法从 origin 推出 owner/repo（origin=$ORIGIN）" >&2
  exit 2
fi

# 默认把仓库里所有 workflow 都查一遍：漏查一个，就等于给它留了「反正没人看」的口子。
if [ ${#WFS[@]} -eq 0 ]; then
  while IFS= read -r f; do WFS+=("$(basename "$f")"); done \
    < <(ls -1 .github/workflows/*.yml .github/workflows/*.yaml 2>/dev/null | sort)
fi
[ ${#WFS[@]} -gt 0 ] || { echo "✗ .github/workflows 下没有 workflow" >&2; exit 2; }

command -v python3 >/dev/null 2>&1 \
  || { echo "✗ 需要 python3 解析页面内嵌 JSON" >&2; exit 2; }

REPO="$REPO" LIMIT="$LIMIT" WFS="${WFS[*]}" EXPECT_SHA="$EXPECT_SHA" STEPS="$STEPS" \
  python3 - <<'PY'
import json, os, re, sys, urllib.error, urllib.request

repo = os.environ["REPO"]
limit = int(os.environ["LIMIT"])
wfs = os.environ["WFS"].split()
expect = os.environ.get("EXPECT_SHA", "").strip()
want_steps = os.environ.get("STEPS", "0") == "1"

def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "apo-ci-status"})
    with urllib.request.urlopen(req, timeout=25) as r:
        return r.read().decode("utf-8", "replace")

def runs(wf):
    html = fetch(f"https://github.com/{repo}/actions/workflows/{wf}")
    m = re.search(r'react-app\.embeddedData[^>]*>(.*?)</script>', html, re.S)
    if not m:
        raise RuntimeError("页面里找不到 embeddedData（结构变了？）")
    data = json.loads(m.group(1))
    rows = data["payload"]["workflowRunsRoute"]["workflowRuns"]
    out = []
    for r in rows:
        # 正在跑的 run 里 state 只有 status、没有 conclusion 键——直接下标会 KeyError
        # 把整条命令打成 traceback，「读不到」就变成了一个异常而不是退出码 2。
        st = r["state"]
        out.append({
            "n": r["runNumber"],
            "id": r["id"],
            "concl": st.get("conclusion", "").replace("WORKFLOW_RUN_CONCLUSION_", "").lower(),
            "st": st.get("status", "").replace("WORKFLOW_RUN_STATUS_", "").lower(),
            "dur": r["timing"]["text"],
            "sha": r["description"]["linkText"],
            "when": r["createdAt"]["timestamp"],
        })
    return out

def failed_steps(run_id):
    # 步骤级证据同样是公开的：run 页给出 job id，job 页里每个 <check-step> 带
    # data-name / data-number / data-conclusion。日志正文需要登录（本轮试过 404），
    # 但「红在哪一步」这件事不需要——差别很大，别因为拿不到日志就放弃定位。
    out = []
    html = fetch(f"https://github.com/{repo}/actions/runs/{run_id}")
    job_ids = []
    for jid in re.findall(r"/runs/%s/job/(\d+)" % run_id, html):
        if jid not in job_ids:
            job_ids.append(jid)
    for jid in job_ids:
        jh = fetch(f"https://github.com/{repo}/actions/runs/{run_id}/job/{jid}")
        name = re.search(r'data-job-name="([^"]+)"', jh)
        label = name.group(1) if name else f"job {jid}"
        steps = re.findall(
            r'data-name="([^"]+)"[^>]*data-number="(\d+)"[^>]*data-conclusion="([^"]*)"', jh)
        fails = [(n, s, c) for (s, n, c) in [(m[0], m[1], m[2]) for m in steps] if c not in ("success", "skipped", "")]
        if fails:
            out.append((label, fails, len(steps)))
    return out

print(f"▶ 远端 CI 状态（{repo}）")
print("")
bad, unreadable, seen = [], [], []
for wf in wfs:
    try:
        rs = runs(wf)
    except (urllib.error.URLError, urllib.error.HTTPError, RuntimeError, ValueError) as e:
        unreadable.append((wf, str(e)))
        print(f"  ? {wf}: 读不到（{e}）")
        continue
    if not rs:
        unreadable.append((wf, "没有运行记录"))
        print(f"  ? {wf}: 没有运行记录")
        continue
    print(f"  {wf}")
    for r in rs[:limit]:
        mark = "✓" if r["concl"] == "success" else ("…" if r["st"] in ("queued", "in_progress") else "✗")
        print(f"    {mark} #{r['n']:<3} {r['concl'] or r['st']:<12} {r['dur']:<8} {r['sha']}  {r['when']}")
        seen.append((wf, r))
    latest = rs[0]
    if latest["concl"] != "success":
        bad.append((wf, latest))

if want_steps and bad:
    print("")
    print("▶ 失败步骤（最新一次运行，公开页面可读；日志正文需要登录）")
    for wf, r in bad:
        try:
            detail = failed_steps(r["id"])
        except (urllib.error.URLError, urllib.error.HTTPError) as e:
            print(f"  ? {wf}: 步骤读不到（{e}）")
            continue
        if not detail:
            print(f"  ? {wf}: 没找到失败步骤（可能仍在进行中）")
            continue
        for label, fails, total in detail:
            print(f"  {wf} · {label}")
            for step, num, concl in fails:
                print(f"    ✗ step {num}: {step}（{concl}）")

print("")
if expect:
    hit = [r for _, r in seen if r["sha"].startswith(expect[:7])]
    if hit:
        print(f"提交 {expect[:7]} 的远端结论：" + "，".join(
            f"{r['sha']}={r['concl'] or r['st']}" for r in hit))
    else:
        print(f"提交 {expect[:7]} 在最近记录里没有出现（可能还没触发，或用 --limit 放大窗口）")

if unreadable:
    for wf, why in unreadable:
        print(f"✗ {wf} 读不到：{why}——「读不到」既不是绿也不是红")
    print("判定：证据不足（退出码 2）")
    sys.exit(2)
if bad:
    for wf, r in bad:
        print(f"✗ {wf} 最近一次 #{r['n']}（{r['sha']}）结论 {r['concl'] or r['st']}")
    print(f"判定：{len(bad)} 个 workflow 最近一次不是 success（退出码 1）")
    sys.exit(1)
print(f"判定：{len(wfs)} 个 workflow 最近一次均为 success（退出码 0）")
PY
