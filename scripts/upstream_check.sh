#!/usr/bin/env bash
# G26（T097）：上游与出站账本 —— 开工第一节的另外半本账。
#
# G25 管「别人报给我们的」（入站）。这本账管另一半：
#   1. **我依赖的上游前进了没有** —— `csiv upstream watch`：落后就红，**红在动手之前**。
#   2. **我交出去的缺口还开着吗** —— `csiv upstream audit`：开着的条目不算关，
#      前进只是线索，必须用各自的复现命令重跑一次才算。
#   3. **我钉的版本与上游是不是同一个** —— 依赖声明（`moon.mod`）与上游本地 `moon.mod`
#      的 version 不等时，必须在 `assets/upstream.json` 里**登记漂移**（why ≥8 字 + waitFor），
#      否则红：悄悄落后和悄悄领先一样没人知道。
#
# 用法：
#   bash scripts/upstream_check.sh              # 判快照（默认；G26 正跑，不联网）
#   bash scripts/upstream_check.sh --refresh    # 联网：watch + audit + 版本对齐，写快照
#   bash scripts/upstream_check.sh --selftest   # 判据自检（不联网）
#
# 边界：
#   - 门禁只判快照，**不联网**；拉数据是开工第一步的 `--refresh`。
#   - 判不了「上游那条提交改得对不对」，只判「落后没有 / 开着的缺口有没有账」。
#   - 版本对齐只比 `moon.mod` 的 version 字段；**已发布最新版**要 `moon add` 才知道（会报 no version），
#     所以「本地领先但没发布」这种情形必须人写进 drift，判据不替你猜。
#   - `path` 是本机作用域：解析不到 git 工作树时 watch 记不可测，这里判红（声明了却看不到 ≠ 没声明）。
set -uo pipefail

PY=$(command -v python3 || command -v python || true)
if [ -z "$PY" ]; then
  echo "  ✗ 没有 python，读不了上游快照（记「没看」，不是「没有」）"
  exit 1
fi

exec "$PY" - "$@" <<'PY'
import json, os, re, subprocess, sys
from datetime import datetime, timedelta, timezone

REPO = os.environ.get("APO_REPO", "walkzzz/apo.mbt")
SNAP = "spec/apo-orchestrator/upstream-snapshot.json"
CONFIG = "assets/upstream.json"
MAX_AGE_DAYS = 7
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


def load(path):
    try:
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    except FileNotFoundError:
        return None
    except Exception:
        return {"_broken": True}


# ---------------------------------------------------------------- 判据（唯一实现）

def judge(snap, today, config, project=REPO):
    rows = []
    if not isinstance(snap, dict) or snap.get("_broken"):
        return [(False, "上游快照不存在或不是 JSON —— 记「没看」，不是「没有」")]
    if str(snap.get("project") or "") != project:
        rows.append((False, "快照是「%s」的，不是「%s」的" % (snap.get("project") or "", project)))
    collected = parse_stamp(snap.get("collectedAt"))
    if collected is None:
        rows.append((False, "快照没有可读的 collectedAt —— 「没看」与「没落后」就分不开"))
    elif collected.tzinfo is None:
        rows.append((False, "collectedAt 没有时区（无法判是否过期）"))
    elif (today - collected) > timedelta(days=MAX_AGE_DAYS):
        rows.append((False, "快照已 %d 天没刷新（上限 %d 天）—— 陈快照等于没看"
                     % ((today - collected).days, MAX_AGE_DAYS)))

    if not isinstance(config, dict) or not (config.get("repos") or []):
        rows.append((False, "assets/upstream.json 空着 —— 空配置不是「全部最新」，是没人看"))
        config = {"repos": []}
    declared = {str(r.get("name") or "") for r in config.get("repos") or []
                if isinstance(r, dict) and str(r.get("name") or "").strip()}

    watch_rows = snap.get("watch") or []
    if not isinstance(watch_rows, list) or not watch_rows:
        rows.append((False, "快照里没有任何上游读数（watch 没跑成或一个仓库都没声明）"))
        watch_rows = []
    for row in watch_rows:
        name = str(row.get("name") or "")
        if name not in declared:
            rows.append((False, "快照里的上游「%s」不在 assets/upstream.json 里（账对不上）" % name))
        head = str(row.get("head") or "")
        if not head:
            rows.append((False, "上游「%s」没读到 head —— 读不到不是「没落后」" % name))
        behind = row.get("behind")
        if not isinstance(behind, int):
            rows.append((False, "上游「%s」的 behind 不是整数（%r）" % (name, behind)))
        elif behind != 0:
            rows.append((False, "上游「%s」落后 %d 个提交 —— 红在动手之前：先 sync 再干活" % (name, behind)))
    seen = {str(r.get("name") or "") for r in watch_rows}
    for name in sorted(declared - seen):
        rows.append((False, "声明了上游「%s」，快照里没有它的读数（声明了却没看）" % name))

    for dep in snap.get("deps") or []:
        if not isinstance(dep, dict):
            rows.append((False, "deps 里有非对象条目"))
            continue
        name = str(dep.get("name") or "")
        pinned = str(dep.get("pinned") or "")
        upstream = str(dep.get("upstreamVersion") or "")
        why = str(dep.get("driftWhy") or "").strip()
        wait = str(dep.get("driftWaitFor") or "").strip()
        if not pinned or not upstream:
            rows.append((False, "依赖「%s」没比出钉的版本/上游版本（钉的=%r 上游=%r）" % (name, pinned, upstream)))
            continue
        if pinned != upstream and (len(why) < 8 or not wait):
            rows.append((False, "依赖「%s」钉 %s，上游是 %s，却没在 assets/upstream.json 登记漂移"
                                "（drift.why ≥8 字 + drift.waitFor）" % (name, pinned, upstream)))

    for item in snap.get("openItems") or []:
        ident = str(item.get("id") or "")
        if not str(item.get("against") or "").strip():
            rows.append((False, "开着的出站条目 %s 没写 against（对着哪个版本报的）" % ident))
        if not str(item.get("repro") or "").strip():
            rows.append((False, "开着的出站条目 %s 没写 repro（一条能贴进终端的复现命令）" % ident))
    for item in snap.get("closedItems") or []:
        ident = str(item.get("id") or "")
        if not str(item.get("fixedIn") or "").strip():
            rows.append((False, "已关的出站条目 %s 没写 fixedIn（关要有版本）" % ident))

    if rows:
        return rows
    return [(True, "上游 %d 个都最新（behind=0），%d 条开着的缺口都带 against+repro，%d 条已关"
             % (len(watch_rows), len(snap.get("openItems") or []), len(snap.get("closedItems") or [])))]


# ---------------------------------------------------------------- 刷新

def csiv(args, timeout=180):
    cmd = [sys.executable, "-m", "csiv_runtime"] + args
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except Exception as exc:
        return None, "跑不起来：%s" % exc
    raw = (proc.stdout or "").strip()
    if not raw:
        return None, (proc.stderr or "").strip()[:200]
    decoder = json.JSONDecoder()
    for pos, char in enumerate(raw):
        if char != "{":
            continue
        try:
            return decoder.raw_decode(raw[pos:])[0], ""
        except Exception:
            continue
    return None, "输出里读不到 JSON：%s" % raw[:120]


def upstream_version(path, module=""):
    """读上游的 moon.mod version。仓库根与模块目录常常不是同一层（MTestFramework/mtest），
    所以按「根 → 模块名同名子目录 → 根下唯一的 moon.mod」依次探，探不到就返回空（空会让判据红）。"""
    cands = [os.path.join(path, "moon.mod")]
    leaf = str(module).rsplit("/", 1)[-1].strip()
    if leaf:
        cands.append(os.path.join(path, leaf, "moon.mod"))
    for cand in cands:
        try:
            text = open(cand, encoding="utf-8").read()
        except Exception:
            continue
        hit = re.search(r'(?m)^\s*version\s*=\s*"([^"]+)"', text)
        if hit:
            return hit.group(1)
    return ""


def ledger_fields():
    """出站账本是唯一带 repro 的地方（`csiv inbox/upstream` 的 JSON 里 repro 是空的）。"""
    out = {}
    try:
        text = open(".csiv/upstream/ledger.jsonl", encoding="utf-8").read()
    except Exception:
        return out
    for line in text.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            rec = json.loads(line)
        except Exception:
            continue
        ident = str(rec.get("id") or "")
        merged = dict(out.get(ident) or {})
        for key, value in rec.items():
            # 同一条会有「草稿」与「已发」两条账：后一条常常缺 repro，所以只让非空值覆盖
            if value not in (None, "", [], {}):
                merged[key] = value
        out[ident] = merged
    return out


def repro_from_body(ident):
    """账本里没有 repro 时的兜底：`upstream.report` 写出的正文里有「### 复现命令」+ 代码块。"""
    try:
        text = open(os.path.join(".csiv/upstream", ident + ".md"), encoding="utf-8").read()
    except Exception:
        return ""
    lines = text.splitlines()
    for idx, line in enumerate(lines):
        if "复现命令" not in line:
            continue
        for nxt in lines[idx + 1:]:
            if nxt.startswith("```"):
                continue
            if nxt.strip():
                return nxt.strip()[:300]
    return ""


def pinned_version(module):
    try:
        text = open("moon.mod", encoding="utf-8").read()
    except Exception:
        return ""
    hit = re.search(r'"' + re.escape(module) + r'@([^"]+)"', text)
    return hit.group(1) if hit else ""


def refresh():
    config = load(CONFIG) or {}
    repos = config.get("repos") or []
    if not repos:
        fail_("assets/upstream.json 空着 —— 先去声明要盯的上游，再写快照")
        return
    watched, err = csiv(["upstream", "watch", "--json"])
    audited, aerr = csiv(["upstream", "audit", "--json"])
    if watched is None:
        fail_("watch 没跑成：%s —— 不写快照（让判据红，不是绿）" % err)
        return
    rows = []
    for row in (watched.get("outputs") or {}).get("rows") or []:
        rows.append({"name": row.get("name"), "behind": row.get("behind"), "ahead": row.get("ahead"),
                     "head": row.get("head"), "remoteHead": row.get("remoteHead"),
                     "tagLocal": row.get("tagLocal"), "tagRemote": row.get("tagRemote"),
                     "path": row.get("path")})
    drift = {str(d.get("module") or d.get("name") or ""): d for d in (config.get("drift") or [])}
    deps = []
    for repo in repos:
        module = str(repo.get("module") or "")
        if not module:
            continue
        name = str(repo.get("name") or module)
        entry = drift.get(module) or drift.get(name) or {}
        deps.append({"name": name, "module": module,
                     "pinned": pinned_version(module),
                     "upstreamVersion": upstream_version(str(repo.get("path") or ""), module),
                     "driftWhy": entry.get("why", ""), "driftWaitFor": entry.get("waitFor", "")})
    open_items, closed_items = [], []
    ledger = ledger_fields()
    if audited is not None:
        outs = audited.get("outputs") or {}
        for item in outs.get("open") or []:
            rec = ledger.get(str(item.get("id") or "")) or {}
            open_items.append({"id": item.get("id"),
                               "against": item.get("against") or rec.get("against") or "",
                               "repro": item.get("repro") or rec.get("repro") or repro_from_body(str(item.get("id") or "")),
                               "issue": item.get("issue") or rec.get("issue") or ""})
        for item in outs.get("closed") or []:
            closed_items.append({"id": item.get("id"), "fixedIn": item.get("fixedIn") or ""})
    else:
        print("  ! audit 没跑成（%s）：出站条目留空，等下一次 --refresh" % aerr)
    snap = {"project": REPO, "collectedAt": stamp(now()), "watch": rows, "deps": deps,
            "openItems": open_items, "closedItems": closed_items,
            "note": "由 scripts/upstream_check.sh --refresh 生成（csiv upstream watch/audit 供数）"}
    with open(SNAP, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(snap, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    pass_("快照已刷新：上游 %d 个 / 依赖 %d 条 / 开着 %d 条 / 已关 %d 条"
          % (len(rows), len(deps), len(open_items), len(closed_items)))


# ---------------------------------------------------------------- 自检

def selftest():
    today = now()
    cfg = {"repos": [{"name": "mtest", "path": "x", "module": "walkzzz/mtest"}]}
    base = {"project": REPO, "collectedAt": stamp(today),
            "watch": [{"name": "mtest", "behind": 0, "head": "abc92b3"}],
            "deps": [{"name": "mtest", "module": "walkzzz/mtest", "pinned": "0.1.91", "upstreamVersion": "0.1.91"}],
            "openItems": [], "closedItems": []}

    def case(name, snap, cfg_, expect_ok):
        rows = judge(snap, today, cfg_)
        ok = all(r[0] for r in rows)
        (pass_ if ok == expect_ok else fail_)("自检 %s：%s" % (name, rows[0][1]))

    case("一致 = 绿", base, cfg, True)
    case("缺快照 = 红", None, cfg, False)
    case("快照过期 = 红",
         dict(base, collectedAt=stamp(today - timedelta(days=MAX_AGE_DAYS + 1))), cfg, False)
    case("配置空 = 红（空配置不是全部最新）", base, {"repos": []}, False)
    case("落后 2 个提交 = 红",
         dict(base, watch=[{"name": "mtest", "behind": 2, "head": "abc92b3"}]), cfg, False)
    case("声明了却没读数 = 红",
         dict(base, watch=[]), cfg, False)
    case("版本漂移没登记 = 红",
         dict(base, deps=[{"name": "mtest", "module": "walkzzz/mtest", "pinned": "0.1.91",
                           "upstreamVersion": "0.1.94"}]), cfg, False)
    case("版本漂移登记了 = 绿",
         dict(base, deps=[{"name": "mtest", "module": "walkzzz/mtest", "pinned": "0.1.91",
                           "upstreamVersion": "0.1.94",
                           "driftWhy": "0.1.94 还没发到 mooncakes", "driftWaitFor": "等 0.1.94 发布"}]), cfg, True)
    case("开着的缺口缺 repro = 红",
         dict(base, openItems=[{"id": "MT-001", "against": "0.1.91", "repro": ""}]), cfg, False)
    case("已关的缺口缺 fixedIn = 红",
         dict(base, closedItems=[{"id": "MT-001", "fixedIn": ""}]), cfg, False)
    print("SELFTEST: upstream %s" % ("10/10" if RC == 0 else "有红"))


argv = sys.argv[1:]
if "--selftest" in argv:
    selftest()
elif "--refresh" in argv:
    refresh()
else:
    rows = judge(load(SNAP), now(), load(CONFIG))
    for ok, text in rows:
        (pass_ if ok else fail_)(text)
sys.exit(RC)
PY
