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
from metalfx_release_gate import HEX, PRIVATE_INPUT, REPOSITORY, build_binding, verify_bundle

ARTIFACT = "proton-fx-compatible-beta"
BRANCH = "dev/fxfg"
JOB = "compatible-beta"
MAX_TOTAL = 512 * 1024 * 1024
MAX_FILE = 256 * 1024 * 1024
RELATIVE = re.compile(r"[A-Za-z0-9_.+/-]{1,180}")


def check_metadata(meta, run, job, binding):
    ci, sha = binding["buildInput"], binding["reviewedSource"]["commit"]
    origin = meta.get("workflow_run")
    if (not isinstance(origin, dict) or meta.get("id") != ci["artifactID"]
            or meta.get("name") != ARTIFACT or meta.get("expired") is not False
            or meta.get("digest") != "sha256:" + ci["artifactSHA256"]
            or origin.get("id") != ci["runID"] or origin.get("head_sha") != sha
            or origin.get("head_branch") != BRANCH
            or type(meta.get("size_in_bytes")) is not int or not 0 < meta["size_in_bytes"] <= MAX_TOTAL):
        raise ValueError("Proton-FX artifact ID, origin, lifetime or digest differs")
    repo = run.get("repository") or {}
    head = run.get("head_repository") or {}
    if (repo.get("full_name") != REPOSITORY or head.get("full_name") != REPOSITORY
            or not repo.get("id") or repo["id"] != head.get("id")
            or repo["id"] != origin.get("repository_id") or repo["id"] != origin.get("head_repository_id")
            or run.get("id") != ci["runID"] or run.get("head_sha") != sha
            or run.get("head_branch") != BRANCH or run.get("event") != "push"
            or run.get("path") != ".github/workflows/checks.yml"
            or run.get("status") != "completed" or run.get("conclusion") != "success"):
        raise ValueError("Expected a successful first-party Proton-FX push run")
    if (job.get("id") != ci["jobID"] or job.get("name") != JOB
            or job.get("run_id") != run["id"] or job.get("head_sha") != sha
            or not run.get("run_attempt") or job.get("run_attempt") != run["run_attempt"]
            or job.get("status") != "completed" or job.get("conclusion") != "success"):
        raise ValueError("Expected the successful Compatible build job of the pinned run")
    for name in ("Assemble Proton-FX Compatible", "Upload Proton-FX Compatible"):
        steps = [s for s in job.get("steps", []) if s.get("name") == name]
        if len(steps) != 1 or steps[0].get("status") != "completed" or steps[0].get("conclusion") != "success":
            raise ValueError("Missing or unsuccessful Compatible build step")


def extract(archive, destination, expected_digest):
    if not HEX.fullmatch(expected_digest) or not 0 < archive.stat().st_size <= MAX_TOTAL:
        raise ValueError("Invalid Proton-FX archive bounds")
    checksum = hashlib.sha256()
    with archive.open("rb") as source:
        for block in iter(lambda: source.read(1 << 20), b""):
            checksum.update(block)
    if checksum.hexdigest() != expected_digest:
        raise ValueError("Proton-FX archive digest differs")
    seen, total, root_items = set(), 0, set()
    with zipfile.ZipFile(archive) as zipped:
        entries = zipped.infolist()
        if not 2 <= len(entries) <= 260:
            raise ValueError("Invalid Proton-FX archive entries")
        for item in entries:
            name = item.filename.removesuffix("/")
            parts = name.split("/")
            mode = item.external_attr >> 16
            kind = stat.S_IFMT(mode)
            normalized = name.casefold()
            if (not RELATIVE.fullmatch(name) or any(x in ("", ".", "..") for x in parts)
                    or normalized in seen or mode & 0o7000 or item.flag_bits & 1
                    or kind not in (0, stat.S_IFDIR if item.is_dir() else stat.S_IFREG)
                    or not ((parts == ["manifest.json"] and not item.is_dir())
                            or (parts[0] == "payload" and (len(parts) > 1 or item.is_dir())))
                    or (item.is_dir() and item.file_size)
                    or (not item.is_dir() and not 0 < item.file_size <= MAX_FILE)
                    or (parts == ["manifest.json"] and item.file_size > 2 * 1024 * 1024)):
                raise ValueError("Unsafe Proton-FX archive member")
            seen.add(normalized)
            root_items.add(parts[0])
            total += item.file_size
            if total > MAX_TOTAL:
                raise ValueError("Proton-FX archive expands beyond maximum")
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
                            raise ValueError("Truncated Proton-FX archive entry")
                        out.write(block)
                        remaining -= len(block)
                    if source.read(1):
                        raise ValueError("Proton-FX archive entry exceeds metadata")
    if root_items != {"manifest.json", "payload"}:
        raise ValueError("Incomplete Proton-FX archive")


def fetch():
    binding = build_binding()
    ci = binding["buildInput"]
    base = f"repos/{REPOSITORY}/actions"

    def metadata(path):
        return json.loads(subprocess.check_output(["gh", "api", path], timeout=45))

    path = f"{base}/artifacts/{ci['artifactID']}"
    meta = metadata(path)
    run = metadata(f"{base}/runs/{ci['runID']}")
    job = metadata(f"{base}/jobs/{ci['jobID']}")
    check_metadata(meta, run, job, binding)
    if PRIVATE_INPUT.exists() or PRIVATE_INPUT.is_symlink() or PRIVATE_INPUT.parent.resolve() != PRIVATE_INPUT.parent:
        raise ValueError("Proton-FX input path exists or is unsafe")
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
                        raise ValueError("Proton-FX artifact ended early")
                    target.write(block)
                    remaining -= len(block)
                if proc.stdout.read(1) or proc.wait(timeout=15):
                    raise ValueError("Proton-FX artifact download size or status differs")
            finally:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait(timeout=15)
        destination = scratch / "FXFG"
        destination.mkdir(mode=0o700)
        extract(archive, destination, ci["artifactSHA256"])
        verify_bundle(destination, binding)
        os.rename(destination, PRIVATE_INPUT)
    print("Verified the pinned Proton-FX CI origin, archive, manifest and payloads")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.parse_args()
    try:
        fetch()
    except (ValueError, OSError, zipfile.BadZipFile, subprocess.SubprocessError) as error:
        p.exit(1, f"Proton-FX CI intake refused: {error}\n")
