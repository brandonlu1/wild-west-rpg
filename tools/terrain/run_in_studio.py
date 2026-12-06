"""Runs a repo Luau tool file (caves.luau, place_mesas.luau, ...) in the open Wild West place (Edit)
through the Studio MCP, and prints what it returns.

    python -X utf8 run_in_studio.py <file.luau>

The MCP bridge unescapes code once more, so the file must hold no backslashes (checked here).
"""
import sys
from pathlib import Path

sys.path.insert(0, r"C:\Users\brand\Documents\Projects\wild-west-rpg-tools")
from territory_run import Studio  # noqa: E402


def main():
    source = Path(sys.argv[1]).read_text(encoding="utf-8")
    if "\\" in source:
        raise ValueError(f"{sys.argv[1]} holds a backslash, which the MCP bridge would unescape; use string.char")
    print(Studio().luau(source))


if __name__ == "__main__":
    main()
