# Clean Storage

**Mac almost full again? Not sure what's taking the space, or what's okay to delete?**

Clean Storage is a small Mac app that shows everything filling your disk, tells you what's
safe to remove, and moves what you pick to the Trash. It never deletes anything itself.

[![Download for Mac](https://img.shields.io/github/v/release/salmonroe17/clean-storage?style=for-the-badge&label=Download%20for%20Mac&color=ff8259&cacheSeconds=300)](https://github.com/salmonroe17/clean-storage/releases/latest/download/Clean-Storage-Mac.zip)

![Clean Storage's Home screen: 412 GB used, split into pictures and movies, app data, documents, applications and more, each with its size](docs/images/home.png)

## <img src="docs/images/icons/storage.svg" width="32" align="absmiddle" alt=""> See everything on your Mac

Home adds up your whole disk, so nothing is left as a mystery. Every part has a name, a
size and a line that says what it is.

- **It all adds up:** the parts come to the space macOS says is in use.
- **Open any part** to see its biggest folders, then jump straight into one.
- **One scan covers it all.** After that, moving between folders is instant.

## <img src="docs/images/icons/explore.svg" width="32" align="absmiddle" alt=""> Look inside any folder

Explore draws a folder as a wheel. The bigger the slice, the more space it takes, and each
ring out goes one folder deeper.

![The Applications folder as a wheel, beside a list of apps with their sizes and labels](docs/images/explore.png)

- **Click a slice or a row** to go inside it, and use the back arrow to come out again.
- **Use the bin on a row** to move one thing to the Trash as soon as you find it. Things that
  aren't safe to remove don't have one.
- **It says what things are,** and what happens if you remove them.

![Inside a game's folder, with a Move to Trash button under its description](docs/images/inside.png)

## <img src="docs/images/icons/cleanup.svg" width="32" align="absmiddle" alt=""> Clear the clutter quickly

Clean up gathers the things worth clearing into one list, biggest first, with a note on
what each one is and whether it comes back.

![Clean up, with four app caches ticked and 29.2 GB ready to review](docs/images/cleanup.png)

- **App caches:** copies that apps like Chrome, Spotify and Adobe make again on their own.
- **Developer leftovers:** Xcode build files, npm and Gradle caches, simulators, and
  packages in projects you haven't touched for 3 months.
- **Old downloads:** anything in Downloads you haven't touched for 3 months.
- **Very large files:** your own files over 500 MB.
- **Nothing starts ticked.** "Tick all safe" only ticks the ones marked Safe.

## <img src="docs/images/icons/labels.svg" width="32" align="absmiddle" alt=""> Know what's okay to delete

Everything has one of three labels, so you don't have to guess.

![Clean up showing all three labels: Adobe is Safe, iPhone simulators are Check first, and Spotify is marked Not safe](docs/images/labels.png)

- **Safe:** it comes back on its own when it's needed.
- **Check first:** it may be yours, or you may still need it. Have a look before you remove it.
- **Not safe:** your Mac, an app or your own work depends on it. The app won't remove it.
- **You have the last word.** Mark anything as Not safe yourself, and it stays put, along
  with any folder that holds it.

## <img src="docs/images/icons/trash.svg" width="32" align="absmiddle" alt=""> Nothing is ever deleted

Before anything moves, you see the full list and the total. Then it goes to the Trash, where
you can put it back until you empty it.

![The review dialog: Move 27.6 GB to the Trash? It lists each item, with a warning beside the one to check first](docs/images/review.png)

- Each item is checked again just before it moves. If it changed since the scan, it stays.
- If an app is open, its files wait until you quit it.
- The space comes back when you empty the Trash.

## One click away

| Button | What it's for | How it helps |
| :-: | --- | --- |
| <img src="docs/images/icons/trash.svg" width="40" alt=""> | **Move to Trash** | Moves the thing you're looking at, after you review it. |
| <img src="docs/images/icons/mark.svg" width="40" alt=""> | **Mark as not safe** | Protects a file or folder. Press it again to undo. |
| <img src="docs/images/icons/finder.svg" width="40" alt=""> | **Show in Finder** | Opens the real folder, so you can check what's inside. |
| <img src="docs/images/icons/rescan.svg" width="40" alt=""> | **Scan again** | Measures your Mac again after things have changed. |
| <img src="docs/images/icons/folder.svg" width="40" alt=""> | **Choose folder** | Looks at any folder you pick, beyond the ones in the sidebar. |

## Installing

You need a Mac with an Apple chip and macOS 15 or later. Open the zip and move Clean Storage
to your Applications folder. The first time, macOS says it can't check the app. Open
System Settings > Privacy & Security, scroll down and choose **Open Anyway**.

This warning appears because Clean Storage isn't signed with a paid developer certificate.

When there's a new version, a red circle appears on the button at the top of the sidebar.
Press it and choose **Update**. The old version goes to the Trash, and your settings are kept.

To let it measure every folder, turn on Clean Storage in System Settings > Privacy & Security >
Full Disk Access, then reopen it. It works without this, but some folders stay hidden and
count as System data.

## Good to know

- **System data** is what's left over: memory files, updates, snapshots and folders macOS
  keeps hidden.
- Clean up only looks in your home folder. Explore can go anywhere on the disk.
- Nothing about your files leaves your Mac, and there's no account. The app only goes online to
  check GitHub for a new version and download it.
- Files that are only in iCloud take no space here, and scanning never downloads them.
- Some apps in Applications need your password to remove. If macOS says no, move them to the
  Trash in Finder.
- After you install a new version, you may need to turn Full Disk Access off and on again.
- The screenshots here use a made-up disk, not a real person's files.

## Build it yourself

Install Apple's command line tools (`xcode-select --install`), then get the code:

```bash
git clone https://github.com/salmonroe17/clean-storage.git
cd clean-storage
```

Run `./install.sh`, which builds the app, puts it in Applications and opens it. If you change
the code, run `./test.sh` and `./build.sh` first, then `./install.sh` again.

## Uninstall

Move Clean Storage from Applications to the Trash. To clear its settings and your Not safe
marks too, delete `~/Library/Preferences/ca.dezc.cleanstorage.plist`.

Icons are from [Phosphor](https://phosphoricons.com) (MIT).
