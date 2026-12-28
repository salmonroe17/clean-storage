# Clean Storage

A native Mac app that shows what fills your disk and helps you move things you don't need to the Trash.

- **Home** shows everything that makes up your storage.
- **Explore** lets you look inside any folder on a wheel, and move single items to the Trash.
- **Clean up** lists caches, developer leftovers, old downloads and very large files.
- Everything is labelled **Safe**, **Check first** or **Not safe**, and you can mark things as not safe yourself.

It never deletes anything. Items only go to the Trash, after you review them.

## Build it

Needs a Mac with Apple silicon, macOS 15 or later, and the Xcode command line tools (`xcode-select --install`).

```bash
./test.sh
```

```bash
./build.sh
```

The app is made at `build/Clean Storage.app`. It is signed for your own Mac only. To let it measure every folder, turn it on under System Settings → Privacy & Security → Full Disk Access.

Icons are from [Phosphor](https://phosphoricons.com) (MIT).
