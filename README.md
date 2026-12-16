<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="HiZip — a native macOS archive workspace">
</p>

# HiZip

Preview archive contents, extract individual files, and edit supported archives without unpacking everything first.

[Download the latest DMG](https://github.com/0ruuid/hi-zip/releases/latest) · [Changelog](./CHANGELOG.en.md) · [简体中文](./README.zh-CN.md)

1. Download the [latest DMG](https://github.com/0ruuid/hi-zip/releases/latest).
2. Open it and drag HiZip to Applications.
3. Launch HiZip, then open an archive—or select files in Finder and use a HiZip service.

Requires macOS 14 or later.

Signing and notarization status varies by release. If macOS shows a first-launch warning, follow [Apple's Gatekeeper guidance](https://support.apple.com/en-us/102445).

![HiZip archive browser in light mode with a file tree, preview pane, and selected extraction action](./assets/readme/app/browser-light.png)

<details>
<summary>More views</summary>

![HiZip archive browser in dark mode](./assets/readme/app/browser-dark.png)

![HiZip archive creation window with format selection](./assets/readme/app/create-dark.png)

</details>

## Archive work in one window

HiZip presents an archive as a file tree and keeps the selected item beside a Quick Look preview. Work on only the entries you need instead of unpacking the entire archive.

- Browse archives, preview files, and extract selected entries or the whole archive.
- Edit supported, unencrypted archives: add, move, rename, delete, and create folders. Drag files in or out, and save supported external-editor changes back to the archive.
- Create archives from files or folders. ZIP creation can use optional AES-256 encryption.

## Finder actions

For selected files in Finder, HiZip provides:

- **Services → Compress with HiZip** to create an automatically named archive beside the selection.
- **Services → Extract with HiZip** to extract beside the selected archive.
- **Services → HiZip Archive Wheel** to choose Compress, Browse, or Extract from a quick action menu.

Use the arrow keys, Return, or Escape in the wheel. Configure a recorded shortcut or modifier double-tap in **HiZip → Settings → Archive Wheel**. Keyboard triggers require Accessibility permission; the Finder Services entry does not. Physical-key modifier double-tap behavior has not been verified across macOS versions; use the recorded shortcut or Finder Services if it does not respond.

## Supported formats

| Format family | Browse & extract | Create | Edit |
| --- | --- | --- | --- |
| ZIP | ✓ | ✓ | Unencrypted only |
| 7z | ✓ | ✓ | Unencrypted only |
| RAR / RAR 5 | ✓ | — | — |
| GZ (pure compression stream) | ✓ | — | — |
| BZ2 (pure compression stream) | ✓ | — | — |
| XZ (pure compression stream) | ✓ | — | — |
| TAR | ✓ | ✓ | Unencrypted only |
| TAR.GZ / TGZ | ✓ | ✓ | Unencrypted only |
| TAR.BZ2 / TBZ2 | ✓ | ✓ | Unencrypted only |
| TAR.XZ / TXZ (`.tar.xz`, `.txz`) | ✓ | ✓ | Unencrypted only |

Pure GZ, BZ2, and XZ streams contain compressed data only; TAR.GZ/TGZ, TAR.BZ2/TBZ2, and TAR.XZ/TXZ are TAR archives with a compression filter. `Edit` applies to unencrypted archives only. Password-protected and encrypted archives are read-only: where supported, they can be browsed, previewed, and extracted, but not edited. RAR / RAR 5 is browse, preview, and extract only. Optional AES-256 encryption is available only when creating ZIP archives.

## Run and develop

Open `HiZip.xcodeproj` in Xcode, choose the `HiZip` scheme, and run the app. HiZip targets macOS 14 or later. CI and release currently use Xcode 16.4.

Run the test suite from the repository root:

```bash
xcodebuild test \
  -project HiZip.xcodeproj \
  -scheme HiZip \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO
```

To build a local DMG, install `create-dmg` and pass a release version. The packaging script clears `build/` before building:

```bash
./Scripts/build-dmg.sh <version>
```

HiZip uses SwiftUI and AppKit for the workspace, libarchive for core archive I/O, and bundled XADMaster helpers for RAR and RAR 5.

## Feedback and license

[Open an issue](https://github.com/0ruuid/hi-zip/issues) for bugs or feature requests.

HiZip is released under the [Apache License 2.0](./LICENSE). See [third-party notices](./THIRD-PARTY-NOTICES.md) for bundled dependencies.
