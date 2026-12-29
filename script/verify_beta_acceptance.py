#!/usr/bin/env python3
"""Bind an explicit Beta publication dispatch to the accepted frozen CI output."""
import argparse
import json
from pathlib import Path
import re

from verify_beta_publication import REPO, HASH, require, sha


def verify_run(metadata, run_id, commit, beta_version):
    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*", beta_version) is not None,
            "Invalid Beta release version")
    event = "workflow_dispatch" if beta_version in ("1.6.1-beta.8", "1.6.1-beta.10", "1.6.1-beta.11", "1.6.1-beta.12", "1.6.1-beta.13", "1.6.1-beta.14", "1.6.1-beta.15", "1.6.4-beta.16") else "push"
    require(re.fullmatch(r"[1-9][0-9]*", run_id) is not None
            and re.fullmatch(r"[0-9a-f]{40}", commit) is not None, "Invalid candidate identity")
    require(metadata.get("id") == int(run_id)
            and metadata.get("head_sha") == commit
            and metadata.get("head_branch") == "dev/dot"
            and metadata.get("event") == event
            and metadata.get("path") == ".github/workflows/native-ci.yml"
            and metadata.get("status") == "completed"
            and metadata.get("conclusion") == "success"
            and (metadata.get("repository") or {}).get("full_name") == REPO
            and (metadata.get("head_repository") or {}).get("full_name") == REPO,
            "Candidate must be a successful frozen dev/dot Native CI " + event + " from this repository")


def verify_files(dmg, dmg_digest, manifest, manifest_digest):
    for path, digest in ((dmg, dmg_digest), (manifest, manifest_digest)):
        require(HASH.fullmatch(digest) is not None and not path.is_symlink() and path.is_file()
                and path.stat().st_size > 0 and sha(path) == digest,
                "Accepted artifact SHA-256 mismatch: " + path.name)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    commands = cli.add_subparsers(dest="mode", required=True)
    run = commands.add_parser("run")
    run.add_argument("metadata", type=Path)
    run.add_argument("run_id")
    run.add_argument("commit")
    run.add_argument("beta_version")
    files = commands.add_parser("files")
    files.add_argument("dmg", type=Path)
    files.add_argument("dmg_digest")
    files.add_argument("manifest", type=Path)
    files.add_argument("manifest_digest")
    args = cli.parse_args()
    if args.mode == "run":
        verify_run(json.loads(args.metadata.read_text()), args.run_id, args.commit, args.beta_version)
    else:
        verify_files(args.dmg, args.dmg_digest, args.manifest, args.manifest_digest)
