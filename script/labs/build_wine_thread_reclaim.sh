#!/usr/bin/env bash
# Build only an isolated experiment. The stable package has its own approved Proton pin.
set -euo pipefail
workspace="${1:?New absolute work directory required}"
[[ "$workspace" == /* && ! -e "$workspace" ]]
mkdir "$workspace"
cd "$workspace"

base=a69793ad2c48dbdf0299e5ef3264b99edb96eeda
wine=d360cd46d58bf6d2601dba414e0f84ad3ec0bd98
name=proton-je-11.0-20261014-3-thread-reclaim-lab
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
make -j2 redist
find redist/files -type f \( -name ntdll.so -o -name ntdll.dll -o -name wineserver \) \
    -exec file {} \; -exec sha256sum {} \; > "$workspace/binary-inventory.txt"
test -s "$workspace/binary-inventory.txt"
tar -I 'xz -T2' -cf "$workspace/$name.tar.xz" --transform "s,^redist,$name," redist
cd "$workspace"
sha512sum "$name.tar.xz" > "$name.sha512sum"
