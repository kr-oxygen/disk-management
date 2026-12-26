# Disk Management

A native macOS app that shows what is taking up space on your disk and helps you delete what you do not need, safely.

![Main window](docs/screenshot.png)

## What it does

- **Scans** the home folder, the whole disk or any folder. About 1.6 million files take 7 seconds on Apple silicon.
- **Shows a treemap**: click a folder to go inside, or look at the list of the largest files.
- **Explains what each thing is** and how risky it is to delete:
  🟢 can be restored, 🟡 worth checking, 🔴 better leave alone. Anything unknown is always 🔴.
- **Moves files to the Trash**, never deletes them directly. Everything is written to a deletion log.
- **Cleans Docker**: the build cache and the images you select. Volumes are only shown, because they may contain databases.
- **Compares scans**, so you can see what has grown since last time.

The interface is in English and Russian. To switch, open Settings (⌘,).

## Privacy

The app does not use the network. Scan snapshots and the deletion log stay in
`~/Library/Application Support/Disk Management`, readable only by you.

## Building

You need macOS 14 or later on Apple silicon, and Xcode. The project was built with Xcode 27.3. There are no third-party
dependencies.

```sh
./build.sh -configuration Release
open "build/app/Build/Products/Release/Disk Management.app"
```

Run the tests with `./test.sh`.

### Full Disk Access

Without Full Disk Access macOS hides some folders, and their size is not counted. The app explains how to turn it on.

macOS ties this permission to the app's signature. By default the project uses an ad hoc signature, so you will probably
have to grant access again after each rebuild. To avoid that, sign the app with your own certificate (a free Apple ID is
enough): create `Config/Local.xcconfig` as described in `Config/App.xcconfig`.

## Before you delete anything

The app checks every item again right before moving it and refuses to touch system folders, keys, mail, iCloud files and
Git history. It still cannot know what matters to you: read the list before confirming. Docker cleanup cannot be undone.

## Documentation

- [docs/PLAN.md](docs/PLAN.md): design, decisions and known limitations
- [docs/SWIFT-NOTES.md](docs/SWIFT-NOTES.md): Swift notes for people who know C# and React
- [CLAUDE.md](CLAUDE.md): project rules, also used by Claude Code

## Licence

[MIT](LICENSE)
