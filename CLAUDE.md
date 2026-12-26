# Disk Management: a macOS app in Swift

A native SwiftUI app that shows what is taking up space on the disk and helps to delete what is not needed, safely.
Design and known limitations: `docs/PLAN.md`. Read it before starting work.

## Language and style

- Documentation, comments and commit messages are in English (British spelling).
- The interface is in English and Russian, English by default. Write every visible string as `tr("English", "Русский")`.
- Prefer simple, readable code to clever language features. Swift cheat sheet: `docs/SWIFT-NOTES.md`.

## Building

- Built with Xcode 27.3 (Swift 6.4, macOS 27.3 SDK). Minimum system: macOS 14.0, arm64.
- Signing and the bundle ID are set in `Config/App.xcconfig`; personal values go in `Config/Local.xcconfig`, not in git.
- There are no third-party dependencies. Discuss before adding any.
- From the terminal, build and test only with `./build.sh` and `./test.sh` (they call `xcodebuild` and pass arguments on).
  They use separate build folders and can run at the same time.
- New files in existing folders are picked up automatically. A new folder in `Sources/` must be added to
  `DiskManagement.xcodeproj`.
- Every folder in `Sources/` except `App/` is compiled into both the app and the tests, so `import DiskManagement` and
  `public` are not needed.
- Tests use Swift Testing (`@Test`, `#expect`).

## Safety rules (never break these)

1. Files are deleted only to the Trash, with `FileManager.trashItem`. No `removeItem`, `unlink` or `rm`.
2. The exception is tools' own cleanup commands (Docker, npm): only on an explicit user action and with a separate
   confirmation saying that it cannot be undone.
3. All deletion code is in one module, `Cleaning/`. No other code changes files.
   The exception is the app's own data: `History/` adds snapshots to its folder in Application Support.
4. Right before deletion the path is checked again: it exists, it is the same item (device + inode), it is not on the
   forbidden list, and symbolic links do not lead outside the allowed area.
5. Nothing is selected for deletion automatically. Unknown items are never marked 🟢.
6. Docker volumes are always 🔴: they may contain databases.
7. Every deletion is logged.
8. Tests work only with temporary folders they created themselves, never with the user's real data.
9. The app does not use the network and never sends file names or paths anywhere.

## Scanning rules

- Count the space actually used (allocated size), not the logical size: otherwise sparse files like `Docker.raw` lie.
- Do not follow symbolic links, do not cross to other volumes, count hard links once.
- Do not read file contents, so that iCloud files are not downloaded.
- Do not skip folders without access silently: show them as “no access”.
- There are millions of files on a disk: do not create an object for each one, sum small ones up per folder.
- Scanning runs off the main thread and can be cancelled.

## Conventions

- Sizes are in decimal units (1 GB = 10⁹ bytes), as in Finder. Dates: DD/MM/YYYY.
- Logic (scanner, categories, safety checks) does not import SwiftUI, so that it can be tested separately.
- Changes in `Cleaning/` and `Rules/` always come with tests.
