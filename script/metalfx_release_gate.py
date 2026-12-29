"""Bind the unified Proton-FX payload to the reviewed launcher checkout and Beta App."""
import argparse
import atexit
import functools
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
DECLARATION = "metalfx-component-status-v1.json"
TRUSTED = ROOT / "native-app/Resources" / DECLARATION
REPOSITORY = "LSJOP/Proton-FX"
BETA_ID = "com.lsjop.helldivers2fx.native.phase1.beta"
BETA_VERSION = "1.6.4-beta.16"
APP_BUILD = "2026123002"
# The reviewed Compatible archive retains its original producer identity.
PAYLOAD_VERSION = "1.6.1-beta.16"
PAYLOAD_BUILD = "2026123001"
COMPONENT_VERSION = "0.1.0-beta.5"
COMPATIBLE_VERSION = "0.3.3-beta.2"
RELEASE_LOCK_SHA256 = "5e3c1fede501dd42e42b51814600b50ab51b03536b20326285a1d35692881388"
PRIVATE_INPUT = ROOT / "native-app/PrivateResources/FXFG"
PAYLOAD_COUNT = 34
HEX = re.compile(r"[a-f0-9]{64}")


def read_declaration(path):
    if path.is_symlink() or not path.is_file() or path.stat().st_size > 16384:
        raise ValueError("MetalFX release declaration missing or unsafe")
    row = json.loads(path.read_bytes())
    if not isinstance(row, dict) or type(row.get("schema")) is not int or row["schema"] != 1:
        raise ValueError("Invalid MetalFX release declaration")
    return row


def build_binding():
    """Read only the launcher's checked-in binding, never dispatch inputs or artifact metadata."""
    row = read_declaration(TRUSTED)
    origin, ci = row.get("reviewedSource"), row.get("buildInput")
    if (row.get("availability") != "held" or row.get("approvedComponent") is not None or row.get("payloads") != []
            or row.get("launcherBinding") != dict(version=BETA_VERSION, build=APP_BUILD,
                                                  payloadVersion=PAYLOAD_VERSION, payloadBuild=PAYLOAD_BUILD)
            or not isinstance(origin, dict) or origin.get("repository") != "https://github.com/" + REPOSITORY
            or not isinstance(origin.get("commit"), str) or not re.fullmatch("[a-f0-9]{40}", origin["commit"])
            or not isinstance(row.get("manifestSHA256"), str) or not HEX.fullmatch(row["manifestSHA256"])
            or not isinstance(ci, dict) or not isinstance(ci.get("artifactSHA256"), str)
            or not HEX.fullmatch(ci["artifactSHA256"])
            or any(type(ci.get(k)) is not int or not 0 < ci[k] < 10**20 for k in ("runID", "jobID", "artifactID"))):
        raise ValueError("Missing or invalid reviewed Proton-FX build binding")
    return row


def info_if_present(resources):
    info = resources.parent / "Info.plist"
    if info.is_symlink() or (info.exists() and not info.is_file()):
        raise ValueError("Unsafe App Info.plist")
    if not info.exists():
        return {}
    if info.stat().st_size > 1024 * 1024:
        raise ValueError("Unsafe App Info.plist")
    contents = plistlib.loads(info.read_bytes())
    if not isinstance(contents, dict):
        raise ValueError("Invalid App Info.plist")
    return contents


def require_app(identity):
    if (identity.get("CFBundleIdentifier"), identity.get("HD2UpdateChannel"), identity.get("HD2BetaReleaseVersion"),
            identity.get("CFBundleVersion"), identity.get("CFBundleShortVersionString")) != (
            BETA_ID, "beta", BETA_VERSION, APP_BUILD, BETA_VERSION.split("-", 1)[0]):
        raise ValueError("Proton-FX payload is restricted to the exact Beta App and build")


def verify_release_lock(directory):
    lock = directory / "payload/Compatible/release.json"
    if (lock.is_symlink() or not lock.is_file() or lock.stat().st_size > 64 * 1024
            or lock.resolve() != directory.resolve() / "payload/Compatible/release.json"):
        raise ValueError("Missing or unsafe Proton-FX release lock")
    data = lock.read_bytes()
    if hashlib.sha256(data).hexdigest() != RELEASE_LOCK_SHA256:
        raise ValueError("Proton-FX release lock digest differs")
    release = json.loads(data)
    binding = {"appVersion": PAYLOAD_VERSION, "appBuild": PAYLOAD_BUILD, "componentVersion": COMPONENT_VERSION,
               "compatibleVersion": COMPATIBLE_VERSION, "profile": "tail1121"}
    if not isinstance(release, dict) or any(release.get(k) != v for k, v in binding.items()):
        raise ValueError("Proton-FX release lock binding differs")


def verify_manifest(directory, binding):
    manifest = directory / "manifest.json"
    if (directory.is_symlink() or not directory.is_dir()
            or {p.name for p in directory.iterdir()} != {"manifest.json", "payload"}
            or manifest.is_symlink() or not manifest.is_file() or manifest.stat().st_size > 2 * 1024 * 1024):
        raise ValueError("Unsafe Proton-FX bundle or manifest")
    data = manifest.read_bytes()
    if hashlib.sha256(data).hexdigest() != binding["manifestSHA256"]:
        raise ValueError("Proton-FX manifest digest differs from the reviewed launcher binding")
    row = json.loads(data)
    if (not isinstance(row, dict) or row.get("sourceCommit") != binding["reviewedSource"]["commit"]
            or row.get("version") != COMPONENT_VERSION or row.get("channel") != "beta"
            or {"acceptance", "payloadBaseURL", "releaseIntent"}.intersection(row)
            or not isinstance(row.get("guestRuntime"), dict) or "productionWindowEvidenceSHA256" in row["guestRuntime"]
            or not isinstance(row.get("files"), list) or len(row["files"]) != PAYLOAD_COUNT
            or any(not isinstance(f, dict) or not isinstance(f.get("path"), str) for f in row["files"])):
        raise ValueError("Unexpected Proton-FX manifest source, version or contents")
    paths = sorted(f["path"] for f in row["files"])
    if len(set(p.casefold() for p in paths)) != PAYLOAD_COUNT:
        raise ValueError("Duplicate Proton-FX payload path")
    return paths


@functools.lru_cache(maxsize=1)
def runtime_verifier():
    # One compiler invocation per process. Never cache a tree check or run artifact code.
    scratch = tempfile.TemporaryDirectory(prefix="proton-fx-release-check-")
    atexit.register(scratch.cleanup)
    executable = Path(scratch.name) / "verify"
    subprocess.run([
        "/usr/bin/xcrun", "swiftc", "-swift-version", "6", "-parse-as-library",
        str(ROOT / "native-app/Core/FXFGComponent.swift"),
        str(ROOT / "native-app/checks/FXFGBundledReleaseCheck.swift"),
        "-o", str(executable),
    ], check=True, timeout=180)
    return executable


def verify_tree(directory, declaration):
    try:
        result = subprocess.run(
            [str(runtime_verifier()), str(directory.resolve()), BETA_VERSION, APP_BUILD],
            input=json.dumps(declaration).encode(), check=True, timeout=90, stdout=subprocess.PIPE
        )
        return json.loads(result.stdout)
    except (subprocess.SubprocessError, OSError) as exc:
        raise ValueError("Proton-FX runtime tree verification failed") from exc


def verify_bundle(directory, binding):
    paths = verify_manifest(directory, binding)
    verify_release_lock(directory)
    expected = {"version": COMPONENT_VERSION, "sourceCommit": binding["reviewedSource"]["commit"],
                "manifestSHA256": binding["manifestSHA256"], "appVersion": PAYLOAD_VERSION,
                "appBuild": PAYLOAD_BUILD, "payloads": paths}
    ready = {**binding, "availability": "ready", "approvedComponent": COMPONENT_VERSION,
             "openGates": [], "payloads": paths}
    if verify_tree(directory, ready) != expected:
        raise ValueError("Runtime verifier does not match the reviewed Proton-FX build")
    return ready


def verify(resources):
    resources = Path(resources)
    if resources.is_symlink() or (resources.name == "Resources" and resources.parent.is_symlink()):
        raise ValueError("Unsafe App Resources")
    row = read_declaration(resources / DECLARATION)
    identity = info_if_present(resources)
    directory = resources / "FXFG"
    root = resources.parent if resources.name == "Resources" else resources
    ready = row.get("availability") == "ready"
    for path in root.rglob("*"):
        if ready and directory in path.parents:
            continue
        name = path.name.lower()
        if (name.startswith("fxfg") or "wmtr" in name) and path.suffix.lower() in {
                ".dylib", ".metallib", ".so", ".bundle", ".dll"}:
            raise ValueError("Unaccepted MetalFX/WMTR runtime payload: " + path.name)
    if not ready:
        if (row != read_declaration(TRUSTED) or row.get("availability") != "held"
                or row.get("approvedComponent") is not None or row.get("payloads") != []
                or directory.exists() or directory.is_symlink()):
            raise ValueError("Restricted App cannot contain a component approval or payload")
        if (identity.get("CFBundleIdentifier") == BETA_ID and identity.get("HD2UpdateChannel") == "beta"
                and identity.get("HD2BetaReleaseVersion") in (BETA_VERSION, "1.6.1-beta.8", "1.6.1-beta.10",
                                                               "1.6.1-beta.11", "1.6.1-beta.12", "1.6.1-beta.13", "1.6.1-beta.14", "1.6.1-beta.15")):
            raise ValueError("Beta requires the unified Proton-FX package")
        return row

    require_app(identity)
    if resources.name != "Resources" or row != verify_bundle(directory, build_binding()):
        raise ValueError("App declaration does not match the reviewed Proton-FX bundle")
    return row


def stage_beta(resources):
    """Stage the checked-in Proton-FX build before sealing it with the App's code signature."""
    resources = Path(resources)
    if resources.name != "Resources" or resources.is_symlink() or resources.parent.is_symlink():
        raise ValueError("Unsafe App Resources")
    require_app(info_if_present(resources))
    if PRIVATE_INPUT.is_symlink() or not PRIVATE_INPUT.is_dir() or PRIVATE_INPUT.resolve() != PRIVATE_INPUT:
        raise ValueError("Missing or unsafe Proton-FX build input")
    destination = resources / "FXFG"
    declaration = resources / DECLARATION
    binding = build_binding()
    if destination.exists() or destination.is_symlink() or read_declaration(declaration) != binding:
        raise ValueError("Cannot replace an existing payload or mismatched declaration")
    expected = verify_bundle(PRIVATE_INPUT, binding)
    with tempfile.TemporaryDirectory(prefix=".proton-fx-stage-", dir=resources.parent) as scratch:
        tree = Path(scratch) / "FXFG"
        shutil.copytree(PRIVATE_INPUT, tree, symlinks=True)
        if verify_bundle(tree, binding) != expected:
            raise ValueError("Staged Proton-FX snapshot changed")
        staged = Path(scratch) / declaration.name
        staged.write_text(json.dumps(expected, indent=2) + "\n")
        tree.rename(destination)
        try:
            staged.replace(declaration)
        except BaseException:
            destination.rename(tree)
            raise


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("resources", type=Path)
    parser.add_argument("--stage-beta", action="store_true")
    args = parser.parse_args()
    try:
        if args.stage_beta:
            stage_beta(args.resources)
            print("MetalFX staging: reviewed Proton-FX build verified")
            parser.exit(0)
        row = verify(args.resources)
    except (ValueError, OSError) as exc:
        parser.exit(1, f"MetalFX release gate: {exc}\n")
    print("MetalFX release gate:", "READY; verified unified Proton-FX build"
          if row["availability"] == "ready" else "HELD; no experimental runtime payload")
