//go:build !plan9

// WinEx's addition to rclone's SFTP backend (added by scripts/build-rclone.sh): permissions set
// on a mounted folder (chmod) reach the server — rclone's VFS keeps none of its own.
package sftp

import (
	"context"
	"os"

	"github.com/rclone/rclone/fs"
)

// WinexChmod sets the permissions of `remote` (a path in f) on the server.
func WinexChmod(ctx context.Context, f fs.Fs, remote string, mode os.FileMode) (err error) {
	sf, ok := f.(*Fs)
	if !ok {
		return fs.ErrorNotImplemented
	}
	c, err := sf.getSftpConnection(ctx)
	if err != nil {
		return err
	}
	defer func() { sf.putSftpConnection(&c, err) }()
	return c.sftpClient.Chmod(sf.remotePath(remote), mode)
}
