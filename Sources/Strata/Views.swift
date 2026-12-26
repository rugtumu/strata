import AppKit
import SwiftUI

@main
struct StrataApp: App {
    @StateObject private var model = AppModel()

    init() { NSApplication.shared.setActivationPolicy(.regular) }

    var body: some Scene {
        Window("Strata", id: "main") {   // one window: all state lives in a single shared model
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 980, minHeight: 640)
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
        }
        .defaultSize(width: 1280, height: 800)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L("Klasör Tara…", "Scan Folder…")) { model.chooseFolder() }.keyboardShortcut("o")
                Button(L("Üst Klasör", "Enclosing Folder")) { model.goUp() }.keyboardShortcut(.upArrow, modifiers: .command)
            }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            Sidebar().navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
        } detail: {
            ZStack {
                Backdrop()
                if model.scanning { ScanningView().transition(.opacity) }
                else if let cur = model.current { ExplorerView(current: cur).transition(.opacity) }
                else { WelcomeView().transition(.opacity) }
            }
        }
        .id(model.language)
        .confirmationDialog(
            L("“\(model.pendingTrash?.name ?? "")” Çöp Sepeti’ne taşınsın mı?", "Move “\(model.pendingTrash?.name ?? "")” to the Trash?"),
            isPresented: Binding(get: { model.pendingTrash != nil }, set: { if !$0 { model.pendingTrash = nil } }),
            titleVisibility: .visible
        ) {
            Button(L("Çöp Sepeti’ne Taşı", "Move to Trash"), role: .destructive) { model.confirmTrash() }
            Button(L("Vazgeç", "Cancel"), role: .cancel) { model.pendingTrash = nil }
        } message: {
            Text(L("\(Fmt.bytes(model.pendingTrash?.size ?? 0)) yer, Çöp Sepeti boşaltılınca açılır. O zamana kadar geri alabilirsiniz.", "\(Fmt.bytes(model.pendingTrash?.size ?? 0)) will be freed when you empty the Trash. Until then you can restore it."))
        }
        .alert(L("İşlem başarısız", "Action failed"), isPresented: Binding(get: { model.lastError != nil }, set: { if !$0 { model.lastError = nil } })) {
            Button(L("Tamam", "OK")) {}
        } message: { Text(model.lastError ?? "") }
    }
}

struct Backdrop: View {
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(colors: [Color(hue: 0.60, saturation: 0.35, brightness: 0.85).opacity(0.10), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 700)
            RadialGradient(colors: [Color.gray.opacity(0.07), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 600)
        }
        .ignoresSafeArea()
    }
}

// MARK: Sidebar

struct Sidebar: View {
    @EnvironmentObject var model: AppModel

    private var places: [(String, String, URL)] {
        let fm = FileManager.default, home = fm.homeDirectoryForCurrentUser
        return [
            (L("Ana Klasör", "Home"), "house", home),
            (L("Kitaplık", "Library"), "books.vertical", home.appendingPathComponent("Library")),
            (L("Uygulamalar", "Applications"), "square.grid.2x2", URL(fileURLWithPath: "/Applications")),
            (L("İndirilenler", "Downloads"), "arrow.down.circle", home.appendingPathComponent("Downloads")),
            (L("Belgeler", "Documents"), "doc", home.appendingPathComponent("Documents")),
            (L("Masaüstü", "Desktop"), "menubar.dock.rectangle", home.appendingPathComponent("Desktop")),
        ]
    }

    var body: some View {
        List {
            Section(L("Diskler", "Disks")) {
                ForEach(model.volumes) { v in
                    Button { model.scan(v.url) } label: { VolumeRow(volume: v) }
                        .buttonStyle(.plain)
                }
            }
            Section(L("Konumlar", "Locations")) {
                ForEach(places, id: \.2) { p in
                    Button { model.scan(p.2) } label: {
                        SidebarLabel(title: p.0, icon: p.1)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(model.root?.url == p.2 ? Color.accentColor : .primary)
                }
                Button { model.chooseFolder() } label: {
                    SidebarLabel(title: L("Klasör Seç…", "Choose Folder…"), icon: "folder.badge.plus")
                }
                .buttonStyle(.plain).foregroundStyle(.primary)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 30, height: 30)
                Text("Strata").font(.system(size: 18, weight: .bold, design: .rounded))
                Spacer()
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 8) {
                Image(systemName: "globe").foregroundStyle(.secondary)
                Picker(L("Dil", "Language"), selection: $model.language) {
                    Text("Türkçe").tag(Lang.tr)
                    Text("English").tag(Lang.en)
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            .padding(12)
        }
    }
}

/// Fixed icon column: SF Symbols differ in width, so a plain Label leaves uneven, tight gaps.
struct SidebarLabel: View {
    let title: String
    let icon: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(Color.accentColor).frame(width: 22)
            Text(title)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct VolumeRow: View {
    let volume: Volume
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: volume.url.path == "/" ? "internaldrive.fill" : "externaldrive.fill").foregroundStyle(.secondary)
                Text(volume.name).fontWeight(.medium).lineLimit(1)
                Spacer()
            }
            CapacityBar(fraction: Double(volume.used) / Double(volume.total)).frame(height: 6)
            Text(L("\(Fmt.bytes(volume.free)) boş · \(Fmt.bytes(volume.total))", "\(Fmt.bytes(volume.free)) free · \(Fmt.bytes(volume.total))"))
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

struct CapacityBar: View {
    let fraction: Double
    var tint: Color? = nil
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(LinearGradient(
                        colors: fraction > 0.9 ? [.orange, .red] : [Color(hue: 0.60, saturation: 0.55, brightness: 0.90), Color(hue: 0.58, saturation: 0.25, brightness: 0.75)],
                        startPoint: .leading, endPoint: .trailing)))
                    .frame(width: max(4, g.size.width * min(1, max(0, fraction))))
            }
        }
    }
}

// MARK: Welcome & scanning

struct WelcomeView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 22) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
            VStack(spacing: 8) {
                Text(L("Diskinizde ne var, görün.", "See what’s on your disk.")).font(.system(size: 30, weight: .bold, design: .rounded))
                Text(L("Strata gizli dosyalar ve sistem klasörleri dahil her şeyi tarar, en çok yer kaplayanları katman katman gösterir.", "Strata scans everything, including hidden files and system folders, and shows what takes up the most space, layer by layer."))
                    .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 520)
            }
            HStack(spacing: 12) {
                Button { model.scan(FileManager.default.homeDirectoryForCurrentUser) } label: {
                    Label(L("Ana Klasörü Tara", "Scan Home Folder"), systemImage: "house.fill").frame(minWidth: 170)
                }
                .buttonStyle(.borderedProminent)
                Button { model.scan(URL(fileURLWithPath: "/")) } label: {
                    Label(L("Tüm Diski Tara", "Scan Entire Disk"), systemImage: "internaldrive").frame(minWidth: 150)
                }
                .buttonStyle(.bordered)
                Button { model.chooseFolder() } label: {
                    Label(L("Klasör Seç…", "Choose Folder…"), systemImage: "folder").frame(minWidth: 120)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            Text(L("İpucu: Kitaplık ve sistem klasörlerinin tamamını görmek için Strata’ya Tam Disk Erişimi verin.", "Tip: Give Strata Full Disk Access to see all of Library and the system folders."))
                .font(.callout).foregroundStyle(.secondary)
            Button(L("Tam Disk Erişimi ayarlarını aç", "Open Full Disk Access settings")) { model.openFullDiskAccessSettings() }
                .buttonStyle(.link).font(.callout)
        }
        .padding(40)
    }
}

struct ScanningView: View {
    @EnvironmentObject var model: AppModel
    @State private var spin = false
    var body: some View {
        VStack(spacing: 26) {
            ZStack {
                ForEach(0..<3) { i in
                    Circle()
                        .trim(from: 0, to: 0.62 - Double(i) * 0.14)
                        .stroke(Color(hue: Palette.hues[i], saturation: 0.45, brightness: 0.88),
                                style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .frame(width: 150 - CGFloat(i) * 36, height: 150 - CGFloat(i) * 36)
                        .rotationEffect(.degrees(spin ? 360 * (i.isMultiple(of: 2) ? 1 : -1) : 0))
                        .animation(.linear(duration: 2.4 + Double(i) * 0.8).repeatForever(autoreverses: false), value: spin)
                }
            }
            .onAppear { spin = true }
            VStack(spacing: 6) {
                Text(L("\(Fmt.count(model.scannedFiles)) dosya tarandı", "\(Fmt.count(model.scannedFiles)) files scanned"))
                    .font(.system(size: 24, weight: .semibold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText())
                Text(model.scanPath).font(.callout.monospaced()).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: 560)
            }
            Button(L("Vazgeç", "Cancel")) { model.cancelScan() }.controlSize(.large)
        }
        .animation(.default, value: model.scannedFiles)
    }
}

// MARK: Explorer

struct ExplorerView: View {
    @EnvironmentObject var model: AppModel
    let current: Node

    var body: some View {
        let _ = model.revision
        VStack(spacing: 0) {
            HeaderBar(current: current)
            if model.deniedCount > 0 { AccessBanner() }
            HStack(alignment: .top, spacing: 20) {
                SunburstView(center: current)
                    .id(current.id)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                    .frame(minWidth: 260, maxWidth: .infinity)
                    .padding(8)
                ItemList(current: current)
                    .frame(minWidth: 360, idealWidth: 440, maxWidth: 540)
            }
            .padding(20)
        }
    }
}

struct HeaderBar: View {
    @EnvironmentObject var model: AppModel
    let current: Node

    var body: some View {
        HStack(spacing: 12) {
            Button { model.goUp() } label: { Image(systemName: "chevron.left") }
                .buttonStyle(.borderless).disabled(current.parent == nil)
                .help(L("Üst klasör (⌘↑)", "Enclosing folder (⌘↑)"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(current.ancestry.enumerated()), id: \.element.id) { i, n in
                        if i > 0 { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary) }
                        Button(n.name) { model.open(n) }
                            .buttonStyle(.plain)
                            .font(.system(size: 13, weight: n === current ? .semibold : .regular))
                            .foregroundStyle(n === current ? .primary : .secondary)
                    }
                }
            }
            Spacer(minLength: 12)
            Text(L("\(Fmt.count(current.fileCount)) dosya · \(Fmt.bytes(current.size))", "\(Fmt.count(current.fileCount)) files · \(Fmt.bytes(current.size))"))
                .font(.callout).foregroundStyle(.secondary).monospacedDigit()
            Button { if let r = model.root { model.scan(r.url) } } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless).help(L("Yeniden tara", "Rescan"))
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.bar)
    }
}

struct AccessBanner: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield").foregroundStyle(.orange)
            Text(L("\(Fmt.count(model.deniedCount)) klasör okunamadı; boyutlar eksik olabilir. Tam Disk Erişimi verip yeniden tarayın.", "\(Fmt.count(model.deniedCount)) folders couldn’t be read, so sizes may be incomplete. Grant Full Disk Access and rescan."))
                .font(.callout)
            Spacer()
            Button(L("Ayarları Aç", "Open Settings")) { model.openFullDiskAccessSettings() }.controlSize(.small)
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
        .background(Color.orange.opacity(0.10))
    }
}

struct ItemList: View {
    @EnvironmentObject var model: AppModel
    let current: Node

    var body: some View {
        let list = model.rows()
        let showPath = model.mode != .folders || !model.query.isEmpty
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Picker("", selection: $model.mode) {
                    ForEach(ListMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            if model.mode != .duplicates {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("Bu klasörde ara", "Search this folder"), text: $model.search).textFieldStyle(.plain)
                if list?.fresh == false { ProgressView().controlSize(.mini) }
                if !model.search.isEmpty {
                    Button { model.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.6)))
            }

            if model.mode == .duplicates {
                DuplicatesPanel(current: current)
            } else if list == nil {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let list, list.fresh, list.rows.isEmpty {
                ContentUnavailableView(L("Öğe yok", "No items"), systemImage: "tray", description: Text(L("Bu görünümde gösterilecek bir şey bulunamadı.", "There’s nothing to show in this view.")))
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(list?.rows ?? []) { g in
                            if g.nodes.count > 1 {
                                GroupRow(group: g, total: max(current.size, 1), base: current)
                            } else {
                                ItemRow(node: g.first, total: max(current.size, 1), path: showPath ? PathLabel.relative(g.first, to: current) : nil, base: current)
                            }
                        }
                    }
                    .padding(4)
                }
            }
        }
        .task(id: model.search) {
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled { model.query = model.search }
        }
        .task(id: model.rowsKey) { await model.loadRows() }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(.background.opacity(0.7)).shadow(color: .black.opacity(0.06), radius: 12, y: 4))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.separator.opacity(0.5)))
    }
}

/// Several files with the same name and size, folded into one row that opens to show where each one is.
struct GroupRow: View {
    @EnvironmentObject var model: AppModel
    let group: RowGroup
    let total: Int64
    let base: Node

    var body: some View {
        let open = model.expanded.contains(group.id), n = group.nodes.count
        let sum = Fmt.bytes(group.first.size * Int64(n))
        VStack(spacing: 2) {
            Button { model.expanded.formSymmetricDifference([group.id]) } label: {
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: group.first.url.path)).resizable().frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(group.first.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                        Text("×\(n)").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                            .padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(.quaternary))
                    }
                    Text(L("\(n) ayrı yerde · toplam \(sum)", "In \(n) places · \(sum) total")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(Fmt.bytes(group.first.size)).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit()
                Color.clear.frame(width: ItemRow.actionsWidth, height: 1)   // line up with ItemRow's size column
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary).rotationEffect(.degrees(open ? 90 : 0))
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("Aynı ad ve boyuttaki ayrı dosyalar", "Separate files with the same name and size"))
            if open {
                let labels = PathLabel.distinct(group.nodes, base: base)
                ForEach(Array(group.nodes.enumerated()), id: \.element.id) { i, node in
                    ItemRow(node: node, total: total, path: labels[i], base: base).padding(.leading, 20)
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(open ? 0.35 : 0)))
    }
}

struct ItemRow: View {
    @EnvironmentObject var model: AppModel
    let node: Node
    let total: Int64
    static let actionsWidth: CGFloat = 44
    let path: String?   // where the item is, when the list mixes folders
    let base: Node

    private var subtitle: String {
        if let path { return path.isEmpty ? L("Bu klasör", "This folder") : path }
        if node.isSymlink { return L("Bağlantı, yer kaplamaz", "Link, takes no space") }
        return node.isDirectory ? L("\(Fmt.count(node.fileCount)) dosya", "\(Fmt.count(node.fileCount)) files") : (node.url.pathExtension.uppercased().isEmpty ? L("Dosya", "File") : node.url.pathExtension.uppercased())
    }

    var body: some View {
        let isHovered = model.hovered === node
        let frac = Double(node.size) / Double(total)
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: node.url.path))
                .resizable().frame(width: 28, height: 28)
                .opacity(node.isHidden ? 0.6 : 1)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(node.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    if node.isHidden {
                        Text(L("gizli", "hidden")).font(.system(size: 9, weight: .semibold)).padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(.quaternary))
                    }
                }
                CapacityBar(fraction: frac, tint: Palette.color(for: node, in: base)).frame(height: 4)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.bytes(node.size)).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(Fmt.percent(frac)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            HStack(spacing: 2) {
                Button { model.reveal(node) } label: { Image(systemName: "magnifyingglass.circle") }.help(L("Finder’da göster", "Show in Finder"))
                Button { model.pendingTrash = node } label: { Image(systemName: "trash") }.help(L("Çöp Sepeti’ne taşı", "Move to Trash"))
            }
            .buttonStyle(.borderless).font(.system(size: 14))
            .frame(width: ItemRow.actionsWidth)
            .opacity(isHovered ? 1 : 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                .opacity(node.isDirectory ? 1 : 0)   // keeps the size column aligned
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(isHovered ? Color.accentColor.opacity(0.10) : .clear))
        .contentShape(Rectangle())
        .onHover { model.hovered = $0 ? node : (model.hovered === node ? nil : model.hovered) }
        .onTapGesture { model.open(node) }
        .help(node.url.path)
        .accessibilityAddTraits(.isButton)
        .contextMenu {
            Button(L("Finder’da Göster", "Show in Finder")) { model.reveal(node) }
            Button(L("Aç", "Open")) { NSWorkspace.shared.open(node.url) }
            Button(L("Yolu Kopyala", "Copy Path")) { model.copyPath(node) }
            Divider()
            Button(L("Çöp Sepeti’ne Taşı…", "Move to Trash…"), role: .destructive) { model.pendingTrash = node }
        }
    }
}

struct DuplicatesPanel: View {
    @EnvironmentObject var model: AppModel
    let current: Node

    var body: some View {
        if model.dupRunning {
            VStack(spacing: 14) {
                ProgressView(value: model.dupProgress).frame(maxWidth: 260)
                Text(L("Kopyalar aranıyor…", "Looking for duplicates…")).foregroundStyle(.secondary)
                Button(L("Vazgeç", "Cancel")) { model.resetDuplicates() }
            }
            .frame(maxHeight: .infinity)
        } else if let groups = model.dupGroups, model.dupFor === current {
            if groups.isEmpty {
                ContentUnavailableView(L("Kopya bulunamadı", "No duplicates found"), systemImage: "checkmark.seal",
                    description: Text(L("Bu klasörde 1 MB üzerinde birebir aynı dosya yok.", "No identical files over 1 MB in this folder.")))
                    .frame(maxHeight: .infinity)
            } else {
                let wasted = groups.reduce(Int64(0)) { $0 + $1.wasted }
                HStack {
                    Label(L("\(groups.count) grup · \(Fmt.bytes(wasted)) kazanılabilir", "\(groups.count) groups · \(Fmt.bytes(wasted)) reclaimable"),
                          systemImage: "square.on.square")
                        .font(.callout.weight(.medium))
                    Spacer()
                    Button { model.findDuplicates() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless).help(L("Yeniden ara", "Search again"))
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(groups) { g in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("\(g.files.count) kopya · her biri \(Fmt.bytes(g.size))", "\(g.files.count) copies · \(Fmt.bytes(g.size)) each"))
                                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 10)
                                let labels = PathLabel.distinct(g.files, base: current)
                                ForEach(Array(g.files.enumerated()), id: \.element.id) { i, n in
                                    ItemRow(node: n, total: max(current.size, 1), path: labels[i], base: current)
                                }
                            }
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.35)))
                        }
                    }
                    .padding(4)
                }
            }
        } else {
            VStack(spacing: 14) {
                Image(systemName: "square.on.square").font(.system(size: 40, weight: .light)).foregroundStyle(.secondary)
                Text(L("Kopya dosyaları bul", "Find duplicate files")).font(.title3.weight(.semibold))
                Text(L("Bu klasördeki 1 MB üzeri dosyaların içerikleri karşılaştırılır; yalnızca birebir aynı olanlar listelenir.",
                       "Compares the contents of files over 1 MB in this folder; only exact matches are listed."))
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 320)
                Button(L("Taramayı Başlat", "Start Scan")) { model.findDuplicates() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            }
            .frame(maxHeight: .infinity)
        }
    }
}
