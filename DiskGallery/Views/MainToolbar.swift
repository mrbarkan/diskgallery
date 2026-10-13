import SwiftUI
import DiskGalleryCore

/// The app-wide, user-customizable toolbar (Finder's "Customize Toolbar…" gives
/// reorder / add-remove / icon+label / small-size / persistence for free — we just
/// declare the items). Only global controls live here; view-specific ones are
/// declared by their view (`DriveToolbarItems`, `GalleryToolbarItems`) so they show
/// above the content they act on, and only there.
struct MainToolbar: CustomizableToolbarContent {
    let env: AppEnvironment

    var body: some CustomizableToolbarContent {
        @Bindable var prefs = env.viewPrefs

        ToolbarItem(id: "scan", placement: .primaryAction) {
            Button { env.chooseAndScan() } label: { Label("New Scan", systemImage: "externaldrive.badge.plus") }
                .help("Catalog a new drive or folder")
        }
        .defaultCustomization(.hidden)

        ToolbarItem(id: "hidden", placement: .primaryAction) {
            Toggle(isOn: $prefs.hideHidden) { Label("Hide Hidden", systemImage: "eye.slash") }
                .help("Hide dotfiles from the browser, Gallery, search, and duplicates")
        }
    }
}

/// Drive-browser controls: re-scan and compare scans for the selected drive.
struct DriveToolbarItems: ToolbarContent {
    let env: AppEnvironment

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button { if let v = env.currentVolumeSummary { env.rescan(volume: v) } }
                label: { Label("Re-scan", systemImage: "arrow.clockwise") }
                .disabled(!(env.currentVolumeSummary != nil && env.isSelectedVolumeConnected))
                .help("Scan the selected drive again")
            Button { env.changesVolume = env.currentVolumeSummary }
                label: { Label("Changes…", systemImage: "clock.arrow.2.circlepath") }
                .disabled(env.currentVolumeSummary?.latestSnapshotId == nil)
                .help("Compare this drive's scans")
        }
    }
}

/// Gallery controls: media filter, grouping, tile size, file-name labels.
struct GalleryToolbarItems: ToolbarContent {
    let env: AppEnvironment

    var body: some ToolbarContent {
        @Bindable var prefs = env.viewPrefs
        ToolbarItemGroup(placement: .primaryAction) {
            Picker("Filter", selection: $prefs.galleryFilter) {
                ForEach(GalleryFilter.allCases) { Text($0.label).tag($0) }
            }
            .help("Filter the Gallery by media type")
            Picker("Group", selection: $prefs.galleryGrouping) {
                ForEach(GalleryGrouping.allCases) { Text($0.label).tag($0) }
            }
            .help("Group the Gallery")
            Picker("Size", selection: $prefs.galleryTileSize) {
                Image(systemName: "square.grid.3x3").tag(GalleryTileSize.small)
                Image(systemName: "square.grid.2x2").tag(GalleryTileSize.large)
            }
            .pickerStyle(.segmented)
            .help("Large or small tiles")
            Toggle(isOn: $prefs.galleryShowLabels) { Label("Labels", systemImage: "textformat") }
                .help("Show file names under tiles")
        }
    }
}
