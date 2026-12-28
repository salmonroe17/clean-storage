import Darwin
import Foundation

enum Category: CaseIterable {
    case caches, developer, downloads, largeFiles

    var title: String {
        switch self {
        case .caches: "App caches"
        case .developer: "Developer leftovers"
        case .downloads: "Old downloads"
        case .largeFiles: "Very large files"
        }
    }

    var summary: String {
        switch self {
        case .caches: "Copies apps keep to open things faster. They make new ones as you use them."
        case .developer: "Packages and build files your tools can fetch or make again."
        case .downloads: "In your Downloads folder and untouched for 3 months or more."
        case .largeFiles: "Your own files over 500 MB. Nothing brings these back once the Trash is emptied."
        }
    }
}

/// Whether something is okay to delete. Only `safe` and `check` things are ever offered for cleanup.
enum Risk {
    case safe, check, notSafe

    var title: String {
        switch self {
        case .safe: "Safe"
        case .check: "Check first"
        case .notSafe: "Not safe"
        }
    }
}

struct CleanupItem: Identifiable {
    let path: String
    let name: String
    /// Nil when the user picked it in Explore, where `CleanupRules.canPick` decides instead.
    let category: Category?
    let risk: Risk
    let detail: String
    let node: Node
    /// Set when quitting this app first is needed.
    var bundleID: String?

    var id: String { path }
    var size: Int64 { node.size }
}

/// Decides what may be offered for cleanup. Anything not matched here is never offered.
struct CleanupRules {
    let home: String
    /// The top of the Mac's own disk. Only differs when trying the app on a made-up one.
    var disk = "/"
    /// Installed apps by bundle ID, used to recognise and name their cache folders.
    var installedApps: [String: String] = [:]
    /// Paths the user marked as not safe. Nothing in them, and nothing that holds them, can be removed.
    var markedNotSafe: Set<String> = []
    var now = Date()

    static let staleAfter: TimeInterval = 90 * 86_400
    static let largeFile: Int64 = 500_000_000
    static let smallestItem: Int64 = 5_000_000

    private struct Known { let name: String; let detail: String; var risk = Risk.safe; var bundleID: String? }

    private static let knownCaches: [String: Known] = [
        "Adobe": Known(name: "Adobe", detail: "Previews and render files. After Effects and Premiere will be slower the first time you reopen a project."),
        "com.spotify.client": Known(name: "Spotify", detail: "Streamed music kept on disk. Spotify streams it again.", bundleID: "com.spotify.client"),
        "Google": Known(name: "Google Chrome", detail: "Saved copies of websites. Pages load a little slower the first time.", bundleID: "com.google.Chrome"),
        "Microsoft Edge": Known(name: "Microsoft Edge", detail: "Saved copies of websites. Pages load a little slower the first time.", bundleID: "com.microsoft.edgemac"),
        "ms-playwright": Known(name: "Playwright browsers", detail: "Test browsers. Playwright needs them downloaded again before its next run."),
        "Homebrew": Known(name: "Homebrew", detail: "Installers for tools you already have."),
        "pip": Known(name: "pip", detail: "Python packages, downloaded again when needed."),
        "Yarn": Known(name: "Yarn", detail: "JavaScript packages, downloaded again when needed."),
        "CocoaPods": Known(name: "CocoaPods", detail: "iOS packages, downloaded again when needed."),
        "electron": Known(name: "Electron", detail: "Downloads used to build desktop apps, fetched again when needed."),
        "pnpm": Known(name: "pnpm", detail: "JavaScript package listings, downloaded again when needed."),
        "ru.keepcoder.Telegram": Known(name: "Telegram", detail: "Media from chats, downloaded again when you open them.", bundleID: "ru.keepcoder.Telegram"),
    ]

    /// Exact folders inside home.
    private static let developerFolders: [String: Known] = [
        ".npm/_cacache": Known(name: "npm cache", detail: "JavaScript packages, downloaded again when a project needs them."),
        ".cache/uv": Known(name: "uv cache", detail: "Python packages, downloaded again when a project needs them."),
        ".cache/pip": Known(name: "pip cache", detail: "Python packages, downloaded again when needed."),
        ".gradle/caches": Known(name: "Gradle cache", detail: "Android build files, made again on the next build."),
        ".cargo/registry": Known(name: "Cargo registry", detail: "Rust packages, downloaded again on the next build."),
        ".cocoapods/repos": Known(name: "CocoaPods index", detail: "A list of iOS packages, downloaded again when needed."),
        "Library/Developer/Xcode/DerivedData": Known(name: "Xcode build files", detail: "Made again the next time you build."),
        "Library/Developer/Xcode/iOS DeviceSupport": Known(name: "iPhone debugging files", detail: "Copied again when you plug the device in."),
        "Library/Developer/CoreSimulator/Caches": Known(name: "Simulator cache", detail: "Made again when a simulator starts."),
        "Library/Developer/CoreSimulator/Devices": Known(name: "iPhone simulators", detail: "Removes your simulators, with the apps and data inside them.", risk: .check),
        "Library/Developer/Xcode/Archives": Known(name: "Xcode archives", detail: "Past app builds. Keep any you may need to submit or debug.", risk: .check),
        "Library/pnpm/store": Known(name: "pnpm store", detail: "Packages shared by your projects. Some of the space may stay in use until those projects go too.", risk: .check),
    ]

    /// Folders that look like one file in Finder. Never look for large files inside them.
    private static let packageExtensions: Set<String> = [
        "app", "photoslibrary", "musiclibrary", "tvlibrary", "imovielibrary", "fcpbundle", "logicx", "band",
        "bundle", "framework", "sparsebundle", "backupbundle", "xcarchive", "pvm", "utm", "vmwarevm", "lrdata", "lrlibrary",
    ]

    // MARK: Finding

    func items(in root: Node) -> [CleanupItem] {
        var found: [CleanupItem] = []
        visit(root, path: root.path, into: &found)
        return found.sorted { $0.size > $1.size }
    }

    private func visit(_ node: Node, path: String, into found: inout [CleanupItem]) {
        // Only the way to home, and what is inside it, matters.
        guard path == home || path.hasPrefix(home + "/") || home.hasPrefix(path == "/" ? "/" : path + "/") else { return }
        if let item = item(for: node, path: path) {
            found.append(item)
            return // Nothing inside an offered item is offered twice.
        }
        for child in node.children {
            visit(child, path: path == "/" ? "/" + child.name : path + "/" + child.name, into: &found)
        }
    }

    private func item(for node: Node, path: String) -> CleanupItem? {
        guard node.size >= Self.smallestItem, let category = category(of: path, isDirectory: node.isDirectory, size: node.size) else { return nil }
        let relative = String(path.dropFirst(home.count + 1))

        switch category {
        case .caches:
            let known = Self.knownCaches[node.name] ?? unlistedCache(node.name)
            return CleanupItem(path: path, name: known.name, category: category, risk: known.risk, detail: known.detail, node: node, bundleID: known.bundleID)

        case .developer:
            if let known = Self.developerFolders[relative] {
                return CleanupItem(path: path, name: known.name, category: category, risk: known.risk, detail: known.detail, node: node)
            }
            // A node_modules folder: only from projects nobody has touched lately, and only if it can be reinstalled.
            guard let project = node.parent, project.hasPackageJSON, isStale(project.newest) else { return nil }
            return CleanupItem(path: path, name: project.name, category: category, risk: .check,
                               detail: "Installed packages. Project last changed \(age(project.newest)). Run its install command to get them back.", node: node)

        case .downloads:
            let added = addedDate(path)
            let latest = max(node.newest, added)
            guard isStale(latest) else { return nil }
            return CleanupItem(path: path, name: node.name, category: category, risk: .check, detail: "Last touched \(age(latest)).", node: node)

        case .largeFiles:
            return CleanupItem(path: path, name: node.name, category: category, risk: .check, detail: "Last changed \(age(node.newest)).", node: node)
        }
    }

    private func unlistedCache(_ folder: String) -> Known {
        // "com.maker.app.ShipIt" and "app-updater" are left behind by app updates.
        if folder.hasSuffix(".ShipIt") || folder.hasSuffix("-updater") {
            let app = folder.replacingOccurrences(of: ".ShipIt", with: "").replacingOccurrences(of: "-updater", with: "")
            return Known(name: "\(installedApps[app] ?? readable(app)) updates", detail: "Left over from updating the app.")
        }
        let detail = "The app makes these files again as you use it."
        if let name = installedApps[folder] { return Known(name: name, detail: detail, bundleID: folder) }
        if let app = installedApps.first(where: { $0.value == folder }) { return Known(name: folder, detail: detail, bundleID: app.key) }
        if folder.split(separator: ".").count >= 3 { return Known(name: readable(folder), detail: detail, bundleID: folder) }
        return Known(name: folder, detail: "Not a cache this app recognises. Look inside before you remove it.", risk: .check)
    }

    private func readable(_ folder: String) -> String {
        let parts = folder.split(separator: ".")
        guard parts.count >= 3 else { return folder }
        let generic: Set<Substring> = ["app", "client", "desktop", "mac", "macos", "helper"]
        let name = generic.contains(parts.last!.lowercased()[...]) ? parts[parts.count - 2] : parts.last!
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    // MARK: Safety

    /// The only places anything can be removed from. Used when offering an item and again just before removing it.
    func category(of path: String, isDirectory: Bool, size: Int64) -> Category? {
        guard path.hasPrefix(home + "/"), !path.contains("/../"), !path.hasSuffix("/..") else { return nil }
        let relative = String(path.dropFirst(home.count + 1))
        let parts = relative.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard let name = parts.last, !name.isEmpty, name != "." else { return nil }

        if Self.developerFolders[relative] != nil { return isDirectory ? .developer : nil }
        if parts.count == 3, parts[0] == "Library", parts[1] == "Caches" {
            let isApple = name.lowercased().hasPrefix("com.apple.") || ["CloudKit", "GeoServices", "FamilyCircle", "PassKit"].contains(name)
            return isDirectory && !isApple ? .caches : nil
        }
        // Hidden folders and Library hold app data, not things to tidy.
        guard parts[0] != "Library", !parts.contains(where: { $0.hasPrefix(".") }) else { return nil }
        guard !parts.dropLast().contains(where: { Self.packageExtensions.contains(($0 as NSString).pathExtension.lowercased()) }) else { return nil }

        if parts.count == 2, parts[0] == "Downloads" { return .downloads }
        // Packages inside packages go with the project's own folder, never on their own.
        guard !parts.dropLast().contains("node_modules") else { return nil }
        if isDirectory { return name == "node_modules" && parts.count >= 2 ? .developer : nil }
        return size >= Self.largeFile ? .largeFiles : nil
    }

    /// What the user may pick by hand in Explore. Never offered or ticked for them, only one at a time, and always reviewed.
    func canPick(_ path: String) -> Bool {
        guard path.hasPrefix("/"), !path.split(separator: "/", omittingEmptySubsequences: false).dropFirst().contains(where: { ["", ".", ".."].contains($0) }) else { return false }
        // These two hold macOS's own files beside the apps' ones, and the Trash is where things go.
        for folder in ["Library/Caches", "Library/Logs", ".Trash"] where path == home + "/" + folder { return false }
        guard !path.hasPrefix(home + "/.Trash/") else { return false }
        return ownAdvice(for: path).risk != .notSafe && markReason(for: path) == nil
    }

    /// Makes an item out of something the user picked, or nil if it has to stay.
    func pick(_ node: Node) -> CleanupItem? {
        let path = node.path
        guard node.parent != nil, !node.unreadable, canPick(path) else { return nil }
        let advice = ownAdvice(for: path)
        var bundleID: String?
        if path.hasPrefix(home + "/Library/Caches/") {
            let folder = String(path.dropFirst(home.count + "/Library/Caches/".count).prefix { $0 != "/" })
            bundleID = (Self.knownCaches[folder] ?? unlistedCache(folder)).bundleID
        }
        return CleanupItem(path: path, name: node.name, category: nil, risk: advice.risk, detail: advice.reason, node: node, bundleID: bundleID)
    }

    /// Looks at the disk again. Returns why an item can't be removed, or nil if it can.
    func objection(to item: CleanupItem) -> String? {
        if let mark = markReason(for: item.path) { return mark }
        var info = stat()
        guard lstat(item.path, &info) == 0 else { return "It's no longer there." }
        let kind = info.st_mode & S_IFMT
        guard kind == S_IFDIR || kind == S_IFREG, info.st_ino == item.node.inode else { return "It changed since the scan. Scan again first." }

        // A symbolic link higher up could lead somewhere else entirely.
        let parent = (item.path as NSString).deletingLastPathComponent
        guard let real = realpath(parent, nil), let realHome = realpath(home, nil) else { return "Its folder can't be read." }
        defer { free(real); free(realHome) }
        let inHome = parent == home || parent.hasPrefix(home + "/")
        let expected = inHome ? String(cString: realHome) + parent.dropFirst(home.count) : parent
        guard String(cString: real) == expected else { return "Its folder is a link to somewhere else." }

        guard item.category != nil else { return canPick(item.path) ? nil : "It isn't safe to remove." }
        let size = kind == S_IFREG ? Int64(info.st_blocks) * 512 : item.size
        guard category(of: item.path, isDirectory: kind == S_IFDIR, size: size) == item.category else {
            return "It's outside the places this app cleans."
        }
        return nil
    }

    // MARK: Advice

    /// Why the user's own marks protect this path, or nil if they don't.
    func markReason(for path: String) -> String? {
        if markedNotSafe.contains(path) { return "You marked this as not safe." }
        if markedNotSafe.contains(where: { path.hasPrefix($0 + "/") }) { return "It's inside a folder you marked as not safe." }
        if markedNotSafe.contains(where: { $0.hasPrefix(path + "/") }) { return "Something inside is marked as not safe by you." }
        return nil
    }

    /// Says whether any file or folder is okay to delete, and why. Clean up never relies on it; in Explore, "not safe" blocks removal.
    /// When in doubt, the answer is the more careful one.
    func advice(for path: String) -> (risk: Risk, reason: String) {
        let own = ownAdvice(for: path)
        if own.risk != .notSafe, let mark = markReason(for: path) { return (.notSafe, mark) }
        return own
    }

    /// The app's view, before the user's marks.
    func ownAdvice(for path: String) -> (risk: Risk, reason: String) {
        if path.hasPrefix(home + "/") { return adviceInHome(String(path.dropFirst(home.count + 1)).split(separator: "/").map(String.init)) }
        let inside = disk == "/" ? path : String(path.dropFirst(disk.count))
        let parts = inside.split(separator: "/").map(String.init)
        if path == home || parts.isEmpty { return (.notSafe, "Everything of yours is in here.") }
        switch parts[0] {
        case "Applications":
            if parts.count == 1 || parts[1] == "Utilities" { return (.notSafe, "Your apps are in here. Look inside for ones you don't use.") }
            if parts[1...].contains(where: { $0.hasSuffix(".app") }), !parts.last!.hasSuffix(".app") { return (.notSafe, "Part of an app. Remove the whole app instead.") }
            if parts.count > 2, !parts.last!.hasSuffix(".app") { return (.check, "Installed with an app, which may stop working without it.") }
            return (.check, "Fine to remove if you don't use this app.")
        case "Users":
            if parts.count >= 3, parts[1] == "Shared" { return (.check, "Shared by apps or accounts on this Mac. Make sure nothing uses it.") }
            return (.notSafe, "Holds people's accounts and files.")
        case "Volumes":
            if parts.count > 2, parts[2].hasPrefix(".") || ["System", "Library", "Users", "Applications", "private", "usr", "bin", "sbin", "opt", "cores"].contains(parts[2]) {
                return (.notSafe, "Part of how this disk works, or a Mac kept on it.")
            }
            return parts.count <= 2 ? (.notSafe, "This is a whole disk.") : (.check, "Your own files. Make sure you don't need them.")
        case "private" where parts.count >= 3 && parts[1] == "tmp" && !parts[2].hasPrefix("com.apple.") && !parts[2].hasPrefix("."):
            return (.check, "Working files. An app that is open may still be using them.")
        case "opt" where parts.count >= 3:
            return (.notSafe, "Tools installed here depend on it. Uninstall them with the tool that added them.")
        default:
            return (.notSafe, "Your Mac or your apps need this to work.")
        }
    }

    private func adviceInHome(_ parts: [String]) -> (risk: Risk, reason: String) {
        // Part of something the cleanup list knows about.
        for length in 1...parts.count {
            if let known = Self.developerFolders[parts.prefix(length).joined(separator: "/")] { return (known.risk, known.detail) }
        }
        if let index = parts.firstIndex(of: "node_modules"), index > 0, !parts[0].hasPrefix("."), parts[0] != "Library" {
            return (.check, "Installed packages. The project needs its install command run again to get them back.")
        }
        if parts[0] == "Library" {
            if parts.count >= 2, parts[1] == "Logs" { return (.check, "Records apps keep of what they did. Only useful for solving problems.") }
            guard parts.count >= 2, parts[1] == "Caches" else { return (.notSafe, "Apps keep settings and data in here. Deleting it can lose your work.") }
            guard parts.count >= 3 else { return (.check, "Most of this is safe. Clean up shows which parts.") }
            guard category(of: ([home] + parts.prefix(3)).joined(separator: "/"), isDirectory: true, size: 0) == .caches else {
                return (.notSafe, "macOS looks after this one itself.")
            }
            let known = Self.knownCaches[parts[2]] ?? unlistedCache(parts[2])
            return (known.risk, known.detail)
        }
        if parts == [".Trash"] || parts[0] == ".Trash" { return (.safe, "Already in the Trash. Empty it to get the space back.") }
        if parts == [".npm"] || parts == [".cache"] { return (.check, "Mostly packages your tools can download again. Look inside first.") }
        if parts[0] == ".cache" { return (.check, "Made by a tool, which can usually make it again.") }
        if parts[0].hasPrefix(".") { return (.notSafe, "Settings and data for a tool you use.") }
        if parts.count == 1, ["Applications", "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public"].contains(parts[0]) {
            return (.notSafe, "One of your Mac's main folders. Look inside for things to remove.")
        }
        if parts.dropLast().contains(where: { Self.packageExtensions.contains(($0 as NSString).pathExtension.lowercased()) }) {
            return (.notSafe, "Part of a library or app. Removing pieces can break it.")
        }
        return (.check, "Your own files. Make sure you don't need them.")
    }

    // MARK: Dates

    private func isStale(_ seconds: Int) -> Bool {
        now.timeIntervalSince1970 - TimeInterval(seconds) >= Self.staleAfter
    }

    private func addedDate(_ path: String) -> Int {
        let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.addedToDirectoryDateKey])
        return Int(values?.addedToDirectoryDate?.timeIntervalSince1970 ?? 0)
    }

    private func age(_ seconds: Int) -> String {
        let days = Int(now.timeIntervalSince1970 - TimeInterval(seconds)) / 86_400
        switch days {
        case ..<1: return "today"
        case 1: return "yesterday"
        case ..<60: return "\(days) days ago"
        case ..<730: return "\(days / 30) months ago"
        default: return "\(days / 365) years ago"
        }
    }
}

struct CleanupOutcome {
    var removed: [CleanupItem] = []
    var failed: [(item: CleanupItem, reason: String)] = []
    var bytes: Int64 { removed.reduce(0) { $0 + $1.size } }
}

/// Moves items to the Trash, checking each one again first. Never deletes.
struct Cleaner {
    let rules: CleanupRules
    var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    func clean(_ items: [CleanupItem]) -> CleanupOutcome {
        var outcome = CleanupOutcome()
        for item in items {
            if let reason = rules.objection(to: item) {
                outcome.failed.append((item, reason))
                continue
            }
            do {
                try moveToTrash(URL(fileURLWithPath: item.path))
                outcome.removed.append(item)
            } catch {
                let blocked = (error as? CocoaError)?.code == .fileWriteNoPermission
                outcome.failed.append((item, blocked ? "macOS wouldn't let this app move it. Move it to the Trash in Finder, which can ask for your password." : error.localizedDescription))
            }
        }
        return outcome
    }
}
