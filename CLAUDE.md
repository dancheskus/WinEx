# WinEx

- When you judge a feature or fix in the app's code (Sources/, Resources/, Package.swift,
  build.sh) ready for the user to try — done, compiling, tests passing — run the `build-app`
  skill: a fresh `./build.sh` build goes to `build/WinEx.app`, then every running WinEx is
  quit and the new build is opened. Not for work still in progress.
