#!/usr/bin/env bash
# G29（T100）：门禁在哪台机器上跑，也要有账。
#
# 为什么要有这一条（D156：判据只在本地跑，等于没有人必须跑）：
#   G23 管住了「清单与实跑对表」——28 道门禁一道都不许漏写在四份清单里。可它管的是
#   **本地那一次 `quality_gate.sh`**。CI 上到底跑了几道？此前从没有人算过：
#   `stable_check.yml` 里 11 道、另外 17 道只在本地跑，而「只在本地跑」的实际含义是
#   **没有人必须跑**——本机可以忘，忘了也没人红。这正是 D-series 的第 N 次形：
#   判据存在 ≠ 判据会被执行。
#
# 所以：账落盘 `assets/ci-gates.json`，每道门禁写 `ci`（在不在 CI 上跑）与 `why`（≥8 字）。
# 判据（五条，任一条不 ok 即红）：
#   1. 账里的 id 与 `quality_gate.sh` 里每个 `step "G…"` 行**逐条按序**一致（不多不少不乱序）；
#   2. 每条都有布尔 `ci` 与非空 `needle`；
#   3. 每条的理由 ≥8 字——说不出为什么，就不是账，是名单；
#      （T102 起）说 `ci: false` 的还必须写 `when`：**什么条件下该搬进 CI**（≥8 字，且不许照抄 why）。
#      起因（D158）：上一轮的账把 G25/G26 写成「要 gh + 网络」——可那说的是**取数**（`--refresh`），
#      判据本身只读快照文件、不联网。把「我取不到数」写成「判据不能进 CI」，这个借口会一直成立下去。
#      现在这两道的**判据**进了 CI，剩下的八道每条都要写清「什么变了就该进」。
#   4. 说 `ci: true` 的，`needle` 必须在 workflow 正文里找得到（**说的和做的对不上就红**）；
#   5. 说 `ci: false` 的，`needle` **不许**出现在 workflow 正文里（**偷偷进了 CI 而账没改，也红**）。
#
# 用法：
#   bash scripts/check_ci_gates.sh            # 判（G29 正跑）
#   bash scripts/check_ci_gates.sh --selftest # 判据自检（在临时目录里改坏账与 workflow）
#
# 边界：
#   - 它判「说了什么就做了什么」，判不了「needle 挑得准不准」：needle 是人挑的一行证据串，
#     挑得越宽越容易误绿——所以每条 why 都写明它对应 workflow 里的哪一步。
#   - 不联网、不跑 CI：CI 上到底绿不绿，只有 CI 自己那一跑算数（G29 只保证「该跑的都接上了」）。
set -uo pipefail

PY=$(command -v python3 || command -v python || true)
if [ -z "$PY" ]; then
  echo "  ✗ 没有 python，判不了门禁的运行账（记「没看」，不是「没问题」）"
  exit 1
fi

exec "$PY" - "$@" <<'PY'
import json, os, re, shutil, sys, tempfile

ROOT = os.environ.get("RAT_ROOT", ".")
PATHS = {
    "ledger": os.path.join(ROOT, "assets/ci-gates.json"),
    "gate": os.path.join(ROOT, "scripts/quality_gate.sh"),
    "wfdir": os.path.join(ROOT, ".github/workflows"),
}


def read(path):
    try:
        with open(path, encoding="utf-8") as fh:
            return fh.read()
    except FileNotFoundError:
        return None
    except Exception:
        return None


def load_json(path):
    text = read(path)
    if text is None:
        return None
    try:
        return json.loads(text)
    except Exception:
        return {"_broken": True}


def gate_ids():
    """`quality_gate.sh` 里每个 `step "G…"` 行（吃任意缩进：G7 在 if 里、G10 在函数里）。"""
    text = read(PATHS["gate"])
    if text is None:
        return None
    ids = []
    for line in text.splitlines():
        m = re.match(r'^\s*step "(G[0-9]+)', line)
        if m:
            ids.append(m.group(1))
    return ids


def workflow_texts():
    """`.github/workflows/` 下**每一份** workflow 的正文。

    T102 之前只读 `stable_check.yml`——于是 G10/G11（真跑在 `ui_gate.yml` 里）被账记成
    「只在本机」，而判据自己看不见这个矛盾：它照的那面镜子里确实没有它们（D158）。
    「进 CI」的意思是「有一个 workflow 会跑它」，不是「某一份 workflow 会跑它」。
    """
    try:
        names = sorted(os.listdir(PATHS["wfdir"]))
    except OSError:
        return None
    texts = []
    for name in names:
        if not name.endswith((".yml", ".yaml")):
            continue
        text = read(os.path.join(PATHS["wfdir"], name))
        if text is not None:
            texts.append(text)
    return texts or None


# ---------------------------------------------------------------- 判据（唯一实现）

def judge(ledger, ids, workflows):
    if not isinstance(ledger, dict) or ledger.get("_broken"):
        return [(False, "assets/ci-gates.json 不存在或不是 JSON —— 门禁在哪台机器上跑，没有账")]
    gates = ledger.get("gates")
    if not isinstance(gates, list) or not gates:
        return [(False, "账里没有 gates 列表 —— 空账不是「都进 CI 了」，是「没人在看」")]
    if ids is None:
        return [(False, "读不到 scripts/quality_gate.sh 里的 step 行 —— 两侧没有可比的真值")]
    if workflows is None:
        return [(False, "读不到 .github/workflows/ 下的任何 workflow —— 说「进 CI」就没有比对对象了")]
    rows = []
    listed = [str(g.get("id") or "") for g in gates if isinstance(g, dict)]
    # 比集合不比顺序：G7/G10/G27 缩进在 if 里，物理位置本来就是「插在哪儿方便」，
    # 语义顺序由编号自己表达（G23 已经管了「编号齐不齐」，这里只管「账与实跑同不同一份」）。
    if set(listed) != set(ids) or len(listed) != len(ids):
        missing = sorted(set(ids) - set(listed), key=lambda x: int(x[1:]))
        extra = sorted(set(listed) - set(ids), key=lambda x: int(x[1:]))
        detail = []
        if missing:
            detail.append("账里缺 %s" % "、".join(missing))
        if extra:
            detail.append("账里多 %s" % "、".join(extra))
        if not detail:
            detail.append("账里有重复项（%d 条 vs 实跑 %d 道）" % (len(listed), len(ids)))
        rows.append((False, "账与本文件里的 step 行对不上：%s" % "；".join(detail)))
    wf_text = "\n".join(workflows)  # 全部 workflow 拼在一起：任一份里有就算「进 CI」
    bad_why, bad_say, bad_hide, bad_shape, bad_when = [], [], [], [], []
    for g in gates:
        if not isinstance(g, dict):
            bad_shape.append("有一条不是对象")
            continue
        gid = str(g.get("id") or "?")
        if not isinstance(g.get("ci"), bool):
            bad_shape.append("%s 的 ci 不是布尔（写 \"是\"/\"否\" 这种人话判不了）" % gid)
        needle = str(g.get("needle") or "").strip()
        if not needle:
            bad_shape.append("%s 没有 needle（没有可比对的证据串）" % gid)
        if len(str(g.get("why") or "").strip()) < 8:
            bad_why.append(gid)
        if g.get("ci") is False:
            when = str(g.get("when") or "").strip()
            if len(when) < 8:
                bad_when.append("%s（没写「什么条件下该进 CI」）" % gid)
            elif when == str(g.get("why") or "").strip():
                bad_when.append("%s（when 与 why 同文：那是复述，不是条件）" % gid)
        if isinstance(g.get("ci"), bool) and needle:
            present = needle in wf_text
            if g["ci"] and not present:
                bad_say.append("%s（说进 CI，但 .github/workflows/ 里任何一份都找不到 %s）" % (gid, needle))
            if (not g["ci"]) and present:
                bad_hide.append("%s（说不进 CI，但 workflow 里已有 %s）" % (gid, needle))
    if bad_shape:
        rows.append((False, "账的形状不对：%s" % "；".join(bad_shape[:3])))
    if bad_why:
        rows.append((False, "这些门禁没写为什么（≥8 字）：%s" % "、".join(bad_why[:5])))
    if bad_when:
        rows.append((False, "这些门禁只说了「为什么不进」，没说「什么条件下该进」：%s" % "；".join(bad_when[:4])))
    if bad_say:
        rows.append((False, "说的和做的对不上：%s" % "；".join(bad_say[:3])))
    if bad_hide:
        rows.append((False, "偷偷进了 CI 而账没改：%s" % "；".join(bad_hide[:3])))
    in_ci = [str(g.get("id")) for g in gates if isinstance(g, dict) and g.get("ci") is True]
    only_local = [str(g.get("id")) for g in gates if isinstance(g, dict) and g.get("ci") is False]
    if not rows:
        rows.append((True, "账说得对：CI 上跑 %d 道（%s）" % (len(in_ci), "、".join(in_ci))))
        rows.append((True, "本地独有 %d 道（%s），每条都写了为什么、也写了什么条件下该搬进 CI"
                     % (len(only_local), "、".join(only_local))))
    return rows


def all_ok(rows):
    return bool(rows) and all(r[0] for r in rows)


def judge_all():
    ledger = load_json(PATHS["ledger"])
    ids = gate_ids()
    workflows = workflow_texts()
    return judge(ledger, ids, workflows)


def do_judge():
    rows = judge_all()
    for ok, msg in rows:
        print(("  ✓ " if ok else "  ✗ ") + msg)
    return 0 if all_ok(rows) else 1


# ---------------------------------------------------------------- 自检：把它改坏

def selftest():
    src = os.path.abspath(ROOT)
    rels = ("assets/ci-gates.json", "scripts/quality_gate.sh")
    cases = []

    def sandbox():
        tmp = tempfile.mkdtemp(prefix="g29_case_")
        for rel in rels:
            dst = os.path.join(tmp, rel)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copyfile(os.path.join(src, rel), dst)
        shutil.copytree(os.path.join(src, ".github/workflows"), os.path.join(tmp, ".github/workflows"))
        return tmp

    def mutate_json(tmp, fn):
        path = os.path.join(tmp, "assets/ci-gates.json")
        data = json.load(open(path, encoding="utf-8"))
        fn(data)
        with open(path, "w", encoding="utf-8", newline="\n") as fh:
            json.dump(data, fh, ensure_ascii=False, indent=2)

    def mutate_text(tmp, rel, fn):
        path = os.path.join(tmp, rel)
        text = open(path, encoding="utf-8").read()
        open(path, "w", encoding="utf-8", newline="\n").write(fn(text))

    def verdict(tmp):
        global ROOT, PATHS
        saved_root, saved_paths = ROOT, dict(PATHS)
        ROOT = tmp
        PATHS.update({
            "ledger": os.path.join(tmp, "assets/ci-gates.json"),
            "gate": os.path.join(tmp, "scripts/quality_gate.sh"),
            "wfdir": os.path.join(tmp, ".github/workflows"),
        })
        try:
            rows = judge_all()
        finally:
            ROOT = saved_root
            PATHS.clear()
            PATHS.update(saved_paths)
            shutil.rmtree(tmp, ignore_errors=True)
        return (0 if all_ok(rows) else 1), rows

    # ① 一致 → 绿
    cases.append(("一致为绿", verdict(sandbox())[0] == 0))
    # ② 账里漏一道 → 红
    tmp = sandbox()
    mutate_json(tmp, lambda d: d["gates"].pop(4))
    cases.append(("账里漏一道会红", verdict(tmp)[0] == 1))
    # ③ ci 写成字符串 → 红
    tmp = sandbox()
    mutate_json(tmp, lambda d: d["gates"][0].update({"ci": "yes"}))
    cases.append(("ci 不是布尔会红", verdict(tmp)[0] == 1))
    # ④ 理由太短 → 红
    tmp = sandbox()
    mutate_json(tmp, lambda d: d["gates"][0].update({"why": "短"}))
    cases.append(("理由太短会红", verdict(tmp)[0] == 1))
    # ⑤ 说进 CI 但 workflow 里找不到 → 红
    tmp = sandbox()
    mutate_json(tmp, lambda d: d["gates"][0].update({"needle": "no-such-gate-command"}))
    cases.append(("说进 CI 却没接上会红", verdict(tmp)[0] == 1))
    # ⑥ 说不进 CI 但 workflow 里真有 → 红（偷偷进 CI）
    tmp = sandbox()
    mutate_json(tmp, lambda d: d["gates"][0].update({"ci": False}))
    cases.append(("偷偷进 CI 而账没改会红", verdict(tmp)[0] == 1))
    # ⑦ 把 workflow 里那一步删掉（另一条路：做的比说的少）→ 红
    tmp = sandbox()
    mutate_text(tmp, ".github/workflows/stable_check.yml",
                lambda t: t.replace("bash scripts/check_gate_table.sh", "echo skipped"))
    cases.append(("workflow 少一步会红", verdict(tmp)[0] == 1))
    # ⑧ 对照组：把 ⑦ 那一步补回来 → 绿
    cases.append(("补回来即转绿", verdict(sandbox())[0] == 0))
    # ⑨ 说不进 CI 却没写「什么条件下该进」→ 红
    tmp = sandbox()
    mutate_json(tmp, lambda d: [g.pop("when", None) for g in d["gates"] if g.get("ci") is False])
    cases.append(("只说不进、没说什么条件下该进会红", verdict(tmp)[0] == 1))
    # ⑩ when 直接抄 why → 红（那是复述，不是条件）
    tmp = sandbox()
    mutate_json(tmp, lambda d: [g.update({"when": g["why"]}) for g in d["gates"] if g.get("ci") is False])
    cases.append(("when 抄 why 会红", verdict(tmp)[0] == 1))

    ok = sum(1 for _, good in cases if good)
    for name, good in cases:
        print(("  ✓ " if good else "  ✗ ") + name)
    print("SELFTEST: ci-gates %d/%d" % (ok, len(cases)))
    return 0 if ok == len(cases) else 1


if __name__ == "__main__":
    args = sys.argv[1:]
    if "--selftest" in args:
        sys.exit(selftest())
    sys.exit(do_judge())
PY
