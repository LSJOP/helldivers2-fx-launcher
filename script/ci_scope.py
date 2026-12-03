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
                         or p.endswith(".md") or p == "native-app/Helldivers2FXLauncher.xcodeproj/project.pbxproj"
                         for p in paths)
    return native, docs


def main():
    base = os.environ.get("BASE", "")
    candidate = False
    if base and subprocess.run(["git", "cat-file", "-e", base + "^{commit}"],
                               capture_output=True).returncode == 0:
        subprocess.run(["git", "diff", "--check", base, "HEAD"], check=True)
        paths = os.fsdecode(subprocess.check_output(
            ["git", "diff", "--name-only", "--no-renames", "-z", base, "HEAD"])).split("\0")
        native, docs = scope([p for p in paths if p])
        if native != "none" and os.environ.get("GITHUB_REF") == "refs/heads/dev/core":
            project = "native-app/Helldivers2FXLauncher.xcodeproj/project.pbxproj"
            version = r'MARKETING_VERSION = "([^"]+)"'
            paths = [project, "native-app/HD2FXNative.xcodeproj/project.pbxproj"]
            old = ""
            for ref in ["refs/remotes/origin/main", base]:
                for path in paths:
                    previous = subprocess.run(["git", "show", f"{ref}:{path}"], capture_output=True, text=True)
                    if previous.returncode == 0:
                        old = previous.stdout
                        break
                if old:
                    break
            candidate = re.findall(version, old) != re.findall(version, Path(project).read_text())
    else:
        native, docs = "full", True
    print(f"Checks: macOS={native}, documentation={docs}")
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        print(f"native={native}", f"docs={str(docs).lower()}", f"candidate={str(candidate).lower()}", sep="\n", file=output)


if __name__ == "__main__":
    main()
