# rclone

rclone 1.76.0 (https://rclone.org, MIT, see COPYING), built by `scripts/build-rclone.sh` with only
the SFTP backend, `serve nfs` and `lsjson`. WinEx runs it as a separate program
(Contents/Helpers/rclone): it logs in over SFTP and serves an SSH folder as NFS on 127.0.0.1, and
macOS mounts that itself — no macFUSE, no system extension to allow.

Two files are added to rclone's source by the build (`scripts/rclone-winex/`, see their comments):
in the NFS server, calls from other users of the Mac are refused, macOS's "._name" files are kept
on the Mac instead of the server, new names go to the server in Unicode's composed form (NFC), the
mounted folder's time follows its contents (so changes made on the server show), and chmod reaches
the server through a small addition to the SFTP backend.
