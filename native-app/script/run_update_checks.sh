#!/usr/bin/env bash
set -euo pipefail
APP_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$APP_ROOT"
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  exec bash "$APP_ROOT/script/run_checks.sh" --updates-only
fi
compile_core_check UpdateChecks >evidence/update-service-compile.txt 2>&1
./build/UpdateChecks >evidence/update-service-checks.txt 2>&1
compile_core_check UpdateManagerChecks >evidence/update-manager-compile.txt 2>&1
./build/UpdateManagerChecks >evidence/update-manager-checks.txt 2>&1
/usr/bin/python3 -I -B checks/update_resources_checks.py >evidence/update-resources-checks.txt 2>&1
/usr/bin/python3 -I -B checks/release_history_checks.py >evidence/release-history-checks.txt 2>&1
cat evidence/update-service-checks.txt evidence/update-manager-checks.txt evidence/update-resources-checks.txt evidence/release-history-checks.txt

/usr/bin/python3 -I -B checks/update_zip_checks.py
