"""Sandbox file grab for the desktop companion.

`files` is an LLM tool, not a va-bus verb. The controller lists or moves
paths inside `data/desktop` (or `VA_DESKTOP_SANDBOX`). Relative names cannot
leave that root. An absolute / ~/ path is allowed only when the player named
it. Envelope `v` stays integer 1. The game never sees `verb: "files"`; a
successful call is followed by `verb: "scene"` (desktop, pose=grab on move).
"""

from __future__ import annotations

import os
import shutil
from pathlib import Path

from bus import ROOT

FILES = "files"
DEFAULT_SANDBOX = ROOT / "data" / "desktop"
DEFAULT_DEST = "outbox"


def sandbox_root() -> Path:
    env = (os.environ.get("VA_DESKTOP_SANDBOX") or "").strip()
    return Path(env).expanduser().resolve() if env else DEFAULT_SANDBOX.resolve()


def _as_dict(raw) -> dict:
    if isinstance(raw, dict):
        return raw
    if isinstance(raw, str) and raw.strip():
        import json

        try:
            val = json.loads(raw)
        except json.JSONDecodeError:
            return {}
        return val if isinstance(val, dict) else {}
    return {}


def parse_files(arguments) -> dict | None:
    """Parse a `files` tool_call. None if the op cannot run."""
    args = _as_dict(arguments)
    op = args.get("op") or args.get("action") or args.get("verb") or "move"
    if not isinstance(op, str) or not op.strip():
        op = "move"
    op = op.strip().lower()
    if op in ("list", "ls"):
        return {"op": "list"}
    if op in ("move", "grab", "mv", "bite"):
        src = args.get("src") or args.get("from") or args.get("path")
        if not isinstance(src, str) or not src.strip():
            return None
        parsed = {"op": "move", "src": src.strip()}
        dest = args.get("dest") or args.get("to")
        if isinstance(dest, str) and dest.strip():
            parsed["dest"] = dest.strip()
        else:
            parsed["dest"] = DEFAULT_DEST
        return parsed
    return None


def _is_named_path(raw: str) -> bool:
    s = raw.strip()
    if not s:
        return False
    if s.startswith("~"):
        return True
    p = Path(s)
    return p.is_absolute()


def _rel_to_sandbox(path: Path, root: Path) -> str | None:
    try:
        return path.resolve().relative_to(root.resolve()).as_posix()
    except ValueError:
        return None


def resolve_user_path(raw: str, root: Path | None = None) -> tuple[Path, bool] | None:
    """Map a tool path to a real path.

    Relative names stay under the sandbox. Absolute / ~/ names are player-named
    and may leave it. `../` from a relative name is rejected.
    """
    if not isinstance(raw, str) or not raw.strip():
        return None
    root = (root or sandbox_root()).resolve()
    named = _is_named_path(raw)
    p = Path(raw.strip()).expanduser()
    if named:
        return p.resolve(), True
    cand = (root / p).resolve()
    if _rel_to_sandbox(cand, root) is None:
        return None
    return cand, False


def _list_sandbox(root: Path) -> list[str]:
    if not root.is_dir():
        return []
    out: list[str] = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if not d.startswith(".")]
        base = Path(dirpath)
        for name in sorted(filenames):
            if name.startswith("."):
                continue
            rel = (base / name).relative_to(root).as_posix()
            out.append(rel)
    out.sort()
    return out


def apply_files(arguments, sandbox: Path | str | None = None) -> dict:
    """Run a parsed `files` tool. Never raises on bad args."""
    parsed = parse_files(arguments)
    if not parsed:
        return {"ok": False, "error": "bad_args"}
    root = Path(sandbox).expanduser().resolve() if sandbox else sandbox_root()
    root.mkdir(parents=True, exist_ok=True)
    if parsed["op"] == "list":
        names = _list_sandbox(root)
        return {"ok": True, "op": "list", "files": names}
    src_res = resolve_user_path(parsed["src"], root)
    if src_res is None:
        return {"ok": False, "error": "sandbox", "src": parsed["src"]}
    src, _src_named = src_res
    if not src.is_file():
        return {"ok": False, "error": "missing", "src": parsed["src"]}
    dest_res = resolve_user_path(parsed["dest"], root)
    if dest_res is None:
        return {"ok": False, "error": "sandbox", "dest": parsed["dest"]}
    dest, _dest_named = dest_res
    as_dir = dest.is_dir() or parsed["dest"].endswith(("/", os.sep))
    if (not dest.exists()) and dest.suffix == "":
        as_dir = True
    if as_dir:
        dest.mkdir(parents=True, exist_ok=True)
        dest = dest / src.name
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.move(str(src), str(dest))
    src_label = _rel_to_sandbox(src, root) or parsed["src"]
    dest_label = _rel_to_sandbox(dest, root) or dest.as_posix()
    return {
        "ok": True,
        "op": "move",
        "src": src_label,
        "dest": dest_label,
    }
