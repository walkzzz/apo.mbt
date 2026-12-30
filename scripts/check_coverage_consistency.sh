#!/usr/bin/env bash
# G28（T099）：覆盖率读数的两个出口，不许各自为政。
#
# 为什么要有这一条（D155：同一个常量抄了两份，两份都烂了）：
#   T098 把本机 G7 的黄字变成了棘轮（G27 + assets/coverage-baseline.json）。可是同一个病
#   在 CI 里还站着：`.github/workflows/stable_check.yml` 的 coverage job 里
#     - 步名写着「js 口径基线 86.9%」，
#     - 注释写着「实测 2404/2766 = 86.9%」，
#     - 代码里只有一个 85% 的告警线（`COV_WARN_THRESHOLD`）+ `COV_ENFORCE: "0"`。
#   真实读数是 2501/2897 = 86.33%（stable_check #124 的日志）：分母从 2766 长到 2897，
#   步名那句 86.9% 已经烂了 0.57 点，**没人发现，因为它只打黄字**。
#   同一句话写在两个地方，两个地方都会烂——这不是「文档没更新」，是**读数没有出处**。
#
# 判据（六条，任一条不 ok 即红）：
#   1. 本机 native 基线（assets/coverage-baseline.json）可解析、有理由、pct 与 covered/all 自洽；
#   2. CI 的 js 基线（assets/coverage-baseline-js.json）同上；
#   3. CI 的 coverage job **真的在跑同一把尺子**：脚本里出现 `scripts/coverage_ratchet.sh`，
#      且 `COV_BASELINE` 指 js 基线、`COV_SUMMARY` 指 coverage-summary.txt；
#      `COV_ENFORCE` 不许在这个 job 里复活（覆盖率在 CI 不再是「可关的告警」）；
#   4. coverage job 的 `name:` / `run:` 里不许出现硬编码百分比（注释行不算：注释是历史叙述）；
#   5. README 里出现的 `A/B` 覆盖率读数必须等于两份基线之一（正面页不许贴会腐烂的数字）；
#   6. **同一把尺子在 CI 形状上真的能判**：拿 js 基线 + `Total: 2501/2897` 跑 G27 → 0；
#      掉 101 行 → 1。判据能判假，才叫判据。
#
# 用法：
#   bash scripts/check_coverage_consistency.sh           # 判（G28 正跑）
#   bash scripts/check_coverage_consistency.sh --selftest # 判据自检（在临时目录里改坏了再判）
#
# 边界：
#   - 不联网、不跑测试：只读文件 + 拿 G27 在 fixture 上复算一次。所以它判得了「接线在不在」，
#     判不了「这次 CI 的读数是不是真的」——后者由 CI 自己那一跑背书。
#   - 只认 `coverage:` 这个 job 段：别的 job 里出现百分比不归它管（G17 管文档常量）。
#   - 禁的是**硬编码百分比**，不是「不许打印覆盖率」：`${PCT}%` 这种从摘要算出来的照打。
set -uo pipefail

PY=$(command -v python3 || command -v python || true)
if [ -z "$PY" ]; then
  echo "  ✗ 没有 python，判不了覆盖率读数的一致性（记「没看」，不是「没问题」）"
  exit 1
fi

exec "$PY" - "$@" <<'PY'
import json, os, re, shutil, subprocess, sys, tempfile

ROOT = os.environ.get("RAT_ROOT", ".")
PATHS = {
    "native": os.path.join(ROOT, "assets/coverage-baseline.json"),
    "js": os.path.join(ROOT, "assets/coverage-baseline-js.json"),
    "workflow": os.path.join(ROOT, ".github/workflows/stable_check.yml"),
    "readme": os.path.join(ROOT, "README.md"),
    "ratchet": os.path.join(ROOT, "scripts/coverage_ratchet.sh"),
}


def read(path):
    try:
        with open(path, encoding="utf-8") as fh:
            return fh.read()
    except FileNotFoundError:
        return None
    except Exception:
        return None


def load(path):
    text = read(path)
    if text is None:
        return None
    try:
        return json.loads(text)
    except Exception:
        return {"_broken": True}


def fmt(x):
    return ("%.2f" % x).rstrip("0").rstrip(".")


# ---------------------------------------------------------------- 判据 1/2：一份基线的自洽

def check_baseline(name, path, data):
    if not isinstance(data, dict) or data.get("_broken"):
        return [(False, "%s 基线不存在或不是 JSON（%s）—— 读数没有出处" % (name, path))]
    rows = []
    reason = str(data.get("reason") or "").strip()
    if len(reason) < 8:
        rows.append((False, "%s 基线没写理由（≥8 字）—— 说不出为什么钉在这个数" % name))
    try:
        pct = float(data.get("pct"))
    except (TypeError, ValueError):
        return rows + [(False, "%s 基线里没有可读的 pct" % name)]
    if not (0.0 < pct <= 100.0):
        rows.append((False, "%s 基线的 pct 不在 (0, 100]：%r" % (name, pct)))
    try:
        tol = float(data.get("tolerance", 0.3))
    except (TypeError, ValueError):
        tol = -1.0
    if tol < 0:
        rows.append((False, "%s 基线的 tolerance 是负数 —— 负带宽等于「掉多少都算绿」" % name))
    try:
        covered, alln = int(data["covered"]), int(data["all"])
    except (KeyError, TypeError, ValueError):
        return rows + [(False, "%s 基线里没有可读的 covered/all" % name)]
    if alln <= 0:
        return rows + [(False, "%s 基线的 all ≤ 0（分母没了，比例无从谈起）" % name)]
    calc = covered * 100.0 / alln
    if abs(calc - pct) > 0.06:
        rows.append((False, "%s 基线的 pct %s 与 covered/all（%d/%d = %s%%）对不上 —— 一个文件里两个数"
                     % (name, fmt(pct), covered, alln, fmt(calc))))
    if not rows:
        rows.append((True, "%s 基线自洽：%s%%（%d/%d，容差 %s，理由 %d 字）"
                     % (name, fmt(pct), covered, alln, fmt(tol), len(reason))))
    return rows


# ---------------------------------------------------------------- 判据 3/4：CI 的 coverage job

def coverage_block(text):
    lines = text.splitlines()
    start = None
    for i, line in enumerate(lines):
        if re.match(r"^  coverage:\s*$", line):
            start = i
            break
    if start is None:
        return None
    body = []
    for line in lines[start + 1:]:
        if re.match(r"^  [A-Za-z0-9_-]+:\s*$", line):
            break
        body.append(line)
    return body


def check_wiring(block):
    if block is None:
        return [(False, "stable_check.yml 里找不到 `  coverage:` 这个 job —— 接线无处可查")]
    text = "\n".join(block)
    # 注释行是历史叙述（「原来是 COV_ENFORCE=0」这种句子必须能写），判据只看真跑的行。
    live = "\n".join(l for l in block if not l.strip().startswith("#"))
    rows = []
    if "scripts/coverage_ratchet.sh" not in live:
        rows.append((False, "coverage job 没有调用 scripts/coverage_ratchet.sh —— 又变回「只打黄字」了"))
    if not re.search(r"COV_BASELINE:\s*assets/coverage-baseline-js\.json", live):
        rows.append((False, "coverage job 没有把 COV_BASELINE 指向 assets/coverage-baseline-js.json —— 判的不是 CI 自己那份基线"))
    if not re.search(r"COV_SUMMARY:\s*coverage-summary\.txt", live):
        rows.append((False, "coverage job 没有把 COV_SUMMARY 指向本 job 产出的 coverage-summary.txt"))
    if "COV_ENFORCE" in live:
        rows.append((False, "coverage job 里又出现了 COV_ENFORCE —— 覆盖率在 CI 不该再是「可关的告警」"))
    if not rows:
        rows.append((True, "coverage job 跑的是同一把尺子（COV_BASELINE→js 基线、COV_SUMMARY→本 job 的摘要），COV_ENFORCE 没复活"))
    return rows


def check_no_literal_pct(block):
    if block is None:
        return []
    hits = []
    for line in block:
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        for m in re.finditer(r"\d+(?:\.\d+)?\s*%", stripped):
            hits.append((line.strip()[:70], m.group(0).strip()))
    if hits:
        return [(False, "coverage job 的 name/run 里写死了百分比 %s —— 基线数字只许活在基线文件里（%s）"
                 % (", ".join(h[1] for h in hits), hits[0][0]))]
    return [(True, "coverage job 的 name/run 里没有硬编码百分比：基线数字只活在基线文件里")]


# ---------------------------------------------------------------- 判据 5：README 的读数

def check_readme(readme, baselines):
    if not readme:
        return [(False, "README.md 读不到 —— 正面页的读数无从核对")]
    pairs = set()
    for data in baselines:
        if isinstance(data, dict) and not data.get("_broken"):
            try:
                pairs.add((int(data["covered"]), int(data["all"])))
            except (KeyError, TypeError, ValueError):
                pass
    bad = []
    for i, line in enumerate(readme.splitlines(), 1):
        if "覆盖率" not in line:
            continue
        if line.lstrip().startswith("|"):
            continue  # 门禁表里的历史叙述不归这条管
        for m in re.finditer(r"(\d{2,})/(\d{2,})", line):
            pair = (int(m.group(1)), int(m.group(2)))
            if pair not in pairs:
                bad.append("L%d 的 %s" % (i, m.group(0)))
    if bad:
        return [(False, "README 里的覆盖率读数不是基线里的数：%s —— 正面页抄数字就等于抄了一份会腐烂的账"
                 % "、".join(bad[:3]))]
    return [(True, "README 里的覆盖率读数都在基线里（两份基线共 %d 个 covered/all）" % len(pairs))]


# ---------------------------------------------------------------- 判据 6：同一把尺子在 CI 形状上能判

def ratchet_program():
    """取 G27 脚本里那段 python（`<<'PY' … PY`），本进程直接执行同一份代码。

    为什么不起 `bash` 子进程：Windows 上 python 的 `bash` 可能落到 WSL 那一个，
    它看不见 `D:\\…` 这一侧的路径，于是「同一把尺子」会以「找不到文件」的方式假红。
    取源码执行既跨平台，又保证**判据只有一份实现**（不是抄一遍规则）。
    """
    text = read(PATHS["ratchet"]) or ""
    m = re.search(r"<<'PY'\n(.*?)\nPY\n", text, re.S)
    return m.group(1) if m else None


def run_ratchet(baseline_path, summary_text):
    program = ratchet_program()
    if program is None:
        return None, "读不出 scripts/coverage_ratchet.sh 里的判据段"
    tmp = tempfile.mkdtemp(prefix="g28_")
    try:
        summary = os.path.join(tmp, "summary.txt")
        with open(summary, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(summary_text)
        env = dict(os.environ)
        env["COV_BASELINE"] = baseline_path
        env["COV_SUMMARY"] = summary
        proc = subprocess.run([sys.executable, "-"], input=program.encode("utf-8"), env=env,
                              cwd=os.path.abspath(ROOT), stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT)
        return proc.returncode, proc.stdout.decode("utf-8", "replace")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def check_ci_shape(js):
    if not isinstance(js, dict) or js.get("_broken"):
        return [(False, "js 基线读不到，判不了「同一把尺子在 CI 形状上能不能判」")]
    try:
        covered, alln = int(js["covered"]), int(js["all"])
    except (KeyError, TypeError, ValueError):
        return [(False, "js 基线里没有 covered/all，判不了 CI 形状")]
    if not os.path.exists(PATHS["ratchet"]):
        return [(False, "%s 不存在 —— 同一把尺子不在，谈不上复用" % PATHS["ratchet"])]
    rc_ok, out_ok = run_ratchet(PATHS["js"], "Total: %d/%d\n" % (covered, alln))
    rows = []
    if rc_ok != 0:
        rows.append((False, "js 基线 + 它自己的读数（%d/%d）竟然判红：%s"
                     % (covered, alln, (out_ok.strip().splitlines() or [""])[-1])))
    else:
        rows.append((True, "同一把尺子在 CI 形状上判绿（%d/%d）" % (covered, alln)))
    dropped = max(covered - 101, 0)
    rc_bad, out_bad = run_ratchet(PATHS["js"], "Total: %d/%d\n" % (dropped, alln))
    if rc_bad == 0:
        rows.append((False, "掉到 %d/%d 居然还是绿 —— 这条尺子在 CI 形状上判不了假" % (dropped, alln)))
    else:
        rows.append((True, "掉 101 行即判红（%d/%d）：判据能判假" % (dropped, alln)))
    return rows


# ---------------------------------------------------------------- 汇总

def judge():
    native = load(PATHS["native"])
    js = load(PATHS["js"])
    rows = []
    rows += check_baseline("native", PATHS["native"], native)
    rows += check_baseline("js", PATHS["js"], js)
    block = coverage_block(read(PATHS["workflow"]) or "")
    rows += check_wiring(block)
    rows += check_no_literal_pct(block)
    rows += check_readme(read(PATHS["readme"]), [native, js])
    rows += check_ci_shape(js)
    return rows


def all_ok(rows):
    return bool(rows) and all(r[0] for r in rows)


def do_judge():
    rows = judge()
    for ok, msg in rows:
        print(("  ✓ " if ok else "  ✗ ") + msg)
    return 0 if all_ok(rows) else 1


# ---------------------------------------------------------------- 自检：在临时目录里把它改坏

def selftest():
    src = os.path.abspath(ROOT)
    cases = []

    def sandbox():
        tmp = tempfile.mkdtemp(prefix="g28_case_")
        for rel in ("assets/coverage-baseline.json", "assets/coverage-baseline-js.json",
                    "scripts/coverage_ratchet.sh", ".github/workflows/stable_check.yml", "README.md"):
            dst = os.path.join(tmp, rel)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copyfile(os.path.join(src, rel), dst)
        return tmp

    def mutate(tmp, rel, fn):
        path = os.path.join(tmp, rel)
        text = open(path, encoding="utf-8").read()
        open(path, "w", encoding="utf-8", newline="\n").write(fn(text))

    def verdict(tmp):
        global ROOT, PATHS
        saved_root, saved_paths = ROOT, dict(PATHS)
        ROOT = tmp
        PATHS.update({
            "native": os.path.join(tmp, "assets/coverage-baseline.json"),
            "js": os.path.join(tmp, "assets/coverage-baseline-js.json"),
            "workflow": os.path.join(tmp, ".github/workflows/stable_check.yml"),
            "readme": os.path.join(tmp, "README.md"),
            "ratchet": os.path.join(tmp, "scripts/coverage_ratchet.sh"),
        })
        try:
            rows = judge()
        finally:
            ROOT = saved_root
            PATHS.clear()
            PATHS.update(saved_paths)
            shutil.rmtree(tmp, ignore_errors=True)
        return (0 if all_ok(rows) else 1), rows

    # ① 一致 → 绿
    rc, rows = verdict(sandbox())
    cases.append(("一致为绿", rc == 0))
    # ② 缺 js 基线 → 红
    tmp = sandbox(); os.remove(os.path.join(tmp, "assets/coverage-baseline-js.json"))
    cases.append(("缺 js 基线会红", verdict(tmp)[0] == 1))
    # ③ js 基线没理由 → 红
    tmp = sandbox()
    mutate(tmp, "assets/coverage-baseline-js.json",
           lambda t: re.sub(r'"reason":\s*"[^"]*"', '"reason": "短"', t))
    cases.append(("js 基线没理由会红", verdict(tmp)[0] == 1))
    # ④ pct 与 covered/all 对不上 → 红
    tmp = sandbox()
    mutate(tmp, "assets/coverage-baseline-js.json", lambda t: re.sub(r'"pct":\s*[0-9.]+', '"pct": 90', t))
    cases.append(("pct 与分子分母对不上会红", verdict(tmp)[0] == 1))
    # ⑤ workflow 不再指向 js 基线 → 红
    tmp = sandbox()
    mutate(tmp, ".github/workflows/stable_check.yml",
           lambda t: t.replace("COV_BASELINE: assets/coverage-baseline-js.json",
                               "COV_BASELINE: assets/coverage-baseline.json"))
    cases.append(("接线指错基线会红", verdict(tmp)[0] == 1))
    # ⑥ workflow 里塞回硬编码百分比 → 红
    tmp = sandbox()
    mutate(tmp, ".github/workflows/stable_check.yml",
           lambda t: t.replace("      - name: coverage ratchet (js 口径，与 G27 同一判据)",
                               "      - name: coverage threshold (js 口径基线 86.9%)"))
    cases.append(("步名写死百分比会红", verdict(tmp)[0] == 1))
    # ⑦ COV_ENFORCE 复活 → 红
    tmp = sandbox()
    mutate(tmp, ".github/workflows/stable_check.yml",
           lambda t: t.replace("          COV_SUMMARY: coverage-summary.txt",
                               "          COV_SUMMARY: coverage-summary.txt\n          COV_ENFORCE: \"0\""))
    cases.append(("COV_ENFORCE 复活会红", verdict(tmp)[0] == 1))
    # ⑧ README 贴了不在基线里的读数 → 红
    tmp = sandbox()
    mutate(tmp, "README.md", lambda t: t + "\n- 覆盖率 93.9%（2469/2657，本机）。\n")
    cases.append(("README 贴旧读数会红", verdict(tmp)[0] == 1))
    # ⑨ 修复后（把 ⑧ 那行删掉）→ 绿（对照组）
    tmp = sandbox()
    cases.append(("删掉旧读数即转绿", verdict(tmp)[0] == 0))

    ok = sum(1 for _, good in cases if good)
    for name, good in cases:
        print(("  ✓ " if good else "  ✗ ") + name)
    print("SELFTEST: coverage-consistency %d/%d" % (ok, len(cases)))
    return 0 if ok == len(cases) else 1


if __name__ == "__main__":
    args = sys.argv[1:]
    if "--selftest" in args:
        sys.exit(selftest())
    sys.exit(do_judge())
PY
