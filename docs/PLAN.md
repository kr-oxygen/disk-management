# Design

Status: the first version, Docker cleanup and scan comparison are done.

## Goal

See what is taking up space on the disk and where it is, understand what can be deleted, and do it safely.

## Scope

Included:

- scanning the home folder, the whole disk or a chosen folder, with progress and cancellation;
- a treemap you can navigate and a list of the largest files;
- categories with risk marks and explanations;
- a selection with a total, confirmation and moving to the Trash;
- a deletion log;
- Docker cleanup;
- comparison with earlier scans;
- Show in Finder;
- English and Russian interface.

Possible later: cleaning npm with its own command, finding duplicates, a menu bar icon.

## Risk marks

| Mark | Meaning | Examples |
|---|---|---|
| 🟢 | Restores itself or with a single command | `node_modules`, npm cache |
| 🟡 | Worth checking | `.venv`, app caches, old downloads |
| 🔴 | Personal data or the system | documents, Docker volumes, anything unknown |

How it works (`Rules/`): a folder inherits its parent's category until a more specific rule applies. Build folders
(`node_modules`, `dist`, `bin` and so on) are recognised only if a project file is next to them and they are not inside
an app or a tool folder, where they are working parts. All rules are in tables in `Classifier.swift`; the texts are in
`Category.swift`.

## Deletion (`Cleaning/`)

- `CleaningPolicy` lists what is always forbidden: everything outside the home folder, Docker, keys, mail, iCloud, Git
  history, the Photos library, top-level folders such as `~/Library` and `~/Documents`, and any folder that contains
  something forbidden.
- `Cleaner` is the only place with `trashItem`. For each item: write to the log → check (exists, same device + inode, no
  links in the path, not forbidden, risk has not increased) → Trash → check that the same item ended up there → log.
  If the log cannot be written, nothing is deleted.
- A folder with something unreadable inside cannot be selected: we do not know what is in it.
- The check does not notice new files that appeared inside a selected folder after the scan. That is why only the Trash
  is used.
- Log: `~/Library/Application Support/Disk Management/journal.jsonl`, readable only by the owner.

## Docker cleanup

- Every possible command is listed in `DockerCommand`: show sizes, clean the build cache, remove a selected image.
  There are no commands for volumes on purpose: they are only shown.
- The Docker address is explicit (`--host unix://…`), so that a remote server from the Docker settings is never touched.
- Images are removed without `--force`; before that we check that the name still belongs to the same image.
- Stopped containers are not cleaned: they take up almost no space, but may hold real data.
- The size of an image is its unique part. Shared layers are freed only when all images using them are removed.

## Comparing scans (`History/`)

- Each scan saves a snapshot: paths and sizes of everything from 20 MB. A snapshot takes no more than about a megabyte.
  They are in `~/Library/Application Support/Disk Management/snapshots`, accessible only to the owner. Old ones are not
  deleted.
- Changes from 50 MB are shown at the deepest place where they happened; caches and `node_modules` are not broken down.
- The space of a file with several names (hard links) always goes to the first folder alphabetically. Otherwise the random
  order of threads would show up as false changes.
- A renamed folder looks like one that disappeared and a new one.

## Languages (`Localization/`)

- Every visible string is written as `tr("English", "Русский")`. With two languages this is simpler than a String Catalog:
  the compiler does not let us forget a translation, and the language changes without a restart.
- The choice is kept in UserDefaults. The app menu and the folder dialog are drawn by macOS and change after a restart.

## Structure

```
  Config/                signing and bundle ID
  DiskManagement.xcodeproj
  build.sh, test.sh
  Tools/make-icon.swift  draws the icon
  Sources/
    App/                 windows and views (SwiftUI)
    Scanning/            disk walk, size tree
    Browsing/            navigation, treemap layout, largest files
    Rules/               categories and risk marks
    Cleaning/            checks, Trash, log, Docker
    History/             snapshots and their comparison
    Localization/        interface language
  Tests/
  docs/
```

## Risks and limitations

- **Disk access.** Without Full Disk Access some folders are not visible. macOS ties this permission to the app's
  signature. With an Apple Development certificate it survives code changes and rebuilds. With an ad hoc signature or
  another certificate it will probably have to be granted again.
- **Size is not the same as space freed.** Because of APFS clones and Time Machine snapshots less may be freed, and after
  moving to the Trash the space appears only when it is emptied. The interface must say so plainly.
- **Speed and memory.** The walk uses 8 threads, about 5 times faster than one: 1.6 million items in 7 seconds with a peak
  of about 10 MB of memory. 12 threads are no faster than 8.
- **Not all space is visible.** Some folders are accessible only to root, even with Full Disk Access. The app shows the
  difference as “Not accounted for”.
- **Scanning the whole disk.** In `/` user folders are visible twice, as `/Users` and as `/System/Volumes/Data/Users`, and
  the System and Data volumes share a volume number (`st_dev`), so the scanner would count them twice. That is why “Whole
  disk” scans `/System/Volumes/Data` (`ScanTarget`). Rules and checks strip this prefix from paths.

## Decisions

1. Name: Disk Management. The bundle ID is set in `Config/`.
2. The home folder is scanned by default.
3. The interface is in English by default; Russian can be chosen in Settings.
