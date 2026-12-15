import SwiftUI
import SwiftData
import UIKit

/// Find Music in Drive: the folders in this account's Drive that already have
/// songs in them, offered as albums to add. It's the first thing a new, empty
/// library shows, and it stays in the + menu for good after that.
///
/// It replaced a four-card intro (2026-12-11) that explained "folders are
/// albums" in the abstract and then left an empty library, with the real first
/// step behind + → Add Existing → a folder tree that doesn't say which
/// folders hold music. Here the idea is shown with the person's own folders,
/// and acting on it is the same tap as reading it.
///
/// A first run opens on one page before the list (`FindMusicIntro`,
/// 2026-12-13): the idea in a picture and a sentence, with the search
/// already running behind it. The list then cements it with their folders.
///
/// Drawn to `DESIGN.md` (2026-12-12, the first screen that was): the count of
/// folders found is the screen's hero number and rolls as the search finds
/// them, the line above it shimmers while the search runs, and the folders sit
/// in a quiet group behind a Yours / Shared selector, with their song counts
/// on the right, like amounts.
///
/// What it reads goes from the phone straight to Google — Addit has no
/// servers — and the footer says so, because "an app just read my Drive" is
/// the question anyone should ask.
struct FindMusicView: View {
    /// Opened by the library itself, on a new and empty one: the way out
    /// says Skip rather than Cancel.
    var isFirstRun = false
    /// Pushed onto the library's stack instead of shown as a sheet. That's
    /// how the first look held back for a song link arrives, once the song is
    /// playing: the mini player stands in front of pages, where a sheet would
    /// cover it, so the song stays in reach (2026-12-12).
    var isPushed = false
    /// Not here? The library opens Add Existing once this has closed.
    let onChooseFolder: () -> Void
    /// The albums just made, in list order, for the library to go to.
    let onAdded: ([Album]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CloudServiceRouter.self) private var cloudRouter
    @Environment(CloudAuthCoordinator.self) private var authService
    @Environment(ThemeService.self) private var themeService

    @State private var scan = MusicFolderScan()
    @State private var selection: Set<String> = []
    /// Folders already albums in this library: listed, dimmed, not offered.
    @State private var existing: Set<String> = []
    /// Set while the chosen folders are being made into albums.
    @State private var adding: (done: Int, total: Int)?
    @State private var addFailure: String?
    /// Bumped by Try Again, which reruns the search.
    @State private var attempt = 0
    /// Albums made by this sheet, for the haptic that says they landed.
    @State private var madeCount = 0
    /// Which folders the list shows: the account's own, or ones shared with it.
    @State private var scope: Scope = .yours
    /// Set once the selector has been touched: from then on the list stays
    /// where the person put it.
    @State private var scopeChosen = false
    /// Past the first run's opening page (`FindMusicIntro`).
    @State private var introDone = false
    /// The wave carrying that page into the list is running: the live list
    /// under a snapshot of the page, which the wave crosses (`AlbumWaveOld`).
    @State private var waving = false
    /// How far the wave has gone, 0 to 1, and where it left from.
    @State private var wave = 0.0
    @State private var waveOrigin: CGPoint = .zero
    /// The page as it was at the tap, for the wave to cross.
    @State private var oldShot: UIImage?
    /// Where the page is in the window, for the snapshot.
    @State private var pageFrame: CGRect = .zero
    /// The list's blur as it arrives under the wave, and the light along the
    /// edges: how far up it has climbed, and how bright it still is.
    @State private var listBlur = 0.0
    @State private var edgeRise = 0.0
    @State private var edgeGlow = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Scope: Hashable { case yours, shared }

    private var accent: Color { themeService.accentColor }

    private func folders(in scope: Scope) -> [MusicFolderScan.Found] {
        scan.found.filter { $0.info.isSharedWithMe == (scope == .shared) }
    }

    /// Rows a tap can pick in the list on screen: found, on this side of the
    /// selector, and not already an album. Select all picks these; picks on
    /// the other side stay picked.
    private var visibleOffered: [MusicFolderScan.Found] {
        folders(in: scope).filter { !existing.contains($0.id) }
    }

    /// Done, and nothing found: the screen is a statement, not a count.
    private var foundNothing: Bool {
        scan.phase == .done && scan.found.isEmpty
    }

    /// Still reading, and nothing to show yet: the screen is a wait, and says
    /// what it's waiting on.
    private var isGathering: Bool {
        scan.phase == .reading && scan.found.isEmpty
    }

    /// A first run opens on the idea, one picture and one sentence, before
    /// the list (2026-12-13, at the user's ask: the list cements what the
    /// page shows straight up). The search runs behind it all along.
    private var showsIntro: Bool {
        isFirstRun && !introDone
    }

    var body: some View {
        Group {
            if isPushed {
                // Skip stands where back would be.
                page.navigationBarBackButtonHidden(true)
            } else {
                // The app's top edge, at the sheet's top: blur and fade
                // behind the handle and buttons as the list scrolls under.
                // Pushed, the library's destination gives it the page's.
                NavigationStack { page.sheetTopBlur() }
            }
        }
        // The sheet's; a pushed page has nothing for these to do.
        .presentationDragIndicator(.visible)
        // Mid-add, a swipe down would close on half a batch.
        .interactiveDismissDisabled(adding != nil)
        .sensoryFeedback(.selection, trigger: selection)
        .sensoryFeedback(.success, trigger: madeCount)
        .animation(Clearcoat.snappy, value: selection.isEmpty)
        .task(id: attempt) {
            existing = existingFolderIds()
            await scan.run(on: cloudRouter.activeService)
        }
        // Nothing of their own, but some shared: show what there is, once
        // the search is done — never mid-search, where the list would jump
        // sides under a reader — and never over a choice they made.
        .onChange(of: scan.phase) { _, phase in
            guard phase == .done, !scopeChosen, scope == .yours,
                  folders(in: .yours).isEmpty, !folders(in: .shared).isEmpty else { return }
            withAnimation(Clearcoat.slide) { scope = .shared }
        }
    }

    /// The screen itself: in its own navigation as a sheet, in the
    /// library's when pushed. On a first run, its opening page comes first,
    /// and its button sends a wave up the sheet that brings the list in over
    /// it (`startWave`).
    private var page: some View {
        ZStack {
            if !showsIntro {
                content
                    .blur(radius: listBlur)
            }
            if showsIntro {
                FindMusicIntro(accent: accent) { origin in startWave(from: origin) }
            }
            if waving, let oldShot {
                AlbumWaveOld(image: oldShot, progress: wave, anchor: waveOrigin)
            }
        }
        .coordinateSpace(.named(FindMusicIntro.space))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pageFrame = $0 }
        .overlay {
            // In from the tap, at nothing, so the climb has a bottom to start
            // from; out as it finishes fading.
            if waving || edgeGlow > 0 {
                WaveEdgeGlow(rise: edgeRise, strength: edgeGlow)
                    .ignoresSafeArea()
            }
        }
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.7), trigger: waving) { old, new in !old && new }
        // Not clipped: the list scrolls up under the top bar's blur, and the
        // sheet's own edges cut the pages as they cross.
        .appBackground()
        // A bar, not an inset: the list goes soft under the button rather
        // than meeting it at an edge — the system's scroll edge effect.
        .safeAreaBar(edge: .bottom) { addBar }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(isFirstRun ? "Skip" : "Cancel") { dismiss() }
                    .disabled(adding != nil)
            }
            // Select all, not a Select mode as Add Existing has: every row
            // here already carries its mark, so the screen is always picking
            // (tried as Add Existing's Select 2026-12-13, put back 12-15 at
            // the user's ask).
            ToolbarItem(placement: .primaryAction) {
                let pickable = visibleOffered.map(\.id)
                if !showsIntro, !waving, pickable.count > 1 {
                    let allPicked = pickable.allSatisfy(selection.contains)
                    Button(allPicked ? "Select none" : "Select all") {
                        if allPicked {
                            selection.subtract(pickable)
                        } else {
                            selection.formUnion(pickable)
                        }
                    }
                    .disabled(adding != nil)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .alert("Some folders weren't added", isPresented: Binding(
            get: { addFailure != nil },
            set: { if !$0 { addFailure = nil } }
        )) {
            Button("OK", role: .cancel) { addFailure = nil }
        } message: {
            Text(addFailure ?? "")
        }
    }

    /// The first page into the list, after libraries.dev's "Distortion waves":
    /// the page is swapped for a snapshot of itself with the live list under
    /// it, then the page leans toward the button, a dome of colour rises from
    /// the button and carries it off, the list sharpens as it arrives, and
    /// light runs up the edges and lingers. About 1.35 s, the edges' light 1.6
    /// more. With Reduce Motion, or no snapshot, a fade.
    private func startWave(from origin: CGPoint) {
        guard !waving else { return }
        guard !reduceMotion, let shot = ScreenSnapshot.image(of: pageFrame) else {
            withAnimation(Clearcoat.snappy) { introDone = true }
            return
        }
        oldShot = shot
        waveOrigin = origin
        wave = 0
        listBlur = 18
        edgeRise = 0
        waving = true
        introDone = true
        Task {
            // A frame for the snapshot and the list to be on screen before
            // anything moves: started in the pass that adds them, the wave
            // would have no 0 to animate from.
            try? await Task.sleep(for: .milliseconds(20))
            withAnimation(.linear(duration: 1.35)) {
                wave = 1
            } completion: {
                finishWave()
            }
            withAnimation(.easeOut(duration: 0.3).delay(0.1)) { edgeGlow = 1 }
            withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 1.1).delay(0.15)) { edgeRise = 1 }
            withAnimation(.easeOut(duration: 0.8).delay(0.6)) { listBlur = 0 }
            // Never left mid-wave if the completion doesn't come.
            try? await Task.sleep(for: .seconds(2.2))
            finishWave()
        }
    }

    private func finishWave() {
        guard waving else { return }
        waving = false
        oldShot = nil
        listBlur = 0
        withAnimation(.easeOut(duration: 1.6)) { edgeGlow = 0 }
    }

    /// The list, or the wait before it.
    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !isGathering {
                    header
                    results
                    footer
                }
            }
            // Full width whatever it holds. Empty while gathering, it was
            // only its 40pt of padding wide, the scroll view took that
            // width, and the gathering screen over it was squeezed into a
            // strip down the middle, a syllable a line (2026-12-12).
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if isGathering {
                gathering
                    .transition(.opacity)
            }
        }
        .animation(Clearcoat.snappy, value: isGathering)
    }

    // MARK: - Gathering

    /// The wait before the first folder: the app's spinner, in the middle,
    /// saying what it's doing and counting the songs it has read so the wait
    /// visibly goes somewhere — and, since it's reading someone's Drive, where
    /// the reading happens.
    private var gathering: some View {
        VStack(spacing: 20) {
            LoadingIndicator(size: .large)
            VStack(spacing: 6) {
                Text("Gathering your folders")
                    .typeRole(.title)
                Text(scan.filesRead == 0
                     ? "Looking through your Drive for songs"
                     : "\(scan.filesRead.formatted()) songs read so far")
                    .typeRole(.subhead)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(scan.filesRead)))
                    .animation(Clearcoat.snappy, value: scan.filesRead)
            }
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            trustLine
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .padding(.bottom, 12)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Header

    @ViewBuilder
    private var header: some View {
        switch scan.phase {
        case .failed(let message):
            VStack(alignment: .leading, spacing: 0) {
                Text("Couldn't read your Drive")
                    .typeRole(.titleLarge)
                Text(message)
                    .typeRole(.subhead)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                Button("Try again") { attempt += 1 }
                    .buttonStyle(Clearcoat.GlassButton())
                    .padding(.top, 24)
            }
            .padding(.top, 12)
        case .done where scan.found.isEmpty:
            VStack(alignment: .leading, spacing: 0) {
                RecordIcon(side: 72)
                    .padding(.bottom, 14)
                Text(lead: "No songs yet.", rest: "Folders with songs in them show up here.")
                    .typeRole(.titleLarge)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Make an album from the library's + and add songs from this phone, or choose a folder below.")
                    .typeRole(.subhead)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
            .padding(.top, 4)
        default:
            counter
        }
    }

    /// The search as a count: folders found, set like a balance, rolling up as
    /// pages arrive, and over it the songs read so far.
    private var counter: some View {
        let folders = scan.found.count
        return VStack(alignment: .leading, spacing: 0) {
            eyebrow
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(folders, format: .number)
                    .typeRole(.heroNumber)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(folders)))
                Text(folders == 1 ? "folder with songs" : "folders with songs")
                    .typeRole(.title)
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
            .padding(.top, 2)
            .animation(Clearcoat.morph, value: folders)
            Text("Each one can be an album. Pick the ones you want.")
                .typeRole(.subhead)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
    }

    /// What's being counted, and whether it still is: the light runs across
    /// it until the search is done.
    private var eyebrow: some View {
        let songs = scan.filesRead
        let status = scan.phase == .reading ? "Reading your Drive" : "Your Drive"
        return Text("\(status) · \(songs.formatted()) \(songs == 1 ? "song" : "songs")")
            .typeRole(.eyebrow)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(songs)))
            .animation(Clearcoat.snappy, value: songs)
            .shimmering(scan.phase == .reading)
    }

    // MARK: - Results

    @ViewBuilder
    private var results: some View {
        if case .failed = scan.phase {
            EmptyView()
        } else if !scan.found.isEmpty {
            Clearcoat.Segmented(
                selection: Binding(
                    get: { scope },
                    set: { scopeChosen = true; scope = $0 }
                ),
                segments: [
                    .init(value: .yours, name: "Yours", count: folders(in: .yours).count),
                    .init(value: .shared, name: "Shared", count: folders(in: .shared).count),
                ],
                animation: Clearcoat.slide
            )
            .padding(.top, 24)

            pages
                .padding(.top, 14)
        }
    }

    /// Both lists, side by side as a push's two pages are: the one shown in
    /// place, the other a screen's width off to its own side — Yours to the
    /// left, Shared to the right — so a choice slides them across together,
    /// edge to edge, on a push's duration and curve (2026-12-12, the user's
    /// ask: "cross screen like the library view to album view"). The one off
    /// screen takes no height, so the page is as tall as the list on it and
    /// grows or shrinks to the next one as they cross.
    private var pages: some View {
        ZStack(alignment: .topLeading) {
            ForEach([Scope.yours, Scope.shared], id: \.self) { side in
                let shown = side == scope
                let away: CGFloat = side == .yours ? -1 : 1
                page(side)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: shown ? nil : 0, alignment: .top)
                    .visualEffect { content, proxy in
                        content.offset(x: shown ? 0 : away * proxy.size.width)
                    }
                    .allowsHitTesting(shown)
                    .accessibilityHidden(!shown)
            }
        }
        // Cut at the screen's edges, not the margins, as a push's pages are.
        .clipped()
        .padding(.horizontal, -20)
        .animation(Clearcoat.slide, value: scope)
    }

    @ViewBuilder
    private func page(_ side: Scope) -> some View {
        let items = folders(in: side)
        if items.isEmpty {
            Text(emptyLine(for: side))
                .typeRole(.subhead)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .padding(.top, 4)
        } else {
            list(items)
        }
    }

    /// For a side with nothing on it (yet).
    private func emptyLine(for side: Scope) -> String {
        let yet = scan.phase == .reading ? " yet" : ""
        return side == .yours
            ? "No folders of your own with songs\(yet)."
            : "Nothing shared with you has songs\(yet)."
    }

    private func list(_ items: [MusicFolderScan.Found]) -> some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                row(item)
                if item.id != items.last?.id {
                    Rectangle()
                        .fill(Clearcoat.divider)
                        .frame(height: 0.5)
                        // From the name's edge, not the group's.
                        .padding(.leading, 54)
                }
            }
        }
        .background(Clearcoat.surface,
                    in: RoundedRectangle(cornerRadius: Clearcoat.groupRadius, style: .continuous))
    }

    private func row(_ item: MusicFolderScan.Found) -> some View {
        let added = existing.contains(item.id)
        let picked = selection.contains(item.id)
        return Button {
            if picked { selection.remove(item.id) } else { selection.insert(item.id) }
        } label: {
            HStack(spacing: 14) {
                PickMark(isOn: picked, isAdded: added, accent: accent)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(item.info.folder.name)
                            .typeRole(.callout)
                            .foregroundStyle(.primary)
                            .fadingTruncation()
                        Text(item.songCount == 1 ? "1 song" : "\(item.songCount) songs")
                            .typeRole(.footnote)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .fixedSize()
                    }
                    detail(item, added: added)
                        .typeRole(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(added || adding != nil)
        .opacity(added ? 0.45 : 1)
        .transition(.opacity)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    /// "From Jamie · 2 days ago" — whose, and how lately. How much is on the
    /// right of the name.
    private func detail(_ item: MusicFolderScan.Found, added: Bool) -> Text {
        var who: String?
        if added {
            who = "Already an album"
        } else if let owner = item.info.ownerName, !owner.isEmpty {
            who = "From \(owner)"
        } else if item.info.isSharedByMe {
            who = "Shared"
        }
        guard let changed = item.latestChange else { return Text(who ?? "In your Drive") }
        guard let who else { return Text(changed, format: .relative(presentation: .named)) }
        return Text("\(who) · \(changed, format: .relative(presentation: .named))")
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 18) {
            if scan.stoppedEarly {
                Text("Read the newest \((MusicFolderScan.pageLimit * 1000).formatted()) songs. Older folders are in Choose a folder.")
                    .typeRole(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // The way around: the screen's main way forward when nothing was
            // found, a quiet one beside a list.
            if foundNothing {
                Button("Choose a folder", action: chooseFolder)
                    .buttonStyle(Clearcoat.GlassButton())
                    .disabled(adding != nil)
            } else {
                Button("Not here? Choose a folder", action: chooseFolder)
                    .buttonStyle(Clearcoat.QuietButton(alignment: .leading))
                    .disabled(adding != nil)
            }
            trustLine
        }
        .padding(.top, foundNothing ? 28 : 24)
    }

    private var trustLine: some View {
        DriveTrustLine()
    }

    private func chooseFolder() {
        onChooseFolder()
        dismiss()
    }

    // MARK: - Adding

    @ViewBuilder
    private var addBar: some View {
        if !selection.isEmpty || adding != nil {
            Button {
                Task { await addSelected() }
            } label: {
                HStack(spacing: 10) {
                    if let adding {
                        ProgressView()
                            .tint(accent.legibleForeground)
                        Text("Adding \(min(adding.done + 1, adding.total)) of \(adding.total)")
                    } else {
                        Text(selection.count == 1 ? "Add 1 album" : "Add \(selection.count) albums")
                    }
                }
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(selection.count)))
                .animation(Clearcoat.snappy, value: selection.count)
            }
            .buttonStyle(Clearcoat.PrimaryButton(accent: accent))
            // Not `disabled`: mid-add it's working, and dimmed it would look
            // like it had stopped.
            .allowsHitTesting(adding == nil)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// Makes each chosen folder an album, in the list's order, one at a time:
    /// both drives rate-limit, and a batch of parallel listings is how an add
    /// turns into a wall of refusals (`FolderBrowserView.addSelected`, same
    /// reason). Each folder is listed again for its tracks — the search
    /// counted songs, it didn't keep them, and an album wants its whole
    /// listing in order.
    private func addSelected() async {
        let chosen = scan.found.filter { selection.contains($0.id) }
        guard !chosen.isEmpty else { return }
        // As `AddAlbumView.addToLibrary` stamps them: the active account, and
        // the provider that routes every later call for the album.
        let service = cloudRouter.activeService
        let accountId = authService.userEmail.map { AccountManager.storageIdentifier(for: $0) }
        let source = authService.activeProvider.storageSource
        let importer = AlbumImporter(driveService: service, modelContext: modelContext)

        var made: [Album] = []
        var missed: [String] = []
        for (index, item) in chosen.enumerated() {
            adding = (index, chosen.count)
            do {
                let files = try await service.listAudioFiles(inFolder: item.id).files
                guard !files.isEmpty else {
                    missed.append(item.info.folder.name)
                    continue
                }
                let album = try importer.insert(
                    folder: item.info.folder, audioFiles: files,
                    accountId: accountId, storageSource: source
                )
                Task { await importer.finishImport(of: album, audioFiles: files) }
                made.append(album)
                existing.insert(item.id)
            } catch {
                missed.append(item.info.folder.name)
            }
        }
        adding = nil
        selection.removeAll()
        if !made.isEmpty {
            madeCount += made.count
            onAdded(made)
        }

        guard !missed.isEmpty else {
            dismiss()
            return
        }
        let names = missed.prefix(4).joined(separator: ", ")
        let more = missed.count > 4 ? ", and \(missed.count - 4) more" : ""
        addFailure = "Couldn't add \(names)\(more). Try again, or add them from Choose a folder."
    }

    private func existingFolderIds() -> Set<String> {
        let accountId = authService.userEmail.map { AccountManager.storageIdentifier(for: $0) }
        let descriptor = FetchDescriptor<Album>(predicate: #Predicate { $0.accountId == accountId })
        let albums = (try? modelContext.fetch(descriptor)) ?? []
        return Set(albums.map(\.googleFolderId))
    }
}

/// The pick on a row: an empty ring, or the accent filling it from the centre
/// with a little give, a tick on top. A folder that's already an album gets a
/// quiet tick of its own.
private struct PickMark: View {
    let isOn: Bool
    let isAdded: Bool
    let accent: Color

    var body: some View {
        ZStack {
            if isAdded {
                Circle().fill(Clearcoat.surfaceRaised)
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
            } else {
                Circle()
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 1.5)
                    .opacity(isOn ? 0 : 1)
                Circle()
                    .fill(accent)
                    .scaleEffect(isOn ? 1 : 0.3)
                    .opacity(isOn ? 1 : 0)
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(accent.legibleForeground)
                    .scaleEffect(isOn ? 1 : 0.3)
                    .opacity(isOn ? 1 : 0)
            }
        }
        .frame(width: 24, height: 24)
        .animation(.spring(response: 0.3, dampingFraction: 0.62), value: isOn)
    }
}
