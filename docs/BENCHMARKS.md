# MoonLua Benchmarks (Reproducible)

- **Host**: `Linux 7.0.0-1021-gcp (x86_64)`
- **MoonBit**: `moon 0.1.20261207 (454d7df 2026-12-07)`
- **Reference**: `Lua 5.3.6  Copyright (C) 1994-2020 Lua.org, PUC-Rio`
- **Command**: `python3 tools/run_bench.py`
- **Note**: Measures in-process evaluation latency via `@env.now()` after warmup (MoonLua is a tree-walk sandboxed interpreter with per-step budget accounting; C `lua5.3` is a bytecode VM baseline without step budgeting).

| Workload | Result | Steps | MoonLua Native (ms/run) | MoonLua WASM (ms/run) | MoonLua JS (ms/run) | C `lua5.3` (ms/run) |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `loop_sum_5k` | `12502500` | 20007 | 0.90 | 3.80 | 2.10 | 0.0188 |
| `fib_16` | `987` | 38316 | 1.00 | 3.80 | 1.60 | 0.0644 |
| `table_build_1k` | `1001000` | 12013 | 0.60 | 2.20 | 1.80 | 0.0183 |
| `sandbox_halt_10k` | `StepBudgetExceeded` | 10000 | 0.50 | 2.20 | 1.25 | N/A (no step sandbox) |
