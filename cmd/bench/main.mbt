///| Reproducible MoonLua runtime benchmark suite (Native / WASM / JS).
///| Measures in-process evaluation latency via `@env.now()` (excluding startup).

fn bench_ok(name : String, src : String, rounds : Int, max_steps : Int) -> Unit {
  // Warmup
  match @moonlua.eval_lua(src, max_steps~) {
    Ok(_) => ()
    Err(e) => {
      println("BENCH_FAIL " + name + ": " + @debug.to_string(e))
      @env.exit(1)
    }
  }
  let t0 = @env.now()
  let mut last_steps = 0
  let mut last_val = ""
  for _i = 0; _i < rounds; _i = _i + 1 {
    match @moonlua.eval_lua(src, max_steps~) {
      Ok(res) => {
        last_steps = res.steps_used
        last_val = @moonlua.lua_tostring(res.value)
      }
      Err(e) => {
        println("BENCH_FAIL " + name + ": " + @debug.to_string(e))
        @env.exit(1)
      }
    }
  }
  let elapsed = @env.now() - t0
  let per_run = elapsed.to_double() / rounds.to_double()
  println(
    "BENCH|" +
    name +
    "|rounds=" +
    rounds.to_string() +
    "|total_ms=" +
    elapsed.to_string() +
    "|avg_ms=" +
    per_run.to_string() +
    "|steps=" +
    last_steps.to_string() +
    "|result=" +
    last_val,
  )
}

fn bench_sandbox_halt(name : String, rounds : Int, budget : Int) -> Unit {
  let src = "while true do end"
  let t0 = @env.now()
  for _i = 0; _i < rounds; _i = _i + 1 {
    match @moonlua.eval_lua(src, max_steps=budget) {
      Err(StepBudgetExceeded(_)) => ()
      _ => {
        println("BENCH_FAIL " + name + ": did not halt")
        @env.exit(1)
      }
    }
  }
  let elapsed = @env.now() - t0
  let per_run = elapsed.to_double() / rounds.to_double()
  println(
    "BENCH|" +
    name +
    "|rounds=" +
    rounds.to_string() +
    "|total_ms=" +
    elapsed.to_string() +
    "|avg_ms=" +
    per_run.to_string() +
    "|steps=" +
    budget.to_string() +
    "|result=StepBudgetExceeded",
  )
}

fn main {
  let loop_src =
    #|local s = 0
    #|for i = 1, 5000 do
    #|  s = s + i
    #|end
    #|return s
  bench_ok("loop_sum_5k", loop_src, 10, 500000)

  let fib_src =
    #|local function fib(n)
    #|  if n <= 1 then return n end
    #|  return fib(n - 1) + fib(n - 2)
    #|end
    #|return fib(16)
  bench_ok("fib_16", fib_src, 5, 500000)

  let table_src =
    #|local t = {}
    #|for i = 1, 1000 do
    #|  t[i] = i * 2
    #|end
    #|local s = 0
    #|for i = 1, #t do
    #|  s = s + t[i]
    #|end
    #|return s
  bench_ok("table_build_1k", table_src, 10, 500000)

  bench_sandbox_halt("sandbox_halt_10k", 20, 10000)
}
