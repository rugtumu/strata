import Foundation

/// A list row. Separate files that share a name and size (three saved copies of a web page, say)
/// become one expandable row, because as individual rows they read as the same file listed twice.
struct RowGroup: Identifiable {
    var nodes: [Node]
    var first: Node { nodes[0] }
    var id: ObjectIdentifier { first.id }

    /// Largest first, at most `limit` rows.
    static func build(_ nodes: [Node], limit: Int) -> [RowGroup] {
        var rows: [RowGroup] = [], sameSize: [String: Int] = [:], size: Int64 = -1
        for n in nodes.sorted(by: { $0.size > $1.size }) {
            if n.size != size {
                if rows.count >= limit { break }
                size = n.size
                sameSize = [:]
            }
            // Folders stay separate: a folder and its only subfolder can match, and summing them double-counts.
            if !n.isDirectory, let i = sameSize[n.name] {
                rows[i].nodes.append(n)
            } else if rows.count < limit {
                if !n.isDirectory { sameSize[n.name] = rows.count }
                rows.append(RowGroup(nodes: [n]))
            }
        }
        return rows
    }
}

enum PathLabel {
    private static func folders(_ n: Node, under base: Node) -> [String] {
        Array(n.url.deletingLastPathComponent().pathComponents.dropFirst(base.url.pathComponents.count))
    }

    /// The folder holding `n`, relative to `base`; empty when that is `base` itself.
    static func relative(_ n: Node, to base: Node) -> String { folders(n, under: base).joined(separator: "/") }

    /// Only the part of each path that differs, so truncation can't make two rows look identical.
    static func distinct(_ nodes: [Node], base: Node) -> [String] {
        let all = nodes.map { folders($0, under: base) }
        let shortest = all.map(\.count).min() ?? 0
        var head = 0, tail = 0
        while head < shortest, all.allSatisfy({ $0[head] == all[0][head] }) { head += 1 }
        while tail < shortest - head, all.allSatisfy({ $0[$0.count - 1 - tail] == all[0][all[0].count - 1 - tail] }) { tail += 1 }
        return all.map { p in
            let mid = p[head..<(p.count - tail)].joined(separator: "/")
            return (head > 0 ? "…/" : "") + mid + (tail > 0 ? "/…" : "")
        }
    }
}
