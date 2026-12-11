#!/usr/bin/env python3
"""Run independent terminal probes, then fail if any probe failed."""
import subprocess
import sys


def run_probes(paths, run=subprocess.run):
    failed = []
    for path in paths:
        print(f"\n=== Terminal probe: {path} ===", flush=True)
        result = run([sys.executable, path])
        if result.returncode:
            failed.append((path, result.returncode))
    print(f"\nTerminal probes: {len(paths) - len(failed)}/{len(paths)} passed", flush=True)
    for path, code in failed:
        print(f"FAIL: {path} (exit {code})", flush=True)
    return int(bool(failed))


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("Specify at least one terminal probe")
    raise SystemExit(run_probes(sys.argv[1:]))
