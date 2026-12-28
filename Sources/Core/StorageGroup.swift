import Foundation

/// The parts of the disk shown on Home. Everything measured belongs to exactly one.
enum StorageKind: String, CaseIterable, Codable {
    case applications, documents, media, appData, caches, developer, otherHome, otherAccounts, temporary, trash, macOS, system

    var title: String {
        switch self {
        case .applications: "Applications"
        case .documents: "Documents, Desktop and Downloads"
        case .media: "Pictures, Movies and Music"
        case .appData: "App data"
        case .caches: "App caches"
        case .developer: "Developer files"
        case .otherHome: "Other folders in your home"
        case .otherAccounts: "Shared and other accounts"
        case .temporary: "Temporary files"
        case .trash: "Trash"
        case .macOS: "macOS"
        case .system: "System data"
        }
    }

    var summary: String {
        switch self {
        case .applications: "The apps themselves, without what they save."
        case .documents: "Your everyday folders."
        case .media: "Photos, videos and songs kept on this Mac."
        case .appData: "What your apps save: settings, projects, messages and downloads."
        case .caches: "Copies apps keep to open things faster."
        case .developer: "Coding tools, packages and simulators, including hidden folders."
        case .otherHome: "Folders you made next to Documents and Desktop."
        case .otherAccounts: "Files shared between accounts, or kept by other people on this Mac."
        case .temporary: "Working files from apps and tools. macOS clears old ones over time."
        case .trash: "Empty the Trash to get this back."
        case .macOS: "The system and the files it shares with every app."
        case .system: "Memory files, updates, snapshots and folders macOS keeps hidden."
        }
    }
}

struct StorageGroup {
    let kind: StorageKind
    fileprivate(set) var size: Int64 = 0
    fileprivate(set) var parts: [Node] = []

    /// The biggest folders to look into. A group with one folder shows what's inside it.
    var biggest: [Node] {
        let nodes = parts.count == 1 ? parts[0].children : parts
        return Array(nodes.filter { $0.size > 0 }.sorted { $0.size > $1.size }.prefix(6))
    }

    static func groups(disk: Node, home: String) -> [StorageGroup] {
        var groups: [StorageKind: StorageGroup] = [:]
        let root = disk.path == "/" ? "" : disk.path
        // Folders that belong to several groups are opened up; anything else is counted whole.
        let opened: Set<String> = [root + "/Users", root + "/Library", root + "/private", root + "/private/var", root + "/usr",
                                   home, home + "/Library"]

        func add(_ size: Int64, _ kind: StorageKind, _ node: Node?) {
            var group = groups[kind] ?? StorageGroup(kind: kind)
            group.size += size
            if let node { group.parts.append(node) }
            groups[kind] = group
        }
        func open(_ node: Node, _ path: String) {
            if node.smallFilesSize > 0 { add(node.smallFilesSize, kind(of: path, root: root, home: home), nil) }
            for child in node.children {
                let full = path + "/" + child.name
                if opened.contains(full) { open(child, full) } else { add(child.size, kind(of: full, root: root, home: home), child) }
            }
        }
        open(disk, root)
        return groups.values.filter { $0.size > 0 }.sorted { $0.size > $1.size }
    }

    private static func kind(of path: String, root: String, home: String) -> StorageKind {
        if path == home || path.hasPrefix(home + "/") {
            switch String(path.dropFirst(home.count + 1)) {
            case "Applications": return .applications
            case "Documents", "Desktop", "Downloads": return .documents
            case "Pictures", "Movies", "Music": return .media
            case ".Trash": return .trash
            case "Library/Caches": return .caches
            case "Library/Developer", "Library/Android", "Library/pnpm", "go", "dev": return .developer
            case let inside where inside == "Library" || inside.hasPrefix("Library/"): return .appData
            case let inside where inside.hasPrefix("."): return .developer
            default: return .otherHome
            }
        }
        switch path.dropFirst(root.count) {
        case "/Applications": return .applications
        case "/opt", "/usr/local", "/Library/Developer": return .developer
        case "/private/tmp", "/private/var/folders", "/private/var/tmp": return .temporary
        case let inside where inside.hasPrefix("/Users"): return .otherAccounts
        default: return .macOS
        }
    }
}

/// What Home shows: sizes that add up to the space in use.
struct StorageSummary: Codable {
    var date: Date
    var sizes: [StorageKind: Int64]

    /// Fits measured sizes to what macOS says is in use now. The gap is what can't be measured.
    func fitted(toUsed used: Int64) -> [(kind: StorageKind, size: Int64)] {
        var sizes = sizes
        let measured = sizes.values.reduce(0, +)
        if measured > used, let trash = sizes[.trash] {
            sizes[.trash] = max(0, trash - (measured - used)) // Most likely emptied since the scan.
        }
        sizes[.system] = max(0, used - sizes.values.reduce(0, +))
        return sizes.filter { $0.value > 0 }.map { ($0.key, $0.value) }.sorted { $0.1 == $1.1 ? $0.0.rawValue < $1.0.rawValue : $0.1 > $1.1 }
    }
}
