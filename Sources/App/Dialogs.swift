import SwiftUI

struct Dialog<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
            content
                .padding(24)
                .frame(width: 480)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line) }
        }
        .foregroundStyle(Theme.ink)
        .font(.system(size: 13))
        .accessibilityAddTraits(.isModal)
    }
}

private struct DialogList: View {
    struct Row: Identifiable { let id: String, icon: Icon, name: String, note: String?, value: String }
    let rows: [Row]
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(rows) { row in
                    HStack(alignment: .top, spacing: 10) {
                        IconView(icon: row.icon, size: 16).foregroundStyle(Theme.muted)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.name).lineLimit(1).truncationMode(.middle)
                            if let note = row.note { Text(note).foregroundStyle(Theme.caution).fixedSize(horizontal: false, vertical: true) }
                        }
                        Spacer(minLength: 8)
                        Text(row.value).foregroundStyle(Theme.muted).monospacedDigit()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
            }
            .padding(.vertical, 4)
        }
        .frame(maxHeight: 260)
        .fixedSize(horizontal: false, vertical: rows.count <= 5)
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct ReviewView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let items = model.reviewItems
        let hold = model.picked.flatMap(model.holdReason)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Move \(formatBytes(items.reduce(0) { $0 + $1.size })) to the Trash?").font(.system(size: 20, weight: .bold))
                Text("You can put anything back until you empty the Trash.").foregroundStyle(Theme.muted)
            }
            DialogList(rows: items.map {
                .init(id: $0.id, icon: .forItem($0), name: $0.name, note: hold ?? ($0.risk == .check ? "Check first. \($0.detail)" : nil), value: formatBytes($0.size))
            })
            HStack(spacing: 10) {
                Spacer()
                Button { model.endReview() } label: { ButtonLabel("Cancel", .x) }.buttonStyle(MainButton(prominent: false)).keyboardShortcut(.cancelAction)
                Button { model.clean() } label: { ButtonLabel(model.cleaning ? "Moving…" : "Move to Trash", .trash) }.buttonStyle(MainButton()).disabled(hold != nil)
            }
            .disabled(model.cleaning)
        }
    }
}

struct OutcomeView: View {
    @EnvironmentObject private var model: AppModel
    let outcome: CleanupOutcome

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(outcome.removed.isEmpty ? "Nothing was moved" : "\(formatBytes(outcome.bytes)) is in the Trash").font(.system(size: 20, weight: .bold))
                if !outcome.removed.isEmpty { Text("Empty the Trash to get the space back.").foregroundStyle(Theme.muted) }
            }
            if !outcome.failed.isEmpty {
                Text(outcome.failed.count == 1 ? "1 item wasn't moved" : "\(outcome.failed.count) items weren't moved").fontWeight(.semibold)
                DialogList(rows: outcome.failed.map { .init(id: $0.item.id, icon: .forItem($0.item), name: $0.item.name, note: $0.reason, value: formatBytes($0.item.size)) })
            }
            HStack(spacing: 10) {
                Spacer()
                Button { model.outcome = nil } label: { ButtonLabel("Done", .check) }.buttonStyle(MainButton(prominent: outcome.removed.isEmpty)).keyboardShortcut(.cancelAction)
                if !outcome.removed.isEmpty { Button { model.openTrash() } label: { ButtonLabel("Open Trash", .trash) }.buttonStyle(MainButton()) }
            }
        }
    }
}
