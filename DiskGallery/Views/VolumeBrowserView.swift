import SwiftUI
import DiskGalleryCore

struct VolumeBrowserView: View {
    @Environment(AppEnvironment.self) private var env
    let summary: VolumeSummary
    @State private var rootEntry: Entry?
    @State private var nav = BrowserNav()

    var body: some View {
        Group {
            if let snapshotId = summary.latestSnapshotId {
                if let root = rootEntry {
                    NavigationStack(path: $nav.path) {
                        FolderView(volume: summary, snapshotId: snapshotId, folder: root, nav: nav)
                            .navigationDestination(for: Entry.self) { child in
                                FolderView(volume: summary, snapshotId: snapshotId, folder: child, nav: nav)
                            }
                    }
                } else {
                    VStack(spacing: 0) {
                        BrowserChrome(summary: summary, nav: nav, itemSummary: nil)
                        ProgressView().frame(maxHeight: .infinity)
                    }
                    .task(id: snapshotId) {
                        rootEntry = try? await env.catalog.library.rootEntry(snapshotId: snapshotId)
                    }
                }
            } else {
                ContentUnavailableView("Not scanned yet",
                                       systemImage: "externaldrive.badge.questionmark",
                                       description: Text("Connect this drive and scan it to browse its contents."))
            }
        }
        .onAppear { env.selectedVolumeKey = summary.uuid ?? summary.name }
    }
}

/// Drive header, incomplete-scan banner, and (once drilled in) the breadcrumb. Built by
/// each folder level, since it carries that level's item count.
struct BrowserChrome: View {
    let summary: VolumeSummary
    let nav: BrowserNav
    /// "14 items" / "3 selected" for the folder on screen; nil while the root loads.
    let itemSummary: String?

    var body: some View {
        VStack(spacing: 0) {
            DriveHeaderBar(summary: summary, itemSummary: itemSummary)
            Divider()
            if summary.latestSnapshotComplete == false {
                IncompleteBanner(summary: summary)
            }
            if !nav.path.isEmpty {
                BrowserBreadcrumb(driveName: summary.name, nav: nav)
                Divider()
            }
        }
        .background(.background)
    }
}

/// Where you are once drilled in: the drive, then each opened folder. Clicking a crumb
/// pops back to it. Matches the Gallery's breadcrumb.
struct BrowserBreadcrumb: View {
    let driveName: String
    let nav: BrowserNav

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                Image(systemName: "externaldrive").font(.system(size: 10)).foregroundStyle(.secondary)
                crumb(driveName, depth: 0)
                ForEach(Array(nav.path.enumerated()), id: \.offset) { i, entry in
                    Image(systemName: "chevron.right").font(.system(size: 8)).foregroundStyle(.tertiary)
                    crumb(entry.name, depth: i + 1)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
        }
    }

    private func crumb(_ label: String, depth: Int) -> some View {
        let isLast = depth == nav.path.count
        return Button(label) { nav.path = Array(nav.path.prefix(depth)) }
            .buttonStyle(.plain)
            .font(.caption.weight(isLast ? .semibold : .regular))
            .foregroundStyle(isLast ? .primary : .secondary)
            .disabled(isLast)
    }
}

/// Per-drive header: last-scanned glance and capacity gauge.
struct DriveHeaderBar: View {
    @Environment(AppEnvironment.self) private var env
    let summary: VolumeSummary
    /// Item count / selection count of the folder on screen. Lives here rather than in
    /// the toolbar: a toolbar item whose width follows its text resizes mid-layout.
    var itemSummary: String? = nil

    var body: some View {
        let connected = env.volumes.isConnected(key: summary.uuid ?? summary.name)
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    DriveStatusDot(connected: connected)
                    Text(summary.name).font(.headline)
                }
                Text(infoLine).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    .help(summary.scannedAt.map { "Last scanned \(Format.date($0))" } ?? "")
                if let hw = summary.hardware.map(DriveHardwareDisplay.init) {
                    HStack(spacing: 5) {
                        Image(systemName: hw.busIcon).font(.system(size: 9))
                        Text(hw.badgeText).lineLimit(1)
                        if let brandModel = hw.brandModel { Text("· \(brandModel)").lineLimit(1) }
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                    .help("Detected \(Format.relativeDate(hw.hardware.capturedAt))")
                }
            }
            .layoutPriority(1)   // the text keeps its room; the gauge gives way
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 4) {
                if summary.totalCapacity != nil {
                    CapacityBar(total: summary.totalCapacity, free: summary.freeCapacity)
                        .frame(minWidth: 90, maxWidth: 200)
                }
                if let itemSummary {
                    Text(itemSummary).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        .lineLimit(1).fixedSize()
                        .help("In the folder shown below")
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private var infoLine: String {
        var parts: [String] = []
        if let total = summary.totalLogical { parts.append(Format.bytes(total)) }
        if let files = summary.fileCount { parts.append("\(Format.count(files)) files") }
        if summary.scannedAt != nil { parts.append("scanned \(Format.relativeDate(summary.scannedAt))") }
        return parts.joined(separator: " · ")
    }
}

struct IncompleteBanner: View {
    @Environment(AppEnvironment.self) private var env
    let summary: VolumeSummary

    var body: some View {
        let connected = env.volumes.isConnected(key: summary.uuid ?? summary.name)
        HStack(spacing: 10) {
            Image(systemName: "pause.circle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text("This scan is incomplete").font(.callout.weight(.medium))
                Text("Folder sizes finish calculating once you resume.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Resume") { env.resumeScan(volume: summary) }
                .disabled(!connected)
                .help(connected ? "Continue where it left off" : "Connect the drive to resume")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.orange.opacity(0.12))
    }
}

/// One level of the tree. Single-click selects (multi-select with ⌘/⇧); a folder's
/// chevron, double-click, or Return opens it. Tagging shortcuts come
/// from a window-level key monitor; right-click also tags.
struct FolderView: View {
    @Environment(AppEnvironment.self) private var env
    let volume: VolumeSummary
    let snapshotId: Int64
    let folder: Entry
    let nav: BrowserNav

    @State private var children: [Entry] = []
    @State private var loaded = false
    @State private var annotations: [String: Annotation] = [:]
    @State private var selection: Set<Int64> = []

    var body: some View {
        List(selection: $selection) {
            ForEach(children) { entry in
                EntryRow(entry: entry, annotation: annotations[entry.relPath],
                         onOpen: entry.isDir ? { nav.open(entry) } : nil)
                    .tag(entry.id)
            }
            if !loaded {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity)
            } else if children.isEmpty {
                Text("Empty folder").foregroundStyle(.secondary)
            }
        }
        .contextMenu(forSelectionType: Int64.self) { ids in
            tagMenu(for: entries(for: ids))
        } primaryAction: { ids in
            if let entry = entries(for: ids).first(where: \.isDir) {
                nav.open(entry)
            }
        }
        // Each level carries the header itself: a pushed destination replaces the whole
        // column, so chrome above the stack would vanish on drill-in.
        .safeAreaInset(edge: .top, spacing: 0) {
            BrowserChrome(summary: volume, nav: nav, itemSummary: headerSummary)
        }
        .navigationTitle(folder.name)
        // Declared per level: a pushed destination replaces the column's toolbar, so items
        // declared outside the stack vanish on drill-in. Keep these fixed-size — a toolbar
        // item whose width follows its content resizes inside the toolbar's own layout
        // pass, which AppKit asserts on ("item's size has been changed during layout").
        .toolbar { DriveToolbarItems(env: env) }
        .task(id: folder.id) { await load() }
        .onChange(of: env.dataVersion) { _, _ in Task { await load() } }
        .onChange(of: env.viewPrefs.hideHidden) { _, _ in Task { await load() } }
        .onChange(of: selection) { _, _ in updateSelection() }
        .onAppear { if selection.isEmpty { env.selectedEntries = [folder] } }
    }

    private var headerSummary: String {
        if selection.count > 1 { return "\(selection.count) selected" }
        let count = children.count
        return "\(count) item\(count == 1 ? "" : "s")"
    }

    private func entries(for ids: Set<Int64>) -> [Entry] {
        children.filter { ids.contains($0.id) }
    }

    private func updateSelection() {
        let selected = entries(for: selection)
        env.selectedEntries = selected.isEmpty ? [folder] : selected
    }

    @ViewBuilder
    private func tagMenu(for targets: [Entry]) -> some View {
        if !targets.isEmpty {
            if targets.count == 1, let target = targets.first,
               env.canReveal(volumeKey: env.selectedVolumeKey) {
                Button("Open in Finder") {
                    env.revealInFinder(volumeKey: env.selectedVolumeKey, relPath: target.relPath)
                }
                Divider()
            }
            if targets.count == 1, let folder = targets.first, folder.isDir {
                Button {
                    env.showFolderCopies(folder)
                } label: {
                    Label("Find Copies on Other Drives…", systemImage: "square.on.square")
                }
                Divider()
            }
            if targets.count == 1, let folder = targets.first, folder.isDir,
               annotations[folder.relPath]?.tag == .review {
                Button {
                    env.detailScan(folder: folder)
                } label: {
                    Label("Detail Scan", systemImage: "photo.on.rectangle.angled")
                }
                .disabled(!env.isSelectedVolumeConnected || env.thumbnailProgress != nil)
                Divider()
            }
            ForEach(Tag.actionTags) { tag in
                Button(tag.label) { Task { await env.applyDecision(tag, to: targets) } }
            }
            Divider()
            Menu("Color") {
                ForEach(FinderColor.keyOrder) { color in
                    Button(color.tagName) { Task { await env.applyColor(color, to: targets) } }
                }
                Button("No Color") { Task { await env.applyColor(.none, to: targets) } }
            }
            Divider()
            Button("Clear Tags") {
                Task {
                    await env.applyDecision(.none, to: targets)
                    await env.applyColor(.none, to: targets)
                }
            }
        }
    }

    private func load() async {
        children = (try? await env.catalog.library.children(
            parentId: folder.id, snapshotId: snapshotId,
            hideHidden: env.viewPrefs.hideHidden)) ?? []
        if let key = env.selectedVolumeKey {
            annotations = (try? await env.catalog.annotations.annotations(
                volumeKey: key, relPaths: children.map(\.relPath))) ?? [:]
        }
        loaded = true
    }
}

struct EntryRow: View {
    @Environment(AppEnvironment.self) private var env
    let entry: Entry
    let annotation: Annotation?
    /// Folders get a trailing chevron that opens them on a single click (double-click
    /// and Return still work).
    var onOpen: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: entry.isDir ? "folder.fill" : "doc")
                .foregroundStyle(entry.isDir ? env.theme.accent.palette.accent : Color.secondary)
                .frame(width: 18)
            Text(entry.name).lineLimit(1)
            Spacer(minLength: 8)
            if let color = annotation?.color, color != .none {
                Circle().fill(color.swiftUIColor).frame(width: 10, height: 10)
            }
            if let tag = annotation?.tag, tag != .none {
                TagChip(tag: tag)
            }
            Text(Format.bytes(entry.displaySize))
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            if let onOpen {
                Button(action: onOpen) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open “\(entry.name)”")
            } else {
                Color.clear.frame(width: 16, height: 16)   // keeps sizes aligned with folder rows
            }
        }
    }
}

struct TagChip: View {
    let tag: Tag

    var body: some View {
        Text(tag.label)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tag.swiftUIColor.opacity(0.18), in: Capsule())
            .foregroundStyle(tag.swiftUIColor)
    }
}
