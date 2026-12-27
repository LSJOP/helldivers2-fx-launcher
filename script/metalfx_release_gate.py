"""Verify the release's held or production-signed MetalFX bundle."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
SOURCE = "8be977780a71d6d64866a0d44eda73a19f3de820"
BETA_ID = "com.lsjop.helldivers2fx.native.phase1.beta"
BETA_VERSION = "1.6.1-beta.11"
APP_BUILD = "2026122801"
COMPONENT_VERSION = "0.1.0-beta.2"
COMPATIBLE_VERSION = "0.3.3-beta.2"
INTENT = "hd2fxnative-beta.11-experimental"
RELEASE_LOCK_SHA256 = "ff37af5389140c7e31b5f3877011907d87003eca3843d41c4d82f98d2bd25926"
HELD_GATES = {
    "five_minute_stability", "fast_camera_image_quality", "safe_fallback",
    "single_game_stream_binding", "ui_independent_completed_statistics",
}
PRIVATE_INPUT = ROOT / "native-app/PrivateResources/FXFG"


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


def verify_release_lock(directory):
    lock = directory / "payload/Compatible/release.json"
    if (lock.is_symlink() or not lock.is_file() or lock.stat().st_size > 64 * 1024
            or lock.resolve() != directory.resolve() / "payload/Compatible/release.json"):
        raise ValueError("Missing or unsafe Proton-FX release lock")
    data = lock.read_bytes()
    if hashlib.sha256(data).hexdigest() != RELEASE_LOCK_SHA256:
        raise ValueError("Proton-FX release lock digest differs")
    release = json.loads(data)
    binding = {"appVersion": BETA_VERSION, "appBuild": APP_BUILD, "componentVersion": COMPONENT_VERSION,
               "compatibleVersion": COMPATIBLE_VERSION, "profile": "tail1121", "intent": INTENT}
    if not isinstance(release, dict) or any(release.get(k) != v for k, v in binding.items()):
        raise ValueError("Proton-FX release lock binding differs")


def verify_signed_bundle(directory):
    # Compile the runtime's verifier and compiled-in trust with reviewed checkout
    # source. No key argument, fixture key, or executable supplied by the bundle.
    if directory.is_symlink():
        raise ValueError("Unsafe FXFG bundle directory")
    with tempfile.TemporaryDirectory(prefix="fxfg-release-check-") as scratch:
        executable = Path(scratch) / "verify"
        try:
            subprocess.run([
                "/usr/bin/xcrun", "swiftc", "-swift-version", "6", "-parse-as-library",
                str(ROOT / "native-app/Core/FXFGComponent.swift"),
                str(ROOT / "native-app/checks/FXFGBundledReleaseCheck.swift"),
                "-o", str(executable),
            ], check=True, timeout=180)
            result = subprocess.run(
                [str(executable), str(directory.resolve())], check=True, timeout=90, stdout=subprocess.PIPE
            )
            verify_release_lock(directory)
            return json.loads(result.stdout)
        except (subprocess.SubprocessError, OSError) as exc:
            raise ValueError("Production FXFG receipt, trust or tree did not verify") from exc


def require_app_binding(identity, approval):
    if (approval.get("appVersion") != BETA_VERSION or approval.get("appBuild") != APP_BUILD
            or approval.get("releaseIntent") != INTENT
            or approval["appBuild"] != identity.get("CFBundleVersion")):
        raise ValueError("Signed FXFG input is for another App release or build")


def verify(resources):
    resources = Path(resources)
    if resources.is_symlink() or (resources.name == "Resources" and resources.parent.is_symlink()):
        raise ValueError("Unsafe App Resources")
    declaration = resources / "metalfx-component-status-v1.json"
    if declaration.is_symlink() or not declaration.is_file() or declaration.stat().st_size > 16384:
        raise ValueError("MetalFX release declaration missing or unsafe")
    row = json.loads(declaration.read_bytes())
    if not isinstance(row, dict) or type(row.get("schema")) is not int or row["schema"] != 1:
        raise ValueError("Invalid MetalFX release declaration")
    source = row.get("reviewedSource")
    if not isinstance(source, dict):
        raise ValueError("Missing reviewed MetalFX source")
    identity = info_if_present(resources)
    is_beta = identity.get("CFBundleIdentifier") == BETA_ID and identity.get("HD2UpdateChannel") == "beta"
    bound_beta = identity.get("HD2BetaReleaseVersion") == BETA_VERSION
    directory = resources / "FXFG"
    # Inspect Contents, including Frameworks and MacOS, for runtime payloads
    # outside the sole signed location (whose complete tree will be verified).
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
        open_gates = row.get("openGates")
        if (row.get("availability") != "held" or row.get("approvedComponent") is not None
                or row.get("payloads") != [] or source.get("commit") != SOURCE
                or not isinstance(open_gates, list) or len(open_gates) != len(HELD_GATES)
                or any(not isinstance(gate, str) for gate in open_gates)
                or set(open_gates) != HELD_GATES
                or "receiptSHA256" in row or "releaseIntent" in row or directory.exists() or directory.is_symlink()):
            raise ValueError("Restricted Beta cannot contain a component approval or payload")
        if is_beta and (bound_beta or identity.get("HD2BetaReleaseVersion") in ("1.6.1-beta.8", "1.6.1-beta.10")):
            raise ValueError("Beta.11 requires an accepted production FXFG component, not a held declaration")
        return row

    if (resources.name != "Resources" or not is_beta or not bound_beta
            or row.get("approvedComponent") != COMPONENT_VERSION or row.get("openGates") != []
            or source.get("repository") != "https://github.com/LSJOP/Proton-FX"
            or directory.is_symlink() or not directory.is_dir()):
        raise ValueError("Ready FXFG is restricted to the exact Beta.11 App and component")
    approval = verify_signed_bundle(directory)
    require_app_binding(identity, approval)
    if (approval.get("sourceCommit") != SOURCE or approval["version"] != COMPONENT_VERSION or row["approvedComponent"] != approval["version"]
            or source.get("commit") != approval["sourceCommit"]
            or row.get("receiptSHA256") != approval["receiptSHA256"]
            or row.get("releaseIntent") != approval.get("releaseIntent")
            or row.get("payloads") != approval["payloads"]):
        raise ValueError("MetalFX release declaration does not match the signed bundle")
    return row


def stage_signed_beta(resources):
    """Install only the separately staged, exact signed input, before signing the App."""
    resources = Path(resources)
    if resources.name != "Resources" or resources.is_symlink() or resources.parent.is_symlink():
        raise ValueError("Unsafe App Resources")
    identity = info_if_present(resources)
    if (identity.get("CFBundleIdentifier"), identity.get("HD2UpdateChannel"),
            identity.get("HD2BetaReleaseVersion")) != (BETA_ID, "beta", BETA_VERSION):
        raise ValueError("Can only stage FXFG in a new Beta.11 App")
    if PRIVATE_INPUT.is_symlink() or not PRIVATE_INPUT.is_dir():
        raise ValueError("No independently signed 0.1.0-beta.2 input was staged")
    if PRIVATE_INPUT.resolve() != PRIVATE_INPUT:
        raise ValueError("Unsafe FXFG input directory")
    destination = resources / "FXFG"
    declaration = resources / "metalfx-component-status-v1.json"
    if destination.exists() or destination.is_symlink() or declaration.is_symlink() or not declaration.is_file():
        raise ValueError("Beta.11 staging will not replace an existing payload or unsafe declaration")
    source_approval = verify_signed_bundle(PRIVATE_INPUT)
    require_app_binding(identity, source_approval)
    with tempfile.TemporaryDirectory(prefix=".fxfg-stage-", dir=resources.parent) as scratch:
        tree = Path(scratch) / "FXFG"
        # Never dereference links from an input bundle. Validate the staged
        # snapshot before it is copied into or signed with the App.
        shutil.copytree(PRIVATE_INPUT, tree, symlinks=True)
        approval = verify_signed_bundle(tree)
        if approval != source_approval or approval.get("sourceCommit") != SOURCE or approval["version"] != COMPONENT_VERSION:
            raise ValueError("Unexpected FXFG release version")
        row = {
            "schema": 1, "feature": "MetalFX 2x", "availability": "ready",
            "approvedComponent": approval["version"],
            "reviewedSource": {"repository": "https://github.com/LSJOP/Proton-FX", "commit": approval["sourceCommit"]},
            "receiptSHA256": approval["receiptSHA256"], "openGates": [], "payloads": approval["payloads"],
        }
        if approval.get("releaseIntent") is not None:
            row["releaseIntent"] = approval["releaseIntent"]
        staged_declaration = Path(scratch) / declaration.name
        staged_declaration.write_text(json.dumps(row, indent=2) + "\n")
        tree.rename(destination)
        try:
            staged_declaration.replace(declaration)
        except BaseException:
            destination.rename(tree)
            raise


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("resources", type=Path)
    parser.add_argument("--stage-signed-beta", action="store_true")
    args = parser.parse_args()
    try:
        if args.stage_signed_beta:
            stage_signed_beta(args.resources)
            print("MetalFX staging: production-signed 1080p component verified")
            parser.exit(0)
        row = verify(args.resources)
    except (ValueError, OSError) as exc:
        parser.exit(1, f"MetalFX release gate: {exc}\n")
    print("MetalFX release gate:", "READY; production-signed 1080p component verified"
          if row["availability"] == "ready" else "HELD; no experimental runtime payload")
