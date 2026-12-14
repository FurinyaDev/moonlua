# MoonLua

**纯 MoonBit 实现的嵌入式、确定性、沙盒化 Lua 5.3 运行时与 Host-FFI 引擎（支持 WASM / Native / JS 多目标编译）**

An embeddable, sandboxed, deterministic Lua 5.3 runtime and Host-FFI engine written in pure MoonBit.

> 2026 MoonBit 开源黑客松（十二月赛季）参赛项目。

## 快速运行与复现（Quickstart）

工具链：`moon 0.1.20261207`（差分对拍需系统安装 `lua5.3`）。

```bash
# 1. 三目标黑盒单元测试（WASM / Native / JS）
moon test
moon test --target native
moon test --target js

# 2. 运行内置 CLI 演示或执行任意 Lua 5.3 片段
moon run cmd/main
moon run cmd/main -- --eval 'print(-7 // 3, -7 % 3)'
moon run cmd/main -- --max-steps 100 --eval 'while true do end'

# 3. 与官方 /usr/bin/lua5.3 自动差分对拍（41 个语义用例 + 3 个沙盒资源守卫）
python3 tools/diff_lua53.py --target native

# 4. 复现 Native / WASM / JS 基准测试（结果写入 docs/BENCHMARKS.md）
python3 tools/run_bench.py
```

## 当前已实现范围（Implemented）

- **词法与语法分析（`lexer.mbt`, `ast.mbt`, `parser.mbt`）**：
  - Lua 5.3 运算符优先级（Ref Manual §3.4.8）、十进制/十六进制整数与浮点、长字符串 `[[...]]`、行注释 `--` 与块注释 `--[[...]]`
  - `local`、多变量并行赋值、具名/匿名函数与 `:` 方法语法糖、`if/elseif/else`、`while`、`repeat..until`、数值 `for`、`break`、`return`、表构造器与 `#` 长度运算
- **确定性沙盒虚拟机（`value.mbt`, `vm.mbt`）**：
  - `max_steps` 确定性步数预算（`StepBudgetExceeded`）与 `max_call_depth` 递归深度守卫（`CallDepthExceeded`），均穿透 `pcall` 防止沙盒逃逸
  - Lua 5.3 核心数值语义：64 位整数与浮点区分、`tostring` 浮点 `.0` 保留、向负无穷 `//` 与 `%`、§3.4.2 移位越界与负移位反转、§3.4.3 算术字符串转浮点、字典序字符串比较
  - 词法闭包与可变 upvalue 捕获、Host FFI（`Vm::register_fn` / `Vm::set_global` / `Vm::get_global`）
- **完整元表与元方法系统（已关闭 Issue #1）**：
  - `setmetatable` / `getmetatable` / `__metatable` 锁定、`rawget` / `rawset` / `rawequal` / `rawlen`
  - `__index` / `__newindex`（表链循环保护 + 函数回调）、`__call`、`__tostring`、`__len`
  - 算术/比较/连接元方法：`__add`, `__sub`, `__mul`, `__div`, `__idiv`, `__mod`, `__pow`, `__unm`, `__concat`, `__eq`, `__lt`, `__le`
- **内置安全标准库**：
  - 基础库：`print`（输出捕获）、`tostring`、`tonumber`、`type`、`assert`、`error`、`pcall`
  - `math`：`pi`, `maxinteger`, `mininteger`, `abs`, `floor`, `ceil`, `sqrt`, `max`, `min`
  - `string`：`len`, `upper`, `lower`, `rep`, `reverse`, `sub`, `byte`, `char`
  - `table`：`insert`, `remove`, `concat`, `sort`（支持默认比较与自定义 Lua 比较闭包）
- **质量验证与基准**：
  - 21 项 MoonBit 黑盒测试在 WASM / Native / JS 全绿；44/44 项官方 `lua5.3` 差分对拍与沙盒用例全绿；完整基准数据见 [docs/BENCHMARKS.md](docs/BENCHMARKS.md)。

## 后续路线图（Roadmap — 尚未实现）

以下能力按计划在后续迭代中实现，当前不宣称已支持：
- **Issue #2 剩余项**：泛型 `for`（`pairs` / `ipairs` / `next`）、真正多返回值与可变参 `...`、`select`、`string.find` 模式匹配
- **进阶语言特性**：协程（`coroutine`）、`goto` 标签、字节码编译器（当前为树遍历解释器）
- **刻意排除项（沙盒安全边界）**：`io` / `os` / `debug` / `package` 文件与系统访问模块默认不向脚本暴露，所有外部能力须通过 Host FFI 显式授权注入。

## 许可证

[Apache-2.0](LICENSE)
