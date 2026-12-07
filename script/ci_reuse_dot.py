"""Reuse verified dev/dot inputs, including a strictly reporting-only follow-up."""
import json
import os
from pathlib import Path
import re
import subprocess
import time

ARTIFACT = "internal-arm64-package"
NATIVE_JOB = "arm64 build and fixtures"
REQUIRED_STEPS = {"Run affected fixtures", "Build and verify internal DMG, ZIP and SHA-256"}


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def api(path, **fields):
    args = ["gh", "api", "--method", "GET", path]
    for key, value in fields.items():
        args.extend(("-f", f"{key}={value}"))
    return json.loads(subprocess.check_output(args, text=True, timeout=25))


def select_push(runs, sha):
    return next((row for row in runs if row.get("event") == "push"
                 and row.get("head_branch") == "dev/dot" and row.get("head_sha") == sha
                 and not (row.get("status") == "completed" and row.get("conclusion") == "cancelled")), None)


def artifact_ready(artifacts):
    return any(a.get("name") == ARTIFACT and a.get("expired") is False
               and a.get("size_in_bytes", 0) > 0 for a in artifacts)


def verified_macos(jobs):
    return any(j.get("name") == NATIVE_JOB and j.get("conclusion") == "success"
               and REQUIRED_STEPS.issubset({s.get("name") for s in (j.get("steps") or [])
                                            if s.get("conclusion") == "success"})
               for j in jobs)


def verified_source_only_macos(jobs):
    return any(job.get("name") == NATIVE_JOB and job.get("conclusion") == "success"
               and any(step.get("name") == "Run affected fixtures" and step.get("conclusion") == "success"
                       for step in job.get("steps") or [])
               for job in jobs)


def published_beta(repo):
    config = Path("native-app/Config/Updates.xcconfig").read_text()
    match = re.search(r"^HD2_BETA_RELEASE_VERSION = ([0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*)$", config, re.M)
    if not match or subprocess.run(["git", "show-ref", "--verify", "--quiet", "refs/tags/v" + match[1]],
                                    check=False).returncode != 0:
        return False
    result = api(f"repos/{repo}/releases/tags/v{match[1]}")
    return result.get("prerelease") is True and result.get("draft") is False


def reporting_only(paths):
    """Keep source, workflow inputs and release copy outside this exception."""
    return bool(paths) and all(
        path in {"README.md", "README.zh-CN.md", "docs/DEVELOPMENT_TASKS.md"}
        or (path.startswith("docs/reports/") and path.endswith(".md"))
        or (path.startswith("docs/images/reviews/") and path.endswith(".png"))
        for path in paths
    )


def report_ancestor(sha):
    parent = git("rev-parse", f"{sha}^")
    paths = subprocess.check_output(
        ["git", "diff", "--no-renames", "--name-only", "-z", parent, sha]
    ).split(b"\0")
    cooked = [os.fsdecode(path) for path in paths if path]
    return parent if reporting_only(cooked) else None


def main():
    repo, sha = os.environ["GITHUB_REPOSITORY"], os.environ["PR_HEAD_SHA"]
    if not re.fullmatch(r"[a-f0-9]{40}", sha):
        raise SystemExit("Invalid PR head SHA")
    if git("rev-parse", "HEAD^{tree}") != git("rev-parse", f"{sha}^{{tree}}"):
        print("The PR merge tree differs from dev/dot; run independent macOS validation.")
        return
    report_base = report_ancestor(sha)
    verified_sha = report_base or sha
    if report_base:
        print(f"Reporting-only follow-up; validate report/README independently and request native evidence from {report_base}.")
    discovered = False
    for attempt in range(40):
        # Query the existing workflow only, not an arbitrary successful status.
        runs = api(f"repos/{repo}/actions/workflows/native-ci.yml/runs", branch="dev/dot",
                   event="push", head_sha=verified_sha, per_page=10)["workflow_runs"]
        selected = select_push(runs, verified_sha)
        if selected:
            discovered = True
            run_id = int(selected["id"])
            url = f"https://github.com/{repo}/actions/runs/{run_id}"
            common = f"repos/{repo}/actions/runs/{run_id}"
            jobs = api(common + "/jobs")["jobs"]
            if verified_macos(jobs) and artifact_ready(api(common + "/artifacts")["artifacts"]):
                # Beta publishing is a separate write-permission job, not a build gate.
                with Path(os.environ["GITHUB_OUTPUT"]).open("a") as output:
                    print("native=none", file=output)
                print(f"Reused verified macOS fixtures and candidate artifact: {url}")
                if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
                    with Path(summary).open("a") as output:
                        detail = "matching native inputs (reporting-only follow-up)" if report_base else "byte-identical dev/dot tree"
                        print(f"Reused {detail} validation and [candidate artifact]({url}) at `{verified_sha}`.", file=output)
                return
            if (not report_base and not verified_macos(jobs)
                                    and verified_source_only_macos(jobs) and published_beta(repo)):
                # A post-tag source change cannot publish under that tag. The
                # exact tested source can satisfy PR CI without re-packaging.
                with Path(os.environ["GITHUB_OUTPUT"]).open("a") as output:
                    print("native=none", file=output)
                if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
                    with Path(summary).open("a") as output:
                        print(f"Reused scoped macOS validation for post-release source [run]({url}). No new package or release.", file=output)
                return
            if selected["status"] == "completed":
                if selected["conclusion"] != "success":
                    raise SystemExit(f"Required matching dev/dot build did not pass: {url}")
                print("The matching push has no verified candidate artifact; run macOS independently.")
                return
        elif attempt == 3 and not discovered:
            print("No matching eligible push was found; run macOS independently.")
            return
        time.sleep(15)
    raise SystemExit("Matching dev/dot validation did not finish before the deadline; rerun the PR check after it finishes.")


if __name__ == "__main__":
    main()
