import SwiftUI

/// The app is always dark.
enum Theme {
    static let background = color(0x11181D)
    static let sidebar = color(0x0C1216)
    static let panel = color(0x1A242B)
    static let hover = color(0x222E37)
    static let line = color(0x2D3A44)
    static let ink = color(0xE8EEF1)
    static let muted = color(0x9DAEB9)
    static let accent = color(0xFF8259)
    static let onAccent = color(0x2A0E05)
    static let safe = color(0x73D2A6)
    static let danger = color(0xFF8A8A)
    static let alert = color(0xF2453D)
    static let caution = color(0xEFB756)

    static func kind(_ kind: StorageKind) -> Color {
        kind == .system ? color(0x6E7F8B) : slice(StorageKind.allCases.firstIndex(of: kind)!)
    }

    private static let wheel: [Color] = [
        color(0xF07A50), color(0x5BA3C6), color(0xE5B04C), color(0x7FB382),
        color(0xBF82B1), color(0x66BDB5), color(0xDB8089), color(0x8C9DD6),
        color(0xC9D36A), color(0xE39A6B), color(0x8FD0E8),
    ]
    static func slice(_ index: Int) -> Color { index < 0 ? line : wheel[index % wheel.count] }

    private static func color(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// Stands in for SwiftUI's @State, which can't be compiled without the full Xcode.
@propertyWrapper
struct Local<Value>: DynamicProperty {
    private final class Box: ObservableObject {
        @Published var value: Value
        init(_ value: Value) { self.value = value }
    }
    @StateObject private var box: Box
    init(wrappedValue: Value) { _box = StateObject(wrappedValue: Box(wrappedValue)) }
    var wrappedValue: Value {
        get { box.value }
        nonmutating set { box.value = newValue }
    }
}

struct IconView: View {
    let icon: Icon
    var size: CGFloat = 16
    var filled = false
    var body: some View {
        Text(icon.rawValue)
            .font(.custom(filled ? "Phosphor-Fill" : "Phosphor", fixedSize: size))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct RiskLabel: View {
    let risk: Risk
    var body: some View {
        HStack(spacing: 5) {
            IconView(icon: risk == .safe ? .shieldCheck : risk == .check ? .warning : .prohibit, size: 15)
            Text(risk.title).fontWeight(.medium).lineLimit(1)
        }
        .foregroundStyle(risk == .safe ? Theme.safe : risk == .check ? Theme.caution : Theme.danger)
    }
}

struct ButtonLabel: View {
    let icon: Icon
    let text: String
    init(_ text: String, _ icon: Icon) { self.text = text; self.icon = icon }
    var body: some View { HStack(spacing: 7) { IconView(icon: icon, size: 16); Text(text) } }
}

struct MainButton: ButtonStyle {
    var prominent = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(prominent ? Theme.onAccent : Theme.ink)
            .padding(.horizontal, 16)
            .frame(height: 34)
            .background(prominent ? Theme.accent : Theme.panel, in: RoundedRectangle(cornerRadius: 8))
            .overlay { if !prominent { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line) } }
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
            .contentShape(Rectangle())
    }
}

struct TickBox: View {
    enum Mark { case off, some, on }
    let mark: Mark
    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(mark == .off ? Color.clear : Theme.accent)
            .overlay { if mark == .off { RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.muted, lineWidth: 1.5) } }
            .overlay { if mark != .off { IconView(icon: mark == .on ? .check : .minus, size: 12).foregroundStyle(Theme.onAccent) } }
            .frame(width: 18, height: 18)
    }
}
