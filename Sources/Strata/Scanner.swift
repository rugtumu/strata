import Foundation

/// One file or folder in the scanned tree. Sizes are on-disk (allocated) bytes,
/// so the numbers match what actually occupies the drive, not the logical length.
final class Node: Identifiable, Hashable, @unchecked Sendable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let isSymlink: Bool
    var size: Int64
    var fileCount: Int
    var children: [Node]
    weak var parent: Node?

    init(url: URL, isDirectory: Bool, isSymlink: Bool = false, size: Int64 = 0, fileCount: Int = 0, children: [Node] = []) {
        self.url = url
        self.name = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
        self.isDirectory = isDirectory
        self.isSymlink = isSymlink
        self.size = size
        self.fileCount = fileCount
        self.children = children
    }

    var id: ObjectIdentifier { ObjectIdentifier(self) }
    static func == (a: Node, b: Node) -> Bool { a === b }
    func hash(into h: inout Hasher) { h.combine(id) }

    var isHidden: Bool { name.hasPrefix(".") }

    var ancestry: [Node] {
        var chain: [Node] = [], n: Node? = self
        while let c = n { chain.insert(c, at: 0); n = c.parent }
        return chain
    }

    /// Removes this node from its parent and subtracts its weight up the chain.
    func detach() {
        guard let p = parent else { return }
        p.children.removeAll { $0 === self }
        var a: Node? = p
        while let n = a { n.size -= size; n.fileCount -= fileCount; a = n.parent }
        parent = nil
    }
}

final class Scanner: @unchecked Sendable {
    private let lock = NSLock()
    private var _files = 0
    private var _denied = 0
    private var _current = ""
    private var _cancelled = false

    var files: Int { lock.withLock { _files } }
    var denied: Int { lock.withLock { _denied } }
    var current: String { lock.withLock { _current } }
    func cancel() { lock.withLock { _cancelled = true } }
    private var cancelled: Bool { lock.withLock { _cancelled } }

    private let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]

    /// When scanning "/", these would double-count the Data volume (firmlinks) or wander into other disks.
    /// /.nofollow and /.resolve are macOS path prefixes that expose the entire disk a second time;
    /// Foundation returns the first one as with the slash.
    static let skipped: Set<String> = ["/System/Volumes", "/Volumes", "/dev", "/Network", "/.vol", "/.nofollow", "/.nofollow/", "/.resolve", "/.resolve/"]

    /// Devices this scan may enter; empty means any. Mounted disk images (Xcode simulator runtimes)
    /// would otherwise be counted twice: once as the image file and again as its mounted contents.
    private var devices: Set<dev_t> = []

    private func device(_ path: String) -> dev_t? {
        var st = stat()
        return lstat(path, &st) == 0 ? st.st_dev : nil
    }

    func scan(_ url: URL) -> Node {
        if url.path != "/Volumes", let d = device(url.path) {
            devices = [d]
            // The startup disk is two volumes, system and data, presented as one.
            if d == device("/"), let data = device("/System/Volumes/Data") { devices.insert(data) }
        }
        let root = Node(url: url, isDirectory: true)
        let entries = list(url)
        // Top-level entries run in parallel; this is where nearly all the time goes.
        var built = [Node?](repeating: nil, count: entries.count)
        built.withUnsafeMutableBufferPointer { slots in
            nonisolated(unsafe) let slots = slots
            DispatchQueue.concurrentPerform(iterations: entries.count) { i in
                slots[i] = self.build(entries[i])
            }
        }
        attach(built.compactMap { $0 }, to: root)
        return root
    }

    private func list(_ url: URL) -> [URL] {
        do {
            return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: [])
        } catch {
            lock.withLock { _denied += 1 }
            return []
        }
    }

    private func build(_ url: URL) -> Node? {
        if cancelled || Self.skipped.contains(url.path) { return nil }
        guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
        if v.isSymbolicLink == true {
            return Node(url: url, isDirectory: false, isSymlink: true, size: 0, fileCount: 1)
        }
        if v.isDirectory == true {
            if !devices.isEmpty, let d = device(url.path), !devices.contains(d) { return nil }
            lock.withLock { _current = url.path }
            let node = Node(url: url, isDirectory: true)
            attach(list(url).compactMap(build), to: node)
            return node
        }
        lock.withLock { _files += 1 }
        let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        return Node(url: url, isDirectory: false, size: size, fileCount: 1)
    }

    private func attach(_ kids: [Node], to node: Node) {
        var size: Int64 = 0, count = 0
        for k in kids { k.parent = node; size += k.size; count += k.fileCount }
        node.children = kids.sorted { $0.size > $1.size }
        node.size = size
        node.fileCount = count
    }
}
