"""Read-only baseline comparison for the existing UI resource checker."""
import json
from pathlib import Path
import subprocess

BASE = Path(__file__).resolve().parents[1] / "docs/visual-baselines/v1.7.0"
PINS = {"manifest.json": "93445e6f89b9178ee93c9bdca711d750d6c6b55e7f14598082c0382e9446eb10",
        "resources.json": "c9e70c828c14fc51d29313b56181883a28d5236c657fa7afeb6f560072539e60"}
THEMES = ("superEarth", "annihilation")
PAGES = ("dashboard", "performance", "mods", "logs", "settings")


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def comparison(page, previous, actual):
    # Positive selection keeps the live clock, app version, hardware values,
    # session text, charts, animation bands and remote MOD contents out of the diff.
    regions = []

    def include(name, rect, limit=0.055, new=None):
        regions.append(dict(name=name, reference=rect, candidate=new or rect, tolerance=limit))

    include("winged logo", [16, 62, 205, 52])
    include("inclined badge and name", [20, 114, 200, 62])
    include("navigation", [5, 216, 230, 226])
    include("soldiers and flag", [5, 485, 230, 235], 0.09)
    include("emblem and footer", [40, 721, 160, 110], 0.065)
    include("dashboard hero" if page == "dashboard" else "themed page banner", [245, 2, 890, 290], 0.055)
    for key in ["nav." + item for item in PAGES] + ["page.title"]:
        require(key in actual and len(actual[key]) == 4 and
                all(abs(a-b) <= 1 for a, b in zip(actual[key], previous[key])), "Changed frame " + key)
    if page == "settings":
        # v1.8 moved the original cards into the first Settings panel. The
        # vertical offset may change, the two cards and their art remain intact.
        positions = []
        for theme in THEMES:
            key = "settings.theme." + theme
            x, y, w, h = previous[key]
            left, top, width, height = actual[key]
            require(abs(w-width) < 1 and abs(h-height) < 1 and abs(x-left) < 1, "Changed preview " + key)
            positions.append(top)
            require(top + height <= 850 and top > actual["settings.language"][1], "Clipped preview " + key)
            for label, offset, span in (("left", 9, 88), ("center", 97, 237), ("right", 334, 88)):
                include(theme + " " + label, [int(x)+offset, round(y)+8, span, 137], 0.17,
                        [int(left)+offset, round(top)+8, span, 137])
        require(abs(positions[0]-positions[1]) < 1, "Misaligned theme previews")
    elif page == "logs":
        include("log actions", [262, 325, 590, 50])
        include("log surface", [265, 550, 881, 260])
    elif page == "performance":
        include("performance actions", [258, 325, 422, 106])
        include("panel headers", [260, 442, 880, 46])
        include("hardware panel", [260, 488, 880, 189], 0.08)
    elif page == "dashboard":
        include("graphics card", [266, 426, 423, 267], 0.09)
        include("launch action", [262, 728, 877, 36])
        include("FX controls", [276, 787, 270, 37])
    return regions


def check(args, result, native, digest, check_resources):
    for name, checksum in PINS.items():
        require(digest(BASE / name) == checksum, "Reference changed without a new baseline " + name)
    ref = json.loads((BASE / "manifest.json").read_bytes())
    assets = json.loads((BASE / "resources.json").read_bytes())
    for path, checksum in assets["catalog"].items():
        require(digest(native / path) == checksum, "Catalog mapping changed " + path)
    for row in assets["images"]:
        require(digest(native / row["path"]) == row["sha256"], "Visual asset changed " + row["path"])
    result.update(visual_assets=len(assets["images"]), mappings=len(assets["catalog"]),
                  reference=ref["app"], scope="protected resources")
    app = args.app.resolve() if args.app else None
    if app:
        resources = app / "Contents/Resources"
        check_resources(resources)
        records = json.loads(subprocess.check_output(["/usr/bin/xcrun", "assetutil", "--info", str(resources / "Assets.car")]))
        names = {(row["Name"], row["PixelWidth"], row["PixelHeight"])
                 for row in records if row.get("AssetType") in ("Image", "Icon Image")}
        for image in assets["images"]:
            if image["bundle"].startswith("Assets.car#"):
                require((image["bundle"].split("#")[1], *image["pixels"]) in names,
                        "Changed compiled image " + image["path"])
        result["bundle"] = json.loads((resources / "BuildMetadata.json").read_bytes())
    pairs = []
    if args.compare:
        require(args.compare.resolve() != BASE, "Reference cannot be a candidate")
        sample = json.loads((args.compare / "manifest.json").read_bytes())
        for key in ("schema", "appearance", "language", "scale", "window", "state"):
            require(sample[key] == ref[key], "Capture conditions differ " + key)
        if app:
            require(all(sample["app"][k] == result["bundle"][k]
                        for k in ("version", "build", "configuration", "commit")), "Candidate and screenshots differ")
        result["scope"] = "selected window regions"
        result["candidate"] = sample["app"]
        for theme in args.themes:
            for page in args.pages:
                name = theme + "-" + page + ".jpg"
                frames = []
                for folder, data in ((BASE, ref), (args.compare, sample)):
                    rows = [r for r in data["captures"] if r["page"] == page and r["theme"] == theme]
                    require(len(rows) == 1 and rows[0]["file"] == name and rows[0]["sha256"] == digest(folder / name),
                            "Missing or altered capture " + name)
                    frames.append(rows[0]["frames"])
                pairs.append(dict(reference=str(BASE / name), candidate=str(args.compare / name),
                                  regions=comparison(page, *frames)))
    elif args.pages != PAGES or args.themes != THEMES:
        raise ValueError("Select --compare when requesting views")
    request = dict(native=str(native), bundle=str(app) if app else None, images=assets["images"], pairs=pairs)
    data = subprocess.check_output(["/usr/bin/xcrun", "swift", str(native / "checks/VisualBaseline.swift")],
                                   input=json.dumps(request).encode())
    checks = json.loads(data)
    result.update(windows=len(pairs), regions=len(checks), differences=[x for x in checks if not x["passed"]],
                  max_changed=max([x["changed"] for x in checks], default=0))
    require(not result["differences"], "Inspect changed regions, keep the reference unchanged")
