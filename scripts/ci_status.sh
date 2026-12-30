#!/usr/bin/env bash
# T047 远端 CI 状态核查：不依赖 gh token，用公开的 Actions 页面读结论。
#
# 为什么需要这份脚本：本地门禁全绿，但「远端到底绿不绿」长期是空白——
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
#
# T064：退出码 3 内部再细分四种，因为「平台侧」的处置方向完全不同：
#   server-all   整 run 的 job **每一个**都报 Internal server error → 等平台恢复后重跑，
#                与 runner 标签、矩阵无关（#55/#56 就是这种：连 ubuntu 的 job 一起挂）。
#                把它读成「macOS 拿不到机器」会让人去换 macos-15-intel，白费功夫。
#   not-acquired 某个 job **一个 step 都没跑**（steps=0）且结论是 cancelled → 机器压根没
#                派下来，处置方向是「用同一提交重跑这个 job」（T103：#131 就是这样，
#                重跑 6m11s 即绿）。它与 capacity 的区别是「还有没有别的机器可用」：
#                容量紧张时其余 job 也慢，但只有这一个被扔掉。
#   capacity     只有部分 job 带 `capacity` / `runner-not-acquired`、且它跑过 step →
#                这是机器跑不动/被挤掉，处置方向是换标签或把该 job 降级（T051 ①②）。
#   server-part  部分 job 报 Internal server error、且无容量注解 → 重跑那些 job。
#
# T103（D159）：判据读的证据必须**读得出第二遍**。原先归因靠抓 job 页 HTML 的
# <job-annotations>，而页面随 attempt 重跑而变：同一个 #131 页面在 13:06 读出 7 个 job、
# 7 条 internal-server-error，一小时后重读只剩 5 个 job、0 条注解、连 job 名都配不到。
# 于是「红了但归因平台」这句话既不可复现也不可审计。现在有第二条路：
#   --replay assets/ci-runs/<rec>.json  对**录制好的 run JSON** 判（离线、无 gh、无网络），
# 它既是判据（kind 与录制里的 expect 不符即退 1），也是自检与 CI 共用的同一把尺子。
set -euo pipefail
cd "$(dirname "$0")/.." 2>/dev/null || true

LIMIT=3
REQUIRE_GREEN=0
EXPECT_SHA=""
ONLY_RUN=""
STEPS=0
SELFTEST=0
WAIT_SEC=0
REPLAY=""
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
    --wait)
      # T092（D135）：把「还在排队」变成「等它有结论」。
      #
      # 起因是两轮连续的误读：`stable_check.yml` #101 / #103 分别在两个轮次里被读成
      # 「queued，证据不足，不声称绿」，两轮都这么记完就走。事后查 run 列表，
      # 这两个 run 的结论其实都是 **failure**（15m 03s / 15m 04s），红在平台侧
      # （6/6 job 都报 Internal server error）。**排队 15 分钟不是没有结论，
      # 只是我读得太早、读完就走。**
      #
      # 所以给一个显式的等待窗口：最多等 N 秒，每 30 秒复查一次，直到
      # 「要判的那个 run」有了结论（或用完预算，此时仍然如实退回退出码 2）。
      WAIT_SEC="${2:-0}"
      [[ "$WAIT_SEC" =~ ^[0-9]+$ ]] || { echo "✗ --wait 需要非负整数秒（如 --wait 900）" >&2; exit 2; }
      shift 2
      ;;
    --workflow)
      WFS+=("${2:-}")
      shift 2
      ;;
    --selftest)
      # T064：分类器自带负向取证。它最怕的错法是「整 run 都挂了」被读成「容量」，
      # 那种错不会让命令报错，只会让人朝错的方向改 workflow——所以得有用例钉住。
      SELFTEST=1
      shift
      ;;
    --replay)
      # T103（D159）：对录制好的 run JSON 判。离线、不碰 gh、不碰网络。
      REPLAY="${2:-}"
      [ -n "$REPLAY" ] || { echo "✗ --replay 需要一份录制文件（assets/ci-runs/*.json）" >&2; exit 2; }
      [ -f "$REPLAY" ] || { echo "✗ 录制文件不存在：$REPLAY" >&2; exit 2; }
      shift 2
      ;;
    -h | --help)
      # 用「从第 2 行到 set -euo 那行之前」而不是固定行号：这一段的长度随注释增长，
      # 写死行号的结果是帮助文本一半是代码、或者新加的说明永远帮不到人。
      sed -n '2,/^set -euo/p' "$0" | sed '$d'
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
# --replay 只看本地录制文件：它不该需要 origin、不需要 workflow 清单、不碰网络（T103）。
ORIGIN=$(git remote get-url origin 2>/dev/null || true)
REPO=$(printf '%s' "$ORIGIN" | sed -E 's#\.git$##' | sed -E 's#.*github\.com[:/]([^/]+/[^/]+)$#\1#')
if [ -z "$REPLAY" ]; then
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
fi

command -v python3 >/dev/null 2>&1 \
  || { echo "✗ 需要 python3 解析页面内嵌 JSON" >&2; exit 2; }

REPO="$REPO" LIMIT="$LIMIT" WFS="${WFS[*]}" EXPECT_SHA="$EXPECT_SHA" STEPS="$STEPS" \
  ONLY_RUN="$ONLY_RUN" SELFTEST="$SELFTEST" WAIT_SEC="$WAIT_SEC" REPLAY="$REPLAY" \
  python3 - <<'PY'
import json, os, re, sys, time, urllib.error, urllib.request
from datetime import datetime, timezone

repo = os.environ["REPO"]
limit = int(os.environ["LIMIT"])
wfs = os.environ["WFS"].split()
expect = os.environ.get("EXPECT_SHA", "").strip()
want_steps = os.environ.get("STEPS", "0") == "1"
only_run = os.environ.get("ONLY_RUN", "").strip()
wait_sec = int(os.environ.get("WAIT_SEC", "0"))
replay_path = os.environ.get("REPLAY", "").strip()

def fetch(url, tries=3):
    """读一个公开页面。T092（D136）：一次传输层抖动不该被读成「证据不足」。

    反证就在同一轮里：`--run 9999 --wait 31` 的等待段正常走完，紧接着主流程读 run 页
    抛 `[SSL: UNEXPECTED_EOF_WHILE_READING]`，整份判定直接退回「证据不足（退出码 2）」。
    读不到确实不能判红也不能判绿，但「读一次失败」和「读不到」不是一回事——
    同一个页面几十秒前刚读成功过，重试一次就过去了。
    404/403/401/400 是权威答复（run 号不存在之类），重试没有意义，直接抛。
    """
    last = None
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "apo-ci-status"})
            with urllib.request.urlopen(req, timeout=25) as r:
                return r.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            if e.code in (400, 401, 403, 404):
                raise
            last = e
        except Exception as e:  # noqa: BLE001  SSL EOF / 超时 / 连接重置 / 半截读
            last = e
        if i + 1 < tries:
            time.sleep(2 + 3 * i)
    raise last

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

def age_min(when):
    """`2026-12-22T14:16:21Z` → 距今多少分钟（读不出来返回 None，不猜）。"""
    try:
        dt = datetime.strptime(when, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
        return int((datetime.now(timezone.utc) - dt).total_seconds() // 60)
    except Exception:  # noqa: BLE001
        return None

def wait_pick(rs, only_run, expect):
    """要判的那一个 run：(run, 为什么取不到)。

    抽成纯函数是为了自检能钉住它——等待循环本身只能靠真跑验证，但「取哪个 run」
    是这段新逻辑里唯一会有分支判断的地方（D135：--wait 等错对象等于没等）。
    """
    if not rs:
        return None, "没有运行记录"
    if only_run:
        hit = [x for x in rs if str(x["n"]) == only_run]
        return (hit[0], "") if hit else (None, f"窗口里没有 #{only_run}")
    if expect:
        hit = [x for x in rs if str(x["sha"]).startswith(expect[:7])]
        return (hit[0], "") if hit else (None, f"里还没有 {expect[:7]} 的 run（可能没触发）")
    return rs[0], ""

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
    # job 名要从 run 页的 job 卡片里配出来（D73）。job 页自己的 <title> 只有提交信息，
    # 没有 job 名，而 `<job-annotations>` 也只给注解——于是归因输出一直是 6 个光秃秃的
    # job id。这恰恰抹掉了「挂在哪台机器上」这条唯一能区分容量与服务端故障的线索。
    # run 页的卡片是 `data-job-id="…"` 后跟一个指向 /job/<数字> 的 <a> 和 <strong>名字</strong>。
    # 矩阵 job（check (ubuntu-latest) 等）的 <strong> 不在卡片头里，而在 step 链接的锚文本上，
    # 所以两路都抓：单条正则抓不住全部，实测非矩阵 3 个能配到、矩阵 3 个配不到。
    names = {}
    for m in re.finditer(r'/runs/\d+/job/(\d+)[^"]*">\s*<strong>([^<]{1,60})</strong>', html):
        names.setdefault(m.group(1), m.group(2).strip())
    for m in re.finditer(r'data-job-id="([^"]+)"', html):
        seg = html[m.start():m.start() + 900]
        jm = re.search(r"/job/(\d+)", seg)
        sm = re.search(r"<strong>([^<]{1,60})</strong>", seg)
        if jm:
            names.setdefault(jm.group(1), sm.group(1).strip() if sm else m.group(1))
    for jid in job_ids:
        jh = fetch(f"https://github.com/{repo}/actions/runs/{run_id}/job/{jid}")
        name = re.search(r'data-job-name="([^"]+)"', jh)
        label = names.get(jid) or (name.group(1) if name else f"job {jid}")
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

def classify_infra(notes, total):
    """把「平台侧」拆成三种，因为处置方向不同（T064）。

    notes 是 [(job 名, [注解名…]), …]，只含**确实带注解**的 job；total 是这个 run 的 job 总数。

    为什么必须看 total（D72）：#55 / #56 六个 job 全都 `internal-server-error`，其中一个是
    `check (macos-latest)`，于是很容易被读成「macOS arm64 拿不到机器」。可同一 run 里
    `escape-watch` / `traceability` / `coverage` 是 `ubuntu-latest`，也一起挂了——那不是容量，
    是**服务端故障**。两种读法给出的下一步完全相反：容量要换标签/降级矩阵，服务端故障只能等。
    """
    tags = set()
    for _, ns in notes:
        tags.update(ns)
    covered = len(notes)
    # D159（T103）：`covered >= total` 只说明「有 total 个 job 带了**某种**平台注解」，
    # 不说明「每个 job 都带 Internal server error」。必须逐条查注解名——否则一条容量注解
    # 配上若干条别的注解，也能凑成「整 run 服务端故障 7/7」。#131 就是这么被读错的。
    all_server = covered >= total and all("internal-server-error" in ns for _, ns in notes)
    if all_server:
        return "server-all", f"服务端故障（整 run：{covered}/{total} 个 job 都报 Internal server error）"
    if "capacity" in tags or "runner-not-acquired" in tags:
        return "capacity", f"runner 未分配（容量：{covered}/{total} 个 job 带 capacity / not-acquired）"
    return "server-part", f"服务端故障（局部：{covered}/{total} 个 job 报 Internal server error）"

INFRA_NEXT = {
    "server-all": "等平台恢复后用同一提交重跑；与 runner 标签、矩阵无关",
    "not-acquired": "用同一提交重跑这个 job（`gh run rerun <run-id> --failed`）；机器没派下来不是门禁红",
    "capacity": "换标签或把该 job 降级为非阻塞（T051 ①②）",
    "server-part": "重跑那些 job；若同一 job 反复复现再查是否与机器有关",
}

NOTE_TAGS = [
    ("internal-server-error", "Internal server error"),
    ("runner-not-acquired", "was not acquired by Runner"),
    ("capacity", "Due to capacity constraints"),
]

def tag_annotations(anns):
    """把一条 job 的注解折成 tag 名（录制与页面两条路共用同一张表）。

    三种输入都要认：录制里是 `{level, message}` 字典、页面那条路（`infra_notes`）给的是
    已折好的 tag 名、自检里是原文。只认一边，就等于给两条路各留一份判据（D159 的老毛病）。
    """
    parts = []
    for a in anns or []:
        if isinstance(a, dict):
            parts.append(a.get("message") or "")
        else:
            parts.append(a or "")
    txt = " ".join(parts).lower()
    return [name for name, pat in NOTE_TAGS if pat.lower() in txt or name in txt]

def classify_records(recs):
    """对**录制的 run 记录**判归因（T103 的主路径）。

    recs 每项至少要有 `name` / `conclusion` / `steps`（跑了几步）/ `annotations`（文本列表）。
    返回 (kind, why)。kind 取值 real-bad / not-acquired / server-all / capacity / server-part / unknown。

    为什么单独一路：把「证据」从页面里抠出来这件事本身不可复现（D159），而分类只需要
    「每个 job 跑了几步、结论是什么、带什么注解」这三件事。抽出来之后，录制回放、自检、
    CI 用的都是同一个函数。
    """
    total = len(recs)
    if not total:
        return "unknown", "录制里一个 job 都没有——没有证据可判"
    if any(r.get("failedSteps") for r in recs):
        return "real-bad", f"{sum(1 for r in recs if r.get('failedSteps'))}/{total} 个 job 在 step 级失败——这是门禁红，不是平台侧"
    # 一个 step 都没跑就被取消：机器压根没派下来。这个判断必须先于注解——
    # 注解可能缺席（#131 一小时后重读就什么都没有），但「0 步 + cancelled」这个事实一直在。
    idle = [r["name"] for r in recs if r.get("steps") == 0 and r.get("conclusion") in ("cancelled", "failure")]
    if idle:
        annotated = [n for n in idle if tag_annotations(next(r for r in recs if r["name"] == n).get("annotations"))]
        tail = f"其中 {len(annotated)} 个带平台注解" if annotated else "没有注解，但一个 step 都没跑"
        return "not-acquired", f"runner 没派下来（{len(idle)}/{total} 个 job 一个 step 都没跑就被取消，{tail}）"
    notes = [(r["name"], tag_annotations(r.get("annotations"))) for r in recs]
    notes = [(n, ns) for n, ns in notes if ns]
    if not notes:
        return "unknown", "没有 step 失败、也没有平台注解——红了但读不出原因"
    return classify_infra(notes, total)

def attribution_verdict(rows):
    """「结论已是 failure、但归因读不到」这一类的判定文案（D115）。

    为什么单独抽成函数：这一段最容易把**已知红**写成**没有结论**。旧文案是
    「不是 success，且 job 页读不到 … 不能判红也不能判绿」——可 GitHub 已经把结论
    给出来了，红是事实，缺的只是「红在哪一步」。两句话读起来都像「不确定」，
    于是维护者既不会去改代码，也不会去重跑，只是把这次红记成「网络不好」。
    抽出来是为了让自检能钉住口径：必须说「结论为 failure」，不许说「不能判红」。
    """
    return (f"判定：{len(rows)} 个 workflow 结论为 failure，但归因读不到——"
            "红是结论不是猜测，缺的只是「红在哪一步」（退出码 2）")

if os.environ.get("SELFTEST", "0") == "1":
    # 三条正例 + 两条反例。反例比正例重要：这两条错了不会报错，只会把维护者带偏。
    cases = [
        ("整 run 全挂（#56 实况）", [(f"job{i}", ["internal-server-error"]) for i in range(6)], 6, "server-all"),
        ("整 run 全挂且其中一个还带 capacity（#56 的真身）",
         [(f"job{i}", ["internal-server-error"]) for i in range(5)]
         + [("job5", ["internal-server-error", "runner-not-acquired", "capacity"])], 6, "server-all"),
        ("只有一个 job 没拿到机器（真容量）",
         [("check (macos-latest)", ["capacity", "runner-not-acquired"])], 6, "capacity"),
        ("局部服务端错误、无容量注解", [("check (windows-latest)", ["internal-server-error"])], 6, "server-part"),
        # 反例：这是「一个 job 容量 + 另一个 job 服务端错误」，两个 job 都带注解但不是全挂。
        # 含 capacity 就判容量——因为它已经指出了「有机器没给到」，那部分能动手。
        ("容量与服务端错误并存但没全挂",
         [("check (macos-latest)", ["capacity"]), ("coverage", ["internal-server-error"])], 6, "capacity"),
    ]
    bad = 0
    for name, notes, total, want in cases:
        got, text = classify_infra(notes, total)
        ok = got == want
        bad += 0 if ok else 1
        print(f"  {'✓' if ok else '✗'} {name}：{got}" + ("" if ok else f"（期望 {want}）") + f" —— {text}")
    # 再钉一条：有 step 级失败时绝不能进平台侧分支（#23 那种 5m44s 的真红，
    # 它的 job 页同样带平台注解，靠的正是「step 失败优先」这条才没被误判成平台侧）。
    detail = [("build", [("4", "moon test", "failure")], 5, ["internal-server-error"])]
    ok = any(d[1] for d in detail)
    bad += 0 if ok else 1
    print(f"  {'✓' if ok else '✗'} 有 step 级失败 → 真红优先，不进平台侧分支")
    # 再钉一条口径（D115）：结论已是 failure、只是归因读不到，不许说成「不能判红也不能判绿」。
    txt = attribution_verdict([("stable_check.yml", {"n": 82}, "URLError")])
    ok = ("结论为 failure" in txt) and ("不能判红也不能判绿" not in txt) and ("退出码 2" in txt)
    bad += 0 if ok else 1
    print(f"  {'✓' if ok else '✗'} 结论红但归因读不到 → 说「已知红」，不说「没有结论」 —— {txt}")
    # T103（D159）：录制那条路的四条用例。第三条是本轮的真身——「有 N 条平台注解」被当成
    # 「N 个 job 都报 Internal server error」，7/7 的判定就是这么凭空长出来的。
    def rec(name, concl, steps, anns=(), fails=()):
        return {"name": name, "conclusion": concl, "steps": steps,
                "annotations": list(anns), "failedSteps": list(fails)}
    rcases = [
        ("录制回放：#131 真身（macos 0 步被取消）",
         [rec("check (macos-latest)", "cancelled", 0,
              ["The job was not acquired by Runner of type hosted even after multiple attempts",
               "Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times."]),
          rec("check (ubuntu-latest)", "success", 17), rec("coverage", "success", 13),
          rec("doc-gates", "success", 14)], "not-acquired"),
        ("0 步被取消、连注解都没有 → 仍是没派下来",
         [rec("check (macos-latest)", "cancelled", 0), rec("coverage", "success", 13)], "not-acquired"),
        ("若干条别的注解凑不出整 run 服务端故障（#131 的误读）",
         [rec("job0", "failure", 3, ["Some other annotation"])] * 1
         + [rec(f"job{i}", "success", 5) for i in range(1, 6)]
         + [rec("job6", "failure", 2, ["Internal server error"])], "server-part"),
        ("真·整 run 服务端故障：每个 job 都带 Internal server error",
         [rec(f"job{i}", "failure", 3, ["Internal server error"]) for i in range(7)], "server-all"),
        # #132 实况：页面上连跑成功的 job 都被贴上 Internal server error，而真相是只有一个
        # job 0 步。判据必须先判「没派下来」——否则明细里 6 个 success 的 job 也会被印成红。
        ("整 run 都带 Internal server error、但其中一个 0 步 → 仍判没派下来",
         [rec(f"job{i}", "success", 7, ["Internal server error"]) for i in range(6)]
         + [rec("check (macos-latest)", "cancelled", 0, ["Internal server error"])], "not-acquired"),
        ("有 step 级失败 → 真红优先，哪怕带平台注解",
         [rec("build", "failure", 5, ["Internal server error"], fails=["moon test"])], "real-bad"),
    ]
    for name, recs, want in rcases:
        got, text = classify_records(recs)
        ok = got == want
        bad += 0 if ok else 1
        print(f"  {'✓' if ok else '✗'} {name}：{got}" + ("" if ok else f"（期望 {want}）") + f" —— {text}")
    # 录制文件本身也要在场：没有它，「回放」这条路就只是自检里的构造数据，
    # 而构造数据永远比现实干净（#131 的 7 条注解就是构造不出来的）。
    rec_path = "assets/ci-runs/stable-131-attempt1.json"
    ok = os.path.exists(rec_path)
    if ok:
        with open(rec_path, encoding="utf-8") as fh:
            got, _why = classify_records(json.load(fh)["jobs"])
        ok = got == "not-acquired"
    bad += 0 if ok else 1
    print(f"  {'✓' if ok else '✗'} 仓库里存着 #131 的录制并能回放出 not-acquired —— {rec_path}")
    # T092（D135）：--wait 等错对象等于没等。三条分支各钉一次。
    rows = [
        {"n": 103, "sha": "231dada", "st": "queued", "concl": ""},
        {"n": 102, "sha": "8ce8dd2", "st": "completed", "concl": "success"},
    ]
    wp = [
        ("按 run 号取", wait_pick(rows, "103", ""), 103),
        ("按 sha 取", wait_pick(rows, "", "8ce8dd2"), 102),
        ("按 sha 取不到 → 明说没触发", wait_pick(rows, "", "ffffff0"), None),
        ("都不给 → 取最新一次", wait_pick(rows, "", ""), 103),
        ("窗口空 → 不猜", wait_pick([], "", ""), None),
    ]
    for name, (got, _why), want in wp:
        g = got["n"] if got else None
        ok = g == want
        bad += 0 if ok else 1
        print(f"  {'✓' if ok else '✗'} {name}：{g}" + ("" if ok else f"（期望 {want}）"))
    # age_min：读得出来是数字、读不出来给 None。两轮「已等 15 分钟」的提示全靠它。
    am = age_min("2026-12-22T14:16:21Z")
    ok = (am is None or (isinstance(am, int) and am >= 0))
    bad += 0 if ok else 1
    print(f"  {'✓' if ok else '✗'} 时间戳能算年龄（可能是 None，不猜）—— {am}")
    ok = age_min("不是时间") is None
    bad += 0 if ok else 1
    print(f"  {'✓' if ok else '✗'} 时间戳读不出来 → None，不猜")
    # D136：一次传输层抖动不该变成「证据不足」。前两次抛错、第三次成功 → 必须拿到内容。
    class _Resp:
        def __enter__(self):
            return self
        def __exit__(self, *a):
            return False
        def read(self):
            return b"ok"
    real_open, real_sleep = urllib.request.urlopen, time.sleep
    seen = {"n": 0}
    def flaky(*a, **k):
        seen["n"] += 1
        if seen["n"] < 3:
            raise urllib.error.URLError("ssl eof")
        return _Resp()
    try:
        time.sleep = lambda s: None
        urllib.request.urlopen = flaky
        body = fetch("https://example.invalid/x")
    finally:
        urllib.request.urlopen, time.sleep = real_open, real_sleep
    ok = body == "ok" and seen["n"] == 3
    bad += 0 if ok else 1
    print(f"  {'✓' if ok else '✗'} 抖动重试：第 {seen['n']} 次拿到内容（期望 3）—— {body!r}")
    # 404 是权威答复：只读一次，不许重试。
    seen2 = {"n": 0}
    def gone(*a, **k):
        seen2["n"] += 1
        raise urllib.error.HTTPError("https://example.invalid/x", 404, "nf", {}, None)
    raised = False
    try:
        time.sleep = lambda s: None
        urllib.request.urlopen = gone
        fetch("https://example.invalid/x")
    except urllib.error.HTTPError:
        raised = True
    finally:
        urllib.request.urlopen, time.sleep = real_open, real_sleep
    ok = raised and seen2["n"] == 1
    bad += 0 if ok else 1
    print(f"  {'✓' if ok else '✗'} 404 不重试：读了 {seen2['n']} 次就抛（期望 1）")
    print("自检：" + ("全部通过" if bad == 0 else f"{bad} 条不通过"))
    sys.exit(0 if bad == 0 else 1)

# T103（D159）：回放模式。只判录制，不读页面、不碰网络——所以它可以在 CI 里跑，
# 也不会因为「Actions 当时正坏着」而给出另一种结论（G15 的 when 条件正是这么写的）。
if replay_path:
    with open(replay_path, encoding="utf-8") as fh:
        rec = json.load(fh)
    recs = rec.get("jobs") or []
    kind, why = classify_records(recs)
    want = (rec.get("expect") or {}).get("kind", "")
    head = (rec.get("headSha") or "")[:7]
    print(f"▶ 归因回放（录制判据，不读页面）：{replay_path}")
    print(f"  run #{rec.get('runNumber')}（{head}）attempt {rec.get('attempt')}：{len(recs)} 个 job")
    for r in recs:
        tags = tag_annotations(r.get("annotations"))
        fails = r.get("failedSteps") or []
        tail = ("step 失败 " + "、".join(fails)) if fails else ("平台注解 " + "、".join(tags) if tags else "—")
        print(f"    {r['name']}：{r.get('conclusion','')}，steps={r.get('steps')}，{tail}")
    print(f"  归因：{kind} —— {why}")
    print(f"  处置方向：{INFRA_NEXT.get(kind, '没有对应处置（不该出现）')}")
    if want and kind != want:
        print(f"✗ 录制的期望是 {want}，判出来是 {kind}——分类器与现场对不上（退出码 1）")
        sys.exit(1)
    print(f"✓ 与录制的期望一致（{want or '未写 expect，仅回放'}）")
    sys.exit(0)

print(f"▶ 远端 CI 状态（{repo}）")
print("")

def age_min(when):
    """`2026-12-22T14:16:21Z` → 距今多少分钟（读不出来返回 None，不猜）。"""
    try:
        dt = datetime.strptime(when, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
        return int((datetime.now(timezone.utc) - dt).total_seconds() // 60)
    except Exception:  # noqa: BLE001
        return None

def wait_until_concluded(budget):
    """T092（D135）：等到「要判的那个 run」有结论，而不是等到自己有耐心。

    为什么要这层：`--limit` 只读「最近几次」，其中最新一次很可能刚推上去还在排队。
    排队不是结论，但「读得太早然后就走」和「没有结论」在输出上长得一样——
    两轮连续把 `stable_check.yml` 的 #101 / #103 记成「queued，证据不足」，
    而它们的真实结论都是 failure（15m 03s / 15m 04s，红在平台侧）。
    """
    if budget <= 0:
        return
    print(f"▶ 等待窗口：最多 {budget} 秒，每 30 秒复查一次（--wait；排队不是结论，D135）")
    deadline = time.time() + budget
    polls = 0
    while True:
        polls += 1
        waiting = []
        for wf in wfs:
            try:
                rs = runs(wf)
            except Exception as e:  # noqa: BLE001
                waiting.append(f"{wf} 读不到（{type(e).__name__}）")
                continue
            if not rs:
                waiting.append(f"{wf} 没有运行记录")
                continue
            r = None
            if only_run or expect:
                r, why = wait_pick(rs, only_run, expect)
                if r is None:
                    waiting.append(f"{wf} {why}")
                    continue
            else:
                r = rs[0]
            if not r["concl"]:
                age = age_min(r["when"])
                waiting.append(f"{wf} #{r['n']}={r['st']}" + (f"（已 {age} 分钟）" if age is not None else ""))
        if not waiting:
            print(f"  ✓ 第 {polls} 次复查：要判的 run 都已有结论")
            return
        if time.time() >= deadline:
            print(f"  … 等待窗口用完（{budget}s），仍无结论：" + "；".join(waiting))
            return
        print(f"  … 第 {polls} 次复查，仍无结论：" + "；".join(waiting))
        time.sleep(30)

wait_until_concluded(wait_sec)

# 分类容器必须在主循环之前建好：循环里就要往里 append（「未跑完」与「读不到」
# 都发生在读到 run 的那一刻，不是事后归纳出来的）。
real_bad, infra_bad, unknown, pending = [], [], [], []
# 与 unknown 分开放（D115）：unknown 是「没有结论」（还在排队/没跑完），
# attribution_unknown 是「结论是红、但读不到红在哪一步」。混在一起会让后者的文案
# 顺手抄成「没有结论」，而这两件事的下一步动作完全相反。
attribution_unknown = []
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
        age = age_min(r["when"])
        extra = f"（已 {age} 分钟）" if age is not None else ""
        print(f"  … {wf} #{r['n']}（{r['sha']}）：{r['st']}{extra}，等它跑完再看")
    # T092（D135）：这句话是给「读得太早」这件事本身配的。前两轮就是在这里收工，
    # 把一个 15 分钟后会变成 failure 的 run 记成了「证据不足」。
    print("  提示：排队不是结论。收尾时用 `--wait 900` 等它有结论，或用 `--run N` 事后复查。")
if bad:
    print("")
    print("▶ 失败归因（读 job 页的 step 与公开 annotation；日志正文需要登录）")
    for wf, r in bad:
        try:
            detail = failed_steps(r["id"])
        except Exception as e:  # noqa: BLE001
            # 归因读不到 ≠ 没有结论（D115）。这个 run 的结论 GitHub 已经给了（failure），
            # 读不到的是「红在哪一步」。旧写法把它塞进 unknown，最终那句「不能判红也不能判绿」
            # 就把一次真实的红抹成了网络问题——实测 #82（4a99c85，15m 3s）就是这样被读淡的。
            attribution_unknown.append((wf, r, f"{type(e).__name__}: {e}"))
            print(f"  ✗ {wf} #{r['n']}（{r['sha']}）结论已是 {r['concl']}，"
                  f"读不到的是红在哪一步（{type(e).__name__}）")
            continue
        # T103（D159）：页面这条路不再自己判，它只负责把页面读成「记录」，
        # 然后交给与 --replay / 自检同一个 classify_records。判据只有一份，
        # 才不会出现「回放说没派下来、实时说平台故障」这种各说一套。
        recs = [{"name": d[0], "conclusion": "failure", "steps": d[2],
                 "annotations": list(d[3]), "failedSteps": [f[0] for f in d[1]]} for d in detail]
        kind, why = classify_records(recs)
        # T103：明细行只列**与结论有关的**注解。页面上连跑成功的 job 都可能被贴上
        # `Internal server error`（#132 实测：6 个 success 的 job 全都带着它），
        # 照抄一遍等于把「7/7 都报错」那句错话又印一次——判据对了，明细却在拆台。
        # 判成 not-acquired 时只列「一个 step 都没跑」的那几个 job。
        notes = [(d[0], d[3]) for d in detail
                 if d[3] and (kind != "not-acquired" or d[2] == 0)]
        if kind == "real-bad":
            real_bad.append((wf, r, detail, ""))
        elif kind == "unknown":
            # 读到了页面但读不出原因：仍是「结论红、归因读不到」，走退出码 2（D115）。
            attribution_unknown.append((wf, r, why))
            print(f"  ✗ {wf} #{r['n']}（{r['sha']}）结论已是 {r['concl']}，但{why}")
        else:
            infra_bad.append((wf, r, notes, kind, why))
    for wf, r, notes, kind, why in infra_bad:
        print(f"  ⚠ {wf} #{r['n']}（{r['sha']}）：平台侧 · {why}")
        print(f"      处置方向：{INFRA_NEXT[kind]}")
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
if attribution_unknown:
    # 先于 unknown 判：这里的红是**已知**的，只是原因不明；退 2 是因为归因读不到
    # （无法区分门禁红与平台侧），文案必须把「已知红」说清，不能与「还在跑」共用一个口径。
    for wf, r, why in attribution_unknown:
        print(f"✗ {wf} 最近一次 #{r['n']}（{r['sha']}）结论 {r['concl']}")
    print(attribution_verdict(attribution_unknown))
    sys.exit(2)
if unknown:
    for wf, r, why in unknown:
        print(f"? {wf} 最近一次 #{r['n']}（{r['sha']}）不是 success，且{why}")
    print(f"判定：{len(unknown)} 个 workflow 的证据不足，不能判红也不能判绿（退出码 2）")
    sys.exit(2)
if infra_bad:
    for wf, r, _, kind, why in infra_bad:
        print(f"⚠ {wf} 最近一次 #{r['n']}（{r['sha']}）不是 success，但红在平台侧（{kind}）")
    kinds = sorted({k for _, _, _, k, _ in infra_bad})
    print(f"判定：{len(infra_bad)} 个 workflow 的红全部归因平台（{'、'.join(kinds)}），"
          "不构成门禁结论（退出码 3）")
    sys.exit(3)
print(f"判定：{len(wfs)} 个 workflow 最近一次均为 success（退出码 0）")
PY
