#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
mkdir -p build evidence
SDK="$(/usr/bin/xcrun --sdk macosx --show-sdk-path)"

# Build the current checkout once per job. Share only this process's Swift 5
# fixture module, never a cached object from another SDK, architecture or run.
fixture_dir="$(mktemp -d "$ROOT_DIR/build/fixture-core.XXXXXXXX")"
trap 'rm -rf -- "$fixture_dir"' EXIT
fixture_flags=(-swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK"
               -module-cache-path "$ROOT_DIR/build/ModuleCache" -parse-as-library)
/usr/bin/xcrun swiftc "${fixture_flags[@]}" -whole-module-optimization -enable-testing \
  -module-name LauncherFixtureCore -emit-module -emit-module-path "$fixture_dir/LauncherFixtureCore.swiftmodule" \
  -emit-object -o "$fixture_dir/LauncherFixtureCore.o" \
  Models/{BridgeModels,LaunchSession,CompatibilityPlan,SessionLogs,StartupExperience,EnvironmentHealth}.swift Core/*.swift \
  Services/{LocalCredentialStore,SessionCredentialManager,TaskManager,AppUpdateManager,FXGamePerformance,UpdateReleaseService}.swift \
  UpdateHelper/{ArchivePathPolicy,UpdateZIPPreflight}.swift >evidence/fixture-core-compile.txt 2>&1

compile_core_check() {
  local name="$1"
  shift
  /usr/bin/xcrun swiftc "${fixture_flags[@]}" -D HD2_SHARED_CORE -I "$fixture_dir" \
    "$fixture_dir/LauncherFixtureCore.o" "$@" "checks/$name.swift" -o "build/$name"
}

check_startup() {
  compile_core_check StartupChecks >evidence/startup-compile.txt 2>&1
  ./build/StartupChecks >evidence/startup-checks.txt 2>&1
  compile_core_check EnvironmentHealthChecks >evidence/health-compile.txt 2>&1
  ./build/EnvironmentHealthChecks >evidence/health-checks.txt 2>&1
}

check_interface_sound() {
  /usr/bin/xcrun swiftc -swift-version 6 -parse-as-library -target arm64-apple-macos14.0 -sdk "$SDK" -module-cache-path "$ROOT_DIR/build/ModuleCache" \
    App/DesignSystem/InterfaceSound.swift checks/InterfaceSoundChecks.swift -o build/InterfaceSoundChecks \
    >evidence/interface-sound-compile.txt 2>&1
  ./build/InterfaceSoundChecks Resources/InterfaceSounds >evidence/interface-sound-checks.txt 2>&1
}

check_mods() {
  compile_core_check ModImportChecks >evidence/mod-compile.txt 2>&1
  compile_core_check ModDirectoryChecks >evidence/mod-directory-compile.txt 2>&1
  ./build/ModDirectoryChecks >evidence/mod-directory.txt 2>&1
  /usr/bin/python3 -I -B checks/mod_checks.py >evidence/mod-checks.txt 2>&1
}

case "${1:-}" in
  --mod-delivery)
    [[ $# -eq 3 ]] || { echo "Usage: --mod-delivery <candidate-directory> <second-dev-executable>" >&2; exit 2; }
    compile_core_check FXModChecks
    ./build/FXModChecks "$2" "$3"
    exit 0 ;;
  --mods)
    check_mods
    exit 0 ;;
  --updates-only)
    source "$ROOT_DIR/script/run_update_checks.sh"
    exit 0 ;;
  --graphics)
    check_startup
    for check in graphics_mode launch_intent steam_readiness product_requirements dashboard_led; do
      /usr/bin/python3 -I -B "checks/${check}_checks.py" >"evidence/$check.txt" 2>&1
    done
    for check in NativeCoreChecks NativeCoreIntegrationChecks DeploymentChecks FXIdentityChecks FXGamePerformanceChecks; do
      extra=()
      if [[ "$check" == NativeCoreChecks ]]; then extra+=(checks/FXLifecycleChecks.swift); fi
      compile_core_check "$check" ${extra[@]+"${extra[@]}"} >"evidence/$check-compile.txt" 2>&1
      "./build/$check" >"evidence/$check.txt" 2>&1
    done
    if [[ "${PREPARE_STABLE:-false}" == true ]]; then
      /usr/bin/python3 -I -B checks/beta9_interface_checks.py > evidence/theme-checks.txt 2>&1
      check_interface_sound
      source "$ROOT_DIR/script/run_update_checks.sh"
      /usr/bin/python3 -I -B checks/update_signing_checks.py
    fi
    exit 0 ;;
  ""|--with-updates) ;;
  *) exit 2 ;;
esac

check_startup
check_mods
/usr/bin/python3 -I -B checks/fex_runtime_checks.py >evidence/fex-runtime-checks.txt 2>&1
/usr/bin/python3 -I -B checks/graphics_mode_checks.py >evidence/graphics-mode-checks.txt 2>&1
/usr/bin/python3 -I -B checks/launch_intent_checks.py >evidence/launch-intent-checks.txt 2>&1
/usr/bin/python3 -I -B checks/native_log_view_checks.py >evidence/native-log-view-checks.txt 2>&1
/usr/bin/python3 -I -B checks/product_requirements_checks.py >evidence/product-requirements-checks.txt 2>&1
/usr/bin/python3 -I -B checks/beta9_interface_checks.py >evidence/beta9-interface-checks.txt 2>&1
/usr/bin/python3 -I -B checks/test_stage_beta_theme_artwork.py >evidence/beta-theme-staging-checks.txt 2>&1
check_interface_sound
/usr/bin/python3 -I -B checks/steam_readiness_checks.py >evidence/steam-readiness-checks.txt 2>&1
/usr/bin/python3 -I -B checks/fex_pipeline_checks.py >evidence/fex-pipeline-checks.txt 2>&1
/usr/bin/python3 -I -B checks/bundle_name_checks.py >evidence/bundle-name-checks.txt
if [[ "${GITHUB_ACTIONS:-}" != true ]]; then
  /usr/bin/python3 -I -B script/check_localization.py >evidence/localization-checks.json
  /usr/bin/python3 -I -B checks/localization_checks.py >evidence/localization-negative-checks.txt 2>&1
fi
/usr/bin/python3 -I -B checks/first_run_portability_checks.py >evidence/first-run-portability-checks.txt 2>&1
/usr/bin/python3 -I -B checks/rf_release_approval_checks.py >evidence/rf-release-approval-checks.txt 2>&1
if [[ -d PrivateResources/Deployment/RF-FEX ]]; then
  /usr/bin/python3 -I -B script/rf_fex_bundle.py verify \
    --manifest Resources/rf-fex-debug-manifest-v1.json \
    --payload PrivateResources/Deployment/RF-FEX >evidence/rf-fex-bundle-checks.txt 2>&1
else
  printf '%s\n' 'NOT_TESTED: private controlled-Debug RF payload is not present' >evidence/rf-fex-bundle-checks.txt
fi
if /usr/bin/git ls-files --error-unmatch PrivateResources >/dev/null 2>&1; then
  echo 'Private RF payload must never be tracked' >&2
  exit 1
fi
if [[ "${GITHUB_ACTIONS:-}" != true ]]; then
  /usr/bin/python3 -I -B script/check_readme_screenshots.py >evidence/readme-screenshot-paths.txt 2>&1
  /usr/bin/python3 -I -B checks/readme_screenshot_checks.py >evidence/readme-screenshot-checks.txt 2>&1
fi
if [[ "${1:-}" != --with-updates ]]; then
  /usr/bin/python3 -I -B checks/release_history_checks.py >evidence/release-history-checks.txt 2>&1
  /usr/bin/python3 -I -B checks/update_resources_checks.py >evidence/update-resources-checks.txt 2>&1
fi

/usr/bin/python3 -I -B checks/proton_release_checks.py >evidence/proton-release-checks.txt 2>&1

# Dashboard status matrix uses the same resolver as the live view; no runtime actions.
/usr/bin/python3 -I -B checks/dashboard_led_checks.py >evidence/dashboard-status-checks.txt 2>&1

# SSH regression: arguments, controlling terminal, password echo, error classes.
compile_core_check SSHChecks >evidence/ssh-compile.txt 2>&1
./build/SSHChecks >evidence/ssh-checks.txt 2>&1

compile_core_check PrivilegedExecutorChecks >evidence/privileged-compile.txt 2>&1
./build/PrivilegedExecutorChecks >evidence/privileged-checks.txt 2>&1
/usr/bin/python3 -I -B script/check_memory_only.py >evidence/memory-only-audit.json

# Host reachability policy and real loopback STUN, independent of Guest and public endpoints.
compile_core_check HostNetworkChecks Services/{HostNetworkMonitor,NetworkPathChecks,GameServiceMonitor,NATBehaviorDetector,NetworkEnvironmentDetector,NetworkCenterClient,GameSessionNetworkMonitor,NetworkQualityEvaluator}.swift >evidence/host-network-compile.txt 2>&1
compile_core_check SystemIPv6Checks >evidence/system-ipv6-compile.txt 2>&1
./build/SystemIPv6Checks >evidence/system-ipv6-checks.txt 2>&1
./build/HostNetworkChecks >evidence/host-network-checks.txt 2>&1

# Runtime network transactions and actual diagnostic protocol validation, isolated.
compile_core_check NetworkChecks >evidence/network-compile.txt 2>&1
./build/NetworkChecks >evidence/network-checks.txt 2>&1

# Native core contract, isolation and integrity checks.
compile_core_check NativeCoreChecks checks/FXLifecycleChecks.swift >evidence/native-core-compile.txt 2>&1
./build/NativeCoreChecks >evidence/native-core-checks.txt 2>&1

compile_core_check NativeCoreIntegrationChecks >evidence/native-integration-compile.txt 2>&1
./build/NativeCoreIntegrationChecks >evidence/native-integration-checks.txt 2>&1

compile_core_check FXIdentityChecks >evidence/fx-identity-compile.txt 2>&1
./build/FXIdentityChecks >evidence/fx-identity-checks.txt 2>&1

/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" -module-cache-path "$ROOT_DIR/build/ModuleCache" Models/BridgeModels.swift Models/LaunchSession.swift checks/LaunchChecks.swift -o build/LaunchChecks >evidence/launch-compile.txt 2>&1
./build/LaunchChecks >evidence/launch-checks.txt 2>&1
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" -module-cache-path "$ROOT_DIR/build/ModuleCache" Services/HostMemoryMonitor.swift checks/HostMemoryChecks.swift -o build/HostMemoryChecks >evidence/host-memory-compile.txt 2>&1
./build/HostMemoryChecks >evidence/host-memory-checks.txt 2>&1
compile_core_check FXGamePerformanceChecks >evidence/fx-game-performance-compile.txt 2>&1
./build/FXGamePerformanceChecks >evidence/fx-game-performance-checks.txt 2>&1
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" -module-cache-path "$ROOT_DIR/build/ModuleCache" Models/BridgeModels.swift Services/LocalCredentialStore.swift Services/SessionCredentialManager.swift checks/CredentialChecks.swift -o build/CredentialChecks >evidence/credential-compile.txt 2>&1
./build/CredentialChecks >evidence/credential-swift-checks.txt 2>&1
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" -module-cache-path "$ROOT_DIR/build/ModuleCache" Models/BridgeModels.swift Services/LocalCredentialStore.swift Services/SessionCredentialManager.swift checks/PersistentCredentialChecks.swift -o build/PersistentCredentialChecks >evidence/encrypted-persistence-compile.txt 2>&1
./build/PersistentCredentialChecks >evidence/encrypted-persistence-checks.txt 2>&1
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" -module-cache-path "$ROOT_DIR/build/ModuleCache" Models/BridgeModels.swift Services/GamePerformanceInferenceService.swift checks/PerformanceChecks.swift -o build/PerformanceChecks >evidence/performance-compile.txt 2>&1
./build/PerformanceChecks >evidence/performance-checks.txt 2>&1
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" -module-cache-path "$ROOT_DIR/build/ModuleCache" Models/BridgeModels.swift Services/FXSelectionManager.swift checks/FXSelectionChecks.swift -o build/FXSelectionChecks >evidence/fx-selection-compile.txt 2>&1
./build/FXSelectionChecks >evidence/fx-selection-checks.txt 2>&1
/usr/bin/plutil -lint "HELLDIVERS 2 FX Launcher.xcodeproj/project.pbxproj" >evidence/project-lint.txt
cat evidence/native-core-checks.txt evidence/native-integration-checks.txt evidence/fx-identity-checks.txt

compile_core_check DeploymentChecks >evidence/deployment-compile.txt 2>&1
./build/DeploymentChecks >evidence/deployment-checks.txt 2>&1
cat evidence/deployment-checks.txt

if [[ "${1:-}" == --with-updates ]]; then
  source "$ROOT_DIR/script/run_update_checks.sh"
fi
