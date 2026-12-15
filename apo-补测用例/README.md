# apo.mbt 补测用例（按《测试系统理论》10.1 落地）

本目录是 2026-12-07 对 `D:\forMoonbit\apo.mbt` 做全面测试时新增的用例，
全部在冻结快照上跑通（除另行标注的缺陷凭证）。测试口径对应理论第 10.1 节的四层落地映射。

## 文件与用途

| 文件 | 安装位置（仓库内路径） | 覆盖目标 |
| --- | --- | --- |
| `core-engine-cmd_guard_test.mbt` | `core/engine/cmd_guard_test.mbt` | 16 个斜杠命令的参数守卫矩阵（engine.mbt 的 9 个用法错误分支）+ 审计 limit 边界 |
| `core-engine-human_op_wbtest.mbt` | `core/engine/human_op_wbtest.mbt` | FR-020「接收先验签」：篡改/未签名人工报文必须被拒且不留痕 |
| `core-engine-leader_slave_failure_test.mbt` | `core/engine/leader_slave_failure_test.mbt` | FR-008/FR-011：主从部分失败继续仲裁、全员失败上报人工不伪造结果 |
| `core-llm-remote_wbtest.mbt` | `core/llm/remote_wbtest.mbt` | LLM 响应逐层畸形（choices/message/content）不留半解析态 |
| `core-orchestration-encapsulate_wbtest.mbt` | `core/orchestration/encapsulate_wbtest.mbt` | 虚拟复合 Agent 封装时跳过已卸载成员 |

## 安装方式

在仓库根目录把文件按上表改名放回对应包，然后：

```powershell
moon test      # 预期：200 个用例，197 通过
```

`_wbtest.mbt` 是白盒用例，必须放在同名包目录下；`_test.mbt` 是黑盒用例。

## 已知缺陷目录

`已知缺陷/D1_回归用例_修复后应转绿.mbt.txt` 是 D1（吊销凭证可被重注册绕过）的回归用例，
修复前运行必然失败，因此以 `.txt` 后缀存放、不进入编译。修复 D1 后改名为
`core/engine/d1_lifecycle_test.mbt` 应转绿。

`已知缺陷/D1_吊销后重注册探针.mbt.txt` 是取证用的打印探针，输出：

```
after_revoke_registry => removed
re_register_after_revoke => | Agent 已接入：a-1（文档Agent）身份码 G185-AG-2f8f 凭证 CRED-73a6ef3f
lifecycle_status_after_re_register => Revoked
registry_state => registered
```