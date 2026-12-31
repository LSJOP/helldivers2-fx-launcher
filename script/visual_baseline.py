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


def comparison(page, previous, actual, *, consolidated=False):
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
        if consolidated:
            require(actual["settings.language"][1] <= actual["settings.appearance"][1] < positions[0],
                    "Basic settings must precede themes")
            require(positions[0] < actual["settings.visualEffects"][1] < actual["settings.interfaceAudio"][1],
                    "Expected themes, effects and sounds together in Settings")
    elif page == "mods":
        # The offline, empty profile keeps the original two embedded icon
        # covers in row one. Compare their drawings, not new text or controls.
        positions = []
        for key, x in (("ping", 260), ("session", 717)):
            # Align the displacement of the backing-pixel origins before
            # converting to points. Both original rows start at 493.5 pt.
            left, top, width, height = actual["mods.cover." + key] if consolidated else [x, 493.5, 443, 86]
            require(abs(left-x) < 1 and abs(width-443) < 1 and abs(height-86) < 1 and
                    410 < top < 745, "Changed MOD cover " + key)
            positions.append(top)
            shift = round(top - 493.5)
            include(key + " artwork", [x+202, 497, 230, 78], 0.13,
                    [round(left)+202, 497+shift, 230, 78])
            include(key + " icon", [x+296, 514, 46, 44], 0.09,
                    [round(left)+296, 514+shift, 46, 44])
        require(abs(positions[0]-positions[1]) < 1, "Misaligned MOD covers")
        if consolidated:
            require(all(k in actual for k in ("mods.filter", "mods.sort", "mods.category", "mods.platform")),
                    "Missing filters or sorting")
            require(actual["mods.sort"][0] > actual["mods.filter"][0], "Sorting must follow status")
    elif page == "logs":
        include("log actions", [262, 325, 590, 50])
        include("log surface", [265, 550, 881, 260])
    elif page == "performance":
        include("performance actions", [258, 325, 422, 106])
        include("panel headers", [260, 442, 880, 46])
        include("hardware panel", [260, 488, 880, 189], 0.08)
    elif page == "dashboard":
        if consolidated:
            require(not any(k.startswith("settings.") for k in actual), "Settings leaked onto Dashboard")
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
                                  regions=comparison(page, *frames,
                                                     consolidated=sample["app"]["commit"] != ref["app"]["commit"])))
    elif args.pages != PAGES or args.themes != THEMES:
        raise ValueError("Select --compare when requesting views")
    request = dict(native=str(native), bundle=str(app) if app else None, images=assets["images"], pairs=pairs)
    data = subprocess.check_output(["/usr/bin/xcrun", "swift", str(native / "checks/VisualBaseline.swift")],
                                   input=json.dumps(request).encode())
    checks = json.loads(data)
    result.update(windows=len(pairs), regions=len(checks), differences=[x for x in checks if not x["passed"]],
                  max_changed=max([x["changed"] for x in checks], default=0))
    require(not result["differences"], "Inspect changed regions, keep the reference unchanged")
