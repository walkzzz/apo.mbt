# 交给 walkzzz/MTestFramework 的发现（1 条）

> 由 `upstream.report` 生成：正文即 issue 正文，命令即提交入口。

## MT-003 · 仓库根没有 moon.mod：模块在 mtest/ 子目录，下游按仓库根读版本读不到

## 仓库根没有 moon.mod：模块在 mtest/ 子目录，下游按仓库根读版本读不到

- 类型：能力缺口（`gap`）

### 现象

下游工具（含 csiv upstream watch 与本仓库的 G26）按「仓库根 > moon.mod > version」取上游版本。MTestFramework 根目录没有 moon.mod，模块在 mtest/ 子目录，于是按根读会拿到空串——版本比对、漂移检测、tag 与版本对齐全部无从谈起，而空串在判据里既可能是「没前进」也可能是「没看过」，两种读法都错。

### 根因

包（mtest）与仓库（MTestFramework）不同层：仓库根是工程/多模块容器，moon.mod 只存在于子目录。任何按仓库根取元数据的调用方都必须先猜到子目录名。

### 证据

D:/forMoonbit365/MTestFramework 根无 moon.mod；mtest/moon.mod 里 version = "0.1.94"。apo.mbt 的 scripts/upstream_check.sh 首版按根读，快照里 upstreamVersion 读成空，判据红在「依赖「mtest」没比出钉的版本/上游版本（钉的=0.1.91 上游=）」；改成「根 → 模块名同名子目录」多路径探测后才比出 0.1.91 vs 0.1.94。

### 复现命令

```bash
test -f moon.mod || echo "根上没有 moon.mod（模块在 mtest/ 子目录）"
```

### 建议修法

二选一：① 在仓库根放一个只有 name/version 的 moon.mod（或说明性 README「模块在 mtest/」并让工具读 mtest/moon.mod）；② 在 README/AGENT_GUIDE 里明确写「本仓库是多模块容器，模块目录=mtest」，让所有下游不必猜。

---

发现于 `walkzzz/mtest 0.1.91`；本条由 csiv-runtime `upstream.report` 生成，编号 `MT-003`。

```bash
# 提交后把编号回填到 .csiv/upstream/ledger.jsonl 对应的 id 上
gh issue create -R walkzzz/MTestFramework --title "[MT-003] 仓库根没有 moon.mod：模块在 mtest/ 子目录，下游按仓库根读版本读不到" --body-file <(sed -n '/^## MT-003 /,/^---$/p' 20261230T060815-walkzzz-MTestFramework-findings.md)
```
