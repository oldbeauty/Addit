import SwiftUI

/// What an empty library shows: the grid it's about to become, with its
/// first slots holding the ways in.
///
/// It was a stock `ContentUnavailableView` — "No Albums Yet", "Tap + to add
/// folders" — which named the first step and left you to go and find it; then
/// (2026-12-11) a centred ornament over a title over two buttons, the empty
/// state every app has. Since 2026-12-12 (`DESIGN.md`, the first run being its
/// first work) it's a two-tone statement over the library's own grid —
/// Cosmos's 12pt gutters, square covers, their 12pt corners — whose first
/// slots are glass tiles that do the steps, and whose last ones are the room
/// the albums will fill. Teaching where the thing happens: the first album
/// lands where the tile that made it was.
struct LibraryEmptyState: View {
    enum Kind: Equatable {
        /// A cloud library. `canFindMusic`: the drive can search itself for
        /// songs (`CloudDriveService.supportsMusicScan`).
        case cloud(source: StorageSource, drive: String, canFindMusic: Bool)
        /// The Local library. `hasCloud`: an account is signed in already, so
        /// there's no sign-in to offer.
        case local(hasCloud: Bool)
    }

    let kind: Kind
    var findMusic: () -> Void = {}
    var chooseFolder: () -> Void = {}
    /// A pasted album link. Returns whether it was one.
    var openLink: (URL) -> Bool = { _ in false }
    var importFiles: () -> Void = {}
    var signIn: () -> Void = {}

    /// Set briefly when what was pasted isn't an album link.
    @State private var refusedPaste = false

    private enum Slot: Hashable {
        case findMusic(StorageSource, String)
        case chooseFolder, importFiles, signIn, link
        case room(Int)
    }

    private static let gutter = LibraryView.gridGutter
    private static let tile = RoundedRectangle(cornerRadius: Clearcoat.tileRadius, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(lead: "No albums yet.", rest: continuation)
                .typeRole(.display)
                .fixedSize(horizontal: false, vertical: true)
                // The library's labels sit 4pt in from their covers.
                .padding(.horizontal, Self.gutter + 4)

            let slots = self.slots
            GlassEffectContainer(spacing: 0) {
                VStack(spacing: Self.gutter) {
                    HStack(spacing: Self.gutter) {
                        slot(slots[0])
                        slot(slots[1])
                    }
                    HStack(spacing: Self.gutter) {
                        slot(slots[2])
                        slot(slots[3])
                    }
                }
            }
            .padding(.horizontal, Self.gutter)
            .padding(.top, 28)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var continuation: String {
        switch kind {
        case .cloud: "Any folder with songs in it can be one."
        case .local: "Songs you import from Files become one."
        }
    }

    /// Two rows of the grid: the ways in first, then the room they'll fill.
    private var slots: [Slot] {
        var ways: [Slot]
        switch kind {
        case .cloud(let source, let drive, let canFindMusic):
            ways = canFindMusic ? [.findMusic(source, drive), .chooseFolder] : [.chooseFolder]
            ways.append(.link)
        case .local(let hasCloud):
            ways = hasCloud ? [.importFiles] : [.importFiles, .signIn]
        }
        return ways + (ways.count..<4).map(Slot.room)
    }

    @ViewBuilder
    private func slot(_ slot: Slot) -> some View {
        switch slot {
        case .findMusic(let source, let drive):
            actionTile("Find music in \(drive)", action: findMusic) {
                StorageSourceLogo(source: source, scale: 40 / StorageSourceLogo.footprint(source).height)
            }
        case .chooseFolder:
            actionTile("Choose a folder", action: chooseFolder) {
                FolderRecordIcon(side: 56)
            }
        case .importFiles:
            actionTile("Import from Files", action: importFiles) {
                FolderRecordIcon(side: 56)
            }
        case .signIn:
            actionTile("Sign in to a drive", action: signIn) {
                HStack(spacing: 10) {
                    StorageSourceLogo(source: .googleDrive, scale: 28 / StorageSourceLogo.footprint(.googleDrive).height)
                    StorageSourceLogo(source: .oneDrive, scale: 28 / StorageSourceLogo.footprint(.oneDrive).height)
                }
            }
        case .link:
            linkTile
        case .room:
            room
        }
    }

    /// A way in, at a cover's size and corner: interactive glass — the dock's
    /// material — with its object at the top and its name at the bottom.
    private func actionTile<Icon: View>(
        _ title: String,
        action: @escaping () -> Void,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                icon()
                Spacer(minLength: 12)
                Text(title)
                    .typeRole(.headline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .aspectRatio(1, contentMode: .fit)
            .contentShape(Self.tile)
            .glassEffect(.regular.interactive(), in: Self.tile)
        }
        .buttonStyle(.plain)
    }

    /// For a link that came before the app did: tapped before Addit was
    /// installed, it opened in Safari, and tapping it again is a trip back to
    /// Messages. Apple's paste button, so reading the clipboard needs no
    /// permission prompt — the tap is the permission. A surface rather than
    /// glass: it's the quiet way in.
    private var linkTile: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(refusedPaste ? "That isn't a link to an album." : "Sent a link to an album?")
                .typeRole(.headline)
                .foregroundStyle(refusedPaste ? HierarchicalShapeStyle.secondary : HierarchicalShapeStyle.primary)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
            Spacer(minLength: 12)
            PasteButton(payloadType: String.self) { strings in
                Task { @MainActor in paste(strings) }
            }
            .buttonBorderShape(.capsule)
            .labelStyle(.titleOnly)
            .tint(Color(white: 0.24))
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .aspectRatio(1, contentMode: .fit)
        .background(Clearcoat.surface, in: Self.tile)
        .animation(Clearcoat.snappy, value: refusedPaste)
    }

    /// The room the albums will fill: a cover's edge, fading out downward.
    private var room: some View {
        Self.tile
            .strokeBorder(
                LinearGradient(colors: [Clearcoat.hairline, Clearcoat.hairline.opacity(0)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: 1
            )
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }

    private func paste(_ strings: [String]) {
        let url = strings.lazy
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .compactMap(URL.init(string:))
            .first
        if let url, openLink(url) { return }
        refusedPaste = true
        Task {
            try? await Task.sleep(for: .seconds(3))
            refusedPaste = false
        }
    }
}
