#!/usr/bin/env bash
# G25（T096）：收件箱闭环 —— 别人报给本项目的 issue/PR，一条也不许悬着。
#
# 起因（用户要求原话）：「如果开发的项目，首先检查自身项目是否收到 issues+pr，如果有
# 则自动进入解决流程，然后修复后自动回复」。
#
# 这条流程的三段，各自有一个可判的落点：
#   1. **收到没有** —— 快照文件 `spec/apo-orchestrator/inbox-snapshot.json`（`--refresh` 写），
#      由 `csiv inbox list` / `csiv inbox triage` 供数（gh 实时，或用 `--snapshot` 离线）。
#      **读不到就记「没看」，不记「没有」**：快照缺失/过期一律红，零条也必须带采集时间。
#   2. **进不进入解决流程** —— 每条必须有一个出口（`fix-on-branch` / `review-then-merge` /
#      `review-with-owner` / `ask-owner` / `clarify`，取自 csiv triage 的 route）。没有出口 = 悬着。
#   3. **修完回不回** —— 修好的条目必须同时有 `fixedIn` 与 `verify`，缺一项就红
#      （**不修就别回「已修」**，那是把债务从「未修」改成「说谎」）；`--reply` 走
#      `csiv inbox reply`（默认只出草稿，`--submit` 才真发），回复正文带版本与验证命令。
#
# 用法：
#   bash scripts/inbox_check.sh                      # 判快照（默认；G25 正跑）
#   bash scripts/inbox_check.sh --refresh             # 拉一次 gh + 分诊，写/更新快照
#   bash scripts/inbox_check.sh --selftest            # 判据自检（不联网）
#   bash scripts/inbox_check.sh --reply 12 --fixed-in 0.1.92 --verify "bash scripts/quality_gate.sh"
#   bash scripts/inbox_check.sh --reply 12 --fixed-in 0.1.92 --verify "…" --submit   # 真发
#
# 边界（写在判据旁边，免得下次以为它管得更多）：
#   - 判不了「这条 issue 说得对不对」，只判「有没有出口、修了有没有回复带证据」；
#   - 判不了「回复发没发出去」——草稿与已发在 `csiv` 账本里是两种状态（发是显式 `--submit`）；
#   - 快照 7 天过期是刻意的：陈快照等于没看，判红而不是判绿；
#   - PR 的 route 由 csiv 给（`review-then-merge` / `review-with-owner`），本脚本不重新分类。
set -uo pipefail

PY=$(command -v python3 || command -v python || true)
if [ -z "$PY" ]; then
  echo "  ✗ 没有 python，读不了收件箱快照（记「没看」，不是「没有」）"
  exit 1
fi

exec "$PY" - "$@" <<'PY'
import json, os, subprocess, sys
from datetime import datetime, timedelta, timezone

REPO = os.environ.get("APO_REPO", "walkzzz/apo.mbt")
SNAP = "spec/apo-orchestrator/inbox-snapshot.json"
MAX_AGE_DAYS = 7
ALLOWED_EXITS = {"fix-on-branch", "review-then-merge", "review-with-owner", "ask-owner", "clarify"}
VERIFY_PREFIXES = ("bash scripts/", "sh scripts/", "moon ", "python -m csiv_runtime",
                   "python -m pytest", "powershell scripts/", "pwsh scripts/", "moon.exe ")

RC = 0


def pass_(msg):
    print("  ✓ " + msg)


def fail_(msg):
    global RC
    RC = 1
    print("  ✗ " + msg)


def now():
    return datetime.now(timezone.utc).astimezone()


def stamp(dt):
    return dt.isoformat(timespec="seconds")


def parse_stamp(text):
    try:
        return datetime.fromisoformat(str(text).replace("Z", "+00:00"))
    except Exception:
        return None


# ---------------------------------------------------------------- 判据（唯一实现）

def judge(snap, today, repo=REPO):
    """返回 [(ok, 文本)]。selftest 与正跑走同一条代码路径 —— 否则自检绿了判据还是假的。"""
    rows = []
    if not isinstance(snap, dict):
        return [(False, "收件箱快照不存在或不是 JSON —— 记「没看」，不是「没有」")]
    if str(snap.get("repo") or "") != repo:
        rows.append((False, "快照盯的是「%s」，不是「%s」—— 抄错仓库等于没看" % (snap.get("repo") or "", repo)))
    collected = parse_stamp(snap.get("collectedAt"))
    if collected is None:
        rows.append((False, "快照没有可读的 collectedAt —— 零条与「没看」就分不开了"))
    elif collected.tzinfo is None:
        rows.append((False, "collectedAt 没有时区（无法判是否过期）"))
    elif (today - collected) > timedelta(days=MAX_AGE_DAYS):
        age = (today - collected).days
        rows.append((False, "快照已 %d 天没刷新（上限 %d 天）—— 陈快照等于没看" % (age, MAX_AGE_DAYS)))
    items = snap.get("items")
    if not isinstance(items, list):
        rows.append((False, "快照里 items 不是数组"))
        items = []
    if snap.get("count") != len(items):
        rows.append((False, "count=%s 与 items 条数 %d 不一致（记账自相矛盾）" % (snap.get("count"), len(items))))
    for item in items:
        if not isinstance(item, dict):
            rows.append((False, "items 里有非对象条目"))
            continue
        ident = "%s-%s" % ("pr" if item.get("kind") == "pr" else "i", item.get("number"))
        exit_ = str(item.get("exit") or "").strip()
        if exit_ not in ALLOWED_EXITS:
            rows.append((False, "%s 没有出口（exit=「%s」）—— 收件箱里悬着一条没人接的" % (ident, exit_)))
            continue
        fixed_in = str(item.get("fixedIn") or "").strip()
        verify = str(item.get("verify") or "").strip()
        if str(item.get("state") or "").lower() in ("closed", "merged"):
            if not fixed_in or not verify:
                rows.append((False, "%s 已关闭但没有 fixedIn/verify —— 修了没回等于没修完" % ident))
                continue
        if fixed_in or verify:
            if not fixed_in or not verify:
                rows.append((False, "%s 只填了 fixedIn/verify 的一半 —— 回复必须两样都有" % ident))
                continue
            if not verify.startswith(VERIFY_PREFIXES):
                rows.append((False, "%s 的 verify 不是一条能贴进终端的命令：「%s」" % (ident, verify[:60])))
    if rows:
        return rows
    return [(True, "收件箱 %d 条，每条都有出口；已关的都有 fixedIn+verify" % len(items))]


# ---------------------------------------------------------------- 读快照 / 刷新

def load_snapshot():
    try:
        with open(SNAP, encoding="utf-8") as fh:
            return json.load(fh)
    except FileNotFoundError:
        return None
    except Exception as exc:
        return {"_broken": str(exc)}


def csiv(args, timeout=180):
    cmd = [sys.executable, "-m", "csiv_runtime"] + args
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except Exception as exc:
        return None, "跑不起来：%s" % exc
    raw = (proc.stdout or "").strip()
    if not raw:
        return None, (proc.stderr or "").strip()[:200]
    # csiv 的 --json 会把一两条给人看的话印在 JSON 前面（例如「- 收件箱 0 条」），
    # 所以不能整段 json.loads：从第一个 `{` 起按 raw_decode 读，读一个对象就停。
    decoder = json.JSONDecoder()
    for pos, char in enumerate(raw):
        if char != "{":
            continue
        try:
            obj, _ = decoder.raw_decode(raw[pos:])
            return obj, ""
        except Exception:
            continue
    return None, "输出里读不到 JSON：%s" % raw[:120]


def find_rows(node):
    """在 csiv 的 JSON 里找分诊行：形如 {number, route, id…} 的字典列表（结构变了也不脆）。"""
    out = []
    if isinstance(node, dict):
        if "route" in node and "number" in node:
            out.append(node)
        for value in node.values():
            out.extend(find_rows(value))
    elif isinstance(node, list):
        for value in node:
            out.extend(find_rows(value))
    return out


def find_items(node):
    out = []
    if isinstance(node, dict):
        if "number" in node and "title" in node and "kind" in node and "route" not in node:
            out.append(node)
        for key, value in node.items():
            if key in ("items", "evidence"):
                out.extend(find_items(value))
    elif isinstance(node, list):
        for value in node:
            out.extend(find_items(value))
    return out


def refresh(submit=False):
    listed, err = csiv(["inbox", "list", "--repo", REPO, "--limit", "100", "--json"])
    if listed is None:
        fail_("读不到收件箱（gh / csiv 都没给数据）：%s —— 记「没看」，不写快照" % err)
        return
    items = find_items(listed)
    triaged, terr = csiv(["inbox", "triage", "--repo", REPO, "--json"])
    routes = {}
    if triaged is not None:
        for row in find_rows(triaged):
            routes[str(row.get("number"))] = str(row.get("route") or "")
    old = load_snapshot() or {}
    keep = {}
    for item in old.get("items") or []:
        if isinstance(item, dict):
            keep[(str(item.get("kind")), str(item.get("number")))] = item
    merged = []
    for item in items:
        key = (str(item.get("kind")), str(item.get("number")))
        prev = keep.get(key, {})
        merged.append({
            "number": item.get("number"),
            "kind": item.get("kind") or "issue",
            "title": str(item.get("title") or "")[:200],
            "state": str(item.get("state") or "open").lower(),
            "url": str(item.get("url") or ""),
            "exit": prev.get("exit") or routes.get(str(item.get("number")), ""),
            "fixedIn": prev.get("fixedIn", ""),
            "verify": prev.get("verify", ""),
            "note": prev.get("note", ""),
        })
    merged.sort(key=lambda r: (str(r.get("kind")), r.get("number") or 0))
    snap = {"repo": REPO, "collectedAt": stamp(now()), "source": "gh",
            "count": len(merged), "items": merged,
            "note": "由 scripts/inbox_check.sh --refresh 生成；exit 取自 csiv inbox triage 的 route"}
    with open(SNAP, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(snap, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    if terr:
        print("  ! 分诊没跑成（%s）：出口留空，等下一次 --refresh 或人工填" % terr)
    pass_("快照已刷新：%d 条（%s）" % (len(merged), SNAP))
    if submit:
        print("  ! --submit 只对 --reply 有效，刷新不受它影响（发回复是另一件事）")


def do_reply(argv):
    number = None
    fixed_in = verify = ""
    submit = False
    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg == "--reply" and i + 1 < len(argv):
            number = argv[i + 1]; i += 2
        elif arg == "--fixed-in" and i + 1 < len(argv):
            fixed_in = argv[i + 1]; i += 2
        elif arg == "--verify" and i + 1 < len(argv):
            verify = argv[i + 1]; i += 2
        elif arg == "--submit":
            submit = True; i += 1
        else:
            i += 1
    if number is None:
        fail_("--reply 要给条目标号（issue/PR 的 number）")
        return
    if not fixed_in or not verify:
        fail_("回复必须带 --fixed-in 与 --verify —— 不修就别回「已修」")
        return
    if not verify.startswith(VERIFY_PREFIXES):
        fail_("--verify 要以可执行命令开头（%s…）：「%s」" % (VERIFY_PREFIXES[0], verify[:60]))
        return
    snap = load_snapshot() or {}
    kind, summary = "issue", ""
    for item in snap.get("items") or []:
        if str(item.get("number")) == str(number):
            kind = item.get("kind") or "issue"
            summary = "已修复：%s" % (item.get("title") or "")
    ident = "%s-%s" % ("pr" if kind == "pr" else "i", number)
    replies = [{"id": ident, "repo": REPO, "summary": summary or "已修复",
                "fixedIn": fixed_in, "verify": verify}]
    args = ["inbox", "reply", "--repo", REPO, "--replies", json.dumps(replies, ensure_ascii=False)]
    if submit:
        args.append("--submit")
    out, err = csiv(args)
    if out is None:
        fail_("csiv inbox reply 没跑成：%s" % err)
        return
    if str(out.get("verdict")) not in ("pass", "PASS"):
        fail_("csiv 拒了这条回复：%s" % "; ".join(out.get("notes") or []))
        return
    # 草稿落地即记账：快照里补 fixedIn / verify（真发没发出去由 --submit 决定，账本里另有状态）
    for item in snap.get("items") or []:
        if str(item.get("number")) == str(number):
            item["fixedIn"] = fixed_in
            item["verify"] = verify
            item["state"] = item.get("state") or "open"
    with open(SNAP, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(snap, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    pass_("回复草稿已写（%s）：fixedIn=%s / verify=%s%s" % (
        ident, fixed_in, verify[:50], "（已 --submit 真发）" if submit else "（默认只出草稿）"))


# ---------------------------------------------------------------- 自检

def selftest():
    today = now()
    base = {"repo": REPO, "collectedAt": stamp(today), "count": 0, "items": []}

    def case(name, snap, expect_ok):
        rows = judge(snap, today)
        ok = all(r[0] for r in rows)
        good = ok == expect_ok
        (pass_ if good else fail_)("自检 %s：%s" % (name, rows[0][1]))

    case("零条且带采集时间 = 绿（收件箱空不是没看）", base, True)
    case("缺快照 = 红", None, False)
    stale = dict(base, collectedAt=stamp(today - timedelta(days=MAX_AGE_DAYS + 1)))
    case("快照过期 = 红", stale, False)
    no_exit = dict(base, count=1, items=[{"number": 7, "kind": "issue", "state": "open", "exit": ""}])
    case("条目没有出口 = 红", no_exit, False)
    closed = dict(base, count=1, items=[{"number": 7, "kind": "issue", "state": "closed",
                                         "exit": "fix-on-branch", "fixedIn": "", "verify": ""}])
    case("已关但没 fixedIn/verify = 红", closed, False)
    bad_verify = dict(base, count=1, items=[{"number": 7, "kind": "issue", "state": "open",
                                              "exit": "fix-on-branch", "fixedIn": "0.1.92",
                                              "verify": "看日志就行"}])
    case("verify 不是命令 = 红", bad_verify, False)
    counted = dict(base, count=2)
    case("count 与条数不符 = 红", counted, False)
    wrong_repo = dict(base, repo="walkzzz/apo")
    case("盯错仓库 = 红", wrong_repo, False)
    good = dict(base, count=1, items=[{"number": 7, "kind": "issue", "state": "closed",
                                       "exit": "fix-on-branch", "fixedIn": "0.1.92",
                                       "verify": "bash scripts/quality_gate.sh"}])
    case("有出口 + fixedIn + verify = 绿", good, True)
    print("SELFTEST: inbox %s" % ("9/9" if RC == 0 else "有红"))


argv = sys.argv[1:]
if "--selftest" in argv:
    selftest()
elif "--refresh" in argv:
    refresh(submit="--submit" in argv)
elif "--reply" in argv:
    do_reply(argv)
else:
    snap = load_snapshot()
    rows = judge(snap, now())
    for ok, text in rows:
        (pass_ if ok else fail_)(text)
sys.exit(RC)
PY
