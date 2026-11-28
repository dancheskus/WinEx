#!/bin/bash
# Builds Resources/sftp-server/sftp-server-linux-{arm64,amd64,armv7}: OpenSSH's sftp-server, static
# (musl), for Linux servers whose SFTP is turned off and that have no sftp-server of their own:
# WinEx copies it into ~/.winex on the server over plain SSH and starts it there. Built in Docker
# (Alpine); the binaries are kept in the repository, so releases don't need this.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=10.6p2
for arch in arm64 amd64 armv7; do
  platform="linux/$arch"; [ "$arch" = armv7 ] && platform="linux/arm/v7"
  docker run --rm --platform "$platform" -v "$PWD/Resources/sftp-server:/out" alpine:3 sh -euc "
    apk add --no-cache build-base curl linux-headers zlib-dev zlib-static >/dev/null
    cd /tmp && curl -sSLf https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/openssh-$VERSION.tar.gz | tar xz
    cd openssh-$VERSION
    ./configure --without-openssl --with-ldflags=-static >/dev/null
    make sftp-server >/dev/null
    strip sftp-server
    cp sftp-server /out/sftp-server-linux-$arch
    cp LICENCE /out/LICENCE
  "
done
ls -la Resources/sftp-server
