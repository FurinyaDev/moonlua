///| Runnable CLI demo for MoonLua: Lua 5.3 execution, Host FFI, and sandbox guard.

fn main {
  let vm = @moonlua.Vm::new(max_steps=5000)
  vm.register_fn("host_mul_add", fn(args) {
    match args {
      [Int(a), Int(b), Int(c)] => Ok(Int(a * b + c))
      _ => Err(RuntimeError("host_mul_add expects 3 integers"))
    }
  })

  let script =
    #|local function make_counter(start)
    #|  local n = start
    #|  return function(step)
    #|    n = n + step
    #|    return n
    #|  end
    #|end
    #|local c = make_counter(10)
    #|local items = { c(2), c(5), host_mul_add(3, 4, 1) }
    #|print("items=" .. table.concat(items, ","))
    #|return #items
  match vm.eval(script) {
    Ok(res) => {
      println("[demo1] output: " + res.output.join(" | "))
      println("[demo1] return: " + @moonlua.lua_tostring(res.value))
      println("[demo1] steps_used: " + res.steps_used.to_string())
    }
    Err(e) => println("[demo1] error: " + @debug.to_string(e))
  }

  let infinite = "while true do end"
  match @moonlua.eval_lua(infinite, max_steps=200) {
    Err(StepBudgetExceeded(limit)) =>
      println("[demo2] sandbox halted infinite loop cleanly at step=" + limit.to_string())
    Err(e) => println("[demo2] unexpected err: " + @debug.to_string(e))
    Ok(r) => println("[demo2] unexpected ok: " + @moonlua.lua_tostring(r.value))
  }
}
