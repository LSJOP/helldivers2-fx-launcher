"""Reject an experimental payload in the restricted MetalFX Beta release.

The in-bundle status document is informational, never an approval mechanism.
Opening the gate requires a separately reviewed implementation and exact payload.
"""
import argparse
import json
from pathlib import Path

SOURCE = "794f57bb0d03898d00a6063b1dc27d8beb299331"


def verify(resources):
    resources = Path(resources)
    declaration = resources / "metalfx-component-status-v1.json"
    if declaration.is_symlink() or not declaration.is_file() or declaration.stat().st_size > 8192:
        raise ValueError("MetalFX release declaration missing or unsafe")
    row = json.loads(declaration.read_bytes())
    if (row.get("schema") != 1 or row.get("availability") != "held"
            or row.get("approvedComponent") is not None or row.get("payloads") != []
            or row.get("reviewedSource", {}).get("commit") != SOURCE
            or set(row.get("openGates", [])) != {
                "five_minute_stability", "fast_camera_image_quality", "safe_fallback",
                "single_game_stream_binding", "ui_independent_completed_statistics"}):
        raise ValueError("Restricted Beta cannot contain a component approval or payload")
    # Inspect the complete App when given its Resources directory, including
    # Frameworks and MacOS. Exact known experiment names cannot ride in a Core ZIP.
    root = resources.parent if resources.name == "Resources" else resources
    for path in root.rglob("*"):
        name = path.name.lower()
        if (name.startswith("fxfg") or "wmtr" in name) and path.suffix.lower() in {
                ".dylib", ".metallib", ".so", ".bundle"}:
            raise ValueError("Unaccepted MetalFX/WMTR runtime payload: " + path.name)
    return row


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("resources", type=Path)
    verify(parser.parse_args().resources)
    print("MetalFX release gate: HELD; no experimental runtime payload")
