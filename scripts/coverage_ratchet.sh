#!/usr/bin/env bash
# G27（T098）：覆盖率棘轮 —— 数字只许升，不许悄悄降。
#
# 为什么要有这一条（D150 的第二次形）：
#   G7 一直在测覆盖率，也一直在**打印**它。可是它只告警：低于 90% 打一行 `!`，只有
#   `COV_ENFORCE=1` 才阻断。于是「覆盖率掉下来」这件事在默认路径上是**绿的**——
#   T095 那一轮就从 93.3% 掉到 87.5%，全量门禁照样 rc=0，只在日志里留了一行黄字。
#   这正是本仓库反复登记的那一类病：**判据打印了，但没人必须读**。
#
# 口径（与 csiv 的文档棘轮同源）：
#   1. 基线落盘 `assets/coverage-baseline.json`（covered/all/pct/tolerance/reason）。
#   2. 当期读数**低于基线 - tolerance** → 红（点名掉了几个点）。
#   3. 当期读数**高于基线 + tolerance** → 也红：**涨了就得重钉基线**，否则基线会腐烂成
#      一个低值，下一次掉回去就没人发现。抬高必须带理由（`--update --reason`）。
#   4. 基线不存在 / 解析不出 / 没理由 —— 全红：「没钉基线」不是「没有退化」。
#
# 用法：
#   bash scripts/coverage_ratchet.sh                 # 判（G27 正跑；读 _build/coverage-summary.txt）
#   bash scripts/coverage_ratchet.sh --update --reason "补了 X 的用例"   # 重钉基线（只许抬高）
#   bash scripts/coverage_ratchet.sh --selftest       # 判据自检（不碰真实基线）
#
# 边界：
#   - 只判**总量的比例**，判不了「哪几行没被测到」（那是 G7 的 caret 清单与人的事）。
#   - 不跑测试：读 G7 已经产出的摘要。摘要缺失按红处理（「没看」不是「没退化」）。
#   - tolerance 是抗抖动带宽（默认 0.3 个百分点）：同一份代码两次采集会因为编译器内联
#     与用例执行顺序有零点几点的浮动，把带宽设 0 会把门禁变成掷骰子。
set -uo pipefail

PY=$(command -v python3 || command -v python || true)
if [ -z "$PY" ]; then
  echo "  ✗ 没有 python，判不了覆盖率棘轮（记「没看」，不是「没退化」）"
  exit 1
fi

exec "$PY" - "$@" <<'PY'
import json, os, sys, tempfile
from datetime import datetime

PATHS = {
    "baseline": os.environ.get("COV_BASELINE", "assets/coverage-baseline.json"),
    "summary": os.environ.get("COV_SUMMARY", "_build/coverage-summary.txt"),
}
DEFAULT_TOLERANCE = 0.3


def load(path):
    try:
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    except FileNotFoundError:
        return None
    except Exception:
        return {"_broken": True}


def parse_summary(text):
    """从 `moon coverage report -f summary` 的 Total 行取 (covered, all)。"""
    for line in (text or "").splitlines():
        if not line.startswith("Total:"):
            continue
        rest = line.split("Total:", 1)[1].strip()
        if not rest:
            return None
        frac = rest.split()[0]
        if "/" not in frac:
            return None
        a, b = frac.split("/", 1)
        try:
            covered, alln = int(a), int(b)
        except ValueError:
            return None
        if alln <= 0:
            return None
        return covered, alln
    return None


def read_summary(path):
    try:
        with open(path, encoding="utf-8") as fh:
            return fh.read()
    except Exception:
        return None


def fmt(x):
    return ("%.2f" % x).rstrip("0").rstrip(".")


def pct_of(covered, alln):
    return covered * 100.0 / alln


# ---------------------------------------------------------------- 判据（唯一实现）

def judge(baseline, summary_text, summary_path=None):
    """返回 [(ok, msg)]：字面判据逐条；任一条不 ok 即整体红。"""
    summary_path = summary_path or PATHS["summary"]
    rows = []
    if not isinstance(baseline, dict) or baseline.get("_broken"):
        return [(False, "覆盖率基线不存在或不是 JSON —— 没钉基线不是「没退化」")]
    reason = str(baseline.get("reason") or "").strip()
    if len(reason) < 8:
        rows.append((False, "基线没写理由（≥8 字）—— 说不清为什么钉在这个数，就不是基线"))
    try:
        base_pct = float(baseline.get("pct"))
    except (TypeError, ValueError):
        return rows + [(False, "基线里没有可读的 pct")]
    if not (0.0 < base_pct <= 100.0):
        rows.append((False, "基线的 pct 不在 (0, 100] 里：%r" % base_pct))
    try:
        tol = float(baseline.get("tolerance", DEFAULT_TOLERANCE))
    except (TypeError, ValueError):
        tol = DEFAULT_TOLERANCE
    if tol < 0:
        rows.append((False, "tolerance 是负数：%r —— 负带宽等于「掉多少都算绿」" % tol))

    if summary_text is None:
        return rows + [(False, "%s 不存在 —— 覆盖率的数字读不到（先跑 G7）" % summary_path)]
    parsed = parse_summary(summary_text)
    if parsed is None:
        return rows + [(False, "摘要有，但读不出 Total 行 —— 没看不是没退化")]
    covered, alln = parsed
    now_pct = pct_of(covered, alln)
    drop = base_pct - now_pct
    rise = now_pct - base_pct

    if drop > tol:
        rows.append((False, "覆盖率 %s%%（%d/%d）比基线 %s%% 掉了 %s 点（容差 %s）—— 掉了就得说，不许只打黄字"
                     % (fmt(now_pct), covered, alln, fmt(base_pct), fmt(drop), fmt(tol))))
    elif rise > tol:
        rows.append((False, "覆盖率涨到 %s%%（%d/%d），比基线 %s%% 高 %s 点却没重钉 —— 涨了要抵账，否则基线腐烂成低值"
                     % (fmt(now_pct), covered, alln, fmt(base_pct), fmt(rise))))
    else:
        rows.append((True, "覆盖率 %s%%（%d/%d）在基线 %s%% 的 ±%s 点内"
                     % (fmt(now_pct), covered, alln, fmt(base_pct), fmt(tol))))
    return rows


def all_ok(rows):
    return bool(rows) and all(r[0] for r in rows)


# ---------------------------------------------------------------- 三个入口

def do_judge():
    rows = judge(load(PATHS["baseline"]), read_summary(PATHS["summary"]))
    for ok, msg in rows:
        print(("  ✓ " if ok else "  ✗ ") + msg)
    return 0 if all_ok(rows) else 1


def do_update(reason, baseline_path, summary_path):
    baseline = load(baseline_path)
    parsed = parse_summary(read_summary(summary_path))
    if parsed is None:
        print("  ✗ 读不到当期覆盖率（%s），不能重钉" % summary_path)
        return 1
    covered, alln = parsed
    now_pct = pct_of(covered, alln)
    old_pct = None
    if isinstance(baseline, dict) and not baseline.get("_broken"):
        try:
            old_pct = float(baseline.get("pct"))
        except (TypeError, ValueError):
            old_pct = None
    if old_pct is not None and now_pct < old_pct - 1e-9:
        print("  ✗ 今 %s%% 比基线 %s%% 低：棘轮只许抬，降了先修回来再重钉" % (fmt(now_pct), fmt(old_pct)))
        return 1
    if len(str(reason or "").strip()) < 8:
        print("  ✗ 重钉必须带理由（≥8 字）：--update --reason \"…\"")
        return 1
    try:
        tol = float((baseline or {}).get("tolerance", DEFAULT_TOLERANCE)) if isinstance(baseline, dict) else DEFAULT_TOLERANCE
    except (TypeError, ValueError):
        tol = DEFAULT_TOLERANCE
    data = {
        "note": "G27 覆盖率棘轮基线：数字只许升；掉超过 tolerance 点即红。covered/all 是钉基线时的分子分母，判据用的是 pct。",
        "measuredAt": datetime.now().astimezone().date().isoformat(),
        "covered": covered,
        "all": alln,
        "pct": round(now_pct, 2),
        "tolerance": tol,
        "reason": str(reason).strip(),
    }
    tmp = baseline_path + ".tmp"
    with open(tmp, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    os.replace(tmp, baseline_path)
    print("  ✓ 基线已重钉：%s%%（%d/%d，容差 %s 点）→ %s"
          % (fmt(now_pct), covered, alln, fmt(tol), baseline_path))
    return 0


def do_selftest():
    good_reason = "第八十二轮首次钉基线：把只告警换成只许升"
    base = {"pct": 93.0, "covered": 930, "all": 1000, "tolerance": 0.3, "reason": good_reason}
    text = lambda a, b: "core/x.mbt: 1/2\n\nTotal: %d/%d\n" % (a, b)
    cases = [
        ("一致 = 绿", base, text(930, 1000), True),
        ("掉 0.5 点 = 红", base, text(925, 1000), False),
        ("掉 0.2 点（容差内）= 绿", base, text(928, 1000), True),
        ("缺基线 = 红", None, text(930, 1000), False),
        ("基线没理由 = 红", dict(base, reason="短"), text(930, 1000), False),
        ("缺摘要 = 红", base, None, False),
        ("摘要读不出 Total = 红", base, "core/x.mbt: 1/2\n", False),
        ("涨 1 点没重钉 = 红", base, text(940, 1000), False),
        ("涨了并已重钉 = 绿", dict(base, pct=94.0), text(940, 1000), True),
        ("分母为 0 = 红", base, "Total: 0/0\n", False),
    ]
    rc = 0
    for name, baseline, summary, want in cases:
        rows = judge(baseline, summary, "fixture/coverage-summary.txt")
        ok = all_ok(rows)
        # 自检里要看到的是「哪一条判据把它判掉的」，所以取第一条红，没有红才取最后一条
        detail = next((m for okk, m in rows if not okk), (rows[-1][1] if rows else "（无判据行）"))
        if ok == want:
            print("  ✓ 自检 %s（%s）" % (name, detail))
        else:
            rc = 1
            print("  ✗ 自检 %s 不成立（want_ok=%s，得到 %s）" % (name, want, ok))

    # 第十一条：棘轮不许降（在临时副本上试 --update）
    with tempfile.TemporaryDirectory() as tmp:
        base_path = os.path.join(tmp, "baseline.json")
        sum_path = os.path.join(tmp, "summary.txt")
        with open(base_path, "w", encoding="utf-8") as fh:
            json.dump(dict(base, pct=95.0), fh)
        with open(sum_path, "w", encoding="utf-8") as fh:
            fh.write(text(930, 1000))
        quiet = _mute()
        rc_update = quiet(do_update)("想把基线降下来", base_path, sum_path)
        kept = load(base_path)
        still = isinstance(kept, dict) and abs(float(kept.get("pct", 0)) - 95.0) < 1e-9
        if rc_update != 0 and still:
            print("  ✓ 自检 --update 不许降（基线仍 95%%，退出码 %d）" % rc_update)
        else:
            rc = 1
            print("  ✗ 自检 --update 把基线降下去了（rc=%d，基线 pct=%r）" % (rc_update, (kept or {}).get("pct")))

    total = len(cases) + 1
    print("SELFTEST: coverage %d/%d" % (total - (1 if rc else 0), total))
    return rc


class _mute:
    """临时吞掉 stdout（自检里的 --update 不该把「拒绝」印成正跑输出）。"""

    def __init__(self):
        self._saved = None

    def __enter__(self):
        self._saved = sys.stdout
        sys.stdout = open(os.devnull, "w")
        return self

    def __exit__(self, *exc):
        sys.stdout.close()
        sys.stdout = self._saved
        return False

    def __call__(self, fn):
        def wrapper(*a, **kw):
            with self:
                return fn(*a, **kw)
        return wrapper


def main(argv):
    args = list(argv)
    if "--selftest" in args:
        return do_selftest()
    if "--update" in args:
        reason = ""
        if "--reason" in args:
            i = args.index("--reason")
            if i + 1 < len(args):
                reason = args[i + 1]
        return do_update(reason, PATHS["baseline"], PATHS["summary"])
    return do_judge()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
PY
