# HiZip build patch for XADMaster v1.10.8

Applied on September 20, 2026.

The upstream macOS command-line targets referenced the removed
`/usr/lib/libstdc++.6.dylib`. HiZip replaces that reference with
`/usr/lib/libc++.1.dylib` in `XADMaster.xcodeproj/project.pbxproj`, matching
the compatibility patch used by Homebrew's `unar` formula.

HiZip also adds a `--password-stdin` option to the `unar` and `lsar`
command-line wrappers. The app uses it to pass an archive password over a
pipe instead of exposing it in the helper process arguments. No archive
parsing or extraction algorithm is changed.
