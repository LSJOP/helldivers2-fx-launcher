"""Install one pinned Proton-FX Actions artifact as private Beta.11 build input."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import tempfile
import zipfile
from metalfx_release_gate import PRIVATE_INPUT, APP_BUILD, COMPONENT_VERSION, SOURCE, require_app_binding, verify_signed_bundle

# Immutable archive exported unchanged by the Proton-FX Compatible release job.
# Its historical Actions name is an internal identifier, not an update channel.
# Set only after independent verification of the new production-signed ZIP.
# No dispatch input can supply a missing pin.
COMPATIBLE_ZIP_SHA256 = ""

ARTIFACT = "fxfg-beta1-signed-launcher-input"
REPOSITORY = "LSJOP/Proton-FX"
MAX_TOTAL = 512 * 1024 * 1024
MAX_FILE = 256 * 1024 * 1024
HEX = re.compile(r"[a-f0-9]{64}")
SHA = re.compile(r"[a-f0-9]{40}")
ID = re.compile(r"[1-9][0-9]{0,19}")
RELATIVE = re.compile(r"[A-Za-z0-9_.+/-]{1,180}")


def check_metadata(meta, artifact_id, run_id, head_sha, digest):
    run = meta.get("workflow_run")
    if (not isinstance(run, dict) or meta.get("id") != int(artifact_id)
            or meta.get("name") != ARTIFACT or meta.get("expired") is not False
            or meta.get("digest") != "sha256:" + digest
            or run.get("id") != int(run_id) or run.get("head_sha") != head_sha
            or type(meta.get("size_in_bytes")) is not int or not 0 < meta["size_in_bytes"] <= MAX_TOTAL):
        raise ValueError("FXFG artifact ID, origin run, source, lifetime or digest differs")


def extract(archive, destination, expected_digest):
    if not HEX.fullmatch(expected_digest) or not 0 < archive.stat().st_size <= MAX_TOTAL:
        raise ValueError("Invalid FXFG archive bounds")
    checksum = hashlib.sha256()
    with archive.open("rb") as source:
        for block in iter(lambda: source.read(1 << 20), b""):
            checksum.update(block)
    if checksum.hexdigest() != expected_digest:
        raise ValueError("FXFG archive digest differs")
    seen, total, root_items = set(), 0, set()
    with zipfile.ZipFile(archive) as zipped:
        entries = zipped.infolist()
        if not 2 <= len(entries) <= 260:
            raise ValueError("Invalid FXFG archive entries")
        for item in entries:
            name = item.filename.removesuffix("/")
            parts = name.split("/")
            mode = item.external_attr >> 16
            kind = stat.S_IFMT(mode)
            normalized = name.casefold()
            if (not RELATIVE.fullmatch(name) or any(x in ("", ".", "..") for x in parts)
                    or normalized in seen or mode & 0o7000 or item.flag_bits & 1
                    or kind not in (0, stat.S_IFDIR if item.is_dir() else stat.S_IFREG)
                    or not ((parts == ["receipt.json"] and not item.is_dir())
                            or (parts[0] == "payload" and (len(parts) > 1 or item.is_dir())))
                    or (item.is_dir() and item.file_size)
                    or (not item.is_dir() and not 0 < item.file_size <= MAX_FILE)
                    or (parts == ["receipt.json"] and item.file_size > 2 * 1024 * 1024)):
                raise ValueError("Unsafe FXFG archive member")
            seen.add(normalized)
            root_items.add(parts[0])
            total += item.file_size
            if total > MAX_TOTAL:
                raise ValueError("FXFG archive expands beyond maximum")
            target = destination / name
            if item.is_dir():
                target.mkdir(parents=True, exist_ok=True)
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                with zipped.open(item) as source, target.open("xb") as out:
                    remaining = item.file_size
                    while remaining:
                        block = source.read(min(1 << 20, remaining))
                        if not block:
                            raise ValueError("Truncated FXFG archive entry")
                        out.write(block)
                        remaining -= len(block)
                    if source.read(1):
                        raise ValueError("FXFG archive entry exceeds metadata")
    if root_items != {"receipt.json", "payload"}:
        raise ValueError("Incomplete FXFG archive")


def fetch(artifact_id, run_id, head_sha, digest):
    if (not ID.fullmatch(artifact_id) or not ID.fullmatch(run_id)
            or not SHA.fullmatch(head_sha) or not HEX.fullmatch(digest)):
        raise ValueError("Beta.11 requires an independently pinned run, artifact and digest")
    if head_sha != SOURCE or not HEX.fullmatch(COMPATIBLE_ZIP_SHA256) or digest != COMPATIBLE_ZIP_SHA256:
        raise ValueError("Compatible release archive differs from the reviewed package")
    path = f"repos/{REPOSITORY}/actions/artifacts/{artifact_id}"
    meta = json.loads(subprocess.check_output(["gh", "api", path], timeout=45))
    check_metadata(meta, artifact_id, run_id, head_sha, digest)
    run = json.loads(subprocess.check_output(["gh", "api", f"repos/{REPOSITORY}/actions/runs/{run_id}"], timeout=45))
    if (run.get("id") != int(run_id) or run.get("head_sha") != head_sha
            or run.get("head_branch") != "dev/fxfg" or run.get("event") != "workflow_dispatch"
            or run.get("path") != ".github/workflows/checks.yml"
            or (run.get("repository") or {}).get("full_name") != REPOSITORY
            or (run.get("head_repository") or {}).get("full_name") != REPOSITORY
            or run.get("status") != "completed" or run.get("conclusion") != "success"):
        raise ValueError("FXFG artifact run is not the pinned successful run")
    if PRIVATE_INPUT.exists() or PRIVATE_INPUT.is_symlink() or PRIVATE_INPUT.parent.resolve() != PRIVATE_INPUT.parent:
        raise ValueError("FXFG input path exists or is unsafe")
    PRIVATE_INPUT.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".fxfg-ci-", dir=PRIVATE_INPUT.parent) as temp:
        scratch = Path(temp)
        archive = scratch / "artifact.zip"
        with archive.open("xb") as target:
            proc = subprocess.Popen(["gh", "api", path + "/zip"], stdout=subprocess.PIPE)
            try:
                assert proc.stdout
                remaining = meta["size_in_bytes"]
                while remaining:
                    block = proc.stdout.read(min(remaining, 1 << 20))
                    if not block:
                        raise ValueError("FXFG artifact ended early")
                    target.write(block)
                    remaining -= len(block)
                if proc.stdout.read(1) or proc.wait(timeout=15):
                    raise ValueError("FXFG artifact download size or status differs")
            finally:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait(timeout=15)
        destination = scratch / "FXFG"
        destination.mkdir(mode=0o700)
        extract(archive, destination, digest)
        approval = verify_signed_bundle(destination)
        if approval.get("version") != COMPONENT_VERSION or approval.get("sourceCommit") != head_sha:
            raise ValueError("Signed FXFG version or source differs from the pinned run")
        require_app_binding({"CFBundleVersion": APP_BUILD}, approval)
        os.rename(destination, PRIVATE_INPUT)
    print("Verified unified Proton-FX Compatible archive and production signature before Beta.11 packaging")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    for option in ("artifact", "run", "head", "sha256"):
        p.add_argument("--" + option, required=True)
    a = p.parse_args()
    try:
        fetch(a.artifact, a.run, a.head, a.sha256)
    except (ValueError, OSError, zipfile.BadZipFile, subprocess.SubprocessError) as error:
        p.exit(1, f"FXFG CI intake refused: {error}\n")
