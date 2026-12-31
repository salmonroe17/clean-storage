import SwiftUI

@main
struct CleanStorageApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var updater = Updater()

    var body: some Scene {
        Window("Clean Storage", id: "main") {
            RootView()
                .environmentObject(model)
                .environmentObject(updater)
                .frame(minWidth: 880, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 760)
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updater: Updater

    var body: some View {
        HStack(spacing: 0) {
            Sidebar().frame(width: 208)
            VStack(spacing: 0) {
                if model.place.isHome || model.root != nil { Header() }
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Theme.background)
        }
        .foregroundStyle(Theme.ink)
        .font(.system(size: 13))
        .disabled(model.reviewing || model.outcome != nil || updater.showing)
        .overlay {
            if model.reviewing { Dialog { ReviewView() } }
            if let outcome = model.outcome { Dialog { OutcomeView(outcome: outcome) } }
            if updater.showing { Dialog { UpdateView() } }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder private var content: some View {
        if model.place.isHome && model.homeTab == .storage {
            HomeView()
        } else if model.root != nil {
            if model.place.isHome || model.tab == .cleanup { CleanupView() } else { ExploreView() }
        } else if model.isScanning(model.place) {
            ScanningView()
        } else {
            ReadyView()
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                SidebarRow(place: model.homePlace)
                heading("Disks")
                ForEach([model.disk] + model.otherDisks, id: \.self) { SidebarRow(place: $0) }
                heading("Folders")
                ForEach(model.folders, id: \.self) { SidebarRow(place: $0) }
                if let chosen = model.chosenFolder { SidebarRow(place: chosen) }
                Button { model.chooseFolder() } label: { SidebarLabel(icon: .folderPlus, name: "Choose folder…", selected: false) }
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 16)
        }
        .padding(.top, 48)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .topTrailing) { UpdateButton().padding(.top, 1).padding(.trailing, 10) }
        .background(Theme.sidebar)
        .disabled(model.cleaning)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
            .padding(.leading, 10).padding(.top, 14).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SidebarRow: View {
    @EnvironmentObject private var model: AppModel
    let place: Place
    var body: some View {
        let selected = model.place == place
        Button { model.select(place) } label: { SidebarLabel(icon: place.icon, name: place.name, selected: selected) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct SidebarLabel: View {
    let icon: Icon
    let name: String
    let selected: Bool
    @Local private var hovering = false
    var body: some View {
        HStack(spacing: 10) {
            IconView(icon: icon, size: 18, filled: selected).foregroundStyle(selected ? Theme.accent : Theme.muted)
            Text(name).fontWeight(selected ? .semibold : .regular).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(selected ? Theme.panel : hovering ? Theme.background : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

struct ReadyView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            IconView(icon: model.place.isHome ? .broom : model.place.icon, size: 56).foregroundStyle(Theme.accent)
            Text(model.place.isHome ? "Clean up" : model.place.name).font(.system(size: 34, weight: .bold)).fontWidth(.expanded).lineLimit(1).padding(.top, 18)
            Text(model.shortPath(model.place.path)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle).padding(.top, 4)
            Text(model.scansWholeDisk(for: model.place)
                 ? "One scan measures your whole Mac. After that, every folder opens straight away. Nothing is removed until you choose it."
                 : "Scan it to see what takes up space.")
                .font(.system(size: 15)).lineSpacing(3).padding(.top, 20)
                .fixedSize(horizontal: false, vertical: true)
            Button { model.scan() } label: { ButtonLabel("Scan", .magnifyingGlass) }
                .buttonStyle(MainButton()).keyboardShortcut(.defaultAction).padding(.top, 24)
            if !model.hasFullAccess {
                Theme.line.frame(height: 1).padding(.vertical, 28)
                AccessNote()
            }
        }
        .frame(width: 400, alignment: .leading)
    }
}

struct ScanningView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(formatBytes(model.progress.bytes)).font(.system(size: 44, weight: .bold)).fontWidth(.expanded).monospacedDigit()
            Text("\(model.progress.files.formatted()) files measured").font(.system(size: 15)).monospacedDigit().padding(.top, 6)
            Text(model.shortPath(model.progress.path)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 20)
            Button { model.cancelScan() } label: { ButtonLabel("Stop", .stop) }
                .buttonStyle(MainButton(prominent: false)).keyboardShortcut(.cancelAction).padding(.top, 24)
        }
        .frame(width: 460, alignment: .leading)
    }
}
