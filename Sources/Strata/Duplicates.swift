import CryptoKit
import Foundation

struct DupGroup: Identifiable {
    let id = UUID()
    var files: [Node]
    var size: Int64 { files.first?.size ?? 0 }
    /// Space that deleting all but one copy would free.
    var wasted: Int64 { size * Int64(max(0, files.count - 1)) }
}

final class DuplicateFinder: @unchecked Sendable {
    static let minSize: Int64 = 1_048_576   // 1 MB: below this, duplicates are mostly noise
    private let lock = NSLock()
    private var _done = 0, _total = 0, _cancelled = false
    var progress: Double { lock.withLock { _total == 0 ? 0 : Double(_done) / Double(_total) } }
    func cancel() { lock.withLock { _cancelled = true } }
    private var cancelled: Bool { lock.withLock { _cancelled } }

    /// Three passes so only real candidates get fully read: same size → same first 64 KB → same SHA-256.
    func find(in root: Node) -> [DupGroup] {
        var bySize: [Int64: [Node]] = [:]
        func collect(_ n: Node) {
            for c in n.children {
                if c.isDirectory { collect(c) } else if c.size >= Self.minSize { bySize[c.size, default: []].append(c) }
            }
        }
        collect(root)
        let candidates = bySize.values.filter { $0.count > 1 }
        lock.withLock { _total = candidates.reduce(0) { $0 + $1.count } }

        var groups: [DupGroup] = []
        for sameSize in candidates {
            if cancelled { return [] }
            let byHead = Dictionary(grouping: sameSize) { digest($0.url, limit: 65_536) ?? UUID().uuidString }
            for (_, heads) in byHead where heads.count > 1 {
                let byFull = Dictionary(grouping: heads) { digest($0.url, limit: nil) ?? UUID().uuidString }
                for (_, same) in byFull {
                    // Hard links are one file under several names; deleting one frees nothing.
                    var seen = Set<String>()
                    let files = same.filter { n in
                        var st = stat()
                        return lstat(n.url.path, &st) == 0 && seen.insert("\(st.st_dev):\(st.st_ino)").inserted
                    }
                    if files.count > 1 { groups.append(DupGroup(files: files)) }
                }
            }
            lock.withLock { _done += sameSize.count }
        }
        return groups.sorted { $0.wasted > $1.wasted }
    }

    private func digest(_ url: URL, limit: Int?) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256(), read = 0
        while limit.map({ read < $0 }) ?? true {
            if cancelled { return nil }
            guard let chunk = try? h.read(upToCount: 1 << 20), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
            read += chunk.count
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
