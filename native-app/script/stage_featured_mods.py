"""Check that older third-party MOD archives cannot reach a Launcher build."""
import argparse
import json
from pathlib import Path


CATALOG = Path(__file__).resolve().parents[1] / "Resources/mod-catalog.json"


def stage(resources, verify):
    # No legacy Lua payload has verified redistribution rights. Run the same
    # check during resource staging and final verification. Never rewrite an
    # unexpected file, including one left behind by an incremental build.
    entries = json.loads(CATALOG.read_bytes())["items"]
    if any(e["role"] in ("builtin", "builtinSupport") for e in entries):
        raise ValueError("A bundled MOD needs an approved distribution source")
    folder = resources / "Featured"
    if resources.is_symlink() or not resources.is_dir() or folder.is_symlink():
        raise ValueError("Invalid app resource directory")
    if folder.exists() and (not folder.is_dir() or any(folder.iterdir())):
        raise ValueError("Unapproved Featured payload. Use a clean build output directory.")
    print("Verified" if verify else "Checked", "no bundled third-party Featured archives")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("resources", type=Path)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    stage(args.resources, args.verify)
