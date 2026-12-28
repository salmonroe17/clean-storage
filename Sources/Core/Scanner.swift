import Darwin
import Foundation

/// A folder, or a file big enough to be worth showing on its own.
final class Node {
    let name: String
    let isDirectory: Bool
    let inode: UInt64
    private(set) weak var parent: Node?
    fileprivate(set) var size: Int64
    /// Files under `Scanner.minimumFileSize`, counted together.
    fileprivate(set) var smallFilesSize: Int64 = 0
    /// Newest change anywhere inside, leaving out node_modules (reinstalling isn't working on a project).
    fileprivate(set) var newest: Int
    fileprivate(set) var children: [Node] = []
    fileprivate(set) var unreadable = false
    fileprivate(set) var hasPackageJSON = false
    /// Folders in here, this one included, that macOS wouldn't open.
    fileprivate(set) var hiddenCount = 0

    init(name: String, isDirectory: Bool, parent: Node?, size: Int64 = 0, modified: Int = 0, inode: UInt64 = 0) {
        self.name = name
        self.isDirectory = isDirectory
        self.parent = parent
        self.size = size
        self.newest = modified
        self.inode = inode
    }

    var path: String {
        guard let parent else { return name }
        let base = parent.path
        return base == "/" ? "/" + name : base + "/" + name
    }

    func child(_ name: String) -> Node? { children.first { $0.name == name } }

    /// Finds a folder by its full path, for a tree whose top holds it.
    func descendant(at target: String) -> Node? {
        let base = path
        if target == base { return self }
        let prefix = base == "/" ? "/" : base + "/"
        guard target.hasPrefix(prefix) else { return nil }
        return target.dropFirst(prefix.count).split(separator: "/").reduce(self as Node?) { $0?.child(String($1)) }
    }

    /// Counts something that was moved in here since the scan.
    func grow(by bytes: Int64) {
        smallFilesSize += bytes
        var node: Node? = self
        while let current = node {
            current.size += bytes
            node = current.parent
            node?.children.sort { $0.size > $1.size }
        }
    }

    /// Takes a cleaned item out and shrinks every folder above it.
    func detach() {
        guard let parent else { return }
        parent.children.removeAll { $0 === self }
        var above: Node? = parent
        while let node = above {
            node.size -= size
            above = node.parent
            above?.children.sort { $0.size > $1.size }
        }
        self.parent = nil
    }

    fileprivate func rollUp() {
        guard isDirectory else { return }
        size = smallFilesSize
        hiddenCount = unreadable ? 1 : 0
        for child in children {
            child.rollUp()
            size += child.size
            hiddenCount += child.hiddenCount
            if child.name != "node_modules" { newest = max(newest, child.newest) }
        }
        children.sort { $0.size > $1.size }
    }
}

struct ScanResult {
    let root: Node
    let fileCount: Int
}

/// Measures a folder by reading directories in bulk on several threads.
final class Scanner: @unchecked Sendable {
    static let minimumFileSize: Int64 = 1_000_000

    private let rootPath: String
    private let skipped: Set<String>
    private let lock = NSCondition()
    private var waiting: [(node: Node, path: String)] = []
    private var busy = 0
    private var cancelled = false
    private var files = 0
    private var bytes: Int64 = 0
    private var currentPath = ""
    private var seenHardLinks = Set<HardLink>()

    private struct HardLink: Hashable { let device: Int32; let inode: UInt64 }

    /// `skipped` folders are counted as unreadable and never opened.
    init(path: String, skipped: Set<String> = []) {
        rootPath = path
        self.skipped = skipped
    }

    var progress: (files: Int, bytes: Int64, path: String) {
        lock.withLock { (files, bytes, currentPath) }
    }

    func cancel() {
        lock.withLock { cancelled = true; lock.broadcast() }
    }

    /// Blocks until finished. Returns nil when cancelled.
    func run() -> ScanResult? {
        let root = Node(name: rootPath, isDirectory: true, parent: nil)
        waiting = [(root, rootPath)]
        let group = DispatchGroup()
        for _ in 0..<min(8, max(2, ProcessInfo.processInfo.activeProcessorCount - 2)) {
            group.enter()
            let thread = Thread { self.work(); group.leave() }
            thread.qualityOfService = .userInitiated
            thread.start()
        }
        group.wait()
        guard !cancelled else { return nil }

        // Folder trees can be deep, so total them on a thread with a roomy stack.
        let done = DispatchSemaphore(value: 0)
        let totals = Thread { root.rollUp(); done.signal() }
        totals.stackSize = 64 << 20
        totals.qualityOfService = .userInitiated
        totals.start()
        done.wait()
        return ScanResult(root: root, fileCount: files)
    }

    private func work() {
        // Looking at a cloud folder must never download what's in it:
        // type 3 = materialize dataless files, scope 1 = this thread, 1 = off.
        _ = setiopolicy_np(3, 1, 1)
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: 256 << 10, alignment: 16)
        defer { buffer.deallocate() }

        while true {
            lock.lock()
            while waiting.isEmpty && busy > 0 && !cancelled { lock.wait() }
            guard !cancelled, let job = waiting.popLast() else {
                lock.broadcast()
                lock.unlock()
                return
            }
            busy += 1
            currentPath = job.path
            lock.unlock()

            let found = skipped.contains(job.path) ? nil : read(job.node, path: job.path, buffer: buffer)

            lock.lock()
            if let found {
                files += found.files
                bytes += found.bytes
                waiting.append(contentsOf: found.folders)
            } else {
                job.node.unreadable = true
            }
            busy -= 1
            lock.broadcast()
            lock.unlock()
        }
    }

    private struct Contents {
        var folders: [(node: Node, path: String)] = []
        var files = 0
        var bytes: Int64 = 0
    }

    private func read(_ node: Node, path: String, buffer: UnsafeMutableRawPointer) -> Contents? {
        let descriptor = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }

        var request = attrlist()
        request.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        request.commonattr = Bit.returned | Bit.error | Bit.name | Bit.device | Bit.type | Bit.modified | Bit.fileID
        request.dirattr = Bit.mountStatus
        request.fileattr = Bit.linkCount | Bit.allocated

        var contents = Contents()
        while true {
            let count = getattrlistbulk(descriptor, &request, buffer, 256 << 10, 0)
            if count < 0 { return contents.files == 0 && contents.folders.isEmpty ? nil : contents }
            if count == 0 { return contents }
            var entry = UnsafeRawPointer(buffer)
            for _ in 0..<count {
                add(entry, to: node, path: path, contents: &contents)
                entry += Int(entry.loadUnaligned(as: UInt32.self))
            }
        }
    }

    /// Attribute bits from <sys/attr.h>. Values come back in this order, each present only if returned.
    private enum Bit {
        static let returned: UInt32 = 0x8000_0000
        static let error: UInt32 = 0x2000_0000
        static let name: UInt32 = 0x1
        static let device: UInt32 = 0x2
        static let type: UInt32 = 0x8
        static let modified: UInt32 = 0x400
        static let fileID: UInt32 = 0x0200_0000
        static let mountStatus: UInt32 = 0x4
        static let linkCount: UInt32 = 0x1
        static let allocated: UInt32 = 0x4
    }

    private func add(_ entry: UnsafeRawPointer, to node: Node, path: String, contents: inout Contents) {
        var cursor = entry + 4
        func take<T: BitwiseCopyable>(_ type: T.Type) -> T {
            defer { cursor += MemoryLayout<T>.size }
            return cursor.loadUnaligned(as: type)
        }
        let returned = take(attribute_set_t.self)
        if returned.commonattr & Bit.error != 0, take(UInt32.self) != 0 { return }
        guard returned.commonattr & Bit.name != 0 else { return }
        let nameStart = cursor
        let reference = take(attrreference_t.self)
        let name = String(cString: (nameStart + Int(reference.attr_dataoffset)).assumingMemoryBound(to: CChar.self))
        let device = returned.commonattr & Bit.device != 0 ? take(Int32.self) : 0
        let type = returned.commonattr & Bit.type != 0 ? take(UInt32.self) : 0
        var modified = 0
        if returned.commonattr & Bit.modified != 0 {
            modified = take(Int.self)
            _ = take(Int.self)
        }
        let inode = returned.commonattr & Bit.fileID != 0 ? take(UInt64.self) : 0

        if type == 2 { // VDIR
            // Another disk mounted here isn't part of this folder's size.
            if returned.dirattr & Bit.mountStatus != 0, take(UInt32.self) & 1 != 0 { return }
            let full = path == "/" ? "/" + name : path + "/" + name
            if path == "/" && (name == "Volumes" || name == "dev") { return }
            // The same files already appear through /Users, /Applications and so on.
            if full == "/System/Volumes" { return }
            let folder = Node(name: name, isDirectory: true, parent: node, modified: modified, inode: inode)
            node.children.append(folder)
            contents.folders.append((folder, full))
            return
        }

        contents.files += 1
        if name != ".DS_Store" { node.newest = max(node.newest, modified) }
        if name == "package.json" { node.hasPackageJSON = true }
        guard type == 1 else { return } // VREG
        let links = returned.fileattr & Bit.linkCount != 0 ? take(UInt32.self) : 1
        let size = returned.fileattr & Bit.allocated != 0 ? take(Int64.self) : 0
        if links > 1 {
            let isNew = lock.withLock { seenHardLinks.insert(HardLink(device: device, inode: inode)).inserted }
            if !isNew { return }
        }
        contents.bytes += size
        if size >= Self.minimumFileSize {
            node.children.append(Node(name: name, isDirectory: false, parent: node, size: size, modified: modified, inode: inode))
        } else {
            node.smallFilesSize += size
        }
    }
}
