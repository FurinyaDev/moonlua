# MoonLua

**纯 MoonBit 实现的嵌入式、确定性、沙盒化 Lua 5.3 运行时与 Host-FFI 引擎（支持 WASM / Native / JS 多目标编译）**

An embeddable, sandboxed, deterministic Lua 5.3 runtime and Host-FFI engine written in pure MoonBit.

> 2026 MoonBit 开源黑客松（十二月赛季）参赛项目。

## 为什么做 MoonLua？

在插件系统、游戏规则引擎、边缘工作流与 AI Agent 工具沙盒场景中，宿主程序常常需要执行外部脚本，但又必须保证：
1. **绝对确定性与安全隔离**：脚本不能死循环卡死宿主（`max_steps` 指令步数预算），也不能无限递归爆栈（`max_call_depth` 调用深度守卫），且连 `pcall` 也无法绕过沙盒资源红线。
2. **零外部依赖、多目标可嵌入**：纯 MoonBit 实现，一次编写即可编译到 **WebAssembly**、**Native** 与 **JS**，通过 `Vm::register_fn` / `Vm::set_global` 以最小接口安全桥接宿主能力。
3. **忠实对齐 Lua 5.3 核心语义**：区分 64 位整数（`Int64`）与浮点（`Double`），完整支持向负无穷取整 `//`、Lua 取模 `%`、位运算 `& | ~ << >>`、词法闭包与可变 upvalue、表与方法语法糖、以及与官方 `lua5.3` 对拍验证。

## 快速运行（Quickstart）

需要安装 MoonBit 工具链（测试版本：`moon 0.1.20261207`）：

```bash
# 运行全部黑盒测试（默认 WASM 目标）
moon test

# 运行 Native 原生目标测试
moon test --target native

# 运行内置 CLI 演示（展示闭包、Host FFI 回调、表操作与无限循环沙盒拦截）
moon run cmd/main
```

## 当前已实现能力（v0.1.0）

- **词法与语法分析（`lexer.mbt`, `ast.mbt`, `parser.mbt`）**：
  - 完整 Lua 5.3 运算符优先级（Ref Manual §3.4.8）、十进制/十六进制整数与浮点、长字符串 `[[...]]`、行注释 `--` 与块注释 `--[[...]]`
  - `local`、多变量并行赋值、具名/匿名函数与 `:` 方法定义、`if/elseif/else`、`while`、`repeat..until`、数值 `for`、`break`、`return`、表构造器与 `#` 长度运算
- **确定性沙盒虚拟机（`value.mbt`, `vm.mbt`）**：
  - `max_steps` 确定性步数预算（`StepBudgetExceeded`）与 `max_call_depth` 递归深度保护（`CallDepthExceeded`），均穿透 `pcall` 防止沙盒逃逸
  - 词法闭包与可变 upvalue 捕获、多实例隔离的 `Vm` 状态机
  - Host FFI：`Vm::register_fn`、`Vm::set_global`、`Vm::get_global`
- **内置安全标准库**：
  - 基础库：`print`（输出捕获至 `ExecResult.output`）、`tostring`、`tonumber`、`type`、`assert`、`error`、`pcall`
  - `math`：`pi`, `maxinteger`, `mininteger`, `abs`, `floor`, `ceil`, `sqrt`, `max`, `min`
  - `string`：`len`, `upper`, `lower`, `rep`, `reverse`
  - `table`：`insert`, `remove`, `concat`

## 十二月赛季演进路线（Roadmap）

1. **Issue #1 · 元表与面向对象（Metatables）**：实现 `setmetatable`/`getmetatable` 与 `__index`/`__newindex`/`__add`/`__tostring`/`__call` 等核心元方法。
2. **Issue #2 · 完整迭代与标准库扩展**：支持泛型 `for`、`pairs`/`ipairs`、多返回值（varargs `...`）及 `string.sub`/`string.find`/`table.sort`。
3. **Issue #3 · 官方 Lua 5.3 差分对拍套件与 WASM 基准**：自动化脚本批量对比 `moonlua` 与系统 `/usr/bin/lua5.3` 的输出一致性，并补充文档与基准数据。

## 许可证

[Apache-2.0](LICENSE)
