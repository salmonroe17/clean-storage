import CryptoKit
import Foundation

struct UpdateProblem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// A published version of the app, as GitHub describes it.
struct Release: Equatable {
    static let page = "https://github.com/salmonroe17/clean-storage/releases/latest"
    static let feed = "https://api.github.com/repos/salmonroe17/clean-storage/releases/latest"
    static let downloads = "https://github.com/salmonroe17/clean-storage/releases/download/"

    let version: String
    let download: URL
    /// What the download has to match, as 64 hex digits.
    let sha256: String

    /// Nil unless the release holds the app's zip, from this project, with a fingerprint to check it against.
    init?(json: Data, downloads: String = Release.downloads) {
        struct Reply: Decodable {
            struct Asset: Decodable { let name: String, browser_download_url: String, digest: String? }
            let tag_name: String, assets: [Asset]
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: json),
              let asset = reply.assets.first(where: { $0.name == "Clean-Storage-Mac.zip" }),
              asset.browser_download_url.hasPrefix(downloads), !asset.browser_download_url.contains(".."), let url = URL(string: asset.browser_download_url),
              let digest = asset.digest, digest.hasPrefix("sha256:"), digest.count == 71 else { return nil }
        version = reply.tag_name.hasPrefix("v") ? String(reply.tag_name.dropFirst()) : reply.tag_name
        guard Self.numbers(version) != nil else { return nil }
        download = url
        sha256 = digest.dropFirst(7).lowercased()
    }

    func isNewer(than current: String) -> Bool {
        guard var new = Self.numbers(version), var old = Self.numbers(current) else { return false }
        while new.count < old.count { new.append(0) }
        while old.count < new.count { old.append(0) }
        return old.lexicographicallyPrecedes(new)
    }

    private static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return parts.contains(nil) ? nil : parts.compactMap { $0 }
    }
}

/// Swaps the app for a downloaded release. The old copy goes to the Trash, and comes back if the new one can't take its place.
struct UpdateInstaller {
    var moveToTrash: (URL) throws -> URL? = { url in
        var result: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &result)
        return result as URL?
    }

    func install(_ zip: URL, _ release: Release, over app: URL) throws {
        let files = FileManager.default
        guard let old = Self.info(app) else { throw UpdateProblem("The app couldn't find itself.") }
        // macOS runs an app from a hidden read-only place until it's moved out of where it was downloaded.
        guard !app.path.contains("/AppTranslocation/"), files.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw UpdateProblem("Move Clean Storage to your Applications folder first, then try again.")
        }
        guard SHA256.hash(data: try Data(contentsOf: zip)).map({ String(format: "%02x", $0) }).joined() == release.sha256 else {
            throw UpdateProblem("The download was damaged, so it wasn't used.")
        }

        // On the same disk as the app, so the swap itself is instant.
        let work = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: work) }
        try Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path])
        let new = work.appendingPathComponent("Clean Storage.app")
        guard let info = Self.info(new), info.id == old.id, info.version == release.version else {
            throw UpdateProblem("The download isn't the version it should be, so it wasn't used.")
        }
        try Self.run("/usr/bin/codesign", ["--verify", "--strict", "--deep", new.path])

        let trashed = try moveToTrash(app)
        do {
            try files.moveItem(at: new, to: app)
        } catch {
            if let trashed { try? files.moveItem(at: trashed, to: app) }
            throw error
        }
    }

    /// Read from the file each time, since Bundle remembers what an app used to be.
    private static func info(_ app: URL) -> (id: String, version: String)? {
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let id = plist["CFBundleIdentifier"] as? String, let version = plist["CFBundleShortVersionString"] as? String else { return nil }
        return (id, version)
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateProblem("The download couldn't be opened, so it wasn't used.") }
    }
}
