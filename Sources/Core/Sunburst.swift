import Foundation

/// One slice of the wheel. Angles are fractions of a full turn, clockwise from the top.
struct Slice {
    let node: Node?          // nil: everything too small to draw, together
    let ring: Int
    let start: Double
    let end: Double
    let colorIndex: Int
}

enum Sunburst {
    static let rings = 4
    static let smallest = 0.004

    static func slices(for root: Node) -> [Slice] {
        var slices: [Slice] = []
        add(root, ring: 0, start: 0, end: 1, color: nil, to: &slices)
        return slices
    }

    private static func add(_ node: Node, ring: Int, start: Double, end: Double, color: Int?, to slices: inout [Slice]) {
        guard ring < rings, node.size > 0 else { return }
        var angle = start
        for (index, child) in node.children.enumerated() {
            let sweep = (end - start) * Double(child.size) / Double(node.size)
            if sweep < smallest { break } // Children are sorted, so the rest are smaller.
            let slice = Slice(node: child, ring: ring, start: angle, end: angle + sweep, colorIndex: color ?? index)
            slices.append(slice)
            add(child, ring: ring + 1, start: angle, end: angle + sweep, color: slice.colorIndex, to: &slices)
            angle += sweep
        }
        if ring == 0, end - angle > 0.0005 {
            slices.append(Slice(node: nil, ring: 0, start: angle, end: end, colorIndex: -1))
        }
    }

    static func hit(_ slices: [Slice], ring: Int, turn: Double) -> Slice? {
        slices.first { $0.ring == ring && turn >= $0.start && turn < $0.end }
    }
}

func formatBytes(_ bytes: Int64) -> String {
    bytes <= 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}
