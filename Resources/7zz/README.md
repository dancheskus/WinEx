# 7zz

7-Zip 26.06 (https://7-zip.org, Igor Pavlov), the console program `7zz`, built by
`scripts/build-7zz.sh` from the official source as one universal binary (arm64 + x86_64), with no
changes. WinEx runs it as a separate program (Contents/Helpers/7zz) to list and extract 7z, RAR and
encrypted ZIP archives and to create 7z ones.

Licences: GNU LGPL 2.1 for most of the code, the LGPL with the unRAR restriction for the RAR
decoder, BSD for a few files — see License.txt, copying.txt (the LGPL) and unRarLicense.txt.
The source is at https://github.com/ip7z/7zip/releases/tag/26.06 and https://7-zip.org.
