# Changelog

All notable changes to HiZip are documented in this file.

## [Unreleased]

## [0.12.0] - 2026-12-16

- Reworked the welcome, archive browser, and archive creation screens around a compact top toolbar, with responsive More Actions, preview switching, task access, and improved reopen and Dock behavior.
- Added a task progress HUD and task list for compression and extraction, covering running, completed, and failed states, Finder reveal, clearing finished tasks, and a Settings toggle for the top-of-screen HUD.
- Redesigned Settings with System, Light, and Dark appearance previews and expanded localized copy for browsing, extraction, compression, and tasks.
- Unified Finder Services and Archive Wheel quick actions: Extract now processes each selected archive beside its source archive, including multi-archive background runs; added inline filename-stem selection for rename.
- Fixed the Settings window from inheriting the archive workspace size migration and being resized to 1200×760.
- Refreshed the bilingual README guides, banners, and localized screenshots.

## [0.11.0] - 2026-12-07

- Added a Finder archive wheel for background compression, browsing, and extraction to a chosen folder. Compress saves an automatically named archive next to the selection.
- Added in-app shortcut recording and optional modifier double-tap. Keyboard triggers require Accessibility permission; the Finder Services entry does not. Physical-key double-tap behavior has not been verified across macOS versions; use the recorded shortcut or Services if it does not respond.
- Long filenames and paths use a middle ellipsis when needed, keeping the beginning and end visible. Action labels no longer add decorative ellipses.
- Standardized the English and Simplified Chinese READMEs and kept their localized screenshots.

## [0.10.0] - 2026-12-05

- Redesigned the welcome, archive browser, and archive creation screens. Browsing and creation now share a layout for the sidebar, file list, and preview pane. Choose System, Light, or Dark appearance in Settings.
- Edit unencrypted ZIP, 7z, and TAR archives, including gzip-, bzip2-, and xz-compressed TAR. Drag files in or out, move, delete, or rename items, and name folders as you create them.
- Save changes from an external editor back into supported archives. If the archive changes on disk before write-back, HiZip stops and retains the edited copy.
- Treat macOS packages such as `.app` bundles as single items rather than expandable folders.
- Updated the app icon and captured separate screenshots for the English and Simplified Chinese READMEs.

## [0.9.8] - 2026-09-20

- Added an XADMaster backend for encrypted RAR / RAR 5 browsing, previews, and extraction.
- Fixed the misleading “incorrect password” message for unsupported encryption errors.
- Made English the default GitHub homepage and added a dedicated Simplified Chinese page.

## [0.9.7] - 2026-09-07

- Added the Apache-2.0 license and third-party dependency notices.
- Added GitHub Actions for continuous testing, DMG builds, signing, and notarized releases.
- Refactored archive services, path handling, error types, and logging for maintainability and diagnostics.
- Added tests for archive I/O, format detection, and secure path handling.

## [0.9.5] - 2026-08-14

- Expanded archive browsing and creation format support, including 7z, RAR, xz, and tar.xz.
- Improved selective extraction paths and fixed paths when dragging nested items out.
- Fixed extraction layout and application conflict issues.
- Refreshed the project homepage showcase.
