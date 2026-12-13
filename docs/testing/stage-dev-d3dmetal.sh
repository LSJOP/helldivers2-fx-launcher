#!/bin/bash
# Run as steamos after verifying the networked DEV binding and stopping Steam.
# Scope the real Steam root to the vendor staging process for this boot only.
set -euo pipefail
[[ $(id -un) == steamos && $HOME == /home/steamos ]]
for flag in protonfx.dev_native=1 steamac.gptk=1 steamac.ssh=0; do
    grep -Fxq "$flag" < <(tr ' ' '\n' </proc/cmdline)
done
[[ -z $(findmnt -rn -t virtiofs) ]]
if pgrep -ix 'steam|helldivers2.exe' >/dev/null; then
    exit 1
else
    [[ $? == 1 ]]
fi
root="$HOME/.local/share/Steam"
tool="$root/compatibilitytools.d/steamac-d3dmetal-test"
for path in "$root/compatibilitytools.d" "$root/steamapps/common/Proton 11.0 (ARM64)" "$tool"; do
    [[ $(realpath -m "$path") == "$path" ]]
done
[[ -x "$root/steamapps/common/Proton 11.0 (ARM64)/proton" ]]
env -u STEAMAC_NEPTUNE_DIR -u STEAMAC_CMDLINE -u STEAMAC_BOOT_ID_FILE \
    STEAMAC_STEAM_ROOT="$root" /usr/lib/steamac/stage-d3dmetal-tool.py --boot
grep -Fq '"steamac_d3dmetal_test"' "$tool/compatibilitytool.vdf"
grep -Fq "$(cat /proc/sys/kernel/random/boot_id)" "$tool/tool/run"
grep -Fq '}-steamac-d3dmetal' "$tool/tool/run"
test -f "$tool/tool/.steamac-d3dmetal-ready"
