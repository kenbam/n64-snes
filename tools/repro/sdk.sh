#!/bin/bash
# sdk.sh LIBDRAGON_REPO COMMIT TOOLCHAIN OUT
# Builds the ROM tools and linker scripts of one libdragon commit into OUT.
# TOOLCHAIN holds bin/mips64-elf-gcc. Needs no network.
set -euo pipefail
repo=$1 commit=$2 toolchain=$3 out=$4
[[ $commit =~ ^[0-9a-f]{40}$ ]] || { echo "give the full commit hash" >&2; exit 1; }
rm -rf "$out"; mkdir -p "$out/src" "$out/bin" "$out/mips64-elf/"{lib,include}
git -C "$repo" archive "$commit" | tar -x -C "$out/src"
export N64_INST=$out N64_GCCPREFIX=$toolchain
ln -s "$toolchain"/bin/mips64-elf-* "$out/bin/"
cd "$out/src"
cp n64.ld rsp.ld "$out/mips64-elf/lib/"
cp include/rsp.inc "$out/mips64-elf/include/"
make -C tools -j4 n64tool-install n64sym-install n64elfcompress-install ed64romconfig-install
echo "$commit" > "$out/libdragon.commit"
