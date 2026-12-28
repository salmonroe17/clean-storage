import AppKit
import Combine

struct Place: Hashable {
    let name: String
    let path: String
    let icon: Icon
    var isHome = false
}

@MainActor
final class AppModel: ObservableObject {
    enum HomeTab { case storage, cleanup }
    enum Tab { case explore, cleanup }

    let home: String
    let homePlace: Place
    let disk: Place
    let folders: [Place]
    @Published var otherDisks: [Place] = []
    @Published var chosenFolder: Place?
    @Published var place: Place
    @Published var homeTab = HomeTab.storage
    @Published var tab = Tab.explore

    /// Space on the Mac's own disk, as macOS reports it now.
    @Published var capacity: Int64 = 0
    @Published var used: Int64 = 0
    /// Kept between launches so Home always has something to show.
    @Published var summary: StorageSummary?
    @Published var groups: [StorageGroup] = []

    @Published var progress: (files: Int, bytes: Int64, path: String) = (0, 0, "")
    @Published private var scanTarget: String?
    @Published private var scans: [String: Scan] = [:]
    /// What the current place shows. Nil until something covering it has been scanned.
    @Published private(set) var root: Node?
    @Published var items: [CleanupItem] = []
    @Published var focus: Node?

    @Published var chosen = Set<String>()
    @Published var reviewing = false
    @Published var cleaning = false
    @Published var outcome: CleanupOutcome?
    @Published var hasFullAccess = false
    /// Paths the user marked as not safe, kept between launches.
    @Published private(set) var marks = Set<String>()
    @Published var openApps = Set<String>()
    private var openAppPaths: [(path: String, name: String)] = []
    /// The one thing being reviewed from Explore. Nil when reviewing what is ticked in Clean up.
    @Published private(set) var picked: CleanupItem?

    private var rules: CleanupRules
    private struct Scan { let tree: Node; var items: [CleanupItem] }
    private var scanner: Scanner?
    private var timer: Timer?
    private var watchers = Set<AnyCancellable>()
    private let isTestDisk: Bool

    init() {
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        // Lets the app be tried on a made-up disk, whose home is Users/me and has its own .Trash.
        let testDisk = ProcessInfo.processInfo.environment["CLEAN_STORAGE_DISK"]
        isTestDisk = testDisk != nil
        let home = testDisk.map { $0 + "/Users/me" } ?? NSHomeDirectory()
        let volume = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeNameKey]).volumeName
        self.home = home
        let marks = Set(UserDefaults.standard.stringArray(forKey: Self.marksKey) ?? [])
        self.marks = marks
        rules = CleanupRules(home: home, disk: testDisk ?? "/", installedApps: Self.installedApps(), markedNotSafe: marks)
        disk = Place(name: volume ?? "This Mac", path: testDisk ?? "/", icon: .hardDrive)
        homePlace = Place(name: "Home", path: disk.path, icon: .house, isHome: true)
        folders = [
            Place(name: (home as NSString).lastPathComponent, path: home, icon: .user),
            Place(name: "Applications", path: (testDisk ?? "") + "/Applications", icon: .squaresFour),
            Place(name: "Desktop", path: home + "/Desktop", icon: .desktop),
            Place(name: "Documents", path: home + "/Documents", icon: .fileText),
            Place(name: "Downloads", path: home + "/Downloads", icon: .downloadSimple),
            Place(name: "Pictures", path: home + "/Pictures", icon: .image),
            Place(name: "Movies", path: home + "/Movies", icon: .filmStrip),
            Place(name: "Music", path: home + "/Music", icon: .musicNotes),
        ]
        place = homePlace
        summary = UserDefaults.standard.data(forKey: Self.summaryKey).flatMap { try? JSONDecoder().decode(StorageSummary.self, from: $0) }
        refreshSurroundings()
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            workspace.publisher(for: name).sink { [weak self] _ in self?.refreshSurroundings() }.store(in: &watchers)
        }
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.refreshSurroundings() }.store(in: &watchers)
        // Without full access a scan makes macOS ask questions, so then it waits for the Scan button.
        if hasFullAccess && !isTestDisk { scan() }
    }

    private func refreshSurroundings() {
        openApps = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        openAppPaths = NSWorkspace.shared.runningApplications.compactMap { app in app.bundleURL.map { ($0.path, app.localizedName ?? $0.lastPathComponent) } }
        hasFullAccess = isTestDisk || (try? FileManager.default.contentsOfDirectory(atPath: home + "/.Trash")) != nil
            && FileManager.default.isReadableFile(atPath: home + "/Library/Application Support/com.apple.TCC/TCC.db")
        for item in items where holdReason(item) != nil { chosen.remove(item.id) }

        if let space = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]) {
            capacity = Int64(space.volumeTotalCapacity ?? 0)
            used = capacity - Int64(space.volumeAvailableCapacity ?? 0)
        }
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeNameKey], options: .skipHiddenVolumes) ?? []
        otherDisks = volumes.filter { $0.path.hasPrefix("/Volumes/") }.map {
            Place(name: (try? $0.resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? $0.lastPathComponent, path: $0.path, icon: .usb)
        }
        for path in scans.keys where path.hasPrefix("/Volumes/") && !FileManager.default.fileExists(atPath: path) { scans[path] = nil }
    }

    // MARK: Places

    func select(_ place: Place) {
        guard !cleaning, place != self.place else { return }
        self.place = place
        tab = .explore
        chosen = []
        show()
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url, let real = realpath(url.path, nil) else { return }
        defer { free(real) }
        let path = String(cString: real)
        if let known = ([disk] + otherDisks + folders).first(where: { $0.path == path }) { return select(known) }
        let folder = Place(name: FileManager.default.displayName(atPath: path), path: path, icon: .folder)
        chosenFolder = folder
        select(folder)
    }

    /// Opens a folder from Home in the disk's wheel.
    func explore(_ node: Node) {
        select(disk)
        focus = node.isDirectory && !node.children.isEmpty ? node : node.parent
    }

    func title(of node: Node) -> String { node === root ? place.name : node.path == disk.path ? disk.name : node.name }

    /// The scan that covers a place: the whole disk where possible, otherwise its own.
    private func scanPath(for place: Place) -> String {
        if place.path.hasPrefix("/Volumes/") { return place.path }
        if let whole = scans[disk.path], whole.tree.descendant(at: place.path) == nil { return place.path }
        return disk.path
    }

    func scansWholeDisk(for place: Place) -> Bool { scanPath(for: place) == disk.path }
    var isScanning: Bool { scanTarget != nil }
    func isScanning(_ place: Place) -> Bool { scanTarget != nil && scanTarget == scanPath(for: place) }

    /// Points the window at the current place's part of whichever scan covers it.
    private func show() {
        let scan = scans[scanPath(for: place)]
        root = scan?.tree.descendant(at: place.path)
        focus = root
        let prefix = place.path == "/" ? "/" : place.path + "/"
        items = root == nil ? [] : (scan?.items ?? []).filter { $0.path.hasPrefix(prefix) }
    }

    func advice(for node: Node) -> (risk: Risk, reason: String) { rules.advice(for: node.path) }

    // MARK: Scanning

    func scan() {
        let target = scanPath(for: place)
        scanner?.cancel()
        timer?.invalidate()
        scans[target] = nil
        if target == disk.path { groups = [] }
        chosen = []
        show()

        // Without full access, opening these makes macOS ask about every app one by one.
        let library = home + "/Library/"
        let skipped = hasFullAccess ? [] : Set([library + "Containers", library + "Group Containers", library + "Daemon Containers",
                                               home + "/Pictures/Photos Library.photoslibrary", home + "/.Trash"])
        let scanner = Scanner(path: target, skipped: skipped)
        self.scanner = scanner
        scanTarget = target
        progress = (0, 0, target)
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.progress = scanner.progress }
        }
        rules.installedApps = Self.installedApps()
        let rules = rules
        Task.detached(priority: .userInitiated) {
            guard let result = scanner.run() else { return }
            let items = rules.items(in: result.root)
            await self.finish(scanner, target, result.root, items)
        }
    }

    func cancelScan() {
        scanner?.cancel()
        endScan()
    }

    private func endScan() {
        timer?.invalidate()
        scanner = nil
        scanTarget = nil
    }

    private func finish(_ scanner: Scanner, _ target: String, _ tree: Node, _ items: [CleanupItem]) {
        guard scanner === self.scanner else { return }
        endScan()
        scans[target] = Scan(tree: tree, items: items)
        refreshSurroundings()
        if target == disk.path { summarize(tree) }
        show()
    }

    private static let summaryKey = "lastScan"

    private func summarize(_ tree: Node) {
        groups = StorageGroup.groups(disk: tree, home: home)
        let summary = StorageSummary(date: Date(), sizes: Dictionary(uniqueKeysWithValues: groups.map { ($0.kind, $0.size) }))
        self.summary = summary
        UserDefaults.standard.set(try? JSONEncoder().encode(summary), forKey: Self.summaryKey)
    }

    nonisolated private static func installedApps() -> [String: String] {
        var apps: [String: String] = [:]
        for folder in ["/Applications", "/Applications/Utilities", NSHomeDirectory() + "/Applications"] {
            for file in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where file.hasSuffix(".app") {
                if let id = Bundle(path: folder + "/" + file)?.bundleIdentifier { apps[id] = String(file.dropLast(4)) }
            }
        }
        return apps
    }

    // MARK: Cleaning

    var chosenItems: [CleanupItem] { items.filter { chosen.contains($0.id) } }
    var chosenSize: Int64 { chosenItems.reduce(0) { $0 + $1.size } }

    /// Why an item can't be ticked right now, or nil if it can.
    func holdReason(_ item: CleanupItem) -> String? {
        if let mark = rules.markReason(for: item.path) { return mark }
        if let open = openAppPaths.first(where: { $0.path == item.path || $0.path.hasPrefix(item.path + "/") }) { return "\(open.name) is open. Quit it to clear this." }
        guard let id = item.bundleID, openApps.contains(id) else { return nil }
        return "\(item.category == nil ? rules.installedApps[id] ?? "The app that uses this" : item.name) is open. Quit it to clear this."
    }

    private static let marksKey = "markedNotSafe"

    /// Marks only add caution, so there's nothing to mark where the app already says not safe.
    func canMark(_ path: String) -> Bool { rules.ownAdvice(for: path).risk != .notSafe }

    func toggleMark(_ path: String) {
        if marks.remove(path) == nil { marks.insert(path) }
        rules.markedNotSafe = marks
        UserDefaults.standard.set(marks.sorted(), forKey: Self.marksKey)
        for item in items where holdReason(item) != nil { chosen.remove(item.id) }
    }

    func toggle(_ item: CleanupItem) {
        guard holdReason(item) == nil else { return }
        if chosen.remove(item.id) == nil { chosen.insert(item.id) }
    }

    /// A section's tick covers only what is safe. Everything else is ticked one at a time.
    func safeItems(in category: Category) -> [CleanupItem] {
        items.filter { $0.category == category && $0.risk == .safe && holdReason($0) == nil }
    }

    func toggleSafe(in category: Category) {
        let ids = safeItems(in: category).map(\.id)
        if ids.allSatisfy(chosen.contains) { chosen.subtract(ids) } else { chosen.formUnion(ids) }
    }

    var reviewItems: [CleanupItem] { picked.map { [$0] } ?? chosenItems }

    func canPick(_ node: Node) -> Bool { node !== root && rules.pick(node) != nil }

    /// Opens the review dialog for one thing in Explore.
    func review(_ node: Node) {
        guard let item = rules.pick(node) else { return }
        refreshSurroundings()
        picked = item
        reviewing = true
    }

    func endReview() {
        reviewing = false
        picked = nil
    }

    func clean() {
        refreshSurroundings()
        let targets = reviewItems.filter { holdReason($0) == nil }
        guard !cleaning else { return }
        guard !targets.isEmpty else { if picked == nil { reviewing = false }; return }
        cleaning = true
        var cleaner = Cleaner(rules: rules)
        if isTestDisk {
            let trash = home + "/.Trash"
            cleaner.moveToTrash = { try FileManager.default.moveItem(atPath: $0.path, toPath: trash + "/" + UUID().uuidString + "-" + $0.lastPathComponent) }
        }
        Task.detached(priority: .userInitiated) { [cleaner] in
            let outcome = cleaner.clean(targets)
            await self.finishCleaning(outcome)
        }
    }

    private func finishCleaning(_ outcome: CleanupOutcome) {
        let removed = Set(outcome.removed.map(\.id))
        let path = scanPath(for: place)
        var stay = focus
        for item in outcome.removed {
            // If the folder on screen went, show the one that held it.
            var above = stay
            while let node = above, node !== item.node { above = node.parent }
            if above != nil { stay = item.node.parent }
            item.node.detach()
        }
        scans[path]?.items.removeAll { item in removed.contains { item.path == $0 || item.path.hasPrefix($0 + "/") } }
        if path == disk.path, let tree = scans[path]?.tree {
            tree.descendant(at: home + "/.Trash")?.grow(by: outcome.bytes)
            summarize(tree)
        }
        chosen.subtract(removed)
        show()
        if tab == .explore, !place.isHome, let stay { focus = stay }
        cleaning = false
        endReview()
        self.outcome = outcome
    }

    // MARK: Elsewhere on the Mac

    func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func openTrash() {
        NSWorkspace.shared.open(URL(fileURLWithPath: home + "/.Trash"))
        outcome = nil
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }

    func shortPath(_ path: String) -> String {
        path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}
