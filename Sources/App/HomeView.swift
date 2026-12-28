import SwiftUI

/// The whole Mac: how full it is and what fills it. Always has something to show.
struct HomeView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let parts = model.summary?.fitted(toUsed: model.used) ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(formatBytes(model.used)).font(.system(size: 40, weight: .bold)).fontWidth(.expanded).monospacedDigit()
                    Text("used of \(formatBytes(model.capacity))").font(.system(size: 17)).foregroundStyle(Theme.muted)
                    Spacer(minLength: 12)
                    Text("\(formatBytes(model.capacity - model.used)) free").font(.system(size: 17, weight: .semibold)).monospacedDigit()
                }
                .lineLimit(1)
                StorageBar(parts: parts, used: model.used, capacity: model.capacity).frame(height: 30).padding(.top, 14)
                status.padding(.top, 14)
                if !parts.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(parts, id: \.kind) { part in
                            if part.kind != parts.first?.kind { Theme.line.frame(height: 1).padding(.leading, 56) }
                            GroupRow(kind: part.kind, size: part.size, group: model.groups.first { $0.kind == part.kind })
                        }
                    }
                    .background(Theme.panel)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .padding(.top, 20)
                }
                if !model.hasFullAccess { AccessNote().padding(.top, 28) }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 28)
        }
    }

    @ViewBuilder private var status: some View {
        if model.isScanning(model.disk) {
            HStack(spacing: 12) {
                Text("Measuring your Mac. \(model.progress.files.formatted()) files so far.").foregroundStyle(Theme.muted).monospacedDigit()
                Spacer()
                Button { model.cancelScan() } label: { ButtonLabel("Stop", .stop) }.buttonStyle(MainButton(prominent: false))
            }
        } else if model.groups.isEmpty {
            HStack(spacing: 12) {
                if let date = model.summary?.date {
                    Text("From your scan \(date.formatted(.relative(presentation: .named))). Scan again to look inside.").foregroundStyle(Theme.muted)
                } else {
                    Text("Scan your Mac to see what makes this up.").foregroundStyle(Theme.muted)
                }
                Spacer()
                Button { model.scan() } label: { ButtonLabel("Scan", .magnifyingGlass) }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
            }
        }
    }
}

private struct StorageBar: View {
    let parts: [(kind: StorageKind, size: Int64)]
    let used: Int64
    let capacity: Int64

    var body: some View {
        GeometryReader { geometry in
            // Measured sizes can slightly exceed what's in use, because copies may share space on disk.
            let total = max(capacity, parts.reduce(0) { $0 + $1.size }, 1)
            let scale = geometry.size.width / CGFloat(total)
            HStack(spacing: 0) {
                if parts.isEmpty { Theme.muted.frame(width: CGFloat(used) * scale) }
                ForEach(parts, id: \.kind) { part in
                    let width = CGFloat(part.size) * scale
                    Theme.kind(part.kind).frame(width: max(0, width - (width > 4 ? 1.5 : 0))).frame(width: width, alignment: .leading)
                        .help("\(part.kind.title), \(formatBytes(part.size))")
                }
                Spacer(minLength: 0)
            }
        }
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(formatBytes(used)) used of \(formatBytes(capacity))")
    }
}

private struct GroupRow: View {
    @EnvironmentObject private var model: AppModel
    let kind: StorageKind
    let size: Int64
    let group: StorageGroup?
    @Local private var expanded = false
    @Local private var hovering = false

    var body: some View {
        let inside = group?.biggest ?? []
        VStack(spacing: 0) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 14) {
                    IconView(icon: .forKind(kind), size: 24, filled: true).foregroundStyle(Theme.kind(kind))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title).fontWeight(.medium)
                        Text(kind.summary).foregroundStyle(Theme.muted).multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(formatBytes(size)).fontWeight(.semibold).monospacedDigit()
                    IconView(icon: expanded ? .caretDown : .caretRight, size: 14).foregroundStyle(Theme.muted).opacity(inside.isEmpty ? 0 : 1)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .background(hovering && !inside.isEmpty ? Theme.hover : .clear)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(!inside.isEmpty)
            .onHover { hovering = $0 }
            if expanded {
                ForEach(inside, id: \.path) { FolderRow(node: $0) }
                Color.clear.frame(height: 6)
            }
        }
    }
}

private struct FolderRow: View {
    @EnvironmentObject private var model: AppModel
    let node: Node
    @Local private var hovering = false

    var body: some View {
        HStack(spacing: 0) {
        Button { model.explore(node) } label: {
            HStack(spacing: 10) {
                IconView(icon: .forFile(node), size: 18).foregroundStyle(Theme.muted)
                Text(node.name).lineLimit(1).layoutPriority(1)
                Text(model.shortPath(node.path)).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 16)
                RiskLabel(risk: model.advice(for: node).risk).frame(width: 96, alignment: .leading)
                Text(formatBytes(node.size)).foregroundStyle(Theme.muted).monospacedDigit().frame(width: 76, alignment: .trailing)
                IconView(icon: .chartDonut, size: 14).foregroundStyle(Theme.muted)
            }
            .padding(.leading, 56)
            .frame(height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(model.advice(for: node).reason)
        MarkButton(path: node.path).frame(height: 32).padding(.leading, 6).padding(.trailing, 8)
        }
        .background(hovering ? Theme.hover : .clear)
        .onHover { hovering = $0 }
    }
}

struct AccessNote: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("macOS is hiding some folders").fontWeight(.semibold)
            Text("To measure everything, turn on Clean Storage under Full Disk Access, then reopen the app. You can also scan without it.")
                .foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            Button { model.openPrivacySettings() } label: { ButtonLabel("Open System Settings", .arrowSquareOut) }.buttonStyle(MainButton(prominent: false))
        }
    }
}
