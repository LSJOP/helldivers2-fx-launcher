"""Route macOS fixtures using the actual push/PR diff, including deletions."""
import os
import re
from pathlib import Path
import subprocess


ACTIONS_MAINTENANCE_PATHS = {
    ".github/workflows/native-ci.yml",
    ".github/workflows/wine-thread-reclaim-lab.yml",
    "script/ci_scope.py",
    "script/test_ci.py",
    "AGENTS.md",
    "docs/README.md",
    "docs/development/ACTIONS_MAINTENANCE.md",
}


def scope(paths, *, actions_maintenance_pr=False, beta_ci_push=False):
    # Dev/dot CI policy and launch-intent source checks run on Linux. An explicit
    # package dispatch still validates the whole delta from the published Beta.
    if beta_ci_push and paths and set(paths) <= {
        ".github/workflows/native-ci.yml", "script/ci_scope.py", "script/test_ci.py",
        "native-app/checks/launch_intent_checks.py",
    }:
        return "none", True
    # Same-repo maintenance PRs get tooling/docs checks, not an App build.
    # Unknown/extra paths and other refs keep the normal fail-closed routing.
    if actions_maintenance_pr and paths and set(paths) <= ACTIONS_MAINTENANCE_PATHS:
        return "none", True
    native_paths = [p for p in paths if p.startswith("native-app/") and not p.endswith(".md")]
    release_only = {"script/ci_release.py", ".github/workflows/native-release-check.yml"}
    shared_inputs = {p for p in paths if p not in release_only and (
        p.startswith(("script/ci_", ".github/workflows/")) or p in (
            "script/stage_compatible.py", "script/proton-fx-release-signers", ".gitattributes", ".gitmodules"))}
    shared = bool(shared_inputs)
    ui_only = ("native-app/Views/", "native-app/Assets.xcassets/",
               "native-app/Localization/", "native-app/Resources/native-locales.json")
    graphics = ("native-app/Core/GraphicsModeService.swift", "native-app/Core/CompatibleInstaller.swift",
                "native-app/Core/FXSupport.swift", "native-app/Services/FXGamePerformance.swift",
                "native-app/Resources/graphics-mode-guest.txt", "native-app/checks/graphics_mode_checks.py",
                "native-app/checks/FXGamePerformanceChecks.swift", "native-app/checks/launch_intent_checks.py")
    # Graphics + Dashboard changes share the launcher and deployment fixtures.
    # A changed updater, package script or unrelated service still expands scope.
    display = set(graphics) | {
        "native-app/Core/GameDisplay.swift", "native-app/Stores/DisplaySettings.swift",
        "native-app/Views/DisplayControls.swift", "native-app/Views/DashboardView.swift",
        "native-app/Views/SoftwareUpdateView.swift", "native-app/Resources/native-locales.json",
        "native-app/Stores/AppState.swift", "native-app/Core/NativeCoreService.swift",
        "native-app/HELLDIVERS 2 FX Launcher.xcodeproj/project.pbxproj",
        "native-app/Config/Updates.xcconfig", "native-app/checks/DeploymentChecks.swift",
        "native-app/checks/product_requirements_checks.py",
    }
    # The Stable dashboard includes the theme card and its playback service.
    # Keep path matching explicit so changes to other services still expand scope.
    feedback = {
        "native-app/App/Helldivers2FXLauncherApp.swift", "native-app/App/DesignSystem/InterfaceSound.swift",
        "native-app/App/DesignSystem/TacticalComponents.swift", "native-app/App/DesignSystem/TacticalTheme.swift",
        "native-app/Views/SettingsView.swift", "native-app/Views/SidebarView.swift",
        "native-app/Views/GamePerformanceView.swift", "native-app/Views/DisplayControls.swift",
        "native-app/Views/LogsView.swift",
        "native-app/checks/InterfaceSoundChecks.swift", "native-app/checks/beta9_interface_checks.py",
    }
    updates = ("native-app/Services/AppUpdateManager.swift", "native-app/Services/UpdateReleaseService.swift",
               "native-app/Config/Updates.xcconfig", "native-app/UpdateHelper/", "native-app/checks/Update",
               "native-app/checks/update_", "native-app/script/run_update_checks.sh")
    # Product-identity migrations span the App, Helper, and both packagers.
    # Never classify unrelated Core services or workflow edits as updater changes.
    naming = {
        "native-app/App/Helldivers2FXLauncherApp.swift", "native-app/Models/SessionLogs.swift",
        "native-app/Core/ComponentDeploymentAdapters.swift", "native-app/checks/NativeCoreChecks.swift",
        "native-app/Resources/native-locales.json", "native-app/checks/bundle_name_checks.py",
        "native-app/script/product_identity.py", "native-app/script/prepare_beta_bundle.py",
        "native-app/script/package_beta_components.py", "native-app/script/check_release_secrets.py",
        "native-app/script/build_and_run.sh", "native-app/script/build_local_release.sh",
        "native-app/script/prepare_native_release.sh", "native-app/script/package_internal_dmg.sh",
        "native-app/script/package_update_zip.sh", "native-app/script/package_component_update.py",
        "native-app/script/check_release_bundle.sh", "native-app/script/record_first_run_build.py",
        "native-app/script/shared_release_components.py",
        "native-app/script/assemble_component_release_candidate.sh",
        "native-app/script/package_component_release_candidate.sh",
    }
    identity_update = (
        "native-app/checks/bundle_name_checks.py" in paths
        and "native-app/Services/UpdateReleaseService.swift" in paths
        and all(p in naming or p.startswith((*updates, "native-app/Localization/")) for p in native_paths)
        and shared_inputs <= {"script/ci_package.sh", "script/ci_scope.py"}
    )
    native = "full" if shared or native_paths else "none"
    if identity_update:
        native = "updates"
    elif native_paths and not shared:
        if (set(native_paths) <= display and "native-app/Core/GameDisplay.swift" in native_paths) or (
                "native-app/App/DesignSystem/InterfaceSound.swift" in native_paths and
                all(p in display or p in feedback or p.startswith(("native-app/Resources/InterfaceSounds/",
                                                                  "native-app/Resources/Beta9InterfaceSounds/"))
                    for p in native_paths)):
            native = "graphics"
        for label, prefixes in [("ui", ui_only), ("graphics", graphics), ("updates", updates)]:
            if all(path.startswith(prefixes) for path in native_paths):
                native = label
                break
    docs = shared or bool(release_only.intersection(paths)) or any(p.startswith(("README", "CHANGELOG", "docs/", "script/check_docs"))
                         or p.endswith(".md") or p == "native-app/Config/Updates.xcconfig"
                         for p in paths)
    return native, docs


def beta_candidate_scope(native, docs, beta):
    """A corrective push must validate all inputs since the prior Beta tag."""
    tags = subprocess.check_output(["git", "tag", "--merged", "HEAD", "--sort=-version:refname"], text=True)
    previous = next((tag for tag in tags.splitlines() if
                     re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*", tag)
                     and tag != "v" + beta), None)
    if previous is None:
        return "full", True
    subprocess.run(["git", "diff", "--check", previous, "HEAD"], check=True)
    delta = os.fsdecode(subprocess.check_output(
        ["git", "diff", "--name-only", "--no-renames", "-z", previous, "HEAD"])).split("\0")
    historical_native, historical_docs = scope([path for path in delta if path])
    required = {native, historical_native} - {"none"}
    combined = "full" if len(required) > 1 else next(iter(required), "none")
    return combined, docs or historical_docs


def beta_stage_only(config):
    fields = re.findall(r"^HD2_BETA_STAGE_ONLY\s*=([^\r\n]*)", config, re.M)
    if not fields:
        return False  # existing immutable branches/configurations
    if len(fields) != 1 or fields[0].strip() not in ("YES", "NO"):
        raise SystemExit("Invalid Beta staging flag")
    return fields[0].strip() == "YES"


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
        native, docs = scope(
            [p for p in paths if p],
            actions_maintenance_pr=os.environ.get("ACTIONS_MAINTENANCE_PR") == "true",
            beta_ci_push=(os.environ.get("GITHUB_REF") == "refs/heads/dev/dot"
                          and os.environ.get("EVENT") == "push"),
        )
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
        if beta_stage_only(config):
            # Keep the last published Beta metadata for update discovery.
            # It need not track the next Stable marketing version.
            internal = False
        elif beta_fields:
            versions = re.findall(r"^MARKETING_VERSION = ([0-9]+\.[0-9]+\.[0-9]+)$", config, re.M)
            if (len(beta_fields) != 1 or len(versions) != 1
                    or not re.fullmatch(re.escape(versions[0]) + r"-beta\.[1-9][0-9]*", beta_fields[0])):
                raise SystemExit("Invalid explicit Beta version; expected MARKETING_VERSION-beta.N")
            planned = beta_fields[0]
            tagged = subprocess.run(["git", "show-ref", "--verify", "--quiet", "refs/tags/v" + planned],
                                    check=False).returncode == 0
            if tagged:
                # Validate follow-up source, but never repackage an immutable tag.
                internal = False
                print(f"Beta {planned} already has an immutable tag; run scoped validation only.")
            else:
                beta = planned
                if os.environ.get("EVENT") == "push":
                    # Source pushes check the diff. Dispatch packages the verified release.
                    internal = False
                else:
                    native, docs = beta_candidate_scope(native, docs, beta)
    print(f"Checks: macOS={native}, documentation={docs}")
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        print(f"native={native}", f"docs={str(docs).lower()}", f"candidate={str(candidate).lower()}",
              f"internal={str(internal).lower()}", f"beta_version={beta}", sep="\n", file=output)


if __name__ == "__main__":
    main()
