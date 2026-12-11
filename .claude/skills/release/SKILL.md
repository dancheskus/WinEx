---
name: release
description: Release a new WinEx version on GitHub — push main, tag the next version (vX.Y.Z), wait for the Release workflow, write the release notes. Use when the user asks to release / publish a version ("выпусти версию", "выпустить версию", "релиз", "release") or presses the «Выпустить версию» button, which sends that request.
---

# Release a WinEx version

The user asking for a release (in words or with the «Выпустить версию» button) is the go-ahead
for every step below — pushing, tagging, publishing the notes. Don't ask again, except where a
step says to stop. Talk to the user in Russian.

## 1. Check what goes out

```bash
cd /Users/danielshleifman/Desktop/WinEx && git status --short && git branch --show-current \
  && git fetch -q origin && git describe --tags --abbrev=0 && git log --oneline $(git describe --tags --abbrev=0)..HEAD
```

Uncommitted changes don't stop the release: commit them all yourself, without asking, before
the tests — `git add -A`, then one commit per coherent change with a message in the repo's usual
style (what changed for the user, in English, with the attribution line). Leave out only files
that look like secrets (`.env`, credentials, `settings.local.json`) and say so in the report.
Uncommitted app changes count as something to release.

Stop and tell the user (don't release) only when:
- the branch isn't `main`;
- `origin/main` has commits that local `main` hasn't (`git log HEAD..origin/main`);
- after committing, nothing changed in the app since the last tag (only `.claude/`, docs,
  scripts) — say there is nothing to release.

## 2. Tests

```bash
swift test 2>&1 | tail -3
```

Failing tests stop the release: report them.

## 3. The version

The next patch after the last tag: `v0.9.32` → `v0.9.33`. Another number only if the user
named one.

## 4. Push and tag

```bash
git push origin main && git tag vX.Y.Z && git push origin vX.Y.Z
```

The tag starts `.github/workflows/release.yml` (build, sign, zip, GitHub Release with an
auto-generated changelog link) — running copies of WinEx pick the release up as an update.

## 5. Wait for the workflow

It takes about 4 minutes. Run it in the background and let it notify you (no polling loops):

```bash
sleep 15; gh run watch $(gh run list --workflow release.yml -L 1 --json databaseId -q '.[0].databaseId') --exit-status
```

If it fails, show the failing step's log (`gh run view <id> --log-failed | tail -40`), don't
delete the tag on your own — ask.

## 6. Release notes

Write them from the commits since the previous tag (read the commit messages and, where unclear,
the diffs), then `gh release edit vX.Y.Z --notes-file <file in the scratchpad>`. Rules:
- English, what changed for someone using WinEx, grouped under `##` headings (e.g. Windows and
  tabs, Search, Files and icons, Desktop, Menus, Fixes); a bold lead sentence for big changes.
- Nothing personal about the user: no NAS or share names, their files, folder names, devices —
  say "network volumes", "a browser" and so on. The repo is public.
- Leave out changes that don't reach the app (`.claude/`, skills, CLAUDE.md, CI-only).
- End with the compare link:
  `**Full Changelog**: https://github.com/dancheskus/WinEx/compare/vPREV...vX.Y.Z`

## 7. Report

In Russian, a few lines: the version, a link to the release
(`https://github.com/dancheskus/WinEx/releases/tag/vX.Y.Z`), what is in it in short.
