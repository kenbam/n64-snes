#!/bin/bash
# build.sh SOURCE SDK OUT [make args]
# Builds SOURCE (an unpacked commit) twice in two fresh folders and compares.
# The copy in OUT is the ROM, the ELF and their hashes.
set -euo pipefail
source=$1 sdk=$2 out=$3; shift 3
export N64_INST=$sdk N64_GCCPREFIX=$sdk LC_ALL=C TZ=UTC SOURCE_DATE_EPOCH=0
mkdir -p "$out"
for run in 1 2; do
    # Different path lengths, so a path in the output shows up as a difference
    work=$out/work$( ((run == 2)) && echo -longer-name || true )
    rm -rf "$work"; cp -r "$source" "$work"
    make -C "$work" -j4 "$@" > "$out/build$run.log" 2>&1 || { tail -30 "$out/build$run.log"; exit 1; }
    rom=$(ls "$work"/*.z64)
    cp "$rom" "$out/run$run.z64"
    cp "$work"/build*/*64*.elf "$out/run$run.elf"
    cp "$work"/build*/*64*.map "$out/run$run.map" 2>/dev/null || true
done
cmp "$out/run1.z64" "$out/run2.z64"
cmp "$out/run1.elf" "$out/run2.elf"
rm -rf "$out/work" "$out/work-longer-name" "$out/run2.z64" "$out/run2.elf" "$out/run2.map"
name=$(basename "$out")
mv "$out/run1.z64" "$out/$name.z64"; mv "$out/run1.elf" "$out/$name.elf"
[ -e "$out/run1.map" ] && mv "$out/run1.map" "$out/$name.map"
(cd "$out" && sha256sum "$name.z64" "$name.elf" | tee SHA256SUMS)
