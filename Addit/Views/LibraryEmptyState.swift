import SwiftUI

/// What an empty library shows: the grid it's about to become, waiting — its
/// covers' edges as hairlines, cleared around two lines that say where the
/// first step is — and nothing else.
///
/// It was a stock `ContentUnavailableView` ("No Albums Yet", "Tap + to add
/// folders from Google Drive"); for a day (2026-12-11) a centred ornament over
/// a title over two buttons; then (2026-12-12) a two-tone statement over glass
/// tiles that did the steps, with a paste-a-link tile. The user wasn't a fan of
/// the tiles (2026-12-16): they liked the old one more, "but a modern twist is
/// not a bad idea" — no gimmicky text, and far simpler than the welcome. This
/// was G of the ten drawn then: the old words, with the library's own grid as
/// the twist. What the tiles did is all in + (Find Music for good), and signing
/// in from Local is in the account menu.
///
/// Fills the size it's given and never scrolls; it sits in a scroll view only
/// because switching libraries slides the new one's scroll view in
/// (`slideArrival`).
struct LibraryEmptyState: View {
    enum Kind: Equatable {
        /// A cloud library, by the drive's name.
        case cloud(drive: String)
        case local
    }

    let kind: Kind

    private static let gutter = LibraryView.gridGutter
    private static let cell = RoundedRectangle(cornerRadius: Clearcoat.tileRadius, style: .continuous)

    /// The clearing's radii, as fractions of the width and the height: clear
    /// out to `clearTo` of them, the grid at full strength by their rim.
    private static let clearingWidth: CGFloat = 0.58
    private static let clearingHeight: CGFloat = 0.40
    private static let clearTo: CGFloat = 0.35
    /// The grid's strength outside the clearing.
    private static let gridStrength: Double = 0.9
    /// How far up from the bottom the grid starts to fade out.
    private static let fadeHeight: CGFloat = 150

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            ZStack {
                waitingGrid(in: size)
                    .mask { clearing(around: centre, in: size) }
                    .mask { fade(in: size) }
                    .accessibilityHidden(true)
                words
                    .position(centre)
            }
        }
    }

    private var words: some View {
        VStack(spacing: 8) {
            Text("No albums yet")
                .typeRole(.titleLarge)
                .foregroundStyle(.primary)
            Text(hint)
                .typeRole(.subhead)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 36)
        .accessibilityElement(children: .combine)
    }

    private var hint: String {
        switch kind {
        case .cloud(let drive): "Tap + to add folders from \(drive)"
        case .local: "Tap + to import songs from your iPhone"
        }
    }

    /// The library's own grid — its columns, gutters and first row's place
    /// (`LibraryView.gridColumnCount`, `gridPadding`) — as bare covers' edges,
    /// rows enough to fill the height.
    private func waitingGrid(in size: CGSize) -> some View {
        let gutter = Self.gutter
        let columns = LibraryView.gridColumnCount(for: size.width)
        let side = max(1, (size.width - CGFloat(columns + 1) * gutter) / CGFloat(columns))
        let rows = max(1, Int(((size.height - LibraryView.gridPadding) / (side + gutter)).rounded(.up)))
        return VStack(spacing: gutter) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(spacing: gutter) {
                    ForEach(0..<columns, id: \.self) { _ in
                        Self.cell
                            .strokeBorder(Clearcoat.hairline, lineWidth: 1)
                            .frame(width: side, height: side)
                    }
                }
            }
        }
        .padding(.top, LibraryView.gridPadding)
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    /// Ink everywhere but an ellipse around the words, clear at its heart and
    /// full by its rim.
    private func clearing(around centre: CGPoint, in size: CGSize) -> some View {
        Rectangle()
            .fill(.black.opacity(Self.gridStrength))
            .overlay {
                EllipticalGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: Self.clearTo),
                        .init(color: .clear, location: 1),
                    ],
                    center: .center,
                    startRadiusFraction: 0,
                    endRadiusFraction: 0.5
                )
                .frame(width: 2 * Self.clearingWidth * size.width,
                       height: 2 * Self.clearingHeight * size.height)
                .position(centre)
                .blendMode(.destinationOut)
            }
            .compositingGroup()
    }

    /// The grid going out before the dock, as the rows would go under it.
    private func fade(in size: CGSize) -> some View {
        let start = max(0, 1 - Self.fadeHeight / max(size.height, 1))
        return LinearGradient(
            stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: start),
                .init(color: .clear, location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}
