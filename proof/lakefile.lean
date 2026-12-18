import Lake
open Lake DSL

/-
APO 的形式化证明工程（T077）。

为什么单独一个 lake 工程而不是藏在 scripts 里：证明要能被 `lake build` 一次跑完，
失败就是失败。放在仓库里，是为了让「我们声称的不变式」和「代码」在同一棵树里，
谁改了一边，另一边就有机会被看到（对齐靠人，见 README 的对照表）。
-/

package apo_proof where

@[default_target]
lean_lib Apo where
