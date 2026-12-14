///| CLI entry point for MoonLua.
///|
///| Usage:
///|   moon run cmd/main                                 (runs built-in demo)
///|   moon run cmd/main -- --eval "print(1 + 2)"        (executes Lua 5.3 snippet)
///|   moon run cmd/main -- --max-steps 500 --eval "..." (sets sandbox step budget)
///|   moon run cmd/main -- --max-depth 32 --eval "..."  (sets call-depth limit)

fn parse_pos_int(raw : String) -> Int? {
  let chars = raw.to_array()
  if chars.length() == 0 {
    return None
  }
  let mut acc = 0
  for c in chars {
    if c < '0' || c > '9' {
      return None
    }
    acc = acc * 10 + (c.to_int() - '0'.to_int())
  }
  Some(acc)
}

fn run_demo() -> Unit {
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

fn main {
  let args = @env.args()
  let mut eval_src : String? = None
  let mut max_steps = 500000
  let mut max_depth = 128
  let mut i = 1
  while i < args.length() {
    let flag = args[i]
    if flag == "--eval" || flag == "-e" {
      if i + 1 < args.length() {
        eval_src = Some(args[i + 1])
        i += 2
      } else {
        println("error: --eval requires a Lua source string")
        @env.exit(2)
      }
    } else if flag == "--max-steps" {
      if i + 1 < args.length() {
        match parse_pos_int(args[i + 1]) {
          Some(n) => {
            max_steps = n
            i += 2
          }
          None => {
            println("error: invalid --max-steps value: " + args[i + 1])
            @env.exit(2)
          }
        }
      } else {
        println("error: --max-steps requires an integer")
        @env.exit(2)
      }
    } else if flag == "--max-depth" {
      if i + 1 < args.length() {
        match parse_pos_int(args[i + 1]) {
          Some(n) => {
            max_depth = n
            i += 2
          }
          None => {
            println("error: invalid --max-depth value: " + args[i + 1])
            @env.exit(2)
          }
        }
      } else {
        println("error: --max-depth requires an integer")
        @env.exit(2)
      }
    } else {
      i += 1
    }
  }

  match eval_src {
    None => run_demo()
    Some(src) =>
      match @moonlua.eval_lua(src, max_steps~, max_call_depth=max_depth) {
        Ok(res) =>
          for line in res.output {
            println(line)
          }
        Err(e) => {
          println("MOONLUA_ERROR:" + @debug.to_string(e))
          @env.exit(1)
        }
      }
  }
}
