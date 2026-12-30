# 交给 walkzzz/MTestFramework 的发现（2 条）

> 由 `upstream.report` 生成：正文即 issue 正文，命令即提交入口。

## MT-001 · 参数化用例无法归属到 suite：Param 没有 with_suite，add_parametrized/add_parametrized_meta 也不收 CaseMeta

## 参数化用例无法归属到 suite：Param 没有 with_suite，add_parametrized/add_parametrized_meta 也不收 CaseMeta

- 类型：能力缺口（`gap`）

### 现象

需要「把一组参数化行归到某个 suite（如 state-machine）」时没有 API：CaseMeta 有 with_suite，但 Param 的 with_* 里没有 suite；add_parametrized 与 add_parametrized_meta 的签名也不接受 CaseMeta/suite。结果是这些行只能落在 default suite，报告里读成 default::迁移合法性[...]，与同套件里的普通用例分家。

### 根因

suite 概念只挂在 CaseMeta 上，而参数化注册走的是 Param（无 suite 字段）或纯字符串轴（连 meta 都没有），两条路都到不了 CaseMeta.with_suite。

### 证据

api_baseline.mbti:798 CaseMeta::with_suite；1425-1438 Param 的全部 with_*（无 with_suite）；2137 add_parametrized(Self,String,Array[String],(String)->Unit raise)；2141 add_parametrized_meta(Self,String,Array[Param],(String)->Unit raise)。实测：walkzzz/apo.mbt 的 mtest_suite 里 7 条迁移真值注册后，报告输出 default::迁移合法性[COMPLETED->ABORTED]。

### 复现命令

```bash
grep -n 'with_suite\|Param::with_' api_baseline.mbti | head -20
```

### 建议修法

给 Param 加 with_suite(String)，或给 add_parametrized_meta 加可选 suite 参数；两者选一即可，报告里就能按 suite 归组。

---

发现于 `walkzzz/mtest 0.1.91`；本条由 csiv-runtime `upstream.report` 生成，编号 `MT-001`。

```bash
# 提交后把编号回填到 .csiv/upstream/ledger.jsonl 对应的 id 上
gh issue create -R walkzzz/MTestFramework --title "[MT-001] 参数化用例无法归属到 suite：Param 没有 with_suite，add_parametrized/add_parametrized_meta 也不收 CaseMeta" --body-file <(sed -n '/^## MT-001 /,/^---$/p' 20261230T031201-walkzzz-MTestFramework-findings.md)
```

## MT-002 · 承载 runner 的包不能叫 mtest：黑盒隐式别名 @mtest 与框架同名，--deny-warn 下编译红

## 承载 runner 的包不能叫 mtest：黑盒隐式别名 @mtest 与框架同名，--deny-warn 下编译红

- 类型：能力缺口（`gap`）

### 现象

把装配入口放在 cmd/mtest/ 时，该包的黑盒测试文件会把被测包隐式别名成 @mtest，与框架的 @mtest 撞名，编译期出 warning；CI 用 --deny-warn 时直接失败。文档没有这条提示，第一反应给 runner 起名 cmd/mtest 就会撞上。

### 根因

框架包名是 mtest，而 MoonBit 黑盒测试按被测包目录名生成隐式别名 @<pkg>，两者同名时没有消歧规则。

### 证据

实测：D:\forMoonbit\apo.mbt 里把 runner 目录命名为 cmd/mtest 时 moon check --target native --deny-warn 报同名告警；改名为 cmd/mtest_runner 后 0 错 0 警。

### 复现命令

```bash
mkdir -p cmd/mtest && printf 'fn main { println("x") }' > cmd/mtest/main.mbt && moon check --target native --deny-warn
```

### 建议修法

在 AGENT_GUIDE / USAGE_GUIDE 里加一句「承载 runner 的包不要叫 mtest/mtest_runner 之外的 mtest 前缀名」，或给出显式别名写法示例。

---

发现于 `walkzzz/mtest 0.1.91`；本条由 csiv-runtime `upstream.report` 生成，编号 `MT-002`。

```bash
# 提交后把编号回填到 .csiv/upstream/ledger.jsonl 对应的 id 上
gh issue create -R walkzzz/MTestFramework --title "[MT-002] 承载 runner 的包不能叫 mtest：黑盒隐式别名 @mtest 与框架同名，--deny-warn 下编译红" --body-file <(sed -n '/^## MT-002 /,/^---$/p' 20261230T031201-walkzzz-MTestFramework-findings.md)
```
