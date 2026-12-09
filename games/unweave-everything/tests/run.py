"""Runs the pure-Luau unit tests and balance simulation outside Roblox Studio.

The shared modules use Roblox-style requires (`require(script.Parent.Config.Objects)`).
The stand-alone `luau` CLI only understands string paths, so this script copies
src/shared into a temporary folder, rewrites those requires into relative string paths
and runs every tests/*.spec.luau file with the `luau` binary.

Usage:
    python tests/run.py                 # luau on PATH
    LUAU=/path/to/luau python tests/run.py

Get the CLI from https://github.com/luau-lang/luau/releases.
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
SHARED = HERE.parent / "src" / "shared"

REQUIRE = re.compile(r"require\(script((?:\.Parent)+)((?:\.\w+)*)\)")


def rewrite(text: str) -> str:
    def replace(match: re.Match[str]) -> str:
        ups = match.group(1).count(".Parent")
        names = [n for n in match.group(2).split(".") if n]
        prefix = "./" if ups == 1 else "../" * (ups - 1)
        return f'require("{prefix}{"/".join(names)}")'

    return REQUIRE.sub(replace, text)


def main() -> int:
    luau = os.environ.get("LUAU") or shutil.which("luau")
    if not luau:
        print("luau CLI not found: set LUAU or put it on PATH", file=sys.stderr)
        return 2
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        for source in SHARED.rglob("*.luau"):
            target = root / "shared" / source.relative_to(SHARED)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(rewrite(source.read_text(encoding="utf-8")), encoding="utf-8")
        specs = sorted(HERE.glob("*.spec.luau"))
        for spec in specs:
            shutil.copy(spec, root / spec.name)
        for spec in specs:
            result = subprocess.run(
                [luau, str(root / spec.name)], capture_output=True, text=True, timeout=300
            )
            sys.stdout.write(result.stdout)
            if result.returncode != 0:
                failures += 1
                sys.stdout.write(result.stderr)
                print(f"FAIL {spec.name}")
            else:
                print(f"ok   {spec.name}")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
