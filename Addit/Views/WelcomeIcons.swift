import SwiftUI

/// The two ornaments modelled for the first-run cards (gone since
/// 2026-12-11), kept for what replaced them. Shapes and lighting live in
/// `WelcomeIcons.metal`; these supply the clock.
///
/// Rocking rather than spinning, like the rest of the set — a folder turning
/// edge-on is a rectangle and a record turning edge-on is a line.

/// A folder with a record rising out of it — "folders are albums", drawn.
/// Unused since 2026-12-16, when the empty library's tiles it stood on went;
/// kept with the set.
struct FolderRecordIcon: View {
    var side: CGFloat = 80
    var period: Double = 11

    @State private var start = Date()

    var body: some View {
        TimelineView(.sixtyHertz) { timeline in
            let elapsed = timeline.date.timeIntervalSince(start)
            Rectangle()
                .fill(.white)
                .frame(width: side, height: side)
                .colorEffect(
                    ShaderLibrary.welcomeFolder(
                        .float2(side, side),
                        .float(2 * .pi * elapsed / period)
                    )
                )
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// The album a folder arrives as. Over the statement on Find Music in Drive
/// when a drive has no songs yet (`FindMusicView`).
struct RecordIcon: View {
    var side: CGFloat = 80
    var period: Double = 13

    @State private var start = Date()

    var body: some View {
        TimelineView(.sixtyHertz) { timeline in
            let elapsed = timeline.date.timeIntervalSince(start)
            Rectangle()
                .fill(.white)
                .frame(width: side, height: side)
                .colorEffect(
                    ShaderLibrary.welcomeRecord(
                        .float2(side, side),
                        .float(2 * .pi * elapsed / period)
                    )
                )
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}
