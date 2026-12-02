#!/bin/bash
# Builds Resources/7zz/7zz — 7-Zip's console program (copied into WinEx.app/Contents/Helpers by
# build.sh): WinEx lists, extracts and creates 7z archives with it, opens RAR and encrypted ZIP.
# Built from the official source (github.com/ip7z/7zip, the releases of 7-zip.org) as one universal
# binary (arm64 + x86_64) with the Command Line Tools' clang; the binary and its licences are kept
# in the repository, so releases don't need this.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=26.06
SHA256=a4e374c8f864f51df48c2cfd0e1413ec3b2ea030deae852d6a655402ebb61ac4
TAG=${VERSION//./}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

curl -sSLf -o "$WORK/src.tar.xz" "https://github.com/ip7z/7zip/releases/download/$VERSION/7z$TAG-src.tar.xz"
echo "$SHA256  $WORK/src.tar.xz" | shasum -a 256 -c - >/dev/null || { echo "7-Zip's source isn't the expected file"; exit 1; }
mkdir "$WORK/src"
tar -xJf "$WORK/src.tar.xz" -C "$WORK/src"
# Alone2: 7zz, the full console 7-Zip in one file (every format, no plugins)
BUNDLE="$WORK/src/CPP/7zip/Bundles/Alone2"
JOBS=$(sysctl -n hw.ncpu)
# (The makefiles' macOS 10.15 minimum is older than today's libc++ allows)
(cd "$BUNDLE" && make -s -j"$JOBS" -f ../../cmpl_mac_arm64.mak MY_ARCH="-arch arm64 -mmacosx-version-min=13.0" >/dev/null)
(cd "$BUNDLE" && make -s -j"$JOBS" -f ../../cmpl_mac_x64.mak MY_ARCH="-arch x86_64 -mmacosx-version-min=13.0" >/dev/null)
mkdir -p Resources/7zz
lipo -create "$BUNDLE/b/m_arm64/7zz" "$BUNDLE/b/m_x64/7zz" -output Resources/7zz/7zz
strip -x Resources/7zz/7zz
cp "$WORK/src/DOC/License.txt" "$WORK/src/DOC/copying.txt" "$WORK/src/DOC/unRarLicense.txt" Resources/7zz/
Resources/7zz/7zz | sed -n 2p
lipo -archs Resources/7zz/7zz
ls -la Resources/7zz/7zz
