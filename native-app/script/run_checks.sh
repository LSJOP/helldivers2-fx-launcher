#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
mkdir -p build evidence
SDK="$(/usr/bin/xcrun --sdk macosx --show-sdk-path)"

/usr/bin/python3 -I -B checks/fex_runtime_checks.py >evidence/fex-runtime-checks.txt 2>&1
/usr/bin/python3 -I -B checks/graphics_mode_checks.py >evidence/graphics-mode-checks.txt 2>&1
/usr/bin/python3 -I -B checks/beta3_launch_intent_checks.py >evidence/beta3-launch-intent-checks.txt 2>&1
/usr/bin/python3 -I -B checks/native_log_view_checks.py >evidence/native-log-view-checks.txt 2>&1
/usr/bin/python3 -I -B checks/product_requirements_checks.py >evidence/product-requirements-checks.txt 2>&1
/usr/bin/python3 -I -B checks/beta9_interface_checks.py >evidence/beta9-interface-checks.txt 2>&1
/usr/bin/python3 -I -B checks/test_stage_beta_theme_artwork.py >evidence/beta-theme-staging-checks.txt 2>&1
/usr/bin/xcrun swiftc -swift-version 6 -parse-as-library -target arm64-apple-macos14.0 -sdk "$SDK" \
  App/DesignSystem/InterfaceSound.swift checks/InterfaceSoundChecks.swift -o build/InterfaceSoundChecks \
  >evidence/interface-sound-compile.txt 2>&1
./build/InterfaceSoundChecks Resources/Beta9InterfaceSounds >evidence/interface-sound-checks.txt 2>&1
/usr/bin/python3 -I -B checks/steam_readiness_checks.py >evidence/steam-readiness-checks.txt 2>&1
/usr/bin/python3 -I -B checks/fex_pipeline_checks.py >evidence/fex-pipeline-checks.txt 2>&1
/usr/bin/python3 -I -B script/check_localization.py >evidence/localization-checks.json
/usr/bin/python3 -I -B checks/bundle_name_checks.py >evidence/bundle-name-checks.txt
/usr/bin/python3 -I -B checks/localization_checks.py >evidence/localization-negative-checks.txt 2>&1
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
if [[ "${HD2_UI_CAPTURE_PENDING:-0}" == 1 ]]; then
  /usr/bin/python3 -I -B script/check_readme_screenshots.py --allow-ui-pending >evidence/readme-screenshot-paths.txt 2>&1
else
  /usr/bin/python3 -I -B script/check_readme_screenshots.py >evidence/readme-screenshot-paths.txt 2>&1
fi
/usr/bin/python3 -I -B checks/readme_screenshot_checks.py >evidence/readme-screenshot-checks.txt 2>&1
/usr/bin/python3 -I -B checks/release_history_checks.py >evidence/release-history-checks.txt 2>&1
/usr/bin/python3 -I -B checks/update_resources_checks.py >evidence/update-resources-checks.txt 2>&1

/usr/bin/python3 -I -B checks/proton_release_checks.py >evidence/proton-release-checks.txt 2>&1

# Dashboard status matrix uses the same resolver as the live view; no runtime actions.
/usr/bin/python3 -I -B checks/dashboard_led_checks.py >evidence/dashboard-status-checks.txt 2>&1

# Build the current checkout once per job. Share only this process's Swift 5
# fixture module, never a cached object from another SDK, architecture or run.
fixture_dir="$(mktemp -d "$ROOT_DIR/build/fixture-core.XXXXXXXX")"
trap 'rm -rf -- "$fixture_dir"' EXIT
fixture_flags=(-swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK"
               -module-cache-path "$ROOT_DIR/build/ModuleCache" -parse-as-library)
/usr/bin/xcrun swiftc "${fixture_flags[@]}" -whole-module-optimization -enable-testing \
  -module-name LauncherFixtureCore -emit-module -emit-module-path "$fixture_dir/LauncherFixtureCore.swiftmodule" \
  -emit-object -o "$fixture_dir/LauncherFixtureCore.o" \
  Models/{BridgeModels,LaunchSession,CompatibilityPlan,SessionLogs}.swift Core/*.swift \
  Services/{LocalCredentialStore,SessionCredentialManager,TaskManager,AppUpdateManager,FXGamePerformance,UpdateReleaseService}.swift \
  UpdateHelper/{ArchivePathPolicy,UpdateZIPPreflight}.swift >evidence/fixture-core-compile.txt 2>&1

compile_core_check() {
  local name="$1"
  shift
  /usr/bin/xcrun swiftc "${fixture_flags[@]}" -D HD2_SHARED_CORE -I "$fixture_dir" \
    "$fixture_dir/LauncherFixtureCore.o" "$@" "checks/$name.swift" -o "build/$name"
}

# SSH regression: arguments, controlling terminal, password echo, error classes.
compile_core_check SSHChecks >evidence/ssh-compile.txt 2>&1
./build/SSHChecks >evidence/ssh-checks.txt 2>&1

compile_core_check PrivilegedExecutorChecks >evidence/privileged-compile.txt 2>&1
./build/PrivilegedExecutorChecks >evidence/privileged-checks.txt 2>&1
/usr/bin/python3 -I -B script/check_memory_only.py >evidence/memory-only-audit.json

# Host reachability policy and real loopback STUN, independent of Guest and public endpoints.
/usr/bin/xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -sdk "$SDK" \
 -module-cache-path "$ROOT_DIR/build/ModuleCache" Core/HostNetworkProbe.swift Core/STUNBinding.swift Services/HostNetworkMonitor.swift checks/HostNetworkChecks.swift \
 -o build/HostNetworkChecks >evidence/host-network-compile.txt 2>&1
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
/usr/bin/xcrun swiftc -swift-version 6 -target arm64-apple-macos14.0 -sdk "$SDK" -module-cache-path "$ROOT_DIR/build/ModuleCache" Core/FXFGComponent.swift Services/FXGamePerformance.swift checks/FXGamePerformanceChecks.swift -o build/FXGamePerformanceChecks >evidence/fx-game-performance-compile.txt 2>&1
./build/FXGamePerformanceChecks >evidence/fx-game-performance-checks.txt 2>&1
/usr/bin/xcrun swiftc -swift-version 6 -target arm64-apple-macos14.0 -sdk "$SDK" -module-cache-path "$ROOT_DIR/build/ModuleCache" Core/FXFGComponent.swift checks/FXFGTransactionChecks.swift -o build/FXFGTransactionChecks >evidence/fxfg-transaction-compile.txt 2>&1
./build/FXFGTransactionChecks >evidence/fxfg-transaction-checks.txt 2>&1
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
