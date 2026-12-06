"""Route macOS fixtures using the actual push/PR diff, including deletions."""
import os
import re
from pathlib import Path
import subprocess


def scope(paths):
    native_paths = [p for p in paths if p.startswith("native-app/") and not p.endswith(".md")]
    release_only = {"script/ci_release.py", ".github/workflows/native-release-check.yml"}
    shared = any(p.startswith(("script/ci_", ".github/workflows/"))
                 or p in ("THIRD_PARTY_NOTICES.md", ".gitattributes", ".gitmodules")
                 for p in paths if p not in release_only)
    ui_only = ("native-app/Views/", "native-app/Assets.xcassets/",
               "native-app/Localization/", "native-app/Resources/native-locales.json")
    native = ("full" if shared or any(not p.startswith(ui_only) for p in native_paths)
              else "ui" if native_paths else "none")
    docs = shared or bool(release_only.intersection(paths)) or any(p.startswith(("README", "CHANGELOG", "docs/", "script/check_docs"))
                         or p.endswith(".md") or p == "native-app/Config/Updates.xcconfig"
                         for p in paths)
    return native, docs


def main():
    base = os.environ.get("BASE", "")
    candidate = False
    internal = False
    beta = ""
    if base and subprocess.run(["git", "cat-file", "-e", base + "^{commit}"],
                               capture_output=True).returncode == 0:
        subprocess.run(["git", "diff", "--check", base, "HEAD"], check=True)
        paths = os.fsdecode(subprocess.check_output(
            ["git", "diff", "--name-only", "--no-renames", "-z", base, "HEAD"])).split("\0")
        native, docs = scope([p for p in paths if p])
        if native != "none" and os.environ.get("GITHUB_REF") == "refs/heads/dev/core":
            config = Path("native-app/Config/Updates.xcconfig").read_text()
            version = r'MARKETING_VERSION = "?([0-9.]+)"?'
            paths = ["native-app/Config/Updates.xcconfig",
                     "native-app/Helldivers2FXLauncher.xcodeproj/project.pbxproj",
                     "native-app/HD2FXNative.xcodeproj/project.pbxproj"]
            for path in paths:
                previous = subprocess.run(["git", "show", f"refs/remotes/origin/main:{path}"],
                                          capture_output=True, text=True)
                old = re.findall(version, previous.stdout)
                if old:
                    changed_version = set(old) != set(re.findall(version, config))
                    ready = bool(re.search(r"^HD2_UPDATE_DISTRIBUTION_READY = YES$", config, re.M))
                    candidate = changed_version and ready
                    internal = changed_version and not ready
                    break
    else:
        native, docs = "full", True
    # The Dot branch may build update-disabled artifacts, never a Stable candidate.
    if os.environ.get("GITHUB_REF") == "refs/heads/dev/dot" and native != "none":
        candidate = False
        internal = True
        config = Path("native-app/Config/Updates.xcconfig").read_text()
        beta_fields = re.findall(r"^HD2_BETA_RELEASE_VERSION = (.+)$", config, re.M)
        if beta_fields:
            versions = re.findall(r"^MARKETING_VERSION = ([0-9]+\.[0-9]+\.[0-9]+)$", config, re.M)
            if (len(beta_fields) != 1 or len(versions) != 1
                    or not re.fullmatch(re.escape(versions[0]) + r"-beta\.[1-9][0-9]*", beta_fields[0])):
                raise SystemExit("Invalid explicit Beta version; expected MARKETING_VERSION-beta.N")
            beta = beta_fields[0]
    print(f"Checks: macOS={native}, documentation={docs}")
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        print(f"native={native}", f"docs={str(docs).lower()}", f"candidate={str(candidate).lower()}",
              f"internal={str(internal).lower()}", f"beta_version={beta}", sep="\n", file=output)


if __name__ == "__main__":
    main()
