
<!-- path: toolchain/index.md -->
# 工具链

- [MoonBit 的构建系统](https://docs.moonbitlang.cn/toolchain/moon/index.html)：`moon`构建系统的完整手册。
- [MoonBit 的 Agent IDE](https://docs.moonbitlang.cn/toolchain/moonide/index.html)：`moon ide`（代理 IDE）的完整手册。
- [MoonBit 的 VSCode 插件](https://docs.moonbitlang.cn/toolchain/vscode/index.html)：关于 VSCode 插件的提示。

其他工具链

- [WebAssembly 工具链](https://docs.moonbitlang.cn/toolchain/wasm/index.html)：如何在 MoonBit 中使用 Wasm。
- ...

# 目录：

* [Moon 构建系统](https://docs.moonbitlang.cn/toolchain/moon/index.html)
  * [MoonBit 构建系统教程](https://docs.moonbitlang.cn/toolchain/moon/tutorial.html)
  * [运行 `.mbtx` 脚本](https://docs.moonbitlang.cn/toolchain/moon/script-mode.html)
  * [使用与发布包](https://docs.moonbitlang.cn/toolchain/moon/package-manage-tour.html)
  * [工作区支持](https://docs.moonbitlang.cn/toolchain/moon/workspace.html)
  * [`moon`的命令行帮助](https://docs.moonbitlang.cn/toolchain/moon/commands.html)
  * [模块配置](https://docs.moonbitlang.cn/toolchain/moon/module.html)
  * [包配置](https://docs.moonbitlang.cn/toolchain/moon/package.html)
  * [测量代码覆盖率](https://docs.moonbitlang.cn/toolchain/moon/coverage.html)
* [MoonBit Agent IDE](https://docs.moonbitlang.cn/toolchain/moonide/index.html)
  * [概览](https://docs.moonbitlang.cn/toolchain/moonide/index.html#overview)
  * [符号语法](https://docs.moonbitlang.cn/toolchain/moonide/index.html#symbol-syntax)
  * [`moon ide peek-def` - 查看符号定义](https://docs.moonbitlang.cn/toolchain/moonide/index.html#moon-ide-peek-def-view-symbol-definitions)
  * [`moon ide find-references` - 追踪所有用法](https://docs.moonbitlang.cn/toolchain/moonide/index.html#moon-ide-find-references-track-all-usages)
  * [`moon ide codelens` - 获取引用 CodeLens](https://docs.moonbitlang.cn/toolchain/moonide/index.html#moon-ide-codelens-get-reference-code-lenses)
  * [`moon ide outline` - 获取结构概览](https://docs.moonbitlang.cn/toolchain/moonide/index.html#moon-ide-outline-get-structural-overview)
  * [`moon ide doc` - 发现与探索 API](https://docs.moonbitlang.cn/toolchain/moonide/index.html#moon-ide-doc-discover-and-explore-apis)
* [MoonBit VSCode 插件](https://docs.moonbitlang.cn/toolchain/vscode/index.html)
  * [命令](https://docs.moonbitlang.cn/toolchain/vscode/index.html#commands)
  * [操作](https://docs.moonbitlang.cn/toolchain/vscode/index.html#actions)
  * [代码透镜](https://docs.moonbitlang.cn/toolchain/vscode/index.html#code-lens)
* [WebAssembly 集成](https://docs.moonbitlang.cn/toolchain/wasm/index.html)
  * [组件模型](https://docs.moonbitlang.cn/toolchain/wasm/index.html#component-model)
  * [自定义导出和导入](https://docs.moonbitlang.cn/toolchain/wasm/index.html#custom-export-and-import)
  * [问与答](https://docs.moonbitlang.cn/toolchain/wasm/index.html#q-a)

<!-- path: toolchain/moon/index.md -->
## Moon 构建系统

## 目录：

* [MoonBit 构建系统教程](https://docs.moonbitlang.cn/toolchain/moon/tutorial.html)
  * [先决条件](https://docs.moonbitlang.cn/toolchain/moon/tutorial.html#prerequisites)
  * [创建一个新模块](https://docs.moonbitlang.cn/toolchain/moon/tutorial.html#creating-a-new-module)
  * [理解模块目录结构](https://docs.moonbitlang.cn/toolchain/moon/tutorial.html#understanding-the-module-directory-structure)
  * [使用包](https://docs.moonbitlang.cn/toolchain/moon/tutorial.html#working-with-packages)
  * [选择目标后端](https://docs.moonbitlang.cn/toolchain/moon/tutorial.html#choosing-a-target)
  * [包导入](https://docs.moonbitlang.cn/toolchain/moon/tutorial.html#package-importing)
  * [创建和使用新包](https://docs.moonbitlang.cn/toolchain/moon/tutorial.html#creating-and-using-a-new-package)
  * [添加测试](https://docs.moonbitlang.cn/toolchain/moon/tutorial.html#adding-tests)
* [运行 `.mbtx` 脚本](https://docs.moonbitlang.cn/toolchain/moon/script-mode.html)
  * [运行 `.mbtx` 文件](https://docs.moonbitlang.cn/toolchain/moon/script-mode.html#run-a-mbtx-file)
  * [测试 `.mbtx` 脚本](https://docs.moonbitlang.cn/toolchain/moon/script-mode.html#test-a-mbtx-script)
  * [从 stdin 运行 `.mbtx` 脚本](https://docs.moonbitlang.cn/toolchain/moon/script-mode.html#run-a-mbtx-script-from-stdin)
* [使用与发布包](https://docs.moonbitlang.cn/toolchain/moon/package-manage-tour.html)
  * [设置 mooncakes.io 账户](https://docs.moonbitlang.cn/toolchain/moon/package-manage-tour.html#setup-mooncakes-io-account)
  * [设置 MoonBit 项目](https://docs.moonbitlang.cn/toolchain/moon/package-manage-tour.html#setup-moonbit-project)
  * [添加依赖](https://docs.moonbitlang.cn/toolchain/moon/package-manage-tour.html#add-dependencies)
  * [从模块导入包](https://docs.moonbitlang.cn/toolchain/moon/package-manage-tour.html#import-packages-from-module)
  * [移除依赖](https://docs.moonbitlang.cn/toolchain/moon/package-manage-tour.html#remove-dependencies)
  * [发布你的模块](https://docs.moonbitlang.cn/toolchain/moon/package-manage-tour.html#publish-your-module)
* [工作区支持](https://docs.moonbitlang.cn/toolchain/moon/workspace.html)
  * [初始化工作区](https://docs.moonbitlang.cn/toolchain/moon/workspace.html#initialize-a-workspace)
  * [添加成员](https://docs.moonbitlang.cn/toolchain/moon/workspace.html#add-members)
  * [在工作区根目录工作](https://docs.moonbitlang.cn/toolchain/moon/workspace.html#work-at-workspace-root)
  * [同步成员版本](https://docs.moonbitlang.cn/toolchain/moon/workspace.html#sync-member-versions)
* [`moon`的命令行帮助](https://docs.moonbitlang.cn/toolchain/moon/commands.html)
  * [`moon`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon)
  * [`moon new`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-new)
  * [`moon build`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-build)
  * [`moon check`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-check)
  * [`moon run`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-run)
  * [`moon test`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-test)
  * [`moon clean`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-clean)
  * [`moon fmt`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-fmt)
  * [`moon doc`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-doc)
  * [`moon info`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-info)
  * [`moon bench`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-bench)
  * [`moon add`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-add)
  * [`moon remove`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-remove)
  * [`moon install`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-install)
  * [`moon tree`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-tree)
  * [`moon login`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-login)
  * [`moon register`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-register)
  * [`moon publish`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-publish)
  * [`moon package`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-package)
  * [`moon update`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-update)
  * [`moon coverage`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-coverage)
  * [`moon coverage analyze`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-coverage-analyze)
  * [`moon coverage report`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-coverage-report)
  * [`moon coverage clean`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-coverage-clean)
  * [`moon generate-build-matrix`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-generate-build-matrix)
  * [`moon upgrade`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-upgrade)
  * [`moon shell-completion`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-shell-completion)
  * [`moon version`](https://docs.moonbitlang.cn/toolchain/moon/commands.html#moon-version)
* [模块配置](https://docs.moonbitlang.cn/toolchain/moon/module.html)
  * [名称](https://docs.moonbitlang.cn/toolchain/moon/module.html#name)
  * [版本](https://docs.moonbitlang.cn/toolchain/moon/module.html#version)
  * [依赖管理](https://docs.moonbitlang.cn/toolchain/moon/module.html#dependency-management)
  * [元信息](https://docs.moonbitlang.cn/toolchain/moon/module.html#meta-information)
  * [使用 `.moonignore` 控制发布文件](https://docs.moonbitlang.cn/toolchain/moon/module.html#publishing-files-with-moonignore)
  * [首选目标](https://docs.moonbitlang.cn/toolchain/moon/module.html#preferred-target)
  * [支持的目标](https://docs.moonbitlang.cn/toolchain/moon/module.html#supported-targets)
  * [源目录](https://docs.moonbitlang.cn/toolchain/moon/module.html#source-directory)
  * [警告列表](https://docs.moonbitlang.cn/toolchain/moon/module.html#warning-list)
  * [Rule](https://docs.moonbitlang.cn/toolchain/moon/module.html#rule)
  * [脚本](https://docs.moonbitlang.cn/toolchain/moon/module.html#scripts)
* [包配置](https://docs.moonbitlang.cn/toolchain/moon/package.html)
  * [新格式（`moon.pkg`）](https://docs.moonbitlang.cn/toolchain/moon/package.html#new-format-moon-pkg)
  * [条件导入](https://docs.moonbitlang.cn/toolchain/moon/package.html#conditional-imports)
  * [实验性包](https://docs.moonbitlang.cn/toolchain/moon/package.html#experimental-packages)
  * [名称](https://docs.moonbitlang.cn/toolchain/moon/package.html#name)
  * [格式化](https://docs.moonbitlang.cn/toolchain/moon/package.html#formatter)
  * [包类型](https://docs.moonbitlang.cn/toolchain/moon/package.html#package-type)
  * [is-main（已弃用）](https://docs.moonbitlang.cn/toolchain/moon/package.html#is-main-deprecated)
  * [导入依赖](https://docs.moonbitlang.cn/toolchain/moon/package.html#importing-dependencies)
  * [最大并发测试数](https://docs.moonbitlang.cn/toolchain/moon/package.html#maximum-concurrent-tests)
  * [条件编译](https://docs.moonbitlang.cn/toolchain/moon/package.html#conditional-compilation)
  * [支持的目标](https://docs.moonbitlang.cn/toolchain/moon/package.html#supported-targets)
  * [原生存根文件](https://docs.moonbitlang.cn/toolchain/moon/package.html#native-stub-files)
  * [链接选项](https://docs.moonbitlang.cn/toolchain/moon/package.html#link-options)
  * [Rule 和 dev_build](https://docs.moonbitlang.cn/toolchain/moon/package.html#rule-and-dev-build)
  * [警告列表](https://docs.moonbitlang.cn/toolchain/moon/package.html#warnings-list)
  * [虚拟包](https://docs.moonbitlang.cn/toolchain/moon/package.html#virtual-package)
* [测量代码覆盖率](https://docs.moonbitlang.cn/toolchain/moon/coverage.html)
  * [在测试中运行代码覆盖率](https://docs.moonbitlang.cn/toolchain/moon/coverage.html#running-code-coverage-in-tests)
  * [可视化覆盖率结果](https://docs.moonbitlang.cn/toolchain/moon/coverage.html#visualizing-the-coverage-results)
  * [跳过覆盖检查](https://docs.moonbitlang.cn/toolchain/moon/coverage.html#skipping-coverage)

<!-- path: toolchain/moonide/index.md -->
## MoonBit Agent IDE

### 概览

`moon ide` 是一套专门用于导航、理解和探索 MoonBit 代码库的 CLI 工具。它基于编译器对项目结构的理解，提供具备语义感知能力的代码发现工具。

这些命令使用语义分析而不是文本匹配，因此在代码导航任务中比基于 grep 的搜索更精确。

导航命令适用于模块、多模块工作区以及独立的 `.mbtx` 脚本。在多模块工作区中，`moon ide` 遵循各模块所配置的后端。对于单个模块，提供 `--target` 选项的命令可以选择项目检查所使用的后端。

#### 可用命令

- **`moon ide peek-def`**：在上下文中定位符号定义
- **`moon ide find-references`**：定位符号在整个项目中的所有用法
- **`moon ide rename`**：计算或应用语义重命名编辑
- **`moon ide hover`**：显示源码位置处的类型和文档
- **`moon ide outline`**：获取文件或包的结构概览
- **`moon ide analyze`**：报告公共 API 的使用次数
- **`moon ide doc`**：结合文档发现并探索 API
- **`moon ide workspace-symbols`**：搜索工作区的顶层符号
- **`moon ide codelens`**：以 JSON 返回引用 CodeLens 条目
- **`moon ide gen-symbols`**：生成包符号索引

### 符号语法

接受 `<symbol>` 参数的命令使用以下模式：

**基础符号：**

- `[@pkg.]symbol` - 包中的符号（例如 `parse_int`、`Array`）
- 如果省略 `@pkg.`，则搜索当前包和 prelude

**类型成员：**

- `[@pkg.]Type::member` - 类型方法、结构体字段、枚举变体、trait 方法
- `Trait::method for Type` - 某个类型对 trait 方法的实现
- 示例：`Array::length`、`@http.Request::new`、`Option::None`

对于当前包和标准库中的符号，包前缀 `@pkg.` 是可选的。

### `moon ide peek-def` - 查看符号定义

快速定位符号定义及其周边上下文。相比用 grep 查找声明，这种方式更快也更准确。

#### 用法

```bash
moon ide peek-def <symbol> [--loc filename[:line[:col]]]
```

**查找模式：**

1. **全局搜索**（不带 `--loc`）：使用上文描述的符号语法搜索模块或工作区。
2. **限定文件的搜索**（`--loc filename`）：将初次符号查找限定在一个文件中。
3. **源码位置查找**（`--loc filename:line[:col]`）：解析该位置处的符号，适用于局部变量、被遮蔽的名称和有歧义的符号。同时给出行号和列号时，可以省略单独的 `<symbol>` 参数。

#### 示例

```bash
$ moon ide peek-def Agent
Found 1 symbols matching 'Agent':

`pub (all) struct Agent` in package moonbitlang/maria/agent at ./agent/agent.mbt:17-47

17 | ///|
   | /// Represents an AI agent that interacts with language models and executes tools.
...|
   | pub(all) struct Agent {
...|
...| }
```

```bash
$ moon ide peek-def Agent --loc ./maria.mbt:7
Definition found at file ./maria/agent/agent.mbt
   | ///
   | /// The `Agent` struct encapsulates the complete state and behavior of an AI agent,
...|
24 | pub(all) struct Agent {
   |                 ^^^^^
   |   /// UUID generator for creating unique identifiers.
...|
```

### `moon ide find-references` - 追踪所有用法

了解一个符号在整个代码库中的使用位置和方式。

#### 用法

```bash
moon ide find-references <symbol>
moon ide find-references <token> --loc <path[:line[:col]]>
moon ide find-references --loc <path:line:col>
```

不带 `--loc` 时，该命令会在当前模块或工作区中搜索语义符号。文件形式和源码位置形式的行为与 `peek-def` 相同，并支持局部变量和被遮蔽的名称。

默认不包含定义。添加 `--include-definition` 可将其包含在内。使用 `--json` 时，每个结果还包含 `is_test` 字段，用于标识测试块和测试文件中的引用。

#### 示例

```bash
$ moon ide find-references Agent --include-definition
`pub (all) struct Agent` in package moonbitlang/maria/agent at ./agent/agent.mbt:17-47
17 | ///|
   | /// Represents an AI agent that interacts with language models and executes tools.
...|
   | pub(all) struct Agent {
...|
...| }
Found 98 references of this symbol:
./agent/agent_tool.mbt:41:8-41:13:
   | /// * `agent` : The agent instance whose tools will be enabled or disabled.
   | /// * `tool_names` : A set containing the names of tools that should be enabled.
   | ///   Tools not in this set will be disabled.
41 | pub fn Agent::set_enabled_tools(
   |        ^^^^^
   |   agent : Agent,
   |   tool_names : Set[String],
...
```

### `moon ide codelens` - 获取引用 CodeLens

返回源码文件中顶层声明的局部引用和全局引用 CodeLens 条目：

```bash
moon ide codelens path/to/file.mbt
```

输出始终为 JSON 数组。局部引用的位置包含 `is_test` 字段，范围使用从 1 开始的 `行:列-行:列` 位置。

### `moon ide outline` - 获取结构概览

快速扫描文件或包的结构，理解其组织方式。

#### 用法

```bash
moon ide outline <path/to/file_or_directory>
```

两种模式：

- `moon ide outline path/to/file.mbt` - 查看单个文件的结构
- `moon ide outline path/to/directory` - 查看包内所有 `.mbt` 文件的结构

#### 示例

**包结构** - 查看所有文件及其顶层符号：

```bash
moon ide outline .
maria.mbt:
 L05 | pub struct Maria {
       ...
 L71 | pub fn Maria::close(self : Maria) -> Unit {
       ...
 L84 | pub async fn Maria::start(self : Maria, prompt? : String) -> Unit {
```

**文件结构** - 查看单个文件的详细结构：

```bash
$ moon ide outline ./internal/readline/readline.mbt
 L0002 | priv struct Edit {
         ...
 L0008 | pub enum KeyName {
         ...
 L0045 | pub struct Key {
         ...
 L1369 | pub async fn Interface::start(self : Interface) -> Unit {
         ...
 L1383 | pub async fn Interface::read_line(self : Interface) -> String {
         ...
 L1390 | pub async fn Interface::read_key(self : Interface) -> Key {
         ...
```

### `moon ide doc` - 发现与探索 API

查询文档并发现可用的符号、包和 API。

#### 用法

```bash
moon ide doc '<query>'
```

#### 查询语法

查询语法专门用于符号和包的发现：

**空查询** - 列出可用包或符号：

- `moon ide doc ''`
  - 在模块内：显示所有可用包（包括依赖和 `moonbitlang/core`）
  - 在包内：显示当前包中的所有符号
  - 在包外：显示所有可用包

**按名称查找：**

- `moon ide doc "[@pkg.]function_name"` - 查找函数或值
- `moon ide doc "[@pkg.]TypeName"` - 查找类型（内建类型不需要前缀）
- `moon ide doc "[@pkg.]Type::member"` - 查找类型方法或字段

**包探索：**

- `moon ide doc "@pkg"` - 列出一个包中所有导出符号
- `moon ide doc "@encoding/utf8"` - 支持嵌套包
- 示例：`moon ide doc "@json"`、`moon ide doc "@buffer"`

**通配匹配（Globbing）** - 使用 `*` 通配符进行部分匹配：

- `moon ide doc "String::*rev*"` - 查找名称中包含 "rev" 的所有 String 方法
- `moon ide doc "*parse*"` - 查找名称中包含 "parse" 的所有符号

#### 示例

**搜索类型方法：**

```bash
## Search for String methods in standard library:
$ moon ide doc "String"

type String

  pub fn String::add(String, String) -> String
  # ... more methods omitted ...
```

**探索一个包：**

```bash
$ moon ide doc "@buffer"
moonbitlang/core/buffer

fn from_array(ArrayView[Byte]) -> Buffer
## ... omitted ...
```

**查询特定函数：**

```bash
$ moon ide doc "@buffer.new"
package "moonbitlang/core/buffer"

pub fn new(size_hint? : Int32) -> Buffer
  Creates ... omitted ...
```

**使用通配匹配查找相关函数：**

```bash
$ moon ide doc "String::*rev*"
package "moonbitlang/core/string"

pub fn String::rev(String) -> String
  Returns ... omitted ...
  # ... more

pub fn String::rev_find(String, StringView) -> Int32?
  Returns ... omitted ...
```

<!-- path: toolchain/vscode/index.md -->
## MoonBit VSCode 插件

MoonBit 为 Visual Studio Code 提供了一个插件，可以在 [Visual Studio 市场](https://marketplace.visualstudio.com/items?itemName=moonbit.moonbit-lang) 和 [Open VSX 仓库](https://open-vsx.org/extension/moonbit/moonbit-lang) 中找到。

### 命令

该插件提供了几个命令，可以通过 [命令面板](https://code.visualstudio.com/docs/getstarted/userinterface#_command-palette) 访问

- 选择后端：它允许你在多个后端之间切换
- 重启 MoonBit 语言服务器：它允许你重启语言服务器，以防它无响应或有一些过时的状态。
- 安装 MoonBit 工具链：手动触发安装过程。该扩展将检查已安装的 MoonBit 工具链是否与扩展的版本匹配。
- 获取 LSP 的编译器版本：它将显示扩展使用的 MoonBit 编译器版本。
- 切换多行字符串：帮助在纯文本与 MoonBit 的 [多行字符串语法](https://docs.moonbitlang.cn/language/fundamentals.html#string) 之间切换所选文本。

### 操作

该插件还提供了几个操作，可以通过 [快速修复](https://code.visualstudio.com/docs/editing/refactoring#_code-actions-quick-fixes-and-refactorings) 访问

- 添加缺失的分支：当遇到 [错误 0011](https://docs.moonbitlang.cn/language/error_codes/E0011.html) 时，它允许你填充 `match` 表达式的分支

### 代码透镜

该插件为每个顶级代码块，特别是测试块，提供代码透镜。

提供的功能包括：

- 格式化：格式化代码块
- 测试 / 基准：测试或基准测试代码块
- Debug：调试测试或 `main`。Native 后端需安装 CodeLLDB，并在 `moon.mod` 中设置 `preferred_target = "native"`。也支持 JavaScript 和 LLVM 调试。
- 更新：更新代码块中的 [快照测试](https://docs.moonbitlang.cn/language/tests.html#snapshot-tests)
- 跟踪：打开/关闭测试块的跟踪，其中每个赋值将在其旁边呈现值

<!-- path: toolchain/wasm/index.md -->
## WebAssembly 集成

MoonBit 是一种提供对 WebAssembly 进行一流支持的编程语言。

### 组件模型

查看 [本教程](https://docs.moonbitlang.cn/toolchain/wasm/component-model-tutorial.html) 了解如何在 MoonBit 中使用 [组件模型](https://component-model.bytecodealliance.org/)。

### 自定义导出和导入

查看 [FFI](https://docs.moonbitlang.cn/language/ffi.html) 部分，了解如何导入或导出函数。

### 问与答

1. 问：什么是 `spectest.print_char`

   A: 这是 MoonBit 打印的方式。它一次打印一个 UTF-16 Unicode 代码。为了可移植性，避免使用 `println`。如果这确实出现在最终结果中，请考虑使用 [`wasm-merge`](https://github.com/WebAssembly/binaryen) 或类似工具。
