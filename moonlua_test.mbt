///| Comprehensive blackbox conformance & sandbox test suite for MoonLua (Lua 5.3).

fn assert_int_result(
  res : Result[@moonlua.ExecResult, @moonlua.LuaError],
  expected : Int64,
) -> Unit raise {
  match res {
    Ok(r) =>
      match r.value {
        Int(v) => assert_eq(v, expected)
        other => fail("expected Int(" + expected.to_string() + "), got " + @moonlua.lua_tostring(other))
      }
    Err(e) => fail("unexpected error: " + @debug.to_string(e))
  }
}

fn assert_str_result(
  res : Result[@moonlua.ExecResult, @moonlua.LuaError],
  expected : String,
) -> Unit raise {
  match res {
    Ok(r) =>
      match r.value {
        Str(v) => assert_eq(v, expected)
        other => fail("expected Str(" + expected + "), got " + @moonlua.lua_tostring(other))
      }
    Err(e) => fail("unexpected error: " + @debug.to_string(e))
  }
}

test "lua5.3 floor division, modulo, and integer preservation" {
  let src =
    #|local a = -7 // 3
    #|local b = -7 % 3
    #|local c = 7 // -3
    #|local d = 7 % -3
    #|print(a, b, c, d)
    #|return a * 1000 + b * 100 + c * 10 + d
  match @moonlua.eval_lua(src) {
    Ok(res) => {
      assert_eq(res.output, ["-3\t2\t-3\t-2"])
      assert_int_result(Ok(res), -2832L)
    }
    Err(e) => fail(@debug.to_string(e))
  }
}

test "lua5.3 bitwise operators and hex literals" {
  let src =
    #|local a = 0xF0 & 0x3C
    #|local b = 0x0F | 0xA0
    #|local c = 0xFF ~ 0x0F
    #|local d = (1 << 5) >> 2
    #|return a + b + c + d
  // 0x30(48) + 0xAF(175) + 0xF0(240) + 8 = 471
  assert_int_result(@moonlua.eval_lua(src), 471L)
}

test "mixed int and float arithmetic with power" {
  let src =
    #|local x = 2 ^ 3 + 0.5
    #|return tostring(x == 8.5) .. ":" .. tostring(1 == 1.0)
  assert_str_result(@moonlua.eval_lua(src), "true:true")
}

test "lexical closures capture mutable upvalues" {
  let src =
    #|local function make_adder(base)
    #|  local acc = base
    #|  return function(delta)
    #|    acc = acc + delta
    #|    return acc
    #|  end
    #|end
    #|local f = make_adder(10)
    #|local g = make_adder(100)
    #|return f(5) + f(3) + g(1)
  // 15 + 18 + 101 = 134
  assert_int_result(@moonlua.eval_lua(src), 134L)
}

test "recursive local function factorial and fibonacci" {
  let src =
    #|local function fib(n)
    #|  if n <= 1 then return n end
    #|  return fib(n - 1) + fib(n - 2)
    #|end
    #|return fib(10)
  assert_int_result(@moonlua.eval_lua(src), 55L)
}

test "tables, array length, named/indexed fields, and method calls" {
  let src =
    #|local obj = { 10, 20, 30, bias = 5, ["key"] = 7 }
    #|function obj:sum()
    #|  local s = self.bias + self["key"]
    #|  for i = 1, #self do
    #|    s = s + self[i]
    #|  end
    #|  return s
    #|end
    #|return obj:sum()
  // 5 + 7 + 10 + 20 + 30 = 72
  assert_int_result(@moonlua.eval_lua(src), 72L)
}

test "numeric for with positive and negative steps plus break" {
  let src =
    #|local sum = 0
    #|for i = 10, 1, -2 do
    #|  if i == 4 then break end
    #|  sum = sum + i
    #|end
    #|return sum
  // 10 + 8 + 6 = 24
  assert_int_result(@moonlua.eval_lua(src), 24L)
}

test "repeat until sees locals declared in body" {
  let src =
    #|local acc = 0
    #|local i = 0
    #|repeat
    #|  i = i + 1
    #|  local done = (i >= 5)
    #|  acc = acc + i
    #|until done
    #|return acc
  // 1+2+3+4+5 = 15
  assert_int_result(@moonlua.eval_lua(src), 15L)
}

test "multi-variable swap assignment evaluates RHS before LHS" {
  let src =
    #|local a, b = 3, 9
    #|a, b = b, a
    #|return a * 10 + b
  assert_int_result(@moonlua.eval_lua(src), 93L)
}

test "long strings and block comments" {
  let src =
    #|--[[ multi-line
    #|     block comment ]]
    #|local s = [[hello
    #|lua]]
    #|return #s
  assert_int_result(@moonlua.eval_lua(src), 9L)
}

test "stdlib table insert, remove, and concat" {
  let src =
    #|local t = { "a", "c" }
    #|table.insert(t, 2, "b")
    #|table.insert(t, "d")
    #|local last = table.remove(t)
    #|return table.concat(t, "-") .. ":" .. last
  assert_str_result(@moonlua.eval_lua(src), "a-b-c:d")
}

test "stdlib string and math helpers" {
  let src =
    #|local s = string.upper(string.reverse("abc"))
    #|local r = string.rep("x", 3, ",")
    #|local m = math.max(3, 9, 5) + math.min(4, 2) + math.abs(-6)
    #|return s .. "|" .. r .. "|" .. tostring(m)
  // CBA|x,x,x|17
  assert_str_result(@moonlua.eval_lua(src), "CBA|x,x,x|17")
}

test "pcall catches runtime errors without aborting script" {
  let src =
    #|local ok1 = pcall(function() return 1 + 2 end)
    #|local ok2 = pcall(function() error("boom") end)
    #|return tostring(ok1) .. ":" .. tostring(ok2)
  assert_str_result(@moonlua.eval_lua(src), "true:false")
}

test "host FFI function registration and persistent VM globals" {
  let vm = @moonlua.Vm::new(max_steps=5000)
  vm.set_global("TAX_RATE", Int(10L))
  vm.register_fn("apply_fee", fn(args) {
    match args {
      [Int(amount), Int(rate)] => Ok(Int(amount + amount * rate / 100L))
      _ => Err(RuntimeError("bad args"))
    }
  })
  let _ = vm.eval("total = apply_fee(200, TAX_RATE)")
  match vm.get_global("total") {
    Int(v) => assert_eq(v, 220L)
    other => fail("expected 220, got " + @moonlua.lua_tostring(other))
  }
}

test "sandbox halts infinite loop via deterministic step budget" {
  match @moonlua.eval_lua("while true do end", max_steps=150) {
    Err(StepBudgetExceeded(limit)) => assert_eq(limit, 150)
    Err(e) => fail("expected StepBudgetExceeded, got " + @debug.to_string(e))
    Ok(r) => fail("expected StepBudgetExceeded, got Ok(" + @moonlua.lua_tostring(r.value) + ")")
  }
}

test "sandbox halts runaway recursion via call depth guard" {
  let src =
    #|local function boom(n)
    #|  return boom(n + 1)
    #|end
    #|return boom(0)
  match @moonlua.eval_lua(src, max_steps=50000, max_call_depth=16) {
    Err(CallDepthExceeded(limit)) => assert_eq(limit, 16)
    Err(e) => fail("expected CallDepthExceeded, got " + @debug.to_string(e))
    Ok(r) => fail("expected CallDepthExceeded, got Ok(" + @moonlua.lua_tostring(r.value) + ")")
  }
}

test "pcall cannot bypass step budget sandbox" {
  let src =
    #|pcall(function()
    #|  while true do end
    #|end)
  match @moonlua.eval_lua(src, max_steps=120) {
    Err(StepBudgetExceeded(limit)) => assert_eq(limit, 120)
    Err(e) => fail("expected StepBudgetExceeded to pierce pcall, got " + @debug.to_string(e))
    Ok(r) => fail("expected StepBudgetExceeded to pierce pcall, got Ok(" + @moonlua.lua_tostring(r.value) + ")")
  }
}

test "short-circuit logical ops and tonumber" {
  let src =
    #|local a = nil or tonumber("0x20")
    #|local b = false and error("must not run")
    #|return tostring(a) .. ":" .. tostring(b)
  assert_str_result(@moonlua.eval_lua(src), "32:false")
}

test "regression: lua 5.3 float tostring preserves .0 for integral floats" {
  let src =
    #|return tostring(3.0) .. "|" .. tostring(4 / 2) .. "|" .. tostring(math.sqrt(9)) .. "|" .. tostring(3)
  assert_str_result(@moonlua.eval_lua(src), "3.0|2.0|3.0|3")
}

test "regression: lua 5.3 shift bounds >=64 and negative shift reversal" {
  let src =
    #|return tostring(1 << 64) .. "," .. tostring(1 >> 64) .. "," .. tostring(16 << -2) .. "," .. tostring(4 >> -2)
  assert_str_result(@moonlua.eval_lua(src), "0,0,4,16")
}

test "regression: lua 5.3 numeric string coercion in arithmetic yields float" {
  let src =
    #|return tostring("10" + 5) .. "|" .. tostring("3.5" * 2) .. "|" .. tostring(-"7")
  assert_str_result(@moonlua.eval_lua(src), "15.0|7.0|-7.0")
}
