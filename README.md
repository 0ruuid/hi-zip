<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="HiZip —— macOS archive tool: browse archive contents without extracting">
</p>

<p align="center">
  <strong>English</strong> · <a href="./README.zh-CN.md">简体中文</a>
</p>

## About

HiZip is a macOS archive utility for browsing, previewing, editing, extracting, and creating archives.

## Download

[Download the latest DMG](https://github.com/0ruuid/hi-zip/releases/latest) · [Browse all Releases](https://github.com/0ruuid/hi-zip/releases)

HiZip currently provides a DMG for macOS 14 or later. The unsigned build may be blocked by Gatekeeper on first launch. In Finder, right-click the app and choose “Open”; if needed, confirm it under “System Settings → Privacy & Security”. You can also run:

```bash
xattr -d com.apple.quarantine /Applications/HiZip.app
```

## Features

- **Browse without extracting**: Open an archive and browse its contents like Finder—no need to extract it first.
- **Quick preview**: Select a file to preview it, or press Space for a quick look.
- **Edit supported archives**: Add, move, rename, and delete items, or create named folders without extracting the archive first. Changes saved in external editors can be written back.
- **Extract what you need**: Extract everything or just selected files, or drag files out directly.
- **Create archives**: Drag in files to create an archive, organize its contents, and add a password.
- **Convenient workflow**: Compress and extract from Finder’s right-click menu, with multiple languages and common settings.

## Showcase

![HiZip archive browser in light mode, with a folder expanded and a text file previewed](./assets/readme/app/browser-light.png)

<details>
<summary>More screenshots: dark mode and archive creation</summary>

### Archive Browser · Dark Mode

![HiZip archive browser in dark mode with the file list and preview pane](./assets/readme/app/browser-dark.png)

### Create an Archive

![HiZip archive creation window showing the files to compress and the archive format selector](./assets/readme/app/create-dark.png)

</details>

## Supported Formats

| Operation        | Formats                                                             |
| ---------------- | ------------------------------------------------------------------- |
| Browse / Extract | zip, 7z, rar / RAR 5 (including password-protected archives), tar, gz, bz2, xz, tgz, tbz2, tar.xz |
| Edit             | Unencrypted zip, 7z, tar, tar.gz, tar.bz2, tar.xz |
| Create           | zip (optional AES-256 encryption), 7z, tar, tar.gz, tar.bz2, tar.xz |

## System Requirements

macOS 14 or later

## Development

Xcode 16.4 or later is required. Build the app directly with:

```bash
xcodebuild -project HiZip.xcodeproj -scheme HiZip -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO
```

Build a local DMG (the version must use the `X.Y.Z` format):

```bash
./Scripts/build-dmg.sh 0.10.0
```

Releases are driven by `.github/workflows/release.yml`. Pushing a tag such as `v0.10.0` validates the project version and bilingual changelogs, builds the DMG, and creates a GitHub Release.

## Installation Note

HiZip is currently distributed without Apple Developer ID signing or notarization. If macOS blocks the first launch, right-click HiZip in Finder, choose “Open”, and confirm the system prompt.

## Architecture

- `HiZip/Core/ArchiveEngine.swift`: libarchive-based archive I/O core; bundled XADMaster helpers handle RAR / RAR 5.
- `HiZip/Core/ArchiveService.swift`: service boundary for archive operations, temporary extraction, and previews.
- `HiZip/Core/ArchivePath.swift`: safe path normalization, selection deduplication, and drag-out path calculation.
- `HiZip/Models/AppState.swift` and `HiZip/Views/`: main-thread UI state and presentation orchestration.
- `HiZipTests/`: format detection, path handling, and archive I/O tests.

## License

HiZip is released under the Apache License 2.0. License notices for libarchive, XADMaster, and UniversalDetector are documented in [`THIRD-PARTY-NOTICES.md`](./THIRD-PARTY-NOTICES.md).

## Feedback

[Submit an Issue](../../issues)
