---
name: build-app
description: Build a fresh WinEx.app into the project's build folder (build/WinEx.app) with ./build.sh. Use PROACTIVELY when you judge a feature or fix in the app's code (Sources/, Resources/, Package.swift, build.sh) ready for the user to try — done, compiling, tests passing; not for work still in progress. Also on "собери", "сбилди", "build the app".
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

3. Tell the user in one line that the new build is at `build/WinEx.app`.

## Don't

- Don't set `APP=` (that's for the scenario scripts' own copies) and don't copy the app anywhere else.
- Don't quit, kill or relaunch any running WinEx (the user's own one may run from
  `/Applications/WinEx.app` or from `build/`), and never `pkill` by path — the user opens the
  build themselves.
- Don't touch `/Applications/WinEx.app`.
- Don't run it when only docs, tests or scripts changed, or nothing did.
