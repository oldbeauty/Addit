import SwiftUI
import UIKit

/// The page before Find Music's list on a first run: the idea shown before the
/// person's own folders are, in one picture and one sentence. Picked from a
/// canvas of mockups (E2, "a shelf of sleeves", 2026-12-13): rows of folders,
/// each with its album's cover rising out of a Liquid Glass front, fading down
/// the page so it reads as a whole Drive, not one folder.
///
/// One page, not a deck (`DESIGN.md`: no card-deck intros), and it's Find
/// Music's own first page rather than a screen in front of it: the search runs
/// behind it from the moment the sheet opens, so by the time "Find my albums"
/// is tapped the wait for the list is shorter or gone. Skip, in the toolbar,
/// still closes the whole first look.
///
/// Its button glows, and tapping it sends a wave of colour up the sheet that
/// brings the list in (`AlbumWaveOld`, `WaveEdgeGlow`), both in the covers' colours
/// (2026-12-13, the user's ask, after libraries.dev's "Distortion waves").
/// The one glow in the app: `DESIGN.md` otherwise has none.
struct FindMusicIntro: View {
    /// The coordinate space the wave is placed in: the page holding both this
    /// and the list.
    static let space = "findMusicPage"

    let accent: Color
    /// The button's centre in `space`, where the wave leaves from.
    let onContinue: (CGPoint) -> Void

    @State private var buttonFrame: CGRect = .zero

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SleeveShelf()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
            Text(lead: "Addit treats your Drive folders as albums.",
                 rest: "Edit, share, and collaborate.")
                .typeRole(.titleLarge)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
                .padding(.bottom, 28)
            // No trust line under it here (the user: fine print under the
            // button "looks like we're hiding something"); the list's footer
            // still says where the reading happens.
            Button("Find my albums") {
                onContinue(CGPoint(x: buttonFrame.midX, y: buttonFrame.midY))
            }
            .buttonStyle(Clearcoat.PrimaryButton(accent: accent))
            .background { ButtonAura() }
            .overlay { ButtonAura.rim.allowsHitTesting(false) }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: {
                buttonFrame = $0
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }
}

/// Light around Find my albums: the covers' colours turning slowly around it,
/// soft behind the button and fine along its edge. Still with Reduce Motion.
private struct ButtonAura: View {
    static let colours = AlbumWaveColours.loop

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.sixtyHertz(paused: reduceMotion)) { context in
            Capsule()
                .fill(AngularGradient(colors: Self.colours, center: .center,
                                      angle: Self.turn(at: context.date)))
                // Turned down 2026-12-14 at the user's ask (was -5, 14,
                // 0.75): a halo about half as strong and reaching less far.
                .padding(-3)
                .blur(radius: 11)
                .opacity(0.4)
        }
        .allowsHitTesting(false)
    }

    /// The same colours as a fine line along the button's edge.
    static var rim: some View {
        RimView()
    }

    /// A full turn every eight seconds.
    static func turn(at date: Date) -> Angle {
        .degrees(date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 8) * 45)
    }

    private struct RimView: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            TimelineView(.sixtyHertz(paused: reduceMotion)) { context in
                Capsule()
                    .strokeBorder(AngularGradient(colors: ButtonAura.colours, center: .center,
                                                  angle: ButtonAura.turn(at: context.date)),
                                  lineWidth: 1.5)
                    .opacity(0.9)
            }
        }
    }
}

/// The wave's colours: the shelf's covers, brightened, around a loop.
enum AlbumWaveColours {
    static let loop: [Color] = [
        Color(rgb: 0xFF7AA2), Color(rgb: 0xFF8C4D), Color(rgb: 0xF5D17A),
        Color(rgb: 0x52BDB8), Color(rgb: 0x9E75FF), Color(rgb: 0xFF7AA2),
    ]
}

/// The screen as it looks right now, as a picture: the rect, in the window's
/// coordinates (SwiftUI's `.global`). Drawn by UIKit from the window, so
/// Liquid Glass and scroll views come out as they look, which nothing drawn by
/// SwiftUI itself can do.
enum ScreenSnapshot {
    @MainActor
    static func image(of rect: CGRect) -> UIImage? {
        guard rect.width > 0, rect.height > 0,
              let window = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap(\.windows)
                .first(where: \.isKeyWindow)
        else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.traitCollection.displayScale
        format.opaque = true
        return UIGraphicsImageRenderer(bounds: rect, format: format).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
    }
}

/// The old screen as the wave crosses it (`albumWaveOld`, AlbumWave.metal):
/// its snapshot, leaning in, stretched, blurred and split into colour toward
/// the front, gone behind it under a trailing wash.
struct AlbumWaveOld: View, Animatable {
    let image: UIImage
    var progress: Double
    var anchor: CGPoint

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .visualEffect { [progress, anchor] view, proxy in
                view.layerEffect(
                    ShaderLibrary.albumWaveOld(.float2(proxy.size), .float2(anchor), .float(progress)),
                    maxSampleOffset: CGSize(width: 110, height: 110)
                )
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Light along the screen's edges, the wave's colours: it climbs the sides as
/// the wave rises (`rise`), then lingers and fades (`strength`). Concentric
/// with the sheet's corners, or the phone's when pushed.
struct WaveEdgeGlow: View, Animatable {
    var rise: Double
    var strength: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(rise, strength) }
        set { rise = newValue.first; strength = newValue.second }
    }

    var body: some View {
        let gradient = AngularGradient(colors: AlbumWaveColours.loop, center: .center)
        let top = 1 - rise * 1.25
        ZStack {
            ConcentricRectangle().stroke(gradient, lineWidth: 10).blur(radius: 12)
            ConcentricRectangle().stroke(gradient, lineWidth: 2).opacity(0.7)
        }
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: min(1, max(0, top))),
                                   .init(color: .black, location: min(1, max(0, top + 0.25)))],
                           startPoint: .top, endPoint: .bottom)
        }
        .opacity(strength)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// "Read on this phone, straight from Google Drive. Addit has no servers." —
/// under anything that reads someone's Drive, because "an app just read my
/// Drive" is the question anyone should ask.
struct DriveTrustLine: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "lock.fill")
                .imageScale(.small)
            Text("Read on this phone, straight from Google Drive. Addit has no servers.")
                .fixedSize(horizontal: false, vertical: true)
        }
        .typeRole(.footnote)
        .foregroundStyle(.tertiary)
    }
}

// MARK: - The shelf

/// Three rows of three sleeves, each row fainter than the one above and the
/// whole shelf fading out at the bottom. Sized to the room it's given: a
/// column is a third of the width, less the gaps, or less if the height
/// can't fit three rows of them.
private struct SleeveShelf: View {
    /// Stand-in covers: a first run has no albums of its own yet. The art is
    /// the colour, as everywhere (`DESIGN.md`), so these are the screen's
    /// only hues. Since 2026-12-14 they're nine pictures the user picked
    /// (`WelcomeCovers` in the asset catalog, 320 px, newest first); the
    /// drawn ones before them are `SleeveArt`, below, kept.
    private static let rows: [[String]] = [
        ["WelcomeCover1", "WelcomeCover2", "WelcomeCover3"],
        ["WelcomeCover4", "WelcomeCover5", "WelcomeCover6"],
        ["WelcomeCover7", "WelcomeCover8", "WelcomeCover9"],
    ]
    private static let rowOpacity: [Double] = [1, 0.75, 0.5]

    @State private var risen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let gap: CGFloat = 22
            // A sleeve is 1.13 columns tall and a row's pitch 1.45; three
            // rows, and the headroom, want about 4.15 columns of height.
            let column = min((proxy.size.width - gap * 2) / 3, proxy.size.height / 4.15)
            let pitch = column * 1.45
            let width = column * 3 + gap * 2
            // Room over the top row, inside the mask: a cover's tilt lifts
            // its top-right corner ~0.03 column above its sleeve, and the
            // mask ends at the frame, so without this the top row's corners
            // were shaved flat (the user: "the top 3 albums cut off").
            let headroom = column * 0.06
            ZStack(alignment: .topLeading) {
                ForEach(Self.rows.indices, id: \.self) { row in
                    ForEach(Self.rows[row].indices, id: \.self) { col in
                        Sleeve(cover: Self.rows[row][col], column: column,
                               risen: risen || reduceMotion)
                            .offset(x: CGFloat(col) * (column + gap), y: headroom + CGFloat(row) * pitch)
                            .opacity(Self.rowOpacity[row])
                            // Row by row, left to right: the covers come up out
                            // of their folders as the page arrives.
                            .animation(Clearcoat.morph.delay(0.12 + Double(row * 3 + col) * 0.045),
                                       value: risen)
                    }
                }
            }
            .frame(width: width, height: headroom + pitch * 2 + column * 1.13, alignment: .topLeading)
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0.62),
                                       .init(color: .black.opacity(0), location: 0.97)],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { risen = true }
    }
}

/// One folder with its album coming out of it: the folder's back as a
/// hairline silhouette with its tab, the cover, tilted, and a Liquid Glass
/// front over the cover's lower part, refracting it.
private struct Sleeve: View {
    /// The cover's image in the asset catalog.
    let cover: String
    let column: CGFloat
    let risen: Bool

    var body: some View {
        let side = column * 0.79
        ZStack(alignment: .topLeading) {
            FolderSilhouette()
                .fill(Color.white.opacity(0.035))
                .overlay { FolderSilhouette().stroke(Color.white.opacity(0.3), lineWidth: 1) }
                .frame(width: column, height: column * 0.85)
                .offset(y: column * 0.28)
            SleeveCover(name: cover, side: side)
                .rotationEffect(.degrees(-4))
                .offset(x: column * 0.104, y: risen ? 0 : column * 0.3)
            Color.clear
                .frame(width: column, height: column * 0.53)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .offset(y: column * 0.6)
        }
        .frame(width: column, height: column * 1.13, alignment: .topLeading)
    }
}

/// A folder's outline: a rounded body with a tab on its top left.
private struct FolderSilhouette: Shape {
    func path(in rect: CGRect) -> Path {
        let tabHeight = rect.height * 0.24
        let tabWidth = rect.width * 0.43
        let radius = min(12, rect.width * 0.11)
        var path = Path()
        path.addRoundedRect(in: CGRect(x: rect.minX, y: rect.minY + tabHeight,
                                       width: rect.width, height: rect.height - tabHeight),
                            cornerSize: CGSize(width: radius, height: radius), style: .continuous)
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + tabHeight + radius))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY),
                          control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + tabWidth - tabHeight * 0.6, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + tabWidth, y: rect.minY + tabHeight))
        return path
    }
}

/// A stand-in album cover from the asset catalog, as `SleeveArt` is drawn:
/// square, its corners and hairline the same.
private struct SleeveCover: View {
    let name: String
    let side: CGFloat

    var body: some View {
        Image(name)
            .resizable()
            .interpolation(.high)
            .scaledToFill()
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Clearcoat.hairline, lineWidth: 0.5)
            }
    }
}

/// A stand-in album cover: flat shapes on a ground, drawn at any size. The
/// shelf's covers until 2026-12-14; unused since, kept to go back to.
private struct SleeveArt: View {
    enum Kind { case nightSwim, arches, tidewater, nightBloom, lowOrbit, fern, staticBloom, paperMoon }

    let kind: Kind
    let side: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            ground
            shapes
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Clearcoat.hairline, lineWidth: 0.5)
        }
    }

    private var ground: Color {
        switch kind {
        case .nightSwim: Color(rgb: 0x0F3D46)
        case .arches: Color(rgb: 0xF1C6CF)
        case .tidewater: Color(rgb: 0xE8562A)
        case .nightBloom: Color(rgb: 0x3B1F5C)
        case .lowOrbit: Color(rgb: 0x14213D)
        case .fern: Color(rgb: 0x2F5233)
        case .staticBloom: Color(rgb: 0xD9A425)
        case .paperMoon: Color(rgb: 0xC9C3B8)
        }
    }

    /// A shape at fractions of the side: `x`, `y` its top left, `w`, `h` its size.
    private func at<S: View>(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
                             _ shape: S) -> some View {
        shape.frame(width: w * side, height: h * side).offset(x: x * side, y: y * side)
    }

    @ViewBuilder
    private var shapes: some View {
        let cream = Color(rgb: 0xF3E2C3)
        let ink = Color(rgb: 0x151515)
        switch kind {
        case .nightSwim:
            at(0.2, 0.16, 0.6, 0.6, Circle().fill(cream))
            at(0, 0.51, 1, 0.03, Rectangle().fill(ground))
            at(0, 0.58, 1, 0.04, Rectangle().fill(ground))
            at(0, 0.66, 1, 0.05, Rectangle().fill(ground))
            at(0, 0.76, 1, 0.24, Rectangle().fill(Color(rgb: 0x0B2E35)))
        case .arches:
            at(0.22, 0.26, 0.56, 0.74, UnevenRoundedRectangle(topLeadingRadius: side * 0.28, topTrailingRadius: side * 0.28)
                .fill(Color(rgb: 0x1E2A5A)))
            at(0.37, 0.42, 0.26, 0.58, UnevenRoundedRectangle(topLeadingRadius: side * 0.13, topTrailingRadius: side * 0.13)
                .fill(ground))
        case .tidewater:
            at(0.22, 0.22, 0.56, 0.56, Rectangle().fill(ink).rotationEffect(.degrees(14)))
            at(0.42, 0.42, 0.16, 0.16, Circle().fill(Color(rgb: 0xF4EDE1)))
        case .nightBloom:
            at(0.16, 0.14, 0.6, 0.6, Circle().fill(Color(rgb: 0xFF7AA2)))
            at(0, 0.73, 1, 0.006, Rectangle().fill(Color(rgb: 0xF4EDE1)))
            at(0.6, 0.48, 0.28, 0.28, Circle().fill(Color(rgb: 0xF4EDE1)))
        case .lowOrbit:
            at(0.23, 0.23, 0.54, 0.54, Circle().strokeBorder(cream, lineWidth: max(2, side * 0.045)))
            at(0.68, 0.26, 0.1, 0.1, Circle().fill(Color(rgb: 0xE8562A)))
        case .fern:
            ForEach([0.2, 0.46, 0.72], id: \.self) { x in
                at(x, 0, 0.08, 1, Rectangle().fill(Color(rgb: 0xE9E1C9)))
            }
        case .staticBloom:
            ForEach([0.18, 0.6], id: \.self) { x in
                ForEach([0.18, 0.6], id: \.self) { y in
                    at(x, y, 0.22, 0.22, Circle().fill(ink))
                }
            }
        case .paperMoon:
            at(0.24, 0.24, 0.52, 0.52, Circle().fill(ink))
            at(0.36, 0.18, 0.52, 0.52, Circle().fill(ground))
        }
    }
}

private extension Color {
    /// A colour from its 0xRRGGBB value, in sRGB.
    init(rgb: UInt32) {
        self.init(.sRGB,
                  red: Double((rgb >> 16) & 0xFF) / 255,
                  green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255)
    }
}
