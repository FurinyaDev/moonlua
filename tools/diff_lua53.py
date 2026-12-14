#!/usr/bin/env python3
"""Automated differential conformance harness: MoonLua vs official /usr/bin/lua5.3.

Builds MoonLua once (`moon build --target native --release` by default, or runs
via `moon run --target wasm` when `--target wasm` is passed) and compares stdout
byte-for-byte against official Lua 5.3 across all `tests/conformance/*.lua`
fixtures, plus sandbox resource-limit verification.
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CONFORMANCE_DIR = ROOT / "tests" / "conformance"
NATIVE_BIN = ROOT / "_build" / "native" / "release" / "build" / "cmd" / "main" / "main.exe"


def moon_env() -> dict[str, str]:
    env = dict(os.environ)
    moon_bin = str(Path.home() / ".moon" / "bin")
    if moon_bin not in env.get("PATH", ""):
        env["PATH"] = f"{moon_bin}:{env.get('PATH', '')}"
    return env


def build_moonlua(target: str) -> list[str]:
    env = moon_env()
    if target == "native":
        subprocess.run(
            ["moon", "build", "--target", "native", "--release"],
            cwd=ROOT,
            env=env,
            check=True,
        )
        if not NATIVE_BIN.exists():
            raise FileNotFoundError(f"Compiled native binary not found at {NATIVE_BIN}")
        return [str(NATIVE_BIN)]
    if target == "wasm":
        subprocess.run(
            ["moon", "build", "--target", "wasm", "--release"],
            cwd=ROOT,
            env=env,
            check=True,
        )
        return ["moon", "run", "--target", "wasm", "--release", "cmd/main", "--"]
    raise ValueError(f"Unsupported target: {target}")


def run_case(lua_bin: str, moon_cmd: list[str], script_path: Path, env: dict[str, str]) -> tuple[bool, str]:
    source = script_path.read_text(encoding="utf-8")
    ref = subprocess.run(
        [lua_bin, str(script_path)],
        capture_output=True,
        text=True,
        timeout=10,
    )
    got = subprocess.run(
        [*moon_cmd, "--eval", source],
        cwd=ROOT,
        env=env,
        capture_output=True,
        text=True,
        timeout=15,
    )
    if ref.returncode != 0:
        return False, f"reference lua5.3 failed (rc={ref.returncode}): {ref.stderr.strip()}"
    if got.returncode != 0:
        return False, f"moonlua failed (rc={got.returncode}): {got.stdout.strip()} {got.stderr.strip()}"
    if got.stdout != ref.stdout:
        return (
            False,
            f"stdout mismatch\n  expected (lua5.3): {ref.stdout!r}\n  actual  (moonlua): {got.stdout!r}",
        )
    return True, "ok"


def run_sandbox_checks(moon_cmd: list[str], env: dict[str, str]) -> list[tuple[str, bool, str]]:
    cases = [
        (
            "sandbox:infinite_loop_step_budget",
            ["--max-steps", "120", "--eval", "while true do end"],
            "MOONLUA_ERROR:StepBudgetExceeded(120)",
        ),
        (
            "sandbox:recursion_call_depth",
            [
                "--max-steps",
                "50000",
                "--max-depth",
                "20",
                "--eval",
                "local function f(n) return f(n+1) end; f(0)",
            ],
            "MOONLUA_ERROR:CallDepthExceeded(20)",
        ),
        (
            "sandbox:pcall_cannot_bypass_step_budget",
            ["--max-steps", "100", "--eval", "pcall(function() while true do end end)"],
            "MOONLUA_ERROR:StepBudgetExceeded(100)",
        ),
    ]
    results = []
    for name, flags, expected_substr in cases:
        proc = subprocess.run(
            [*moon_cmd, *flags],
            cwd=ROOT,
            env=env,
            capture_output=True,
            text=True,
            timeout=15,
        )
        ok = proc.returncode == 1 and expected_substr in proc.stdout
        detail = "ok" if ok else f"rc={proc.returncode}, stdout={proc.stdout!r}"
        results.append((name, ok, detail))
    return results


def main() -> int:
    parser = argparse.ArgumentParser(description="Differential conformance test: MoonLua vs lua5.3")
    parser.add_argument("--lua", default="lua5.3", help="Reference Lua 5.3 binary")
    parser.add_argument("--target", choices=["native", "wasm"], default="native")
    parser.add_argument("--filter", default="", help="Only run fixtures containing substring")
    args = parser.parse_args()

    env = moon_env()
    moon_cmd = build_moonlua(args.target)
    fixtures = sorted(CONFORMANCE_DIR.glob("*.lua"))
    if args.filter:
        fixtures = [p for p in fixtures if args.filter in p.name]
    if not fixtures:
        print("No conformance fixtures found.", file=sys.stderr)
        return 2

    passed = 0
    failed = 0
    for fx in fixtures:
        ok, detail = run_case(args.lua, moon_cmd, fx, env)
        if ok:
            passed += 1
            print(f"PASS  {fx.name}")
        else:
            failed += 1
            print(f"FAIL  {fx.name}: {detail}")

    for name, ok, detail in run_sandbox_checks(moon_cmd, env):
        if ok:
            passed += 1
            print(f"PASS  {name}")
        else:
            failed += 1
            print(f"FAIL  {name}: {detail}")

    total = passed + failed
    print(f"\nDifferential conformance ({args.target} vs {args.lua}): {passed}/{total} passed, {failed} failed")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
