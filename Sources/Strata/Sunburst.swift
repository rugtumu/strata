import SwiftUI

enum Palette {
    static let hues: [Double] = [0.60, 0.53, 0.10, 0.45, 0.66, 0.07, 0.50, 0.58, 0.13, 0.40]

    static func color(for node: Node, in current: Node?) -> Color {
        guard let cur = current else { return .accentColor }
        // Hue comes from the branch (child of `current`) the node sits under; depth darkens it.
        var n = node, depth = 0
        while let p = n.parent, p !== cur { n = p; depth += 1 }
        let idx = cur.children.firstIndex { $0 === n } ?? 0
        if !node.isDirectory && depth == 0 && node.parent === cur {
            return Color(hue: hues[idx % hues.count], saturation: 0.22, brightness: 0.80)
        }
        return Color(hue: hues[idx % hues.count], saturation: 0.48 - Double(depth) * 0.07, brightness: 0.88 - Double(depth) * 0.09)
    }
}

private struct Segment {
    let node: Node
    let ring: Int
    let start: Double   // radians, 0 = 12 o'clock, clockwise
    let end: Double
}

struct SunburstView: View {
    @EnvironmentObject var model: AppModel
    let center: Node
    private let rings = 4

    private func layout() -> [Segment] {
        var out: [Segment] = []
        func place(_ n: Node, ring: Int, start: Double, span: Double) {
            guard ring < rings, n.size > 0 else { return }
            var a = start
            for c in n.children {
                let s = span * Double(c.size) / Double(n.size)
                if s < 0.004 { break } // children are sorted by size; the rest are slivers
                out.append(Segment(node: c, ring: ring, start: a, end: a + s))
                if c.isDirectory { place(c, ring: ring + 1, start: a, span: s) }
                a += s
            }
        }
        place(center, ring: 0, start: 0, span: .pi * 2)
        return out
    }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let mid = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let hole = side * 0.19
            let ringW = (side / 2 - hole - 4) / CGFloat(rings)
            let segs = layout()
            let hoveredSet = Set((model.hovered?.ancestry ?? []).map(\.id))

            ZStack {
                Canvas { ctx, _ in
                    for s in segs {
                        let r0 = hole + CGFloat(s.ring) * ringW + 1.5
                        let r1 = r0 + ringW - 1.5
                        var p = Path()
                        let gap = min(0.004, (s.end - s.start) * 0.15)
                        p.addArc(center: mid, radius: r1, startAngle: .radians(s.start + gap - .pi / 2), endAngle: .radians(s.end - gap - .pi / 2), clockwise: false)
                        p.addArc(center: mid, radius: r0, startAngle: .radians(s.end - gap - .pi / 2), endAngle: .radians(s.start + gap - .pi / 2), clockwise: true)
                        p.closeSubpath()
                        let dim = model.hovered != nil && !hoveredSet.contains(s.node.id)
                        ctx.fill(p, with: .color(Palette.color(for: s.node, in: center).opacity(dim ? 0.28 : 1)))
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let pt): model.hovered = hit(pt, mid: mid, hole: hole, ringW: ringW, segs: segs)
                    case .ended: model.hovered = nil
                    }
                }
                .onTapGesture { loc in
                    if let n = hit(loc, mid: mid, hole: hole, ringW: ringW, segs: segs) {
                        model.open(n.isDirectory ? n : (n.parent ?? n))
                    } else if hypot(loc.x - mid.x, loc.y - mid.y) < hole {
                        model.goUp()
                    }
                }

                CenterLabel(node: model.hovered ?? center, isRoot: model.hovered == nil, canGoUp: center.parent != nil)
                    .frame(width: hole * 1.8)
                    .allowsHitTesting(false)
            }
            .animation(.smooth(duration: 0.25), value: model.hovered)
        }
    }

    private func hit(_ pt: CGPoint, mid: CGPoint, hole: CGFloat, ringW: CGFloat, segs: [Segment]) -> Node? {
        let dx = pt.x - mid.x, dy = pt.y - mid.y
        let r = hypot(dx, dy)
        guard r >= hole else { return nil }
        let ring = Int((r - hole) / ringW)
        var a = atan2(dy, dx) + .pi / 2
        if a < 0 { a += .pi * 2 }
        return segs.first { $0.ring == ring && a >= $0.start && a < $0.end }?.node
    }
}

private struct CenterLabel: View {
    let node: Node
    let isRoot: Bool
    let canGoUp: Bool

    var body: some View {
        VStack(spacing: 4) {
            Text(Fmt.bytes(node.size))
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(node.name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if isRoot && canGoUp {
                Label(L("Yukarı", "Up"), systemImage: "arrow.up")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }
        }
    }
}
