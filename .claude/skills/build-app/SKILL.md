---
name: build-app
description: Build a fresh WinEx.app into the project's build folder (build/WinEx.app) with ./build.sh, then quit every running WinEx and open the new build. Use PROACTIVELY when you judge a feature or fix in the app's code (Sources/, Resources/, Package.swift, build.sh) ready for the user to try — done, compiling, tests passing; not for work still in progress. Also on "собери", "сбилди", "build the app".
---

# Build WinEx into build/

When a feature or fix is ready, the user wants a new build at
`/Users/danielshleifman/Desktop/WinEx/build/WinEx.app` to try it.

## When

You decide. Build when, in your judgment, the feature or fix is finished and worth trying:
the code is complete, it compiles, the tests (and the scenario, if there is one) pass. Don't
build after intermediate steps of a larger change, half-done work, or while you're still
fixing things — one build at the end, not one per edit.

## Steps

1. Build the release app — `build.sh` puts it in `build/WinEx.app`, signs it with the stable
   "WinEx Signing" identity (privacy permissions survive the rebuild) and registers it with
   LaunchServices. Give it a long timeout:

   ```bash
   cd /Users/danielshleifman/Desktop/WinEx && ./build.sh
   ```

   If it fails, fix the error and build again — never say there is a new build when there isn't.

2. Check it: `codesign --verify --deep build/WinEx.app` and the modification date
   (`stat -f '%Sm' build/WinEx.app/Contents/MacOS/WinEx`) — it must be now.

3. Only after a successful, verified build — automatically, without asking the user first:
   quit every running WinEx and open the new one —

   ```bash
   cd /Users/danielshleifman/Desktop/WinEx && .claude/skills/build-app/relaunch.sh
   ```

   It quits each WinEx (from `/Applications`, `build/` or elsewhere; not the scenario runner's
   copy in `build/scenario/`, not helpers like WinExStack) the way ⌘Q does, waits up to 10 s,
   sends TERM to the PID of any that is still there, then runs `open build/WinEx.app` and
   prints the PID and path now running. If it says WinEx did not start, find out why and say so.
   The app stays running while it builds, so a failed build leaves the user's WinEx alone.

4. Tell the user in one line that the new build is at `build/WinEx.app` and is running.

## Don't

- Don't set `APP=` (that's for the scenario scripts' own copies) and don't copy the app anywhere else.
- Don't quit or relaunch WinEx any other way than `relaunch.sh`, never `pkill`/`killall` by
  name or path, and never while a scenario run is still going.
- Don't touch `/Applications/WinEx.app`.
- Don't run it when only docs, tests or scripts changed, or nothing did.
