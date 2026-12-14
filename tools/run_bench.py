#!/usr/bin/env python3
"""Reproducible benchmark runner across MoonLua (Native / WASM / JS) and lua5.3."""

from __future__ import annotations

import os
import platform
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def moon_env() -> dict[str, str]:
    env = dict(os.environ)
    moon_bin = str(Path.home() / ".moon" / "bin")
    if moon_bin not in env.get("PATH", ""):
        env["PATH"] = f"{moon_bin}:{env.get('PATH', '')}"
    return env


def parse_bench_lines(stdout: str) -> dict[str, dict[str, str]]:
    out: dict[str, dict[str, str]] = {}
    for line in stdout.splitlines():
        if not line.startswith("BENCH|"):
            continue
        parts = line.split("|")
        name = parts[1]
        kv = dict(p.split("=", 1) for p in parts[2:])
        out[name] = kv
    return out


def run_moon_target(target: str, env: dict[str, str]) -> dict[str, dict[str, str]]:
    subprocess.run(
        ["moon", "build", "--target", target, "--release"],
        cwd=ROOT,
        env=env,
        check=True,
        stdout=subprocess.DEVNULL,
    )
    if target == "native":
        bin_path = ROOT / "_build" / "native" / "release" / "build" / "cmd" / "bench" / "bench.exe"
        proc = subprocess.run([str(bin_path)], capture_output=True, text=True, check=True)
    else:
        proc = subprocess.run(
            ["moon", "run", "--target", target, "--release", "cmd/bench"],
            cwd=ROOT,
            env=env,
            capture_output=True,
            text=True,
            check=True,
        )
    return parse_bench_lines(proc.stdout)


def run_lua53_baseline() -> dict[str, str]:
    lua_driver = """
local function bench(name, fn, rounds)
  fn()
  local t0 = os.clock()
  local res
  for _ = 1, rounds do res = fn() end
  local avg_ms = ((os.clock() - t0) * 1000.0) / rounds
  print(string.format("LUA|%s|%.4f|%s", name, avg_ms, tostring(res)))
end
bench("loop_sum_5k", function()
  local s = 0
  for i = 1, 5000 do s = s + i end
  return s
end, 200)
bench("fib_16", function()
  local function fib(n)
    if n <= 1 then return n end
    return fib(n - 1) + fib(n - 2)
  end
  return fib(16)
end, 50)
bench("table_build_1k", function()
  local t = {}
  for i = 1, 1000 do t[i] = i * 2 end
  local s = 0
  for i = 1, #t do s = s + t[i] end
  return s
end, 200)
"""
    proc = subprocess.run(["lua5.3", "-e", lua_driver], capture_output=True, text=True, check=True)
    res: dict[str, str] = {}
    for line in proc.stdout.splitlines():
        if line.startswith("LUA|"):
            _, name, avg_ms, _ = line.split("|")
            res[name] = avg_ms
    return res


def main() -> int:
    env = moon_env()
    moon_ver = subprocess.check_output(["moon", "version"], env=env, text=True).strip()
    lua_ver = subprocess.check_output(["lua5.3", "-v"], text=True).strip()

    native = run_moon_target("native", env)
    wasm = run_moon_target("wasm", env)
    js = run_moon_target("js", env)
    lua_ref = run_lua53_baseline()

    workloads = ["loop_sum_5k", "fib_16", "table_build_1k", "sandbox_halt_10k"]
    lines = [
        "# MoonLua Benchmarks (Reproducible)",
        "",
        f"- **Host**: `{platform.system()} {platform.release()} ({platform.machine()})`",
        f"- **MoonBit**: `{moon_ver}`",
        f"- **Reference**: `{lua_ver}`",
        "- **Command**: `python3 tools/run_bench.py`",
        "- **Note**: Measures in-process evaluation latency via `@env.now()` after warmup (MoonLua is a tree-walk sandboxed interpreter with per-step budget accounting; C `lua5.3` is a bytecode VM baseline without step budgeting).",
        "",
        "| Workload | Result | Steps | MoonLua Native (ms/run) | MoonLua WASM (ms/run) | MoonLua JS (ms/run) | C `lua5.3` (ms/run) |",
        "| --- | --- | ---: | ---: | ---: | ---: | ---: |",
    ]
    for w in workloads:
        n_ms = float(native[w]["avg_ms"])
        w_ms = float(wasm[w]["avg_ms"])
        j_ms = float(js[w]["avg_ms"])
        l_ms = lua_ref.get(w, "N/A (no step sandbox)")
        lines.append(
            f"| `{w}` | `{native[w]['result']}` | {native[w]['steps']} | {n_ms:.2f} | {w_ms:.2f} | {j_ms:.2f} | {l_ms} |"
        )
    lines.append("")
    md = "\n".join(lines)
    out_path = ROOT / "docs" / "BENCHMARKS.md"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(md, encoding="utf-8")
    print(md)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
