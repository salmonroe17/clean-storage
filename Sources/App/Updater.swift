import AppKit
import SwiftUI

@MainActor
final class Updater: ObservableObject {
    enum Phase { case resting, checking, installing, failed(String) }

    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    /// The newest release, only when it's newer than this copy.
    @Published private(set) var available: Release?
    @Published private(set) var phase = Phase.resting
    @Published var showing = false

    private let feed: URL
    private let downloads: String
    private var timer: Timer?

    init() {
        // Lets updating be tried with a made-up release: a folder holding latest.json and the zip.
        let testFolder = ProcessInfo.processInfo.environment["CLEAN_STORAGE_RELEASE"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        feed = testFolder?.appendingPathComponent("latest.json") ?? URL(string: Release.feed)!
        downloads = testFolder?.absoluteString ?? Release.downloads
        checkQuietly()
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkQuietly() } }
    }

    private func newest() async throws -> Release? {
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
        guard (response as? HTTPURLResponse)?.statusCode ?? 200 == 200, let release = Release(json: data, downloads: downloads) else {
            throw UpdateProblem("GitHub didn't give a usable answer. Try again later.")
        }
        return release.isNewer(than: version) ? release : nil
    }

    /// Without an answer, whatever was known before still stands.
    private func checkQuietly() {
        Task { if let found = try? await newest(), !isInstalling { available = found } }
    }

    private var isInstalling: Bool { if case .installing = phase { true } else { false } }

    /// The button: offers the update that was found, or looks for one now.
    func open() {
        showing = true
        phase = .resting
        if available == nil { check() }
    }

    func check() {
        phase = .checking
        Task {
            do {
                available = try await newest()
                phase = .resting
            } catch { phase = .failed(error.localizedDescription) }
        }
    }

    func install() {
        guard let release = available, !isInstalling else { return }
        phase = .installing
        let app = Bundle.main.bundleURL
        Task {
            do {
                let (zip, response) = try await URLSession.shared.download(from: release.download)
                defer { try? FileManager.default.removeItem(at: zip) }
                guard (response as? HTTPURLResponse)?.statusCode ?? 200 == 200 else { throw UpdateProblem("The download didn't work. Try again later.") }
                try await Task.detached { try UpdateInstaller().install(zip, release, over: app) }.value
                try reopen(app)
            } catch { phase = .failed(error.localizedDescription) }
        }
    }

    /// Opens the new copy once this one has quit.
    private func reopen(_ app: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open \"$2\"", "sh", String(getpid()), app.path]
        try process.run()
        NSApplication.shared.terminate(nil)
    }

    func openPage() {
        NSWorkspace.shared.open(URL(string: Release.page)!)
        showing = false
    }
}

struct UpdateButton: View {
    @EnvironmentObject private var updater: Updater
    @Local private var hovering = false

    var body: some View {
        let label = updater.available.map { "Update to version \($0.version)" } ?? "Check for updates"
        Button { updater.open() } label: {
            IconView(icon: .arrowCircleUp, size: 18)
                .foregroundStyle(hovering ? Theme.ink : Theme.muted)
                .overlay(alignment: .topTrailing) {
                    if updater.available != nil { Circle().fill(Theme.alert).frame(width: 8, height: 8).offset(x: 2, y: -2) }
                }
                .frame(width: 30, height: 30)
                .background(hovering ? Theme.background : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

struct UpdateView: View {
    @EnvironmentObject private var updater: Updater

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 20, weight: .bold))
                Text(detail).foregroundStyle(Theme.muted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Spacer()
                switch updater.phase {
                case .checking:
                    close("Cancel", .x)
                case .installing:
                    close("Cancel", .x).disabled(true)
                    Button {} label: { ButtonLabel("Updating…", .arrowCircleUp) }.buttonStyle(MainButton()).disabled(true)
                case .failed:
                    close("Close", .x)
                    Button { updater.openPage() } label: { ButtonLabel("Open download page", .arrowSquareOut) }.buttonStyle(MainButton())
                case .resting where updater.available != nil:
                    close("Not now", .x)
                    Button { updater.install() } label: { ButtonLabel("Update", .arrowCircleUp) }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
                case .resting:
                    close("Done", .check)
                }
            }
        }
    }

    private var title: String {
        switch updater.phase {
        case .checking: "Checking for updates…"
        case .installing: "Updating Clean Storage…"
        case .failed: updater.available == nil ? "Couldn't check for updates" : "Couldn't update"
        case .resting: updater.available.map { "Update to version \($0.version)?" } ?? "You have the newest version"
        }
    }

    private var detail: String {
        switch updater.phase {
        case .failed(let reason): reason
        case .resting where updater.available == nil, .checking: "This is version \(updater.version)."
        default: "You have version \(updater.version). The app closes and opens again, and the old version goes to the Trash. macOS may ask you to allow access again."
        }
    }

    private func close(_ text: String, _ icon: Icon) -> some View {
        Button { updater.showing = false } label: { ButtonLabel(text, icon) }
            .buttonStyle(MainButton(prominent: false)).keyboardShortcut(.cancelAction)
    }
}
