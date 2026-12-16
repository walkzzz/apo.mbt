#!/usr/bin/env bash
# T047 远端 CI 状态核查：不依赖 gh token，用公开的 Actions 页面读结论。
#
# 为什么需要这份脚本：本地十一道门禁全绿，但「远端到底绿不绿」长期是空白——
# `gh` 的 keyring token 失效（401）、匿名 api.github.com 被拦（403），于是「远端绿」
# 既没有被证实，也没有被证伪，报告里那句「38 条全闭环」实际上只覆盖本机。
# 公共仓库的 Actions 页面是公开可读的（页面内嵌 react-app.embeddedData 的 JSON），
# 所以这件事不需要任何凭据——只需要有人真的去看。本脚本把「去看」变成一条命令。
#
# 四种退出码，刻意分开（T051：把「平台没给机器」和「门禁判红」分开）：
#   0  全部 workflow 最近一次都是 success
#   1  有 workflow 的红是**门禁判定**（至少一个 job 有 step 级失败）
#   2  读不到（网络、仓库私有、页面结构变了）——「读不到」不是「绿」，也不是「红」；
#       **「还在跑」也走这一档**（queued / in_progress / waiting / pending）：
#       没有结论就是没有结论，不能因为「不是 success」就判红（T055，#39 踩到过）
#   3  有 workflow 不是 success，但它的红**全部归因平台侧**：
#      `Internal server error` / `job was not acquired by Runner` /
#      `Due to capacity constraints`。这些出现在 job 层，不经任何 `run:` 步骤，
#      改代码无用——把它读成红会让人去改本来没坏的代码，读成绿门禁就失去意义。
set -euo pipefail
cd "$(dirname "$0")/.." 2>/dev/null || true

LIMIT=3
REQUIRE_GREEN=0
EXPECT_SHA=""
ONLY_RUN=""
STEPS=0
WFS=()

while [ $# -gt 0 ]; do
  case "$1" in
    --limit)
      LIMIT="${2:-3}"
      [[ "$LIMIT" =~ ^[0-9]+$ ]] || { echo "✗ --limit 需要正整数" >&2; exit 2; }
      shift 2
      ;;
    --run)
      # 只判指定的那一个 run（按 run 号，不是 run id）。
      # 为什么需要它（T056）：判定只认「最新一次」时，平台抖动一次就把可复盘性弄丢了——
      # #39 排了 15 分钟才跑、红在 `Internal server error`，而下一个 run 已在排队，
      # 「#39 到底算红还是平台侧」只能靠翻页面。有了这个开关，历史 run 也能当场判。
      ONLY_RUN="${2:-}"
      [[ "$ONLY_RUN" =~ ^[0-9]+$ ]] || { echo "✗ --run 需要 run 号（纯数字）" >&2; exit 2; }
      shift 2
      ;;
    --require-green)
      REQUIRE_GREEN=1
      shift
      ;;
    --steps)
      # T051 之后失败归因默认就做（不打开它也判不出红与平台侧的区别），
      # 这个开关保留只为兼容既有调用方。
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

# run 号是每个 workflow 各自的一条序列（stable_check #39 与 ui_gate #39 是两个不相干的 run）。
# 只给 --run 不给 --workflow 时，别的 workflow 找不到这个编号会被算成「读不到」，
# 整体退回退出码 2——那不是网络问题，是用法问题。宁可直接拦下。
if [ -n "$ONLY_RUN" ] && [ "${#WFS[@]}" -eq 0 ]; then
  echo "✗ --run 必须配 --workflow（run 号按 workflow 各自计数，跨 workflow 没有意义）" >&2
  exit 2
fi

# 仓库从 origin 推，避免在这里写死一次、后来又漂移。
# 先剥掉 `.git` 再取 owner/repo：origin 是 SSH 形态（git@github.com:walkzzz/apo.mbt.git），
# 若把 `.git` 交给同一个正则去可选匹配，非贪婪那一段会把它一起吞进 repo 名（实测踩过）。
ORIGIN=$(git remote get-url origin 2>/dev/null || true)
REPO=$(printf '%s' "$ORIGIN" | sed -E 's#\.git$##' | sed -E 's#.*github\.com[:/]([^/]+/[^/]+)$#\1#')
if [ -z "$REPO" ] || [ "$REPO" = "$ORIGIN" ]; then
  echo "✗ 无法从 origin 推出 owner/repo（origin=${ORIGIN}）" >&2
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
  ONLY_RUN="$ONLY_RUN" \
  python3 - <<'PY'
import json, os, re, sys, urllib.error, urllib.request

repo = os.environ["REPO"]
limit = int(os.environ["LIMIT"])
wfs = os.environ["WFS"].split()
expect = os.environ.get("EXPECT_SHA", "").strip()
want_steps = os.environ.get("STEPS", "0") == "1"
only_run = os.environ.get("ONLY_RUN", "").strip()

def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "apo-ci-status"})
    with urllib.request.urlopen(req, timeout=25) as r:
        return r.read().decode("utf-8", "replace")

def secs(t):
    """把 '15m 3s' / '1m 28s' / '34s' / '1h 2m 3s' 折成秒。读不出来返回 None。"""
    t = (t or "").strip()
    unit = {"h": 3600, "m": 60, "s": 1}
    total = 0
    for v, u in re.findall(r"(\d+)\s*([hms])", t):
        total += int(v) * unit[u]
    return total or None

def median(xs):
    xs = sorted(x for x in xs if x)
    if not xs:
        return None
    mid = len(xs) // 2
    return xs[mid] if len(xs) % 2 else (xs[mid - 1] + xs[mid]) / 2

# 每个 workflow「绿的时候」通常多久。判定平台侧时拿它做参照：
# 一个 15 分钟的红与一个 2 分钟的绿，差别往往不在测试而在机器（T057）。
base = {}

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
    #
    # 返回值每项多加一个 infra 列表：job 层的 <job-annotations> 里若出现平台侧文案，
    # 说明这个 job 根本没拿到机器（或被服务端错误结束），不是断言失败。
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
        out.append((label, fails, len(steps), infra_notes(jh)))
    return out

INFRA_PATTERNS = [
    ("internal-server-error", "Internal server error"),
    ("runner-not-acquired", "was not acquired by Runner"),
    ("capacity", "Due to capacity constraints"),
]

def infra_notes(job_html):
    """job 页的公开 annotation 里，属于平台侧的文案。"""
    m = re.search(r"<job-annotations.*?</job-annotations>", job_html, re.S)
    if not m:
        return []
    txt = re.sub(r"<[^>]+>", " ", m.group(0))
    txt = re.sub(r"\s+", " ", txt).lower()
    return [name for name, pat in INFRA_PATTERNS if pat.lower() in txt]

print(f"▶ 远端 CI 状态（{repo}）")
print("")

# 分类容器必须在主循环之前建好：循环里就要往里 append（「未跑完」与「读不到」
# 都发生在读到 run 的那一刻，不是事后归纳出来的）。
real_bad, infra_bad, unknown, pending = [], [], [], []
bad, unreadable, seen = [], [], []
for wf in wfs:
    try:
        rs = runs(wf)
    except Exception as e:  # noqa: BLE001
        # 刻意兜住所有异常：本脚本的设计是「读不到 → 退出码 2」，
        # 而网络层会以 ConnectionResetError / ssl.SSLError / TimeoutError 等
        # 五花八门的形态出现（实测被 RST 时就是 ConnectionResetError）。
        # 少列一种类型，就会让「读不到」变成一段 traceback，等于把设计丢了。
        unreadable.append((wf, f"{type(e).__name__}: {e}"))
        print(f"  ? {wf}: 读不到（{type(e).__name__}）")
        continue
    if not rs:
        unreadable.append((wf, "没有运行记录"))
        print(f"  ? {wf}: 没有运行记录")
        continue
    if only_run:
        # --run N：只判这一个。找不到就是「读不到」，不能悄悄退回「最新一次」——
        # 那会让人以为看到的是 #N，实际是别的 run。
        picked = [r for r in rs if str(r["n"]) == only_run]
        if not picked:
            unreadable.append((wf, f"最近 {len(rs)} 次里没有 #{only_run}（用 --limit 放大窗口）"))
            print(f"  ? {wf}: 窗口里没有 #{only_run}")
            continue
        # 中位数必须在过滤前算：只剩一条时它的中位数就是它自己，比较毫无意义。
        base[wf] = median([secs(r["dur"]) for r in rs if r["concl"] == "success"])
        rs = picked
    else:
        base[wf] = median([secs(r["dur"]) for r in rs if r["concl"] == "success"])
    print(f"  {wf}")
    for r in rs[:limit]:
        mark = "✓" if r["concl"] == "success" else ("…" if r["st"] in ("queued", "in_progress") else "✗")
        print(f"    {mark} #{r['n']:<3} {r['concl'] or r['st']:<12} {r['dur']:<8} {r['sha']}  {r['when']}")
        seen.append((wf, r))
    latest = rs[0]
    if latest["concl"] != "success":
        # 「还在跑」与「红」必须分开（T055）。#39 的 stable_check 处于 queued，
        # 旧逻辑只看 `concl != "success"`，于是把一个刚推上去、还没被 runner 接手的
        # run 判成了「门禁失败」，退出码 1。这与「读不到判成红」是同一族错误：
        # 把「没有结论」当成了结论。没有结论的走 unknown（退出码 2）。
        if latest["st"] in ("queued", "in_progress", "waiting", "pending", "requested"):
            unknown.append((wf, latest, f"尚未跑完（{latest['st']}），没有结论可判"))
            pending.append((wf, latest))
        else:
            bad.append((wf, latest))

if pending:
    print("")
    print("▶ 尚未跑完（不是红：没有结论就不判）")
    for wf, r in pending:
        print(f"  … {wf} #{r['n']}（{r['sha']}）：{r['st']}，等它跑完再看")
if bad:
    print("")
    print("▶ 失败归因（读 job 页的 step 与公开 annotation；日志正文需要登录）")
    for wf, r in bad:
        try:
            detail = failed_steps(r["id"])
        except Exception as e:  # noqa: BLE001
            # 归因读不到 ≠ 门禁红：网络抖动一次就把「不可读」判成红，是最容易犯的错。
            # 它进 unknown，最后统一按「证据不足」处理（退出码 2）。
            unknown.append((wf, r, f"job 页读不到：{type(e).__name__}"))
            print(f"  ? {wf}: job 页读不到（{type(e).__name__}），证据不足")
            continue
        any_step_fail = any(d[1] for d in detail)
        notes = [(d[0], d[3]) for d in detail if d[3]]
        if (not any_step_fail) and notes:
            infra_bad.append((wf, r, notes))
        else:
            real_bad.append((wf, r, detail, ""))
    for wf, r, notes in infra_bad:
        print(f"  ⚠ {wf} #{r['n']}（{r['sha']}）：平台侧，不是门禁判定")
        d, b = secs(r["dur"]), base.get(wf)
        if d and b:
            # 旁证，不是判据。实测两簇：真门禁红 1m1s / 5m44s（#34 / #23），
            # 平台侧 15m3s–15m19s（#39 / #40 / #27）。#23 这条 5m44s 的真红，
            # 就是「别按时间判红」的反例——判据始终是 step 级失败与 job 层注解。
            print(f"      时长 {d}s，同一 workflow 成功 run 的中位数 {int(b)}s（{d / b:.1f}×；旁证，不作判据）")
        for label, ns in notes:
            print(f"      {label}：" + "、".join(ns))
    for wf, r, detail, why in real_bad:
        print(f"  ✗ {wf} #{r['n']}（{r['sha']}）：门禁判定失败" + (f"（{why}）" if why else ""))
        for label, fails, total, ns in (detail or []):
            if fails:
                for step, num, concl in fails:
                    print(f"      {label} · step {num}: {step}（{concl}）")
            elif ns:
                # 有平台注解又有别的失败：以 step 失败为准，但把注解一并列出，便于人判断
                print(f"      {label}：另含平台注解 " + "、".join(ns))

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
if real_bad:
    for wf, r, _, _ in real_bad:
        print(f"✗ {wf} 最近一次 #{r['n']}（{r['sha']}）结论 {r['concl'] or r['st']}")
    print(f"判定：{len(real_bad)} 个 workflow 最近一次是门禁失败（退出码 1）")
    sys.exit(1)
if unknown:
    for wf, r, why in unknown:
        print(f"? {wf} 最近一次 #{r['n']}（{r['sha']}）不是 success，且{why}")
    print(f"判定：{len(unknown)} 个 workflow 的证据不足，不能判红也不能判绿（退出码 2）")
    sys.exit(2)
if infra_bad:
    for wf, r, _ in infra_bad:
        print(f"⚠ {wf} 最近一次 #{r['n']}（{r['sha']}）不是 success，但红在平台侧")
    print(f"判定：{len(infra_bad)} 个 workflow 的红全部归因平台（runner 未分配 / 服务端错误），"
          "不构成门禁结论（退出码 3）")
    sys.exit(3)
print(f"判定：{len(wfs)} 个 workflow 最近一次均为 success（退出码 0）")
PY
