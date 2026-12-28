import SwiftUI

struct ExploreView: View {
    @EnvironmentObject private var model: AppModel
    @Local private var hovered: Node?

    var body: some View {
        if let focus = model.focus, let root = model.root {
            GeometryReader { geometry in
                let size = geometry.size
                let wheel = Wheel(focus: focus, hovered: hovered, hover: { hovered = $0 }, open: open)
                Group {
                    if size.width < 760 && size.height > 600 {
                        // Tall window: the wheel on top, the list across the full width.
                        VStack(alignment: .leading, spacing: 20) {
                            HStack(spacing: 28) {
                                wheel.frame(width: size.height * 0.46, height: size.height * 0.46)
                                about(focus, root).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            list(focus, roomy: true)
                        }
                    } else {
                        let side = max(360, size.width * 0.42)
                        HStack(alignment: .top, spacing: 28) {
                            wheel.frame(maxWidth: .infinity, maxHeight: .infinity)
                            VStack(alignment: .leading, spacing: 14) {
                                about(focus, root)
                                list(focus, roomy: side > 420)
                            }
                            .frame(width: side)
                        }
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .top)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
        }
    }

    private func open(_ node: Node) {
        guard node.isDirectory, !node.children.isEmpty || node.smallFilesSize > 0 else { return }
        hovered = nil
        model.focus = node
    }

    private func about(_ focus: Node, _ root: Node) -> some View {
        let advice = model.advice(for: focus)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                if focus !== root, let parent = focus.parent {
                    Button { open(parent) } label: { IconView(icon: .caretLeft, size: 16).frame(width: 28, height: 28).contentShape(Rectangle()) }
                        .buttonStyle(.plain).foregroundStyle(Theme.muted).help("Back").accessibilityLabel("Back")
                }
                Text(model.title(of: focus)).font(.system(size: 17, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                MarkButton(path: focus.path)
                RevealButton(path: focus.path).padding(.trailing, -6)
            }
            .frame(height: 28)
            RiskLabel(risk: advice.risk)
            Text(advice.reason).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            if model.canPick(focus) {
                Button { model.review(focus) } label: { ButtonLabel("Move to Trash", .trash) }.buttonStyle(MainButton(prominent: false)).padding(.top, 4)
            }
        }
    }

    private func list(_ focus: Node, roomy: Bool) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                let shown = Array(focus.children.prefix(200).enumerated().filter { $0.element.size > 0 || $0.element.unreadable })
                ForEach(shown, id: \.element.name) { index, child in
                    row(child, color: Theme.slice(index), roomy: roomy)
                }
                let rest = focus.size - shown.reduce(0) { $0 + $1.element.size }
                if rest > 0 {
                    HStack(spacing: 12) {
                        IconView(icon: .files, size: 20, filled: true).foregroundStyle(Theme.muted)
                        Text("Smaller files")
                        Spacer()
                        Text(formatBytes(rest)).foregroundStyle(Theme.muted).monospacedDigit().fixedSize().padding(.trailing, 104)
                    }
                    .padding(.leading, 14)
                    .frame(height: 42)
                }
            }
            .background(Theme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func row(_ node: Node, color: Color, roomy: Bool) -> some View {
        let advice = model.advice(for: node)
        return HStack(spacing: 0) {
            Button { open(node) } label: {
                HStack(spacing: 12) {
                    IconView(icon: .forFile(node), size: 20, filled: true).foregroundStyle(color)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 12) {
                            Text(node.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                            if roomy { RiskLabel(risk: advice.risk).fixedSize() }
                        }
                        if roomy { Text(advice.reason).foregroundStyle(Theme.muted).lineLimit(1) } else { RiskLabel(risk: advice.risk) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(node.unreadable ? "Hidden" : formatBytes(node.size)).foregroundStyle(Theme.muted).monospacedDigit()
                    IconView(icon: .caretRight, size: 12).foregroundStyle(Theme.muted).opacity(node.isDirectory && node.size > 0 ? 1 : 0)
                }
                .padding(.leading, 14)
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(advice.reason)
            MarkButton(path: node.path).padding(.leading, 4)
            TrashButton(node: node).padding(.trailing, 4)
        }
        .background(node === hovered ? Theme.hover : .clear)
        .onHover { hovered = $0 ? node : nil }
    }
}

private struct Wheel: View {
    @EnvironmentObject private var model: AppModel
    let focus: Node
    let hovered: Node?
    let hover: (Node?) -> Void
    let open: (Node) -> Void

    private struct Shape {
        let center: CGPoint, hole: CGFloat, ring: CGFloat
        init(_ size: CGSize) {
            let radius = max(40, min(size.width, size.height) / 2 - 4)
            center = CGPoint(x: size.width / 2, y: size.height / 2)
            hole = radius * 0.36
            ring = (radius - hole) / CGFloat(Sunburst.rings)
        }
    }

    var body: some View {
        let slices = Sunburst.slices(for: focus)
        GeometryReader { geometry in
            let shape = Shape(geometry.size)
            Canvas { context, _ in
                for slice in slices {
                    let path = outline(slice, shape)
                    let faded = hovered != nil && slice.node !== hovered
                    let strength = (1 - Double(slice.ring) * 0.19) * (faded ? 0.45 : 1)
                    context.fill(path, with: .color(Theme.slice(slice.colorIndex).opacity(strength)))
                    context.stroke(path, with: .color(Theme.background), lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let point) = phase { hover(node(at: point, slices, shape)) } else { hover(nil) }
            }
            .onTapGesture(coordinateSpace: .local) { point in
                if hypot(point.x - shape.center.x, point.y - shape.center.y) < shape.hole {
                    if focus !== model.root, let parent = focus.parent { open(parent) }
                } else if let node = node(at: point, slices, shape) {
                    open(node)
                }
            }
            .overlay {
                let named = hovered ?? focus
                VStack(spacing: 3) {
                    Text(model.title(of: named)).fontWeight(.medium).lineLimit(model.title(of: named).contains(" ") ? 2 : 1).minimumScaleFactor(0.75).truncationMode(.middle).multilineTextAlignment(.center)
                    Text(formatBytes(named.size)).font(.system(size: min(22, shape.hole * 0.26), weight: .bold)).fontWidth(.expanded).monospacedDigit().lineLimit(1).fixedSize()
                }
                .frame(width: shape.hole * 1.55)
                .allowsHitTesting(false)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Wheel of what is in \(model.title(of: focus)). The list beside it has the same items.")
        }
    }

    private func outline(_ slice: Slice, _ shape: Shape) -> Path {
        let inner = shape.hole + CGFloat(slice.ring) * shape.ring
        let start = Angle(degrees: slice.start * 360 - 90), end = Angle(degrees: slice.end * 360 - 90)
        var path = Path()
        path.addArc(center: shape.center, radius: inner + shape.ring, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: shape.center, radius: inner, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }

    private func node(at point: CGPoint, _ slices: [Slice], _ shape: Shape) -> Node? {
        let x = point.x - shape.center.x, y = point.y - shape.center.y
        let distance = hypot(x, y)
        guard distance >= shape.hole else { return nil }
        let turn = (atan2(y, x) / (2 * .pi) + 1.25).truncatingRemainder(dividingBy: 1)
        return Sunburst.hit(slices, ring: Int((distance - shape.hole) / shape.ring), turn: turn)?.node
    }
}
