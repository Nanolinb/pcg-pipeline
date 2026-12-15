# /// script
# requires-python = ">=3.10"
# dependencies = ["mcp==1.30.0"]
# ///
"""Local stdio MCP bridge for the Godot district editor. Run via uv run."""
import base64
import json
import os
from pathlib import Path
import shutil
import subprocess
from typing import Any
from threading import Lock

from mcp.server.fastmcp import FastMCP

ROOT = Path(__file__).resolve().parents[1]
GODOT = (os.getenv("GODOT_BIN") or shutil.which("godot") or shutil.which("godot4")
         or "/Applications/Godot.app/Contents/MacOS/Godot")
server = FastMCP("PCG District")
lock = Lock()


def call(action: str, **data) -> dict[str, Any]:
    payload = json.dumps(dict(action=action, **data), allow_nan=False).encode()
    if len(payload) > 20000:
        raise ValueError("Request too large")
    with lock:
        process = subprocess.run(
            [GODOT, "--headless", "--path", str(ROOT), "-s", "scripts/district/agent.gd",
             "--", base64.b64encode(payload).decode()],
            capture_output=True, text=True, timeout=45, check=True)
    if "SCRIPT ERROR" in process.stderr:
        raise RuntimeError("Godot script error. Check project import and the local log.")
    result = next(line for line in process.stdout.splitlines() if line.startswith("DISTRICT_JSON "))
    return json.loads(result.split(" ", 1)[1])


@server.tool()
def building_inspect() -> dict[str, Any]:
    """Read the native editor's last saved plan, revision, allowed layout limits and live L0/L1 inventory."""
    return call("building_inspect")


@server.tool()
def building_layout(base: str, sample: str, kind: str, length: int, width: int,
                    bend: int, spacing: int, setback: int, propose: bool = False) -> dict[str, Any]:
    """Preview replacement by copies of an authored building along line/arc/ring.
    Use revision, sample ID and integer layout limits from building_inspect. Angles in degrees,
    lengths in meters. Replaces bridges and bindings ONLY if the user later confirms in the editor.
    Set propose to write the pending offer. Cannot modify the plan, post tasks or publish assets.
    """
    offer = dict(base=base, sample=sample, kind=kind, length=length, width=width,
                 bend=bend, spacing=spacing, setback=setback)
    return call("building_propose" if propose else "building_preview", offer=offer)


@server.tool()
def district_inspect() -> dict[str, Any]:
    """Read the optional eight-parcel draft (or demo), revision base, limits, paths and demand. Unsaved UI edits are private."""
    return call("inspect")


@server.tool()
def district_preview(base: str, commands: list[dict]) -> dict[str, Any]:
    """Validate and simulate 1–32 commands. Use base from inspect. Each has op and exactly these keys:
    grow(seed 0..999999), reroll(id), sample(id,sample),
    edit(id,field,value). Fields: active bool, floors/bays within limits, offset -1..1,
    setback 0..3. road(kind line/arc/ring, length 68..116 or 100..180 for ring,
    width 6..14, bend 10..70 degrees), layer(field,value) with booleans for bridge, lights,
    trees, stops, bins, yard, or height 4..7. interior(id,spec) requires use (warehouse/workshop/office/housing),
    stairs ([] for automatic or [x1,z1,x2,z2]), halls (0..12 such segments), integer mm
    relative to first facade corner with +x along facade and +z into building. Locked lots and human sample ranges are protected. No writes.
    """
    return call("preview", base=base, commands=commands)


@server.tool()
def district_propose(base: str, commands: list[dict]) -> dict[str, Any]:
    """Replace the single pending proposal after validation. Same commands as district_preview.
    No automatic application. A human reviews and applies it in the editor.
    """
    return call("propose", base=base, commands=commands)


if __name__ == "__main__":
    server.run(transport="stdio")
