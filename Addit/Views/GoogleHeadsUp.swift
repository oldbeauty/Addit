import SwiftUI

/// What Google's sign-in is about to put in front of you, said before it does.
///
/// Two of Google's screens are where a first sign-in most often goes wrong,
/// and neither is Addit's to change: the "Google hasn't verified this app"
/// warning, shown until Google finishes reviewing Addit
/// (`Constants.googleReviewPending`), and the Drive permission — a checkbox
/// that starts unticked, without which the sign-in still succeeds and leaves
/// a library where nothing plays. The Drive-access card (`DriveAccessPrompt`)
/// catches a missed box afterwards; this is so it isn't missed.
///
/// Shown before a phone's first Google account only (and in Developer
/// settings' sign-in replay): someone adding a third account has been
/// through it, and the Drive card is still there if they slip.
///
/// A tray (`clearcoatTray`, `DESIGN.md`): the steps are named the way Google
/// names its screens, so what's read here is what's seen there.
private struct GoogleHeadsUpTray: View {
    let onContinue: () -> Void
    let onCancel: () -> Void

    @Environment(ThemeService.self) private var themeService

    private var steps: Int { Constants.googleReviewPending ? 2 : 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StorageSourceLogo(source: .googleDrive, scale: 36 / StorageSourceLogo.footprint(.googleDrive).height)
                .padding(.bottom, 18)

            Text(lead: "Before Google.", rest: steps == 2
                 ? "Two of its screens trip people up."
                 : "One of its screens trips people up.")
                .typeRole(.title)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 20) {
                if Constants.googleReviewPending {
                    HeadsUpStep(number: 1, title: "Google hasn't verified this app") {
                        Text("Addit is still in Google's review. Tap \(Text("Advanced").foregroundStyle(.primary)), then \(Text("Go to Addit").foregroundStyle(.primary)).")
                    }
                }
                HeadsUpStep(number: steps, title: "Tick Google Drive", showsConsent: true) {
                    Text("It starts unticked, and without it nothing plays.")
                }
            }
            .padding(.top, 24)

            VStack(spacing: 2) {
                Button("Continue to Google", action: onContinue)
                    .buttonStyle(Clearcoat.PrimaryButton(accent: themeService.accentColor))
                Button("Not now", action: onCancel)
                    .buttonStyle(Clearcoat.QuietButton())
            }
            .padding(.top, 28)
        }
    }
}

/// One of Google's screens, by its own name: the number on a raised disc, the
/// name, what to do there, and for the Drive step the box as Google words it.
private struct HeadsUpStep<Detail: View>: View {
    let number: Int
    let title: String
    var showsConsent = false
    @ViewBuilder let detail: () -> Detail

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)")
                .font(.custom("Inter", size: 13, relativeTo: .footnote).weight(.semibold))
                .monospacedDigit()
                .frame(width: 24, height: 24)
                .background(Clearcoat.surfaceRaised, in: .circle)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .typeRole(.headline)
                detail()
                    .typeRole(.subhead)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if showsConsent {
                    DriveConsentRow()
                        .padding(.top, 8)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Puts the Google heads-up over this view; Continue closes it and calls
    /// `onContinue`, which starts the sign-in. `clearance` lifts the tray over
    /// the mini player, which the library can't cover (`clearcoatTray`).
    func googleHeadsUp(
        isPresented: Binding<Bool>,
        clearance: CGFloat = 0,
        onContinue: @escaping () -> Void
    ) -> some View {
        clearcoatTray(
            isPresented: isPresented.wrappedValue,
            clearance: clearance,
            // Out is only "not now" — nothing's been asked yet.
            onScrimTap: { isPresented.wrappedValue = false }
        ) {
            GoogleHeadsUpTray(
                onContinue: {
                    isPresented.wrappedValue = false
                    onContinue()
                },
                onCancel: { isPresented.wrappedValue = false }
            )
        }
    }
}
