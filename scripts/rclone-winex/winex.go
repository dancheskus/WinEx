//go:build unix

// WinEx's changes to rclone's NFS server (added by scripts/build-rclone.sh). rclone serves an SSH
// folder on 127.0.0.1 and macOS's own NFS client mounts it; three things suit a Mac better:
//
//   - Only this Mac's user: the server has no password, so with WINEX_NFS_PRIVATE set it answers
//     only calls made for this user (or root) — the AUTH_UNIX credential macOS's NFS client
//     sends with each. Another user's mount of the port gets nothing. (A program of their own
//     could claim another uid: NFS without Kerberos can't tell; the port is still on 127.0.0.1
//     only and changes with every mount.)
//   - No "._name" files on the server: NFS v3 has no extended attributes, so macOS keeps them
//     (tags, where a file came from) in "._name" files next to each file — litter for everyone
//     else on the server. They're kept on this Mac instead, in WINEX_NFS_APPLEDOUBLE.
//   - Permissions: chmod reaches the server (rclone's VFS keeps none; see winex_sftp.go).
//   - Names in Unicode's composed form (NFC): Cocoa passes "й" as "и" + a combining mark (NFD),
//     which Linux tools and people take for another name. New names go to the server in NFC; a
//     name looked up in one form finds the file in the other.
package nfs

import (
	"context"
	"encoding/binary"
	"fmt"
	"io"
	"net"
	"os"
	"path"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	billy "github.com/go-git/go-billy/v5"
	"github.com/rclone/rclone/backend/sftp"
	"github.com/rclone/rclone/fs"
	"github.com/willscott/go-nfs"
	"github.com/willscott/go-nfs/file"
	"golang.org/x/text/unicode/norm"
)

var (
	winexPrivate     = os.Getenv("WINEX_NFS_PRIVATE") != ""
	winexAppleDouble = os.Getenv("WINEX_NFS_APPLEDOUBLE")
)

// winexListener: when private, every call must come from this Mac's user (or root), as the
// AUTH_UNIX credential the kernel sends with it says — another user's processes, through their
// own mount of the port, are refused.
func winexListener(l net.Listener) net.Listener {
	if !winexPrivate {
		return l
	}
	return privateListener{l}
}

type privateListener struct{ net.Listener }

func (l privateListener) Accept() (net.Conn, error) {
	conn, err := l.Listener.Accept()
	if err != nil {
		return nil, err
	}
	return &privateConn{Conn: conn, recordStart: true}, nil
}

// privateConn reads RPC records (RFC 5531 record marking) and turns calls from another user
// into calls of a procedure nobody has.
type privateConn struct {
	net.Conn
	pending       []byte // read, checked, not handed on yet
	remaining     int    // bytes of the current fragment still to hand on
	recordStart   bool   // the next fragment begins a record
	loggedRefusal bool
}

func (c *privateConn) Read(p []byte) (int, error) {
	if len(c.pending) == 0 && c.remaining == 0 {
		header := make([]byte, 4)
		if _, err := io.ReadFull(c.Conn, header); err != nil {
			return 0, err
		}
		marker := binary.BigEndian.Uint32(header)
		length := int(marker & 0x7fffffff)
		first := c.recordStart
		c.recordStart = marker&0x80000000 != 0
		c.pending = header
		c.remaining = length
		if first {
			// xid, message type, RPC version, program, version, procedure, credential's flavor
			// and length, then the credential
			call := make([]byte, 32)
			if length < len(call) {
				return 0, c.refuse("a short record")
			}
			if _, err := io.ReadFull(c.Conn, call); err != nil {
				return 0, err
			}
			procedure := binary.BigEndian.Uint32(call[20:24])
			flavor, credLength := binary.BigEndian.Uint32(call[24:28]), int(binary.BigEndian.Uint32(call[28:32]))
			if credLength > 400 || length < len(call)+credLength {
				return 0, c.refuse("a malformed call")
			}
			cred := make([]byte, credLength)
			if _, err := io.ReadFull(c.Conn, cred); err != nil {
				return 0, err
			}
			// (NULL — "are you there?" — tells nothing and comes without a user.) Another user's
			// call is answered "no such procedure": the kernel sends every user's calls on one
			// connection, so this user's own go on
			if uid, ok := authUnixUID(flavor, cred); procedure != 0 && (!ok || uid != uint32(os.Getuid()) && uid != 0) {
				c.refused(uid)
				binary.BigEndian.PutUint32(call[20:24], refusedProcedure)
			}
			c.pending = append(append(c.pending, call...), cred...)
			c.remaining -= len(call) + credLength
		}
	}
	if len(c.pending) > 0 {
		n := copy(p, c.pending)
		c.pending = c.pending[n:]
		return n, nil
	}
	if len(p) > c.remaining {
		p = p[:c.remaining]
	}
	n, err := c.Conn.Read(p)
	c.remaining -= n
	return n, err
}

func (c *privateConn) refuse(what string) error {
	fs.Logf("nfs", "Refused %s from %v", what, c.RemoteAddr())
	_ = c.Conn.Close()
	return net.ErrClosed
}

// refusedProcedure: no program has it — go-nfs answers PROC_UNAVAIL.
const refusedProcedure = 0x7fffffff

func (c *privateConn) refused(uid uint32) {
	if !c.loggedRefusal {
		c.loggedRefusal = true
		fs.Logf("nfs", "Refused calls from uid %d: not this Mac's user", uid)
	}
}

// authUnixUID is the user an AUTH_UNIX credential names.
func authUnixUID(flavor uint32, body []byte) (uint32, bool) {
	// stamp, machine name (length, then padded to 4 bytes), uid
	if flavor != uint32(nfs.AuthFlavorUnix) || len(body) < 8 {
		return 0, false
	}
	nameLength := int(binary.BigEndian.Uint32(body[4:8]))
	offset := 8 + (nameLength+3)/4*4
	if nameLength < 0 || len(body) < offset+4 {
		return 0, false
	}
	return binary.BigEndian.Uint32(body[offset : offset+4]), true
}

// Mount: what's mounted keeps "._" files here and new names in NFC.
func (h *Handler) Mount(ctx context.Context, conn net.Conn, req nfs.MountRequest) (nfs.MountStatus, billy.Filesystem, []nfs.AuthFlavor) {
	status, filesystem, auths := h.rcloneMount(ctx, conn, req)
	if inner, ok := filesystem.(*FS); ok && status == nfs.MountStatusOk {
		filesystem = newWinexFS(inner)
	}
	return status, filesystem, auths
}

// winexFS is rclone's FS with "._" files kept on this Mac and names in NFC.
type winexFS struct {
	*FS
	local *localFiles // nil: "._" files go to the server as before
}

func newWinexFS(inner *FS) *winexFS {
	f := &winexFS{FS: inner}
	if winexAppleDouble != "" && os.MkdirAll(winexAppleDouble, 0o700) == nil {
		f.local = &localFiles{root: winexAppleDouble}
	}
	return f
}

// localFiles: a folder of this Mac's that "._" files are kept in, by their path in the mount.
type localFiles struct{ root string }

func (l *localFiles) at(name string) string { return filepath.Join(l.root, path.Clean("/"+name)) }

// localFile: an open "._" file, named as in the mount (go-nfs joins that name to its folder's).
type localFile struct {
	*os.File
	name string
}

func (f localFile) Name() string { return f.name }
func (localFile) Lock() error    { return nil }
func (localFile) Unlock() error  { return nil }

func (l *localFiles) OpenFile(name string, flag int, perm os.FileMode) (billy.File, error) {
	if flag&os.O_CREATE != 0 {
		_ = os.MkdirAll(filepath.Dir(l.at(name)), 0o700)
	}
	file, err := os.OpenFile(l.at(name), flag, perm)
	if err != nil {
		return nil, err
	}
	return localFile{file, name}, nil
}
func (l *localFiles) Create(name string) (billy.File, error) {
	return l.OpenFile(name, os.O_RDWR|os.O_CREATE|os.O_TRUNC, 0o600)
}
func (l *localFiles) Open(name string) (billy.File, error)   { return l.OpenFile(name, os.O_RDONLY, 0) }
func (l *localFiles) Stat(name string) (os.FileInfo, error)  { return os.Stat(l.at(name)) }
func (l *localFiles) Lstat(name string) (os.FileInfo, error) { return os.Lstat(l.at(name)) }
func (l *localFiles) Remove(name string) error               { return os.Remove(l.at(name)) }
func (l *localFiles) MkdirAll(name string, _ os.FileMode) error {
	return os.MkdirAll(l.at(name), 0o700)
}
func (l *localFiles) Rename(oldpath, newpath string) error {
	_ = os.MkdirAll(filepath.Dir(l.at(newpath)), 0o700)
	return os.Rename(l.at(oldpath), l.at(newpath))
}

func isAppleDouble(name string) bool { return strings.HasPrefix(path.Base(name), "._") }

func (f *winexFS) keptHere(name string) bool { return f.local != nil && isAppleDouble(name) }

// localName: where on this Mac a "._" file of `name` (relative to the mount) is kept.
func (f *winexFS) localName(name string) string { return f.fullPath(name) }

func (f *winexFS) exists(name string) bool {
	_, err := f.vfs.Stat(f.fullPath(name))
	return err == nil
}

// existing: `name` as it is on the server — as given, or in the other Unicode form.
func (f *winexFS) existing(name string) string {
	composed := norm.NFC.String(name)
	if composed == name || f.exists(name) {
		return name
	}
	if f.exists(composed) {
		return composed
	}
	if decomposed := norm.NFD.String(name); decomposed != name && f.exists(decomposed) {
		return decomposed
	}
	return name
}

// fresh: the name for something new — its folder as it is on the server, its own name in NFC
// (or the existing one when it's already there).
func (f *winexFS) fresh(name string) string {
	if found := f.existing(name); f.exists(found) {
		return found
	}
	dir, base := path.Split(name)
	return path.Join(f.existing(path.Clean(dir)), norm.NFC.String(base))
}

// appleDoubleInfo gives a "._" file a file id of its own, apart from rclone's inode numbers.
type appleDoubleInfo struct {
	os.FileInfo
	sys *file.FileInfo
}

func (i appleDoubleInfo) Sys() interface{} { return i.sys }

func (f *winexFS) localInfo(fi os.FileInfo, err error) (os.FileInfo, error) {
	if err != nil {
		return nil, err
	}
	var id uint64
	if stat, ok := fi.Sys().(*syscall.Stat_t); ok {
		id = uint64(stat.Ino)
	}
	return appleDoubleInfo{fi, &file.FileInfo{Nlink: 1, UID: f.vfs.Opt.UID, GID: f.vfs.Opt.GID, Fileid: id | 1<<62}}, nil
}

func (f *winexFS) ReadDir(p string) ([]os.FileInfo, error) {
	items, err := f.FS.ReadDir(f.existing(p))
	if err != nil || f.local == nil {
		return items, err
	}
	// (The server's own "._" files — left by other Macs — aren't shown: they'd be looked for here)
	shown := items[:0]
	for _, item := range items {
		if !strings.HasPrefix(item.Name(), "._") {
			shown = append(shown, item)
		}
	}
	return shown, nil
}

func (f *winexFS) Create(name string) (billy.File, error) {
	if f.keptHere(name) {
		return f.local.Create(f.localName(name))
	}
	return f.FS.Create(f.fresh(name))
}

func (f *winexFS) Open(name string) (billy.File, error) {
	if f.keptHere(name) {
		return f.local.Open(f.localName(name))
	}
	return f.FS.Open(f.existing(name))
}

func (f *winexFS) OpenFile(name string, flag int, perm os.FileMode) (billy.File, error) {
	if f.keptHere(name) {
		return f.local.OpenFile(f.localName(name), flag, perm)
	}
	if flag&os.O_CREATE != 0 {
		return f.FS.OpenFile(f.fresh(name), flag, perm)
	}
	return f.FS.OpenFile(f.existing(name), flag, perm)
}

func (f *winexFS) Stat(name string) (os.FileInfo, error) {
	if f.keptHere(name) {
		return f.localInfo(f.local.Stat(f.localName(name)))
	}
	fi, err := f.FS.Stat(f.existing(name))
	return f.rootChanges(name, fi, err)
}

func (f *winexFS) Lstat(name string) (os.FileInfo, error) {
	if f.keptHere(name) {
		return f.localInfo(f.local.Lstat(f.localName(name)))
	}
	fi, err := f.FS.Lstat(f.existing(name))
	return f.rootChanges(name, fi, err)
}

// rootChanges: the mounted folder's own time tells of changes made on the server. The kernel
// reads a folder again only when its time changed; a folder's time comes from its parent's
// listing, which rclone reads again every few seconds — but the root has no parent here, so
// its time never changed and nothing made on the server showed. Its nanoseconds now follow
// what's in it (names, sizes, times): another file there, another time.
func (f *winexFS) rootChanges(name string, fi os.FileInfo, err error) (os.FileInfo, error) {
	if err != nil || !fi.IsDir() || strings.Trim(path.Clean("/"+name), "/") != "" {
		return fi, err
	}
	items, listErr := f.vfs.ReadDir(f.fullPath(""))
	if listErr != nil {
		return fi, nil
	}
	hash := uint64(14695981039346656037)
	for _, item := range items {
		for _, b := range []byte(fmt.Sprintf("%s|%d|%d;", item.Name(), item.Size(), item.ModTime().UnixNano())) {
			hash = (hash ^ uint64(b)) * 1099511628211
		}
	}
	at := fi.ModTime().Truncate(time.Second).Add(time.Duration(hash % uint64(time.Second)))
	return rootInfo{fi, at}, nil
}

type rootInfo struct {
	os.FileInfo
	at time.Time
}

func (i rootInfo) ModTime() time.Time { return i.at }

func (f *winexFS) Rename(oldpath, newpath string) error {
	switch {
	case f.keptHere(oldpath) && f.keptHere(newpath):
		return f.local.Rename(f.localName(oldpath), f.localName(newpath))
	case f.keptHere(oldpath) || f.keptHere(newpath):
		return os.ErrInvalid
	}
	oldpath = f.existing(oldpath)
	newpath = f.fresh(newpath)
	if err := f.FS.Rename(oldpath, newpath); err != nil {
		return err
	}
	// A folder's own "._" files go with it
	if f.local != nil {
		if _, err := f.local.Stat(f.localName(oldpath)); err == nil {
			_ = f.local.Rename(f.localName(oldpath), f.localName(newpath))
		}
	}
	return nil
}

func (f *winexFS) Remove(name string) error {
	if f.keptHere(name) {
		return f.local.Remove(f.localName(name))
	}
	name = f.existing(name)
	err := f.FS.Remove(name)
	if err != nil && f.local != nil {
		// A folder that only has the server's own (hidden) "._" files left: those go too
		if items, listErr := f.vfs.ReadDir(f.fullPath(name)); listErr == nil && len(items) > 0 {
			onlyAppleDouble := true
			for _, item := range items {
				onlyAppleDouble = onlyAppleDouble && strings.HasPrefix(item.Name(), "._")
			}
			if onlyAppleDouble {
				for _, item := range items {
					_ = f.FS.Remove(path.Join(name, item.Name()))
				}
				err = f.FS.Remove(name)
			}
		}
	}
	if err == nil && f.local != nil {
		_ = os.RemoveAll(f.local.at(f.localName(name)))
	}
	return err
}

func (f *winexFS) MkdirAll(name string, perm os.FileMode) error {
	if f.keptHere(name) {
		return f.local.MkdirAll(f.localName(name), 0o700)
	}
	return f.FS.MkdirAll(f.fresh(name), perm)
}

func (f *winexFS) Symlink(target, link string) error {
	if f.keptHere(link) {
		return os.ErrInvalid
	}
	return f.FS.Symlink(target, f.fresh(link))
}

func (f *winexFS) Readlink(link string) (string, error) { return f.FS.Readlink(f.existing(link)) }

// Chmod: rclone's VFS keeps no permissions — set on the server itself (a file not sent there
// yet gets what the server gives a new file).
func (f *winexFS) Chmod(name string, mode os.FileMode) error {
	if f.keptHere(name) {
		return nil
	}
	name = f.existing(name)
	if err := f.FS.Chmod(name, mode); err != nil {
		return err
	}
	if err := sftp.WinexChmod(context.Background(), f.vfs.Fs(), f.fullPath(name), mode&os.ModePerm); err != nil {
		fs.Debugf("nfs", "chmod %q on the server: %v", name, err)
	}
	return nil
}

func (f *winexFS) Lchown(name string, uid, gid int) error { return f.Chown(name, uid, gid) }

func (f *winexFS) Chown(name string, uid, gid int) error {
	if f.keptHere(name) {
		return nil
	}
	return f.FS.Chown(f.existing(name), uid, gid)
}

// Chtimes: a "._" file's times are kept with it here.
func (f *winexFS) Chtimes(name string, atime, mtime time.Time) error {
	if f.keptHere(name) {
		return os.Chtimes(f.local.at(f.localName(name)), atime, mtime)
	}
	return f.FS.Chtimes(f.existing(name), atime, mtime)
}
