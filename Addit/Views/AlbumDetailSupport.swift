import SwiftUI
import UIKit

// Supporting views for AlbumDetailView, split out for file size.

/// The playing track's name in an album's tracklist, lit the way a song is in
/// the chat (`SongMentionRenderer`): two shades flowing through the letters as
/// the phone tips, still when it's still (2026-12-04, the user's pick from ten
/// studies). The globe beside it (`GlobeBeatOrb`) says something is playing; this says
/// which, on the default accent too — white in dark mode, where an accent
/// title was the same white as every other name.
struct PlayingTrackName: View {
    let name: String

    @Environment(ThemeService.self) private var themeService
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var subscribed = false
    @State private var isOnScreen = false
    private let motion = MotionShine.shared

    var body: some View {
        let palette = SongChipPalette.forPlayingTrack(accent: themeService.accentColor, scheme: scheme)
        Text(name)
            .font(.uiBody.weight(.medium))
            .foregroundStyle(palette.color(at: 0))
            .customAttribute(SongMentionRun())
            .textRenderer(SongMentionRenderer(tilt: tilt, palette: palette))
            .animation(.easeOut(duration: 0.18), value: tilt)
            .fadingTruncation()
            .onAppear { isOnScreen = true; syncMotion(to: true) }
            .onDisappear { isOnScreen = false; syncMotion(to: false) }
            .onChange(of: isFrozen) { _, _ in syncMotion(to: isOnScreen) }
    }

    private var tilt: Double { isFrozen ? 0 : motion.gravityX }

    /// Reduce Motion, or Low Power Mode — the chat's rule, and `GlassRim`'s:
    /// the ink holds still, level.
    private var isFrozen: Bool { reduceMotion || PowerState.shared.isLowPower }

    /// `GlassRim`'s funnel: one subscription while on screen, never two, never
    /// released twice.
    private func syncMotion(to want: Bool) {
        let want = want && !isFrozen
        guard want != subscribed else { return }
        subscribed = want
        if want { motion.addConsumer() } else { motion.removeConsumer() }
    }
}

extension SongChipPalette {
    /// The playing track's ink, from the accent. In dark mode, the accent
    /// running to a lighter shade of itself, with the bubbles' faint bloom —
    /// except on white (the default), where there's nothing lighter to run to:
    /// there it's the silver of the other side of the chat, white at the crest.
    /// In light mode, the accent running a little lighter, no bloom.
    static func forPlayingTrack(accent: Color, scheme: ColorScheme) -> SongChipPalette {
        var r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1, a: CGFloat = 1
        UIColor(accent).getRed(&r, green: &g, blue: &b, alpha: &a)
        let ink = SIMD3(Double(r), Double(g), Double(b))
        if scheme == .dark {
            if ink.min() > 0.92 { return .forBubble(isMe: false, scheme: .dark) }
            return SongChipPalette(from: ink, to: ink + (1 - ink) * 0.6, glow: 0.25)
        }
        return SongChipPalette(from: ink, to: ink + (1 - ink) * 0.35, glow: 0)
    }
}

struct TrackRow: View {
    let track: Track
    let number: Int
    let isCurrentTrack: Bool
    let isPlaying: Bool
    let isCached: Bool
    var isLocal: Bool = false
    var onToggleCache: (() -> Void)?
    var onDownload: (() -> Void)?
    var onToggleHidden: (() -> Void)?
    var onSplit: (() -> Void)?
    var onShareLink: (() -> Void)?
    /// The playing-track globe's core colours, from the album's cover; `nil`
    /// for the orb's own.
    var orbColors: PlasmaOrbColors?
    /// Edit mode's version of the row; `nil` in view mode. The same row in
    /// both, so each part turns into its counterpart where it stands
    /// (`GlyphSwap`): the number into the trash, and the ⋯ shrinking away
    /// where the system's reorder knob comes in.
    var editing: Editing?

    struct Editing {
        /// The name as it stands in the edit.
        let name: String
        /// `nil` where the album can't be written: the number stays.
        let onDelete: (() -> Void)?
        let onRename: () -> Void
    }

    private var name: String { editing?.name ?? track.displayName }

    /// Which of the two modes the row draws, and whether its trash shows.
    private struct Look: Equatable {
        var editing = false
        var deletable = false
    }

    private var liveLook: Look {
        Look(editing: editing != nil, deletable: editing?.onDelete != nil)
    }

    /// Plain text, styled as the file size under the name. Phosphor readouts
    /// until 2026-12-04, when the user asked for the app's own font and grey
    /// (and for an hour that day, the titles' size). Shrinks rather than
    /// wraps when Dynamic Type outgrows the column.
    private var numberText: some View {
        Text("\(number)")
            .font(.uiCaption)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }

    var body: some View {
        FollowsInOwnAnimation(liveLook) { look in
            row(look)
        }
    }

    /// The row as `look` draws it; what it does goes by `editing` as it is.
    private func row(_ look: Look) -> some View {
        HStack(spacing: 12) {
            // Ranged left, not centered. Centering meant the column had no
            // fixed left edge — a single digit sat ~9pt right of the row's
            // own, and a double digit somewhere between — so nothing above
            // could line up with "the track numbers". Leading-aligning the
            // numbers gives the column one edge, which is the edge the album
            // title is ranged off. The 24pt width is unchanged, so no track
            // name moves.
            ZStack(alignment: .leading) {
                if look.deletable {
                    Button {
                        editing?.onDelete?()
                    } label: {
                        Image(systemName: "trash")
                            .font(.uiSubheadline)
                            .foregroundStyle(.red)
                            .frame(width: 24)
                    }
                    .buttonStyle(.plain)
                    .transition(.glyphSwap)
                } else if isCurrentTrack && !look.editing {
                    // The globe stands in for the number, centred on where the
                    // number's text is (2026-12-04, at the user's ask, for the
                    // fluid orb before it): the number is laid out unseen, so the
                    // column and the row keep their measure, and the globe is an
                    // overlay on it, which centres on the text itself — over a
                    // "1" or a "23", not the column. Twice the number's height,
                    // it reaches past the column; nothing on it takes a touch.
                    numberText
                        .hidden()
                        .overlay { GlobeBeatOrb(isPlaying: isPlaying, colors: orbColors) }
                        .transition(.glyphSwap)
                } else {
                    // Edit mode's too, where the album can't be written.
                    numberText
                        .foregroundStyle(track.isHidden ? Color.secondary.opacity(0.3) : .secondary)
                        .transition(.glyphSwap)
                }
            }
            .frame(width: 24, alignment: .leading)

            // Tapping the name renames it in edit mode. A button in both modes,
            // so nothing is swapped at the flip, but one that takes no touches
            // in view mode, where a tap goes through to the row and plays.
            Button {
                editing?.onRename()
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    if isCurrentTrack {
                        PlayingTrackName(name: name)
                    } else {
                        Text(name)
                            .font(.uiBody.weight(.medium))
                            .foregroundColor(track.isHidden ? Color.secondary.opacity(0.5) : .primary)
                            .fadingTruncation()
                    }

                    HStack(spacing: 4) {
                        if isCached {
                            // Small dot marks a downloaded/on-device track.
                            Circle()
                                .frame(width: 6, height: 6)
                                .foregroundColor(track.isHidden ? Color.secondary.opacity(0.3) : .secondary)
                        }
                        if let size = track.fileSize {
                            Text(formatFileSize(size))
                                .font(.uiCaption)
                                .foregroundColor(track.isHidden ? Color.secondary.opacity(0.3) : .secondary)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .allowsHitTesting(editing != nil)
            .accessibilityRemoveTraits(editing == nil ? .isButton : [])

            Spacer()

            if !look.editing {
                menu
                    .transition(.glyphSwap)
            }
        }
        .padding(.vertical, 8)
    }

    /// The ⋯: everything you can do to one track. View mode's; edit mode has
    /// the system's reorder knob in its place.
    private var menu: some View {
        Menu {
            // File info section
            Section {
                HStack {
                    if let date = track.formattedModifiedDate {
                        Text(date)
                            .font(.ui(9))
                    }
                    if track.formattedModifiedDate != nil && !track.fileExtension.isEmpty {
                        Divider()
                    }
                    if !track.fileExtension.isEmpty {
                        Text(track.fileExtension)
                            .font(.ui(9))
                    }
                }
                .frame(height: 10)
            }

            Button {
                onToggleHidden?()
            } label: {
                Label(track.isHidden ? "Unhide Track" : "Hide Track",
                      systemImage: track.isHidden ? "eye" : "eye.slash")
            }

            if let onShareLink {
                Button(action: onShareLink) {
                    Label("Share Link", systemImage: "link")
                }
            }

            Button {
                onDownload?()
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }

            if let onSplit {
                Button(action: onSplit) {
                    Label("Split Track", systemImage: "scissors")
                }
            }

            if !isLocal {
                Button {
                    onToggleCache?()
                } label: {
                    if isCached {
                        Label("Remove Offline Access", systemImage: "xmark.circle")
                    } else {
                        Label("Make Available Offline", systemImage: "arrow.down.circle")
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.uiSubheadline)
                .foregroundStyle(.primary)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
    }

    private func formatFileSize(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1_048_576.0
        return String(format: "%.1f MB", mb)
    }
}

struct DiscMarkerRow: View {
    let label: String
    /// Pre-formatted disc duration (e.g. "42:18" or "1:05:22"). `nil` when
    /// the underlying tracks haven't been measured yet — in that case the
    /// trailing side stays empty rather than showing "0:00".
    var duration: String? = nil
    /// Edit mode's: takes the marker out. Drawn where the length is, which
    /// gives way to it (`GlyphSwap`). `nil` in view mode.
    var onRemove: (() -> Void)? = nil

    var body: some View {
        FollowsInOwnAnimation(onRemove != nil) { editing in
            row(editing: editing)
        }
    }

    /// The row as edit mode or view mode draws it; the button's action goes
    /// by `onRemove` as it is.
    private func row(editing: Bool) -> some View {
        HStack(spacing: 8) {
            // Invisible mirror of the trailing piece. Kept in layout
            // (hidden, not omitted) so it reserves the same width as the
            // real one on the right — the two sides must have matching
            // fixed-width pieces for the flexible dividers to balance and
            // put the label at the true horizontal center.
            trailingPiece(editing: editing).hidden()

            // Use matching VStack{Divider()} constructs on both sides
            // (rather than Spacer on the left) so their flex behavior
            // is identical — Spacer and Divider don't share leftover
            // space equally in an HStack, which would push the label
            // off-center.
            VStack { Divider() }
                .opacity(0)

            Text(label)
                .font(.uiCaption)
                .foregroundStyle(.secondary)

            // Thin line from the label's right edge to the trailing piece.
            // When there's nothing there (no disc length measured, in view
            // mode) it's kept in the layout but hidden, so the label still
            // lands at the exact horizontal center.
            VStack { Divider() }
                .opacity(duration == nil && !editing ? 0 : 1)

            trailingPiece(editing: editing)
        }
        .padding(.vertical, 4)
    }

    /// The disc's length in view mode; the button that removes the marker in
    /// edit mode, in the same place.
    private func trailingPiece(editing: Bool) -> some View {
        ZStack(alignment: .trailing) {
            if editing {
                Button {
                    onRemove?()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.uiCaption)
                        .foregroundStyle(.tertiary)
                        // The duration's trailing offset, so the icon's right
                        // edge lines up with the disc's time.
                        .padding(.trailing, 7)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .transition(.glyphSwap)
            } else if let duration {
                durationText(duration)
                    .transition(.glyphSwap)
            }
        }
    }

    @ViewBuilder
    private func durationText(_ value: String) -> some View {
        // Styled as the disc label beside it (Phosphor readouts until
        // 2026-12-04, at the user's ask).
        Text(value)
            .font(.uiCaption)
            .foregroundStyle(.secondary)
            // Matches the per-row alignment used by the album total:
            // push the text's right edge to line up with each TrackRow's
            // ellipsis glyph (which sits ~7pt inside its 32pt frame,
            // with an 8pt row inset).
            .padding(.trailing, 7)
    }
}

/// Draws `content` with `value` as of the row's own last animation, not as it
/// arrives. The List redoes a track's or disc marker's cell when edit mode
/// flips (it gains or loses the reorder knob; see
/// `AlbumDetailView.listEditKick`), and a redone cell is redrawn without the
/// flip's animation, so a change carried in on the row's parameters lands in
/// one frame: on the simulator (2026-12-15) the trash and the ⋯ changed at
/// once while the header beside them morphed. A change the row makes to its
/// own state animates, so the row takes the new value into its own and
/// animates that. Off screen it follows without one, so a row scrolled back
/// in shows where things stand rather than catching up.
private struct FollowsInOwnAnimation<Value: Equatable, Content: View>: View {
    let value: Value
    let content: (Value) -> Content
    @State private var drawn: Value?
    @State private var isOnScreen = false

    init(_ value: Value, @ViewBuilder content: @escaping (Value) -> Content) {
        self.value = value
        self.content = content
    }

    var body: some View {
        content(drawn ?? value)
            .onAppear {
                isOnScreen = true
                take(value, animated: false)
            }
            .onDisappear { isOnScreen = false }
            .onChange(of: value) { _, new in
                take(new, animated: isOnScreen)
            }
    }

    /// The flip's own animation (`withAnimation`'s default), so a row keeps
    /// time with the header.
    private func take(_ new: Value, animated: Bool) {
        var transaction = Transaction(animation: animated ? .default : nil)
        transaction.disablesAnimations = !animated
        withTransaction(transaction) { drawn = new }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]
    /// UIActivityViewController dismisses *itself* — via its close button or
    /// once an activity finishes — without ever touching the SwiftUI
    /// `isPresented` binding that presented it. Nothing then flips the binding
    /// to false, so its cleanup closure never runs and the staged export file
    /// is stranded in tmp for good. This handler is the only signal SwiftUI
    /// gets; it fires on completion *and* on cancel.
    var onFinish: () -> Void = {}

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: activityItems,
                                                  applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in onFinish() }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// Sheet that lets the user pick a destination folder in a cloud account,
/// reusing the same browser used by CreateAlbumView.
struct ChooseDriveFolderSheet: View {
    /// Whose cloud to browse; `nil` for the active account.
    var provider: AccountProvider? = nil
    let onSelectParent: (_ parentId: String, _ markStarred: Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(CloudServiceRouter.self) private var cloudRouter
    @State private var selectedSource: FolderSource = .personal

    private var driveService: any CloudDriveService {
        guard let provider else { return cloudRouter.activeService }
        return cloudRouter.service(for: provider.storageSource)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Source", selection: $selectedSource) {
                    // Capability-driven: OneDrive has no "Starred", so the tab
                    // set follows the provider being browsed, not the active one.
                    ForEach(FolderSource.availableCases(for: driveService), id: \.self) { source in
                        Text(source.rawValue).tag(source)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                ParentFolderBrowserView(
                    folderId: nil,
                    folderName: selectedSource.rawValue,
                    source: selectedSource,
                    buttonLabel: "Save Here",
                    buttonIcon: "icloud.and.arrow.up",
                    provider: provider,
                    onSelectParent: { parentId, markStarred in
                        onSelectParent(parentId, markStarred)
                    }
                )
                .id(selectedSource)
            }
            .flatSlideNavigation()
            .navigationDestination(for: DriveItem.self) { folder in
                ParentFolderBrowserView(
                    folderId: folder.id,
                    folderName: folder.name,
                    source: selectedSource,
                    buttonLabel: "Save Here",
                    buttonIcon: "icloud.and.arrow.up",
                    provider: provider,
                    onSelectParent: { parentId, markStarred in
                        onSelectParent(parentId, markStarred)
                    }
                )
            }
            .navigationTitle("Save to Drive")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

/// Identifiable wrapper so a picked cover photo can drive the cropper's
/// `fullScreenCover(item:)`.
struct CoverCropItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

// MARK: - Download Progress Ring

/// Circular progress indicator sized to fit inside a toolbar button. The
/// surrounding `Button { } label: { ... }` in a `ToolbarItem` is what
/// gives this its liquid-glass shell on iOS 26 — the system styles the
/// button automatically when it lives in the nav-bar trailing group, so
/// we don't apply `.glassEffect()` here. We just draw the two concentric
/// rings (a faint track plus a stroked arc representing progress) and
/// let the toolbar do the rest.
struct DownloadProgressRing: View {
    /// 0…1 fill fraction.
    let progress: Double

    private var clamped: Double {
        max(0, min(1, progress))
    }

    var body: some View {
        ZStack {
            // Track ring — faint background that shows the unfilled
            // portion of the circumference.
            Circle()
                .stroke(Color.primary.opacity(0.22), lineWidth: 2.2)

            // Progress arc — drawn from 12 o'clock clockwise. `trim`
            // controls the fraction of the circumference that's drawn;
            // the `-90°` rotation moves the start point from the
            // default (3 o'clock) up to 12 o'clock so the ring fills
            // the way users expect from a clock face.
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(
                    Color.primary,
                    style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.25), value: clamped)
        }
        // ~17pt matches the visual weight of the SF Symbol glyphs the
        // adjacent toolbar buttons use, so the two buttons read as the
        // same family even though one is text-shaped and the other is
        // a custom drawing.
        .frame(width: 17, height: 17)
    }
}


/// The toolbar's one indicator for background work: an album's offline
/// download, or a transfer (duplicate / save to device).
///
/// It lives in both the library's toolbar and an album's, which is the point —
/// progress for both kinds already outlives the screen that started it
/// (`AudioCacheService.albumCacheProgress`, `TransferService.jobs`), but until
/// there was somewhere else to draw it, leaving the album page made it vanish
/// and the work looked like it had stopped.
///
/// `albumFolderId` scopes the download half to one album; `nil` — the library —
/// counts every download in flight.
struct ActivityRing: View {
    var albumFolderId: String?

    @Environment(AudioCacheService.self) private var cacheService
    @Environment(TransferService.self) private var transfers

    /// A transfer takes precedence: it's the one the user just started, and
    /// it's the slower of the two by a wide margin.
    private var fraction: Double? {
        if let job = transfers.active, job.total > 0 {
            return job.fraction
        }
        let runs: [AudioCacheService.AlbumCacheProgress]
        if let albumFolderId {
            runs = cacheService.albumCacheProgress[albumFolderId].map { [$0] } ?? []
        } else {
            runs = Array(cacheService.albumCacheProgress.values)
        }
        let total = runs.reduce(0) { $0 + $1.total }
        guard total > 0 else { return nil }
        let current = runs.reduce(0) { $0 + $1.current }
        return Double(current) / Double(total)
    }

    var body: some View {
        Group {
            if let fraction {
                Button {
                    // A visual affordance for now; cancel/details would hang
                    // off here.
                } label: {
                    DownloadProgressRing(progress: fraction)
                }
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: fraction != nil)
    }
}
