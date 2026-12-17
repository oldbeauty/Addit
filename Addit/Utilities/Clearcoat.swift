import SwiftUI

/// Clearcoat — the kit for `DESIGN.md`, Addit's design language since
/// 2026-12-12: a dark stage where the art is the only colour, Liquid Glass for
/// whatever floats over it, gloss and chrome light on objects, and type that's
/// precise and quiet. Every value here is a token there; change both or
/// neither.
///
/// It replaces Phosphor (`Phosphor.swift`) for new work: no pixel type, no
/// ice-cyan, no glow. The first run — the empty library, Find Music in Drive,
/// the heads-up before Google and the Drive card — was the first thing built
/// entirely to it. The rest of the app moves over a screen at a time.
enum Clearcoat {
    // MARK: Colour

    /// Groups, chips, quiet tiles: a surface, never a box. No shadow under it.
    static let surface = Color.white.opacity(0.06)
    /// A surface on a surface — the step discs on a tray.
    static let surfaceRaised = Color.white.opacity(0.10)
    /// The covers' edge (`GlassRim`'s base line in dark).
    static let hairline = Color.white.opacity(0.12)
    /// Between rows of a group: fainter than an edge, since it divides
    /// rather than outlines.
    static let divider = Color.white.opacity(0.08)
    /// Behind a tray.
    static let scrim = Color.black.opacity(0.4)
    /// The tint that makes a tray's glass smoked glass, so text on it reads
    /// over anything — the role the player's contrast panels play under its.
    static let smoke = Color.appBackground.opacity(0.55)

    // MARK: Shape

    /// Covers, and the tiles that stand in for them.
    static let tileRadius: CGFloat = 12
    /// A surface inside a tray: concentric with `trayRadius` at the tray's
    /// 24pt padding.
    static let insetRadius: CGFloat = 14
    /// A group of rows on a sheet.
    static let groupRadius: CGFloat = 20
    /// Trays — the expanded player's own corner, so a tray reads as its kin.
    static let trayRadius: CGFloat = 38
    /// Every full-width button.
    static let buttonHeight: CGFloat = 52

    // MARK: Motion

    /// Anything that grows, rises or settles: the player pill's own spring.
    static let morph = Animation.spring(response: 0.45, dampingFraction: 0.85)
    /// A change of state that isn't movement: a selection, a label swapping.
    static let snappy = Animation.snappy(duration: 0.22)
    /// Pages crossing the screen: a push's own duration and curve
    /// (`FlatSlideAnimator`), for anything that moves like one — the library
    /// to an album, one library to the next, Yours to Shared.
    static let slide = Animation.timingCurve(0.33, 1, 0.68, 1, duration: FlatSlideAnimator.duration)
}

// MARK: - One control turning into another

/// A control giving way to its counterpart in the same place — edit mode's ⋯
/// for shuffle, ⊕ for play, a track's trash for its number, a row's ⋯ for the
/// reorder knob: the old glyph shrinks and blurs away as the new one grows out
/// of the same point, the way a symbol's own Replace effect morphs between two
/// symbols that share no shapes. Whatever the two share, a ring, is drawn
/// outside them and holds still. Under Reduce Motion, a cross-fade.
///
/// Rides the transaction that inserts and removes the two, so a mode flip's
/// own animation times it.
struct GlyphSwap: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(GlyphSwapPhase(isIdentity: phase.isIdentity))
    }
}

private struct GlyphSwapPhase: ViewModifier {
    let isIdentity: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let still = isIdentity || reduceMotion
        content
            .scaleEffect(still ? 1 : 0.5)
            .blur(radius: still ? 0 : 3)
            .opacity(isIdentity ? 1 : 0)
    }
}

extension Transition where Self == GlyphSwap {
    /// See `GlyphSwap`.
    static var glyphSwap: GlyphSwap { GlyphSwap() }
}

// MARK: - Type

/// A rung of the type ramp: face, size, weight and the tracking that goes
/// with that size. Neither bundled face tracks itself the way SF does, so
/// tracking lives with the size here rather than at each call.
///
/// Headlines and hero numbers are BDO Grotesk, whose dense forms give the big
/// moments a voice; everything you read is Inter, the face the library and the
/// player already speak.
struct TypeRole {
    let font: Font
    let tracking: CGFloat

    private static func headlineFace(_ size: CGFloat, _ style: Font.TextStyle, _ tracking: CGFloat) -> TypeRole {
        TypeRole(font: .custom("BDO Grotesk", size: size, relativeTo: style).weight(.semibold), tracking: tracking)
    }

    private static func textFace(_ size: CGFloat, _ weight: Font.Weight, _ style: Font.TextStyle, _ tracking: CGFloat) -> TypeRole {
        TypeRole(font: .custom("Inter", size: size, relativeTo: style).weight(weight), tracking: tracking)
    }

    /// A count that is the screen's subject, the way a balance is a bank's.
    static let heroNumber = headlineFace(56, .largeTitle, -1.7)
    /// A screen's statement.
    static let display = headlineFace(32, .largeTitle, -0.8)
    /// A sheet's statement.
    static let titleLarge = headlineFace(26, .title, -0.52)
    /// A tray's statement.
    static let title = headlineFace(22, .title2, -0.35)

    /// A step's or a tile's name, and every button.
    static let headline = textFace(17, .semibold, .headline, -0.22)
    static let body = textFace(17, .regular, .body, -0.22)
    /// A name in a list.
    static let callout = textFace(16, .medium, .callout, -0.18)
    /// Explanations under a statement.
    static let subhead = textFace(15, .regular, .subheadline, -0.13)
    /// A group's name. The library's album titles are this size and weight.
    static let label = textFace(15, .medium, .subheadline, -0.13)
    /// The line above a hero number — what's being counted, and whether it's
    /// still counting.
    static let eyebrow = textFace(13, .medium, .footnote, -0.04)
    static let footnote = textFace(13, .regular, .footnote, -0.04)
    static let caption = textFace(12, .regular, .caption, 0)
}

extension View {
    /// Sets a rung of the type ramp: its font and its tracking together.
    func typeRole(_ role: TypeRole) -> some View {
        font(role.font).tracking(role.tracking)
    }

    /// The light that runs across a label while work is in progress. Off, or
    /// with Reduce Motion, the label just sits there.
    func shimmering(_ active: Bool) -> some View {
        modifier(Shimmer(active: active))
    }
}

extension Text {
    /// A two-tone statement: what is, in the primary ink, then what to do
    /// about it, in grey — one sentence after the other at one size.
    /// "No songs yet. Folders with songs in them show up here."
    init(lead: String, rest: String) {
        self.init("\(Text(lead).foregroundStyle(.primary)) \(Text(rest).foregroundStyle(.secondary))")
    }
}

private struct Shimmer: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// One pass of the light, start to finish.
    private static let period: Double = 1.8

    @ViewBuilder
    func body(content: Content) -> some View {
        if active && !reduceMotion {
            content.overlay {
                TimelineView(.sixtyHertz) { context in
                    let phase = (context.date.timeIntervalSinceReferenceDate / Self.period)
                        .truncatingRemainder(dividingBy: 1)
                    GeometryReader { geo in
                        let band = max(48, geo.size.width * 0.4)
                        LinearGradient(
                            colors: [.white.opacity(0), .white.opacity(0.9), .white.opacity(0)],
                            startPoint: .leading, endPoint: .trailing
                        )
                        .frame(width: band)
                        .offset(x: -band + (geo.size.width + band) * phase)
                    }
                }
                // The light shows only where the letters are.
                .mask(content)
                .allowsHitTesting(false)
            }
        } else {
            content
        }
    }
}

// MARK: - Buttons

extension Clearcoat {
    /// The one thing to do: the accent, filled, full width, with light along
    /// its top edge — the clear coat over the colour. Its label takes
    /// `legibleForeground`, so a pale accent gets black text.
    struct PrimaryButton: ButtonStyle {
        let accent: Color

        func makeBody(configuration: Configuration) -> some View {
            Face(configuration: configuration, accent: accent)
        }

        private struct Face: View {
            let configuration: ButtonStyleConfiguration
            let accent: Color
            @Environment(\.isEnabled) private var isEnabled

            var body: some View {
                configuration.label
                    .typeRole(.headline)
                    .foregroundStyle(accent.legibleForeground)
                    .frame(maxWidth: .infinity)
                    .frame(height: Clearcoat.buttonHeight)
                    .background {
                        Capsule()
                            .fill(accent)
                            // Gloss over the top half, and a rim lit from
                            // above: on a white accent both vanish, on a
                            // colour they read as candy.
                            .overlay {
                                Capsule().fill(LinearGradient(
                                    stops: [.init(color: .white.opacity(0.16), location: 0),
                                            .init(color: .white.opacity(0), location: 0.55)],
                                    startPoint: .top, endPoint: .bottom
                                ))
                            }
                            .overlay {
                                Capsule().strokeBorder(LinearGradient(
                                    stops: [.init(color: .white.opacity(0.45), location: 0),
                                            .init(color: .white.opacity(0), location: 0.5),
                                            .init(color: .black.opacity(0.10), location: 1)],
                                    startPoint: .top, endPoint: .bottom
                                ), lineWidth: 1)
                            }
                    }
                    .contentShape(Capsule())
                    .scaleEffect(configuration.isPressed ? 0.97 : 1)
                    .opacity(isEnabled ? 1 : 0.45)
                    .animation(.easeOut(duration: configuration.isPressed ? 0.08 : 0.18), value: configuration.isPressed)
            }
        }
    }

    /// The other thing to do: clear, interactive Liquid Glass — the dock's
    /// material — at the primary button's size.
    struct GlassButton: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            Face(configuration: configuration)
        }

        private struct Face: View {
            let configuration: ButtonStyleConfiguration
            @Environment(\.isEnabled) private var isEnabled

            var body: some View {
                configuration.label
                    .typeRole(.headline)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: Clearcoat.buttonHeight)
                    .contentShape(Capsule())
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .opacity(isEnabled ? 1 : 0.45)
            }
        }
    }

    /// A way out or a way around: words in grey that brighten under the finger.
    struct QuietButton: ButtonStyle {
        var alignment: Alignment = .center

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .typeRole(.callout)
                .foregroundStyle(configuration.isPressed ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: alignment)
                .contentShape(Rectangle())
        }
    }
}

// MARK: - Segmented

extension Clearcoat {
    /// A choice between a few views of one thing — Yours and Shared, say. A
    /// surface capsule holds the segments; the chosen one sits on a glass
    /// thumb that flows to the next when it's chosen (`glassEffectID`, the
    /// same morph as the dock's + becoming the search field). Names in
    /// `label`, each count after its name in grey, tabular and rolling.
    struct Segmented<Value: Hashable>: View {
        struct Segment {
            let value: Value
            let name: String
            var count: Int?
        }

        @Binding var selection: Value
        let segments: [Segment]
        /// How the thumb moves: with whatever the choice moves, so the two
        /// arrive together.
        var animation: Animation = Clearcoat.morph

        @Namespace private var glass
        /// Taps only, so a choice made for the person (a list switching
        /// itself) doesn't buzz in their hand.
        @State private var taps = 0

        var body: some View {
            GlassEffectContainer(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(segments, id: \.value) { segment in
                        button(segment)
                    }
                }
                .padding(4)
                .background(Clearcoat.surface, in: Capsule())
            }
            .sensoryFeedback(.selection, trigger: taps)
            .accessibilityElement(children: .contain)
        }

        private func button(_ segment: Segment) -> some View {
            let isOn = segment.value == selection
            return Button {
                guard !isOn else { return }
                taps += 1
                withAnimation(animation) { selection = segment.value }
            } label: {
                face(segment, isOn: isOn)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }

        /// The glass goes on the label itself, never on a layer behind it: a
        /// container draws its glass in one pass over everything that isn't a
        /// glass view's own content, so glass on a background covered the very
        /// name it was meant to sit under.
        @ViewBuilder
        private func face(_ segment: Segment, isOn: Bool) -> some View {
            let label = HStack(spacing: 6) {
                Text(segment.name)
                    .typeRole(.label)
                    .foregroundStyle(isOn ? AnyShapeStyle(Color.white) : AnyShapeStyle(.secondary))
                if let count = segment.count {
                    Text(count, format: .number)
                        .typeRole(.footnote)
                        .foregroundStyle(isOn ? AnyShapeStyle(Color.white.opacity(0.7)) : AnyShapeStyle(.tertiary))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(count)))
                        .animation(Clearcoat.snappy, value: count)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .contentShape(Capsule())

            if isOn {
                label
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .glassEffectID("thumb", in: glass)
            } else {
                label
            }
        }
    }
}

// MARK: - Tray

extension View {
    /// A tray: smoked Liquid Glass that rises from the bottom, where the
    /// player lives, over a scrim — the expanded player's corner, inset and
    /// spring, so it reads as the same family. `clearance` lifts it over
    /// whatever is pinned to the bottom of the screen above this view (the
    /// mini player, from inside the library). A tap on the scrim calls
    /// `onScrimTap`; with none, the scrim only blocks.
    func clearcoatTray<Tray: View>(
        isPresented: Bool,
        clearance: CGFloat = 0,
        onScrimTap: (() -> Void)? = nil,
        @ViewBuilder tray: @escaping () -> Tray
    ) -> some View {
        modifier(TrayPresenter(isPresented: isPresented, clearance: clearance,
                               onScrimTap: onScrimTap, tray: tray))
    }
}

private struct TrayPresenter<Tray: View>: ViewModifier {
    let isPresented: Bool
    let clearance: CGFloat
    let onScrimTap: (() -> Void)?
    let tray: () -> Tray

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            // A stable container for the transitions to run in, and one
            // animation for the scrim and the tray together.
            ZStack(alignment: .bottom) {
                if isPresented {
                    Clearcoat.scrim
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { onScrimTap?() }
                        .accessibilityHidden(true)
                        .transition(.opacity)

                    let shape = RoundedRectangle(cornerRadius: Clearcoat.trayRadius, style: .continuous)
                    VStack(alignment: .leading, spacing: 0) {
                        tray()
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 28)
                    .padding(.bottom, 14)
                    .frame(maxWidth: 520, alignment: .leading)
                    .glassEffect(.regular.tint(Clearcoat.smoke), in: shape)
                    .contentShape(shape)
                    .accessibilityAddTraits(.isModal)
                    // The pill's own insets: 8 from the sides, 4 off the bottom.
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4 + clearance)
                    .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(Clearcoat.morph, value: isPresented)
        }
    }
}
