import Darwin
import Foundation

// A plain test program: the command line tools have no XCTest. Everything happens in a made-up home folder.
var failures = 0
func check(_ condition: Bool, _ what: String, line: Int = #line) {
    print(condition ? "  ok    \(what)" : "  FAIL  \(what) (line \(line))")
    if !condition { failures += 1 }
}

let files = FileManager.default
let base = String(cString: realpath(NSTemporaryDirectory(), nil)) + "/clean-storage-tests-\(getpid())"
let home = base + "/home"
let trash = base + "/trash"
defer { try? files.removeItem(atPath: base) }
try files.createDirectory(atPath: trash, withIntermediateDirectories: true)

func write(_ path: String, megabytes: Double = 0.01, daysOld: Double = 0, under root: String = home) throws {
    let full = root + "/" + path
    try files.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try Data(repeating: 7, count: Int(megabytes * 1_000_000)).write(to: URL(fileURLWithPath: full))
    try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -daysOld * 86_400)], ofItemAtPath: full)
}

try write("Library/Caches/com.spotify.client/a.bin", megabytes: 6)
try write("Library/Caches/com.apple.Safari/a.bin", megabytes: 6)
try write("Library/Caches/my-build/a.bin", megabytes: 6)
try write("Library/Caches/tiny.app.name/a.bin")
try write("Library/Application Support/Notes/data.bin", megabytes: 6)
try write(".npm/_cacache/x", megabytes: 6)
try write(".ssh/key", megabytes: 2)
try write("Documents/old/package.json", daysOld: 200)
try write("Documents/old/node_modules/p/i.js", megabytes: 6, daysOld: 1)
try write("Documents/old/node_modules/p/node_modules/q/i.js", megabytes: 6)
try write("Documents/new/package.json", daysOld: 2)
try write("Documents/new/node_modules/p/i.js", megabytes: 6, daysOld: 300)
try write("Documents/new/node_modules/p/package.json", daysOld: 9000)
try write("Documents/new/node_modules/p/node_modules/q/i.js", megabytes: 6, daysOld: 9000)
try write("Documents/orphan/node_modules/p/i.js", megabytes: 6, daysOld: 300)
try write("Downloads/fresh.zip", megabytes: 6, daysOld: 300)
try write("Movies/film.mov", megabytes: 510)
try write("Pictures/Photos Library.photoslibrary/film.mov", megabytes: 510)
try write("outside/secret.bin", megabytes: 6, under: base)
try files.linkItem(atPath: home + "/Movies/film.mov", toPath: home + "/Movies/same-film.mov")
try files.createSymbolicLink(atPath: home + "/Documents/link", withDestinationPath: base + "/outside")
for path in ["old", "old/node_modules", "new"] {
    try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -200 * 86_400)], ofItemAtPath: home + "/Documents/" + path)
}

print("Scanner")
let result = Scanner(path: home).run()!
let du = Process()
let pipe = Pipe()
du.executableURL = URL(fileURLWithPath: "/usr/bin/du")
du.arguments = ["-sk", home]
du.standardOutput = pipe
try du.run()
let kilobytes = Int64(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\t")[0])!
check(abs(result.root.size - kilobytes * 1024) < 200_000, "total matches du (\(result.root.size) vs \(kilobytes * 1024))")
check(result.root.child("Movies")!.size < 520_000_000, "a file with two names is counted once")
check(result.root.child("Documents")!.child("link") == nil, "symbolic links aren't followed")
check(result.root.hiddenCount == 0, "everything was readable")
let blocked = Scanner(path: home, skipped: [home + "/Library"]).run()!
check(blocked.root.hiddenCount == 1 && blocked.root.child("Library")!.size == 0, "skipped folders are reported, not opened")
let stopped = Scanner(path: home)
stopped.cancel()
check(stopped.run() == nil, "a cancelled scan returns nothing")

print("What gets offered")
let rules = CleanupRules(home: home)
var items = rules.items(in: result.root)
func item(_ path: String) -> CleanupItem? { items.first { $0.path == home + "/" + path } }
check(item("Library/Caches/com.spotify.client")?.risk == .safe, "known cache is safe")
check(item("Library/Caches/my-build")?.risk == .check, "unrecognised cache needs a look")
check(item("Library/Caches/com.apple.Safari") == nil, "Apple's caches are left alone")
check(item("Library/Caches/tiny.app.name") == nil, "tiny caches are left out")
check(item(".npm/_cacache")?.category == .developer, "npm cache")
check(item("Documents/old/node_modules")?.risk == .check, "packages of an untouched project")
check(item("Documents/new/node_modules") == nil, "packages of a current project are left alone")
check(!items.contains { $0.path.contains("/new/") }, "nor are packages inside those packages")
check(item("Documents/orphan/node_modules") == nil, "packages that can't be reinstalled are left alone")
check(item("Downloads/fresh.zip") == nil, "a download added today is left alone, whatever its own date")
check(items.filter { $0.category == .largeFiles }.count == 1, "one large file, and none from inside the photo library")
check(items.count == 5, "nothing else is offered (\(items.count))")
var later = rules
later.now = Date(timeIntervalSinceNow: 100 * 86_400)
check(later.items(in: result.root).contains { $0.path.hasSuffix("fresh.zip") }, "the same download is offered 100 days later")

print("Safety")
func allowed(_ path: String, folder: Bool = true, size: Int64 = 9_000_000_000) -> Bool {
    rules.category(of: path, isDirectory: folder, size: size) != nil
}
for path in [home, home + "/", home + "/Library", home + "/Library/Caches", home + "/Documents", home + "/Downloads", home + "/.ssh",
             home + "/Library/Caches/..", home + "/Library/Caches/../Mail", home + "/Library/Caches/com.apple.x", home + "/Library/Caches/",
             home + "/Library/Mobile Documents/a", home + "/Documents/work", home + "/node_modules", home + "-other/Downloads/a", "/", "/System", "/Applications/Mail.app"] {
    check(!allowed(path), "refuses \(path.replacingOccurrences(of: home, with: "~"))")
}
for path in ["/.ssh/big", "/Library/Mail/big", "/Library/Mobile Documents/big", "/Pictures/A.photoslibrary/big"] {
    check(!allowed(home + path, folder: false), "refuses the file ~\(path)")
}

print("Advice")
for (path, risk) in [("/System", Risk.notSafe), ("/", .notSafe), ("/Library/Fonts", .notSafe), ("/opt/homebrew", .notSafe), ("/Applications", .notSafe),
                     ("/Applications/Chess.app", .check), ("/Applications/Chess.app/Contents", .notSafe), (home, .notSafe), (home + "/Library", .notSafe),
                     (home + "/Library/Mail", .notSafe), (home + "/Library/Logs", .check), (home + "/Library/Caches/com.apple.x", .notSafe), (home + "/Library/Caches/com.spotify.client", .safe),
                     (home + "/Library/Caches/com.spotify.client/Data", .safe), (home + "/Library/Caches/my-build", .check), (home + "/.ssh", .notSafe),
                     (home + "/.npm/_cacache", .safe), (home + "/Documents", .notSafe), (home + "/Documents/a.pdf", .check), (home + "/Documents/p/node_modules", .check),
                     (home + "/Pictures/A.photoslibrary/originals", .notSafe), (home + "/Pictures/A.photoslibrary", .check)] {
    check(rules.advice(for: path).risk == risk, "\(path.replacingOccurrences(of: home, with: "~")): \(risk.title)")
}
check(items.allSatisfy { $0.risk != .notSafe && rules.advice(for: $0.path).risk == $0.risk }, "advice agrees with every offered item")

print("Cleaning")
func toTestTrash(_ url: URL) throws { try files.moveItem(atPath: url.path, toPath: trash + "/" + UUID().uuidString) }
let marked = item("Library/Caches/com.spotify.client")!
for (mark, what) in [(marked.path, "a marked item"), (marked.path + "/Data", "a folder holding something marked"), (home + "/Library", "anything inside a marked folder")] {
    var careful = rules
    careful.markedNotSafe = [mark]
    check(Cleaner(rules: careful, moveToTrash: toTestTrash).clean([marked]).removed.isEmpty && files.fileExists(atPath: marked.path)
          && careful.advice(for: marked.path).risk == .notSafe, "\(what) is kept and shown as not safe")
}
var neighbour = rules
neighbour.markedNotSafe = [home + "/Library/Caches/com.spotify"]
check(neighbour.advice(for: marked.path).risk == .safe, "a mark doesn't spread to similar names")
let cleaner = Cleaner(rules: rules, moveToTrash: toTestTrash)
let spotify = item("Library/Caches/com.spotify.client")!
let before = result.root.size
let outcome = cleaner.clean([spotify])
check(outcome.removed.count == 1 && !files.fileExists(atPath: spotify.path), "a chosen item is moved")
check(try files.contentsOfDirectory(atPath: trash).count == 1, "and is in the Trash, not deleted")
spotify.node.detach()
check(result.root.size == before - spotify.size, "totals shrink by its size")
check(cleaner.clean([spotify]).failed.count == 1, "cleaning it twice is reported")

let build = item("Library/Caches/my-build")!
try files.moveItem(atPath: build.path, toPath: base + "/set-aside")
try write("Library/Caches/my-build/new.bin")
check(cleaner.clean([build]).failed.count == 1 && files.fileExists(atPath: build.path), "a folder replaced since the scan is kept")

let packages = item("Documents/old/node_modules")!
try files.moveItem(atPath: home + "/Documents/old", toPath: base + "/moved")
try files.createSymbolicLink(atPath: home + "/Documents/old", withDestinationPath: base + "/moved")
check(cleaner.clean([packages]).failed.count == 1 && files.fileExists(atPath: base + "/moved/node_modules"), "a folder reached through a link is kept")

let forged = CleanupItem(path: home + "/Library", name: "x", category: .caches, risk: .safe, detail: "", node: result.root.child("Library")!)
check(cleaner.clean([forged]).failed.count == 1 && files.fileExists(atPath: home + "/Library"), "an item outside the rules is kept")

print("Picking in Explore")
for path in ["/Applications/Chess.app", "/Applications/Hearthstone", home + "/Documents/work", home + "/Movies/film.mov", home + "/Library/Caches/com.spotify.client", home + "/.npm/_cacache", "/Volumes/Stick/a"] {
    check(rules.canPick(path), "allows \(path.replacingOccurrences(of: home, with: "~"))")
}
for path in ["/", "", "relative", "/System", "/Library/Fonts", "/usr/local", "/opt/homebrew", "/Applications", "/Applications/Utilities", "/Applications/Chess.app/Contents", "/Applications/", "/Applications/../System",
             "/Applications/./a", "/Users", "/Users/other", home, home + "/", home + "/Library", home + "/Library/Mail", home + "/Library/Caches", home + "/Library/Logs", home + "/Library/Caches/com.apple.x",
             home + "/Documents", home + "/Desktop", home + "/.ssh", home + "/.ssh/key", home + "/.Trash", home + "/.Trash/a", home + "/Pictures/A.photoslibrary/originals",
             "/Volumes", "/Volumes/Stick", "/Volumes/Stick/.Trashes", "/Volumes/Mac/System", "/Volumes/Mac/Users", "/Volumes/Mac/Users/me/a", "/private/tmp", "/private/tmp/com.apple.launchd.x", "/private/var/db"] {
    check(!rules.canPick(path), "refuses \(path.replacingOccurrences(of: home, with: "~"))")
}
var chooser = rules
chooser.disk = base + "/pickdisk"
for path in ["Applications/Game/Game.app/a", "Applications/Other/b", "Applications/Linked/c", "System/s"] { try write(path, megabytes: 6, under: chooser.disk) }
let pickDisk = Scanner(path: chooser.disk).run()!.root
func node(_ path: String) -> Node { pickDisk.descendant(at: chooser.disk + "/" + path)! }
let game = chooser.pick(node("Applications/Game"))!
check(game.category == nil && game.risk == .check, "a picked folder is marked Check first")
check(chooser.pick(node("System")) == nil && chooser.pick(node("Applications")) == nil && chooser.pick(pickDisk) == nil, "system folders and whole disks can't be picked")
var protective = chooser
protective.markedNotSafe = [game.path + "/Game.app"]
check(Cleaner(rules: protective, moveToTrash: toTestTrash).clean([game]).failed.count == 1, "a mark made after picking still keeps it")
let picker = Cleaner(rules: chooser, moveToTrash: toTestTrash)
check(picker.clean([game]).removed.count == 1 && !files.fileExists(atPath: game.path), "a picked folder is moved")
let other = chooser.pick(node("Applications/Other"))!
try files.moveItem(atPath: other.path, toPath: base + "/other-aside")
try write("Applications/Other/new", under: chooser.disk)
check(picker.clean([other]).failed.count == 1 && files.fileExists(atPath: other.path), "a picked folder replaced since the scan is kept")
let linked = chooser.pick(node("Applications/Linked"))!
try files.moveItem(atPath: chooser.disk + "/Applications", toPath: base + "/apps-aside")
try files.createSymbolicLink(atPath: chooser.disk + "/Applications", withDestinationPath: base + "/apps-aside")
check(picker.clean([linked]).failed.count == 1 && files.fileExists(atPath: base + "/apps-aside/Linked"), "a picked folder reached through a link is kept")
let forgedPick = CleanupItem(path: home + "/Library", name: "x", category: nil, risk: .safe, detail: "", node: result.root.child("Library")!)
check(cleaner.clean([forgedPick]).failed.count == 1 && files.fileExists(atPath: home + "/Library"), "a forged pick is kept")

print("Storage groups")
let disk = base + "/disk", me = disk + "/Users/me"
for path in ["Applications/A.app/a", "System/s", "private/tmp/t", "opt/homebrew/h", "Library/Fonts/f", "Library/Developer/d", "loose",
             "Users/Shared/s", "Users/me/Documents/d", "Users/me/Movies/m", "Users/me/.Trash/t", "Users/me/.tool/t", "Users/me/Project/p",
             "Users/me/loose", "Users/me/Library/Caches/c", "Users/me/Library/Mail/m"] { try write(path, megabytes: 2, under: disk) }
let whole = Scanner(path: disk).run()!.root
let groups = StorageGroup.groups(disk: whole, home: me)
check(groups.reduce(0) { $0 + $1.size } == whole.size, "groups add up to everything measured")
for (kind, count) in [(StorageKind.applications, 1), (.documents, 1), (.media, 1), (.caches, 1), (.appData, 1), (.trash, 1), (.temporary, 1),
                      (.otherAccounts, 1), (.otherHome, 2), (.developer, 3), (.macOS, 3)] {
    let size = groups.first { $0.kind == kind }?.size ?? 0
    check(abs(size - Int64(count) * 2_000_000) < 100_000, "\(kind.title): \(formatBytes(size))")
}
check(whole.descendant(at: me + "/Library/Mail")?.name == "Mail" && whole.descendant(at: base + "/other") == nil, "folders are found by path")
let all = whole.size
whole.descendant(at: me + "/.Trash")!.grow(by: 5)
check(whole.size == all + 5, "what goes in the Trash still counts")
whole.descendant(at: me + "/.Trash")!.grow(by: 50_000_000)
check(whole.descendant(at: me)!.children.first?.name == ".Trash", "and folders stay in size order")
let summary = StorageSummary(date: Date(), sizes: [.documents: 60, .trash: 20])
check(summary.fitted(toUsed: 100).reduce(0) { $0 + $1.size } == 100, "the total always matches the space in use")
check(!summary.fitted(toUsed: 60).contains { $0.kind == .trash }, "an emptied Trash disappears")

print("Wheel")
let slices = Sunburst.slices(for: result.root)
let inner = slices.filter { $0.ring == 0 }
check(abs(inner.last!.end - 1) < 0.001 && inner.first!.start == 0, "the first ring fills the circle")
check(Sunburst.hit(slices, ring: 0, turn: 0.01)?.node === result.root.children.first, "the biggest folder starts at the top")

print("Updates")
func reply(tag: String = "v1.2.0", name: String = "Clean-Storage-Mac.zip", url: String = Release.downloads + "v1.2.0/Clean-Storage-Mac.zip", digest: String = "sha256:" + String(repeating: "a", count: 64)) -> Data {
    Data(#"{"tag_name":"\#(tag)","assets":[{"name":"\#(name)","browser_download_url":"\#(url)","digest":"\#(digest)"}]}"#.utf8)
}
let found = Release(json: reply())!
check(found.version == "1.2.0" && found.isNewer(than: "1.1.9") && found.isNewer(than: "0.1"), "a newer version is noticed")
check(!found.isNewer(than: "1.2.0") && !found.isNewer(than: "1.2") && !found.isNewer(than: "1.10.0") && !found.isNewer(than: "2"), "the same or an older one isn't offered")
check(Release(json: reply(url: "https://example.com/Clean-Storage-Mac.zip")) == nil && Release(json: reply(url: Release.downloads + "../../../x/y.zip")) == nil, "a download from anywhere else is refused")
check(Release(json: reply(digest: "")) == nil && Release(json: reply(name: "Other.zip")) == nil && Release(json: reply(tag: "beta")) == nil && Release(json: Data()) == nil, "an incomplete release is refused")

func shell(_ command: String) -> String {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/zsh")
    process.arguments = ["-c", command]
    process.standardOutput = pipe
    process.standardError = pipe
    try! process.run()
    let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    return output.trimmingCharacters(in: .whitespacesAndNewlines)
}
/// A tiny signed app, so nothing real is replaced.
func makeApp(_ folder: String, _ version: String, id: String = "test.clean", sign: Bool = true) throws -> URL {
    let app = "\(base)/\(folder)/Clean Storage.app"
    try files.createDirectory(atPath: app + "/Contents/MacOS", withIntermediateDirectories: true)
    try files.copyItem(atPath: "/usr/bin/true", toPath: app + "/Contents/MacOS/x")
    let info = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": "x", "CFBundlePackageType": "APPL"]
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: URL(fileURLWithPath: app + "/Contents/Info.plist"))
    if sign { _ = shell("codesign --force --sign - '\(app)'") }
    return URL(fileURLWithPath: app)
}
func pack(_ app: URL) -> (URL, Release) {
    let zip = app.deletingLastPathComponent().path + "/Clean-Storage-Mac.zip"
    _ = shell("ditto -c -k --norsrc --keepParent '\(app.path)' '\(zip)'")
    return (URL(fileURLWithPath: zip), Release(json: reply(digest: "sha256:" + shell("shasum -a 256 '\(zip)' | cut -c1-64")))!)
}
func installed(_ app: URL) -> String { shell("plutil -extract CFBundleShortVersionString raw '\(app.path)/Contents/Info.plist'") }
var installer = UpdateInstaller()
installer.moveToTrash = { let to = URL(fileURLWithPath: trash + "/" + UUID().uuidString + ".app"); try files.moveItem(at: $0, to: to); return to }
let mine = try makeApp("installed", "1.1.0")
let (goodZip, good) = pack(try makeApp("good", "1.2.0"))
let refused = [
    ("a download that doesn't match its fingerprint", (goodZip, found)),
    ("another app", pack(try makeApp("other-app", "1.2.0", id: "test.other"))),
    ("a different version than promised", pack(try makeApp("wrong", "1.3.0"))),
    ("an app without a signature", pack(try makeApp("unsigned", "1.2.0", sign: false))),
]
for (what, (zip, release)) in refused {
    let worked = (try? installer.install(zip, release, over: mine)) != nil
    check(!worked && installed(mine) == "1.1.0", "\(what) is refused, and the app stays")
}
var clumsy = installer
clumsy.moveToTrash = { let to = try installer.moveToTrash($0); try files.createDirectory(at: $0, withIntermediateDirectories: false); try Data().write(to: $0.appendingPathComponent("in-the-way")); return to }
check((try? clumsy.install(goodZip, good, over: mine)) == nil, "a swap that can't finish says so")
try files.removeItem(at: mine)
_ = try makeApp("installed", "1.1.0")
let inTrash = try files.contentsOfDirectory(atPath: trash).count
try installer.install(goodZip, good, over: mine)
check(installed(mine) == "1.2.0" && shell("codesign --verify --strict '\(mine.path)'").isEmpty, "a good update takes the app's place")
check(try files.contentsOfDirectory(atPath: trash).count == inTrash + 1, "and the old version is in the Trash")

print(failures == 0 ? "\nAll passed" : "\n\(failures) failed")
try? files.removeItem(atPath: base)
exit(failures == 0 ? 0 : 1)
