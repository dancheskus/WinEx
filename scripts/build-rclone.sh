#!/bin/bash
# Builds Resources/rclone/rclone — what WinEx mounts SSH folders with (copied into
# WinEx.app/Contents/Helpers by build.sh): rclone with only the SFTP backend, "serve nfs" and
# "lsjson" (about 20 MB instead of 90). It logs in over SFTP and serves the folder as NFS on
# 127.0.0.1, which macOS mounts itself — users install nothing. Go is fetched into a temporary
# folder (nothing is installed); the binary is kept in the repository, so releases don't need this.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=1.76.0
WORK=$(mktemp -d)
# (Go's module cache is read-only)
trap 'chmod -R u+w "$WORK" 2>/dev/null; rm -rf "$WORK"' EXIT

GO_VERSION=$(curl -sSLf "https://go.dev/VERSION?m=text" | head -1)
curl -sSLf -o "$WORK/go.tgz" "https://go.dev/dl/$GO_VERSION.darwin-arm64.tar.gz"
tar -xzf "$WORK/go.tgz" -C "$WORK"
curl -sSLf -o "$WORK/rclone.tar.gz" "https://github.com/rclone/rclone/archive/refs/tags/v$VERSION.tar.gz"
tar -xzf "$WORK/rclone.tar.gz" -C "$WORK"
SRC="$WORK/rclone-$VERSION"

# WinEx's changes to the NFS server (see scripts/rclone-winex/winex.go): its Mount and listener
# put in front of rclone's own
cp scripts/rclone-winex/winex.go "$SRC/cmd/serve/nfs/winex.go"
cp scripts/rclone-winex/winex_sftp.go "$SRC/backend/sftp/winex.go"
sed -i '' 's/^func (h \*Handler) Mount(/func (h *Handler) rcloneMount(/' "$SRC/cmd/serve/nfs/handler.go"
sed -i '' 's/return nfs.Serve(s.listener, s.handler)/return nfs.Serve(winexListener(s.listener), s.handler)/' "$SRC/cmd/serve/nfs/server.go"
grep -q 'func (h \*Handler) rcloneMount(' "$SRC/cmd/serve/nfs/handler.go" && grep -q 'winexListener(s.listener)' "$SRC/cmd/serve/nfs/server.go" \
  || { echo "rclone's NFS server changed: scripts/rclone-winex/winex.go needs a look"; exit 1; }

mkdir -p "$SRC/winexrclone"
cat > "$SRC/winexrclone/main.go" <<'GO'
// WinEx's rclone: only what mounting SSH folders needs.
package main

import (
	_ "github.com/rclone/rclone/backend/local" // the write cache
	_ "github.com/rclone/rclone/backend/sftp"
	"github.com/rclone/rclone/cmd"
	_ "github.com/rclone/rclone/cmd/lsjson"
	_ "github.com/rclone/rclone/cmd/serve/nfs"
	_ "github.com/rclone/rclone/cmd/version"
)

func main() {
	cmd.Main()
}
GO
export GOPATH="$WORK/gopath" GOCACHE="$WORK/cache" GOTOOLCHAIN=local CGO_ENABLED=0
(cd "$SRC" && "$WORK/go/bin/go" build -trimpath -ldflags "-s -w -X github.com/rclone/rclone/fs.Version=v$VERSION" \
  -o "$OLDPWD/Resources/rclone/rclone" ./winexrclone)
cp "$SRC/COPYING" Resources/rclone/COPYING
Resources/rclone/rclone version | head -1
ls -la Resources/rclone/rclone
