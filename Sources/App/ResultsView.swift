import SwiftUI

/// The title, tabs and scan button above every screen that has results.
struct Header: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.place.name).font(.system(size: 20, weight: .bold)).fontWidth(.expanded).lineLimit(1)
                Text(summary).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 12)
            HStack(spacing: 2) {
                if model.place.isHome {
                    tab("Storage", .hardDrives, model.homeTab == .storage) { model.homeTab = .storage }
                    tab("Clean up", .broom, model.homeTab == .cleanup) { model.homeTab = .cleanup }
                } else {
                    tab("Explore", .chartDonut, model.tab == .explore) { model.tab = .explore }
                    tab("Clean up", .broom, model.tab == .cleanup) { model.tab = .cleanup }
                }
            }
            .padding(3)
            .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 10))
            if model.root != nil {
                Button { model.scan() } label: { IconView(icon: .arrowClockwise, size: 18).frame(width: 34, height: 34).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(Theme.muted).help("Scan again").accessibilityLabel("Scan again")
                    .disabled(model.isScanning)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 26)
        .padding(.bottom, 22)
    }

    private var summary: String {
        if model.place.isHome { return "Everything on \(model.disk.name)" }
        guard let root = model.root else { return "" }
        let hidden = root.hiddenCount
        let size = formatBytes(root.size)
        return hidden == 0 ? size : "\(size), plus \(hidden.formatted()) \(hidden == 1 ? "folder" : "folders") macOS kept hidden"
    }

    private func tab(_ name: String, _ icon: Icon, _ selected: Bool, _ select: @escaping () -> Void) -> some View {
        Button(action: select) {
            HStack(spacing: 7) {
                IconView(icon: icon, size: 16, filled: selected)
                Text(name).fontWeight(.medium)
            }
            .foregroundStyle(selected ? Theme.ink : Theme.muted)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(selected ? Theme.panel : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct CleanupView: View {
    @EnvironmentObject private var model: AppModel

    private var insideHome: Bool { (model.place.path + "/").hasPrefix(model.home + "/") }

    private var categories: [(category: Category, items: [CleanupItem], size: Int64)] {
        Category.allCases.compactMap { category in
            let items = model.items.filter { $0.category == category }
            return items.isEmpty ? nil : (category, items, items.reduce(0) { $0 + $1.size })
        }
        .sorted { $0.size > $1.size }
    }

    var body: some View {
        if model.items.isEmpty {
            VStack(spacing: 6) {
                IconView(icon: .broom, size: 36).foregroundStyle(Theme.muted).padding(.bottom, 8)
                Text("Nothing to clear here").font(.system(size: 17, weight: .semibold))
                Text(insideHome ? "No caches, developer leftovers, old downloads or very large files in \(model.place.name)." : "Cleanup only covers your home folder. Explore shows what takes up space here.")
                    .foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 28) {
                        ForEach(categories, id: \.category) { CategorySection(category: $0.category, items: $0.items, size: $0.size) }
                    }
                    .padding(.horizontal, 28)
                    .padding(.bottom, 28)
                }
                footer
            }
        }
    }

    private var footer: some View {
        HStack {
            if model.chosen.isEmpty {
                Text("Tick what you want to clear").foregroundStyle(Theme.muted)
            } else {
                Text(formatBytes(model.chosenSize)).font(.system(size: 17, weight: .bold)).monospacedDigit()
                Text("in \(model.chosen.count) \(model.chosen.count == 1 ? "item" : "items")").foregroundStyle(Theme.muted)
            }
            Spacer()
            Button { model.reviewing = true } label: { ButtonLabel("Review", .listChecks) }.buttonStyle(MainButton()).disabled(model.chosen.isEmpty)
        }
        .padding(.horizontal, 28)
        .frame(height: 64)
        .background(Theme.panel)
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
    }
}

private struct CategorySection: View {
    @EnvironmentObject private var model: AppModel
    let category: Category
    let items: [CleanupItem]
    let size: Int64
    @Local private var expanded = false
    private let short = 6

    var body: some View {
        let safe = model.safeItems(in: category)
        let ticked = safe.filter { model.chosen.contains($0.id) }.count
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                IconView(icon: .forCategory(category), size: 20, filled: true).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(category.title).font(.system(size: 16, weight: .semibold))
                    Text(category.summary).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(formatBytes(size)).font(.system(size: 16, weight: .semibold)).monospacedDigit()
                    if !safe.isEmpty {
                        Button(ticked == safe.count ? "Untick all safe" : "Tick all safe") { model.toggleSafe(in: category) }
                            .buttonStyle(.plain).foregroundStyle(Theme.accent).fontWeight(.medium)
                    }
                }
            }
            VStack(spacing: 0) {
                let shown = expanded ? items : Array(items.prefix(short))
                ForEach(shown) { item in
                    if item.id != shown.first?.id { Theme.line.frame(height: 1).padding(.leading, 86) }
                    ItemRow(item: item)
                }
                if items.count > short {
                    Theme.line.frame(height: 1)
                    Button { expanded.toggle() } label: {
                        Text(expanded ? "Show fewer" : "Show \(items.count - short) more")
                            .fontWeight(.medium).frame(maxWidth: .infinity).frame(height: 38).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(Theme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}

private struct ItemRow: View {
    @EnvironmentObject private var model: AppModel
    let item: CleanupItem
    @Local private var hovering = false

    var body: some View {
        let hold = model.holdReason(item)
        let risk = model.advice(for: item.node).risk
        let on = model.chosen.contains(item.id)
        HStack(spacing: 0) {
            Button { model.toggle(item) } label: {
                HStack(spacing: 14) {
                    TickBox(mark: on ? .on : .off).opacity(hold == nil ? 1 : 0.35)
                    IconView(icon: .forItem(item), size: 24).foregroundStyle(Theme.muted)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 12) {
                            Text(item.name).fontWeight(.medium).foregroundStyle(hold == nil ? Theme.ink : Theme.muted).lineLimit(1).truncationMode(.middle)
                            RiskLabel(risk: risk).fixedSize()
                        }
                        Text(hold ?? item.detail)
                            .foregroundStyle(Theme.muted).lineLimit(2).multilineTextAlignment(.leading)
                        Text(model.shortPath(item.path)).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(formatBytes(item.size)).fontWeight(.medium).monospacedDigit().frame(width: 82, alignment: .trailing)
                }
                .padding(.leading, 16)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.name), \(formatBytes(item.size)), \(risk.title)")
            .accessibilityAddTraits(on ? .isSelected : [])
            MarkButton(path: item.path).padding(.leading, 8)
            RevealButton(path: item.path).padding(.trailing, 6)
        }
        .background(hovering && hold == nil ? Theme.hover : .clear)
        .onHover { hovering = $0 }
    }
}

/// Lets the user mark something as not safe, or take the mark off again.
struct MarkButton: View {
    @EnvironmentObject private var model: AppModel
    let path: String
    var body: some View {
        let marked = model.marks.contains(path)
        let label = marked ? "Remove your Not safe mark" : "Mark as not safe"
        Button { model.toggleMark(path) } label: {
            IconView(icon: .prohibit, size: 17, filled: marked).frame(width: 36, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(marked ? Theme.danger : Theme.muted)
        .help(label)
        .accessibilityLabel(label)
        .opacity(marked || model.canMark(path) ? 1 : 0)
        .disabled(!marked && !model.canMark(path))
    }
}

struct TrashButton: View {
    @EnvironmentObject private var model: AppModel
    let node: Node
    var body: some View {
        let allowed = model.canPick(node)
        Button { model.review(node) } label: {
            IconView(icon: .trash, size: 17).frame(width: 36, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.muted)
        .help("Move to Trash")
        .accessibilityLabel("Move \(node.name) to Trash")
        .opacity(allowed ? 1 : 0)
        .disabled(!allowed)
    }
}

struct RevealButton: View {
    @EnvironmentObject private var model: AppModel
    let path: String
    var body: some View {
        Button { model.reveal(path) } label: {
            IconView(icon: .folderOpen, size: 17).frame(width: 36, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.muted)
        .help("Show in Finder")
        .accessibilityLabel("Show in Finder")
    }
}
