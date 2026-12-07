<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="HiZip — macOS archive utility">
</p>

# HiZip

Browse, preview, edit, and extract archives on macOS without unpacking everything first.

**English** · [简体中文](./README.zh-CN.md) · [Download DMG](https://github.com/0ruuid/hi-zip/releases/latest) · [Changelog](./CHANGELOG.en.md)

![HiZip showing an archive file list and text preview in light mode](./assets/readme/app/browser-light.png)

<details>
<summary>More screenshots</summary>

**Archive browser · Dark mode**

![HiZip archive browser and preview pane in dark mode](./assets/readme/app/browser-dark.png)

**Create an archive**

![HiZip archive creation window showing the files and format selector](./assets/readme/app/create-dark.png)

</details>

## Install

1. Download the [DMG](https://github.com/0ruuid/hi-zip/releases/latest), open it, and drag HiZip to Applications.
2. Open HiZip from Applications. The GitHub DMG is not notarized; if macOS warns on first launch, see [Apple’s guidance](https://support.apple.com/en-us/102445).

**Requires macOS 14 or later.**

## What you can do

- **Browse and preview** files without extracting the archive. Press Space for Quick Look.
- **Edit supported archives**: add, move, rename, or delete items, create folders, and save edits from external apps back into the archive.
- **Extract only what you need**, or drag files out directly. macOS packages such as `.app` stay together as single items.
- **Create archives** from files or folders, choose a format, and optionally encrypt ZIP archives.

## Finder and Archive Wheel

Select files in Finder and choose **Services → HiZip Archive Wheel**. Use the arrow keys to select an action, Return or click to confirm, and Esc to cancel.

| Action | Result |
| --- | --- |
| Compress | Automatically names the archive and saves it beside the selection, without opening the main window. |
| Browse | Opens a single archive in HiZip. |
| Extract | Lets you choose an output folder. |

In **HiZip → Settings → Archive Wheel**, record a shortcut or choose a modifier to double-tap. Both keyboard triggers need Accessibility permission and work while HiZip is running and Finder is in front. The Finder service does not need Accessibility permission.

## Supported formats

| Operation | Formats |
| --- | --- |
| Browse / Extract | ZIP, 7z, RAR / RAR 5 (including password-protected archives), TAR, GZ, BZ2, XZ, TGZ, TBZ2, TAR.XZ |
| Edit | Unencrypted ZIP, 7z, TAR, TAR.GZ, TAR.BZ2, TAR.XZ |
| Create | ZIP (optional AES-256 encryption), 7z, TAR, TAR.GZ, TAR.BZ2, TAR.XZ |

## Development

Requires Xcode 16.4 or later. Run the tests with:

```bash
xcodebuild test -project HiZip.xcodeproj -scheme HiZip -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO
```

With `create-dmg` installed, build a local installer with `./Scripts/build-dmg.sh 0.11.0`. The [release workflow](./.github/workflows/release.yml) builds the DMG and SHA-256 checksum from a `vX.Y.Z` tag.

HiZip uses SwiftUI and AppKit. Archive I/O uses libarchive, with bundled XADMaster helpers for RAR and RAR 5.

## License and feedback

[Apache License 2.0](./LICENSE) · [Third-party notices](./THIRD-PARTY-NOTICES.md) · [Report an issue](https://github.com/0ruuid/hi-zip/issues)
