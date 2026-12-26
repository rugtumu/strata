import Foundation

/// Builds the right-hand list for a folder. On a whole disk this visits millions of nodes, so it
/// runs off the main thread and can be cancelled when the user types on or switches tabs.
final class Listing: @unchecked Sendable {
    /// Held while the tree is read here, and by whoever changes the tree.
    static let treeLock = NSLock()

    private let lock = NSLock()
    private var _cancelled = false
    private var cancelled: Bool { lock.withLock { _cancelled } }
    func cancel() { lock.withLock { _cancelled = true } }

    /// nil when cancelled.
    func rows(in root: Node, mode: ListMode, query: String) -> [RowGroup]? {
        Self.treeLock.withLock {
            let needle = NameMatch(query)
            func matches(_ n: Node) -> Bool { needle.matches(n.name) }
            var found: [Node] = [], stack = [root]
            while let dir = stack.popLast() {
                if cancelled { return nil }
                for c in dir.children {
                    switch mode {
                    case .folders: found.append(c)
                    case .largest: if !c.isDirectory && !c.isSymlink { found.append(c) }
                    case .hidden:
                        if c.isHidden && matches(c) { found.append(c); continue } // don't list contents twice
                    case .duplicates: break
                    }
                    if c.isDirectory { stack.append(c) }
                }
            }
            if !query.isEmpty && mode != .hidden {
                // Comparing names is the slow part, so spread it over the cores.
                let all = found, chunk = 20_000, chunks = (all.count + chunk - 1) / chunk
                var hits = [[Node]](repeating: [], count: chunks)
                hits.withUnsafeMutableBufferPointer { slots in
                    nonisolated(unsafe) let slots = slots
                    DispatchQueue.concurrentPerform(iterations: chunks) { i in
                        if self.cancelled { return }
                        slots[i] = all[(i * chunk)..<min((i + 1) * chunk, all.count)].filter(matches)
                    }
                }
                found = hits.flatMap { $0 }
            }
            if cancelled { return nil }
            return RowGroup.build(found, limit: 300)
        }
    }
}

/// Case-insensitive "contains" for file names. Foundation's localized version took seconds over two
/// million names, and outside a Turkish locale it doesn't match İ/i or I/ı.
struct NameMatch {
    private let needle: [UInt8]
    init(_ query: String) { needle = Array(Self.fold(query).utf8) }

    func matches(_ name: String) -> Bool {
        if needle.isEmpty { return true }
        var folded = Self.fold(name)
        return folded.withUTF8 { h in memmem(h.baseAddress, h.count, needle, needle.count) != nil }
    }

    private static func fold(_ s: String) -> String {
        let l = s.lowercased()
        if l.utf8.allSatisfy({ $0 < 0x80 }) { return l }
        // İ lowercases to i plus a combining dot; accents may be stored composed or decomposed.
        return l.precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "\u{307}", with: "", options: .literal)
            .replacingOccurrences(of: "ı", with: "i", options: .literal)
    }
}
