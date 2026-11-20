"""Fallback test runner when no system `lua` is installed:
    uv run --with lupa python tests/run_lupa.py
Runs tests/run.lua under lupa's embedded Lua 5.4 from the repo root.
"""
import os
import sys
from pathlib import Path

import lupa.lua54 as lupa

os.chdir(Path(__file__).resolve().parent.parent)
L = lupa.LuaRuntime(unpack_returned_tuples=True)
try:
    L.execute(Path("tests/run.lua").read_text())
except lupa.LuaError as e:
    print(e)
    sys.exit(1)
