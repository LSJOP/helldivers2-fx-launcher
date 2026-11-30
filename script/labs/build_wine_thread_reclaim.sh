#!/usr/bin/env bash
# Build only an isolated experiment. The stable package has its own approved Proton pin.
set -euo pipefail
workspace="${1:?New absolute work directory required}"
[[ "$workspace" == /* && ! -e "$workspace" ]]
mkdir "$workspace"
cd "$workspace"

base=a69793ad2c48dbdf0299e5ef3264b99edb96eeda
wine=d360cd46d58bf6d2601dba414e0f84ad3ec0bd98
stock=proton-je-11.0-20261014-3
name="$stock-thread-reclaim-lab"
stock_sha=aa5430696ca39451299e2f007ef652bc030e6419242776343d48947e21827485
git init upstream
cd upstream
git remote add origin https://github.com/jegglest/proton-je.git
git fetch --depth=1 origin "$base"
git checkout --detach FETCH_HEAD
test "$(git rev-parse HEAD)" = "$base"
git submodule update --init --depth 1 --filter=tree:0 wine
test "$(git -C wine rev-parse HEAD)" = "$wine"

for change in e77a883bccbfbe5cac92056fd2d63b2937e204b2 350463e691710aa23b7f5adc6dc12f6377e57a01; do
    curl --proto '=https' --tlsv1.2 --fail --location --retry 3 \
        "https://github.com/jegglest/wine/commit/$change.patch" -o "$workspace/$change.patch"
    git -C wine apply --check "$workspace/$change.patch"
    git -C wine apply "$workspace/$change.patch"
done

# Adapt the upstream duplicate-queue correction to the pinned JE source.
# That source only enqueues from abort_thread; its drain does a blocking join.
python3 - <<'PY'
from pathlib import Path

path = Path("wine/dlls/ntdll/unix/thread.c")
source = path.read_text()
old = """        do thread_data->next_killed = killed_threads;
        while (InterlockedCompareExchangePointer( (void **)&killed_threads, NtCurrentTeb(),
                                                  thread_data->next_killed ) != thread_data->next_killed);"""
replacement = """        TEB *next;
        do
        {
            next = killed_threads;
            thread_data->next_killed = next;
        } while (InterlockedCompareExchangePointer( (void **)&killed_threads, NtCurrentTeb(), next ) != next);"""
if source.count(old) != 1:
    raise SystemExit("Unexpected killed-thread queue implementation")
path.write_text(source.replace(old, replacement))

# The protocol generator spells the same value as 0x01. Match its token
# here so GCC accepts the repeated definition under the pinned -Werror.
header = Path("wine/include/ntuser.h")
source = header.read_text()
old = "#define SEND_HWMSG_INJECTED 1\n"
if source.count(old) != 1:
    raise SystemExit("Unexpected SEND_HWMSG_INJECTED definition")
header.write_text(source.replace(old, "#define SEND_HWMSG_INJECTED 0x01\n"))
PY
git -C wine diff --check
git -C wine diff > "$workspace/wine-thread-reclaim.diff"
git submodule update --init --depth 1 --filter=tree:0 --recursive
git submodule status --recursive > "$workspace/sources.txt"
printf 'Proton-JE %s\nWine %s\n' "$base" "$wine" >> "$workspace/sources.txt"
git tag "$name"
mkdir build
cd build
../configure.sh --build-name="$name" --container-engine=docker
make get-steamrt-image
# Compile the patched Unix module in Proton's pinned SteamRT SDK. Build
# dependency packages are unnecessary for this ntdll-only target. The test
# overlay will preserve the entire remainder of the original Proton tool.
# Upstream's module64 rule skips the request generator used by the full
# Wine build. On this pinned tree the tracked header lags protocol.def.
python3 - <<'PYTHON'
from pathlib import Path

path = Path("../Makefile.in")
source = path.read_text()
old = "module64: | all-source wine-x86_64-configure"
if source.count(old) != 1:
    raise SystemExit("Unexpected Proton module64 rule")
path.write_text(source.replace(old, "module64: $(OBJ)/.wine-wine-requests | all-source wine-x86_64-configure"))
PYTHON
make -j2 module64 module=ntdll WINE_DEPENDS= WINE_x86_64_DEPENDS=
grep -E '^#define SERVER_PROTOCOL_VERSION ' src-wine/include/wine/server_protocol.h >> "$workspace/sources.txt"
module="$PWD/obj-wine-x86_64/dlls/ntdll/ntdll.so"
test -f "$module"

archive="$workspace/$stock.tar.xz"
curl --proto '=https' --tlsv1.2 --fail --location --retry 3 \
    "https://github.com/jegglest/proton-je/releases/download/$stock/$stock.tar.xz" -o "$archive"
printf '%s  %s\n' "$stock_sha" "$archive" | sha256sum -c -
stock_file="$stock/files/lib/wine/x86_64-unix/ntdll.so"
baseline="$workspace/stock-ntdll.so"
tar -xOf "$archive" "$stock_file" > "$baseline"
test -s "$baseline"
strip --strip-unneeded "$module"

elf_abi() {
    LC_ALL=C readelf -h "$1" | awk '/Class:|Data:|Type:|Machine:/'
    LC_ALL=C readelf -d "$1" | sed -nE 's/.*\((NEEDED|SONAME)\).*\[([^]]+)\].*/\1 \2/p' | sort -u
    # The public exports and their version names must match. Addresses can move.
    LC_ALL=C readelf --dyn-syms --wide "$1" |
        awk '$5 ~ /^(GLOBAL|WEAK)$/ && $7 != "UND" && NF>=8 {print $4,$5,$6,$8}' | sort -u
}
elf_abi "$baseline" > "$workspace/stock-abi.txt"
elf_abi "$module" > "$workspace/candidate-abi.txt"
diff -u "$workspace/stock-abi.txt" "$workspace/candidate-abi.txt"
for input in "$baseline" "$module"; do
    LC_ALL=C readelf --version-info "$input" | sed -nE 's/.*Name: ((GLIBC|GLIBCXX|GCC)_[^ ]+).*/\1/p' | sort -u > "$input.versions"
done
comm -13 "$baseline.versions" "$module.versions" > "$workspace/new-runtime-versions.txt"
test ! -s "$workspace/new-runtime-versions.txt"
{
    file "$baseline" "$module"
    sha256sum "$baseline" "$module"
    printf 'Base tool archive SHA-256 %s\n' "$stock_sha"
} > "$workspace/binary-inventory.txt"
mkdir "$workspace/overlay"
cp "$module" "$workspace/overlay/ntdll.so"
cp "$workspace/binary-inventory.txt" "$workspace/sources.txt" \
    "$workspace/wine-thread-reclaim.diff" "$workspace/stock-abi.txt" "$workspace/candidate-abi.txt" "$workspace/overlay/"
cd "$workspace"
tar -I 'xz -T2' -cf "$name.tar.xz" overlay
sha512sum "$name.tar.xz" > "$name.sha512sum"
