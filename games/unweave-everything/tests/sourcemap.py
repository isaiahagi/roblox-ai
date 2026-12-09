"""Writes sourcemap.json for luau-lsp without needing Rojo installed.

It mirrors default.project.json: src/shared -> ReplicatedStorage.Shared,
src/server -> ServerScriptService.Server, src/client -> StarterPlayerScripts.Client.
Rojo users can run `rojo sourcemap -o sourcemap.json` instead.

Then type-check everything:
    luau-lsp analyze --definitions=globalTypes.d.luau --sourcemap=sourcemap.json src
"""

from __future__ import annotations

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def node(path: Path, name: str) -> dict:
    rel = path.relative_to(ROOT).as_posix()
    if path.is_dir():
        init = next((path / n for n in ("init.server.luau", "init.client.luau", "init.luau") if (path / n).exists()), None)
        if init:
            cls = "Script" if init.name == "init.server.luau" else "LocalScript" if init.name == "init.client.luau" else "ModuleScript"
            entry = {"name": name, "className": cls, "filePaths": [init.relative_to(ROOT).as_posix()]}
        else:
            entry = {"name": name, "className": "Folder"}
        children = [node(child, child.stem if child.is_file() else child.name) for child in sorted(path.iterdir()) if child != init and (child.is_dir() or child.suffix == ".luau")]
        if children:
            entry["children"] = children
        return entry
    stem = path.name.removesuffix(".luau")
    if stem.endswith(".server"):
        return {"name": stem.removesuffix(".server"), "className": "Script", "filePaths": [rel]}
    if stem.endswith(".client"):
        return {"name": stem.removesuffix(".client"), "className": "LocalScript", "filePaths": [rel]}
    return {"name": stem, "className": "ModuleScript", "filePaths": [rel]}


def main() -> None:
    tree = {
        "name": "UnweaveEverything",
        "className": "DataModel",
        "filePaths": ["default.project.json"],
        "children": [
            {"name": "ReplicatedStorage", "className": "ReplicatedStorage", "children": [node(ROOT / "src/shared", "Shared")]},
            {"name": "ServerScriptService", "className": "ServerScriptService", "children": [node(ROOT / "src/server", "Server")]},
            {
                "name": "StarterPlayer",
                "className": "StarterPlayer",
                "children": [
                    {"name": "StarterPlayerScripts", "className": "StarterPlayerScripts", "children": [node(ROOT / "src/client", "Client")]}
                ],
            },
        ],
    }
    (ROOT / "sourcemap.json").write_text(json.dumps(tree, indent=1), encoding="utf-8")
    print("wrote", ROOT / "sourcemap.json")


if __name__ == "__main__":
    main()
