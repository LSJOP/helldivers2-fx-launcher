"""Route macOS fixtures using the actual push/PR diff, including deletions."""
import os
import subprocess


def scope(paths):
    native_paths = [p for p in paths if p.startswith("native-app/") and not p.endswith(".md")]
    shared = any(p.startswith(("script/ci_", ".github/workflows/"))
                 or p in ("THIRD_PARTY_NOTICES.md", ".gitattributes", ".gitmodules")
                 for p in paths)
    ui_only = ("native-app/Views/", "native-app/Assets.xcassets/",
               "native-app/Localization/", "native-app/Resources/native-locales.json")
    native = ("full" if shared or any(not p.startswith(ui_only) for p in native_paths)
              else "ui" if native_paths else "none")
    docs = shared or any(p.startswith(("README", "CHANGELOG", "docs/", "script/check_docs"))
                         or p.endswith(".md") or p == "native-app/HD2FXNative.xcodeproj/project.pbxproj"
                         for p in paths)
    return native, docs


def main():
    base = os.environ.get("BASE", "")
    if base and subprocess.run(["git", "cat-file", "-e", base + "^{commit}"],
                               capture_output=True).returncode == 0:
        subprocess.run(["git", "diff", "--check", base, "HEAD"], check=True)
        paths = os.fsdecode(subprocess.check_output(
            ["git", "diff", "--name-only", "--no-renames", "-z", base, "HEAD"])).split("\0")
        native, docs = scope([p for p in paths if p])
    else:
        native, docs = "full", True
    print(f"Checks: macOS={native}, documentation={docs}")
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        print(f"native={native}", f"docs={str(docs).lower()}", sep="\n", file=output)


if __name__ == "__main__":
    main()
