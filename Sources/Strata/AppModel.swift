import AppKit
import SwiftUI

struct Volume: Identifiable, Hashable {
    let url: URL
    let name: String
    let total: Int64
    let free: Int64
    var id: URL { url }
    var used: Int64 { total - free }
}

enum ListMode: String, CaseIterable {
    case folders, largest, hidden, duplicates
    var title: String {
        switch self {
        case .folders: L("İçerik", "Contents")
        case .largest: L("En büyükler", "Largest")
        case .hidden: L("Gizli", "Hidden")
        case .duplicates: L("Kopyalar", "Duplicates")
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var root: Node?
    @Published var current: Node?
    @Published var hovered: Node?
    @Published var scanning = false
    @Published var scannedFiles = 0
    @Published var scanPath = ""
    @Published var deniedCount = 0
    @Published var search = "" { didSet { if search.isEmpty { query = "" } } }
    @Published var query = ""     // `search` once typing pauses; this is what filters the list
    @Published var expanded: Set<ObjectIdentifier> = []
    @Published var mode: ListMode = .folders
    @Published var pendingTrash: Node?
    @Published var volumes: [Volume] = []
    @Published var revision = 0   // bumped when the tree mutates in place
    @Published var lastError: String?
    @Published var language: Lang = Lang.current {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: Lang.key) }
    }
    @Published var dupGroups: [DupGroup]?
    @Published var dupFor: Node?          // folder the duplicate results belong to
    @Published var dupRunning = false
    @Published var dupProgress = 0.0
    private var dupFinder: DuplicateFinder?

    private var scanner: Scanner?

    init() { loadVolumes() }

    func loadVolumes() {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        volumes = urls.compactMap { u in
            guard let v = try? u.resourceValues(forKeys: Set(keys)), let total = v.volumeTotalCapacity, total > 0 else { return nil }
            let free = v.volumeAvailableCapacityForImportantUsage ?? Int64(v.volumeAvailableCapacity ?? 0)
            return Volume(url: u, name: v.volumeName ?? u.lastPathComponent, total: Int64(total), free: free)
        }
    }

    func scan(_ url: URL) {
        scanner?.cancel()
        let s = Scanner()
        scanner = s
        scanning = true
        scannedFiles = 0
        deniedCount = 0
        search = ""
        mode = .folders
        resetDuplicates()
        // Keep macOS from napping the app mid-scan when its window is in the background;
        // a napped app delayed delivery of the finished tree indefinitely.
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Disk taraması")
        progressTimer?.invalidate()
        let timer = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.scanner === s else { return }
                self.scannedFiles = s.files
                self.scanPath = s.current
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer
        // GCD rather than a Swift Task: Scanner blocks inside concurrentPerform, which
        // shouldn't run on the cooperative thread pool.
        DispatchQueue.global(qos: .userInitiated).async {
            let tree = s.scan(url)
            DispatchQueue.main.async {
                ProcessInfo.processInfo.endActivity(activity)
                MainActor.assumeIsolated { self.finish(s, tree) }
            }
        }
    }

    private var progressTimer: Timer?

    private func finish(_ s: Scanner, _ tree: Node) {
        guard scanner === s else { return }
        progressTimer?.invalidate()
        root = tree
        current = tree
        revision += 1   // node ids are addresses, so they can repeat across scans
        loaded = nil
        expanded = []
        deniedCount = s.denied
        scannedFiles = s.files
        // Not animated: SwiftUI can get stuck on ScanningView when it animates away a view that is
        // itself animating continuously, leaving a finished scan on the scanning screen.
        scanning = false
    }

    func cancelScan() {
        scanner?.cancel()
        scanner = nil
        progressTimer?.invalidate()
        scanning = false
    }

    func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.showsHiddenFiles = true
        p.treatsFilePackagesAsDirectories = true
        p.prompt = L("Tara", "Scan")
        if p.runModal() == .OK, let u = p.url { scan(u) }
    }

    func open(_ node: Node) {
        if node.isDirectory, !node.children.isEmpty {
            withAnimation(.smooth(duration: 0.35)) { current = node; hovered = nil; search = "" }
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([node.url])
        }
    }

    func goUp() {
        guard let p = current?.parent else { return }
        withAnimation(.smooth(duration: 0.35)) { current = p; hovered = nil }
    }

    struct RowsKey: Equatable {
        let node: ObjectIdentifier?, mode: ListMode, query: String, revision: Int
        /// Plain folder contents need no walk through the subtree.
        var isPlain: Bool { mode == .folders && query.isEmpty }
    }
    var rowsKey: RowsKey {
        RowsKey(node: current?.id, mode: mode, query: query.trimmingCharacters(in: .whitespaces), revision: revision)
    }
    @Published private var loaded: (key: RowsKey, rows: [RowGroup])?
    private var plainCache: (key: RowsKey, rows: [RowGroup])?
    private var listing: Listing?

    /// Rows for the right-hand list, and whether they are up to date. While a new search runs the
    /// previous results stay (`fresh` false); nil means there is nothing to show yet.
    func rows() -> (rows: [RowGroup], fresh: Bool)? {
        let key = rowsKey
        if key.isPlain {
            if let c = plainCache, c.key == key { return (c.rows, true) }
            let rows = (current?.children ?? []).map { RowGroup(nodes: [$0]) }
            plainCache = (key, rows)
            return (rows, true)
        }
        guard let l = loaded, l.key.node == key.node, l.key.mode == key.mode else { return nil }
        return (l.rows, l.key == key)
    }

    func loadRows() async {
        let key = rowsKey
        guard let cur = current, !key.isPlain, key.mode != .duplicates else { loaded = nil; return }
        if loaded?.key == key { return }
        let l = Listing()
        listing = l
        let rows = await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                DispatchQueue.global(qos: .userInitiated).async {
                    done.resume(returning: l.rows(in: cur, mode: key.mode, query: key.query))
                }
            }
        } onCancel: { l.cancel() }
        if let rows, !Task.isCancelled, key == rowsKey { loaded = (key, rows) }
    }

    func findDuplicates() {
        guard let cur = current else { return }
        resetDuplicates()
        let f = DuplicateFinder()
        dupFinder = f
        dupFor = cur
        dupRunning = true
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated], reason: "Duplicate scan")
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, self.dupFinder === f else { t.invalidate(); return }
                self.dupProgress = f.progress
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        DispatchQueue.global(qos: .userInitiated).async {
            let groups = f.find(in: cur)
            DispatchQueue.main.async {
                ProcessInfo.processInfo.endActivity(activity)
                timer.invalidate()
                MainActor.assumeIsolated {
                    guard self.dupFinder === f else { return }
                    self.dupGroups = groups
                    self.dupRunning = false
                }
            }
        }
    }

    func resetDuplicates() {
        dupFinder?.cancel()
        dupFinder = nil
        dupGroups = nil
        dupFor = nil
        dupRunning = false
        dupProgress = 0
    }

    func reveal(_ n: Node) { NSWorkspace.shared.activateFileViewerSelecting([n.url]) }

    func copyPath(_ n: Node) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(n.url.path, forType: .string)
    }

    func confirmTrash() {
        guard let n = pendingTrash else { return }
        pendingTrash = nil
        do {
            try FileManager.default.trashItem(at: n.url, resultingItemURL: nil)
            if hovered === n { hovered = nil }
            withAnimation(.smooth) {
                listing?.cancel()   // so the lock is free almost at once
                Listing.treeLock.withLock { n.detach() }
                loaded?.rows = loaded?.rows.compactMap { g in
                    let left = g.nodes.filter { !$0.ancestry.contains(n) }
                    return left.isEmpty ? nil : RowGroup(nodes: left)
                } ?? []
                dupGroups = dupGroups?.compactMap { g in
                    var g = g
                    g.files.removeAll { $0.ancestry.contains(n) }
                    return g.files.count > 1 ? g : nil
                }
                revision += 1
            }
            loadVolumes()
        } catch {
            lastError = L("“\(n.name)” Çöp Sepeti’ne taşınamadı: \(error.localizedDescription)", "Couldn’t move “\(n.name)” to the Trash: \(error.localizedDescription)")
        }
    }

    func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }
}

enum Fmt {
    static func bytes(_ b: Int64) -> String { b.formatted(.byteCount(style: .file, spellsOutZero: false).locale(Lang.current.locale)) }
    static func percent(_ f: Double) -> String { f.formatted(.percent.precision(.fractionLength(1)).locale(Lang.current.locale)) }
    static func count(_ c: Int) -> String { c.formatted(.number.locale(Lang.current.locale)) }
}
