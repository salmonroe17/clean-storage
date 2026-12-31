# Clean Storage

A native Mac app (Swift, SwiftUI) that shows what fills a folder and moves safe-to-remove things to the Trash. For personal use on this Mac.

## Where things live

- `Sources/Core`: no interface code. `Scanner.swift` measures folders, `Cleanup.swift` decides what may be offered and removed, `StorageGroup.swift` sorts the disk into the groups on Home, `Sunburst.swift` lays out the wheel.
- `Update.swift` (Core) checks and installs releases; `Updater.swift` (App) is its button and dialog.
- `Sources/App`: the window. Colours and shared controls are in `Theme.swift`.
- `Tests/main.swift`: a plain test program that works in a temporary folder.
- `Resources`: `Info.plist`, the Phosphor icon fonts and the app icon, which `swift Resources/make-icon.swift` redraws.
- `docs/images`: the README's screenshots and icons. The repo is public, so take screenshots only on a made-up disk.

## Run and check

- `./test.sh` runs the checks. `./build.sh` makes `build/Clean Storage.app`.
- After each change: run both, then look at the screens you touched.
- The copy in use is `/Applications/Clean Storage.app`. After a checked build, give the user `./install.sh` to run themselves. Claude never runs it on Applications: deleting there is blocked for Claude, and the script isn't a way around that.
- To release, when the user asks: raise the version in `Resources/Info.plist`, test, build, commit and push. Then zip with `ditto -c -k --norsrc --noextattr --keepParent "build/Clean Storage.app" build/Clean-Storage-Mac.zip` and attach it to a new GitHub release `vX.Y.Z`. The README's button and the app's own updater need exactly that file name.
- Try cleanup on a made-up disk, never the real one. Its home is `Users/me`, which needs its own `.Trash` folder:
  `open -n --env CLEAN_STORAGE_DISK=/path/to/fake-disk "build/Clean Storage.app"`

- Try updating on a spare copy with its own bundle id, and `--env CLEAN_STORAGE_RELEASE=/folder` holding a `latest.json` like GitHub's and the zip.

## Rules

- Never delete. Only move to the Trash, only what the user ticked or picked, and only after the review dialog.
- `CleanupRules.category(of:)` is the full list of places Clean up can remove from. Every item is checked against it again just before it moves. Any change there needs a test.
- Explore can also move one thing the user picked (`CleanupRules.canPick`), checked the same way. Anything labelled "Not safe" stays put.
- Updating is the one other thing that moves: the app's own old copy goes to the Trash, after the user presses Update and the download passes every check in `UpdateInstaller`.
- Nothing starts ticked. "Tick all safe" never includes "Check first" items.
- Anything the user marked as not safe stays put, as does any folder holding it. In Clean up, `advice(for:)` is only a label and never makes something removable.
- One scan of the whole disk feeds every folder. Only other disks get their own.
- The scanner must not follow links, download cloud files or cross into other disks.
- The app is always dark.

## Working without Xcode

Only the command line tools are installed, so:

- SwiftUI's `@State` doesn't compile. Use `@Local` from `Theme.swift`.
- `swift build` fails and there is no XCTest, hence the two scripts.
- The app is signed for this Mac only. Each rebuild makes macOS forget its Full Disk Access.
- To add an icon, add its code from Phosphor's `style.css` to `Icon.swift`.
