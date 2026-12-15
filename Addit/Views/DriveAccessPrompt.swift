import SwiftUI

/// The way back to a Google Drive that Addit can't reach — a sign-in with the
/// Drive box left unticked, or a library whose session is gone.
///
/// Google's consent screen gives Drive its own checkbox, unticked, and a
/// sign-in without it still succeeds — so this is the one mistake the sign-in
/// flow can't stop you making. The card says what happened, shows the box as
/// Google words it, and sends you back to Google. It sits over whatever is on
/// screen, because either can come from any route in: the sign-in screen,
/// adding an account from the library, a switch, or a relaunch — which, with
/// "use local" on, opens the library whether or not there's a session behind
/// it.
private struct DriveAccessPopup: View {
    let request: GoogleAuthService.DriveAccessRequest

    @Environment(CloudAuthCoordinator.self) private var authService
    @Environment(ThemeService.self) private var themeService
    /// Written on success for the same reason `SignInView` writes it: granting
    /// Drive is asking to see the Drive library, and this can be reached from
    /// the Local one.
    @AppStorage(AppStorageKey.viewedLibrary) private var viewedLibrary =
        StorageSource.googleDrive.rawValue

    @State private var isAsking = false
    @State private var outcome: GoogleAuthService.DriveAccessOutcome?

    private var isSignedOut: Bool { request.reason == .signedOut }

    private var title: String {
        isSignedOut ? "Sign in to Google again" : "Google Drive wasn't ticked"
    }

    private var copy: String {
        switch outcome {
        case .stillMissing:
            return "Still unticked. On Google's screen, tick the Drive box before you press Continue."
        case .failed(let message):
            return message
        default:
            if isSignedOut {
                return "Addit was signed out of \(request.email). Your library is still here, and plays again once you sign back in."
            }
            let who = request.email.isEmpty ? "You signed in" : "You signed in as \(request.email)"
            return "\(who), but Addit wasn't given your Drive, so nothing can play and no covers can load."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StorageSourceLogo(source: .googleDrive, scale: 36 / StorageSourceLogo.footprint(.googleDrive).height)
                .padding(.bottom, 18)

            Text(title)
                .typeRole(.title)
                .fixedSize(horizontal: false, vertical: true)

            Text(copy)
                .typeRole(.subhead)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .padding(.top, 8)

            Text(isSignedOut ? "If Google asks, keep this ticked:" : "On Google's screen, tick this:")
                .typeRole(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 20)

            DriveConsentRow()
                .padding(.top, 10)

            VStack(spacing: 2) {
                Button(isSignedOut ? "Sign in" : "Go to Google") { ask() }
                    .buttonStyle(Clearcoat.PrimaryButton(accent: themeService.accentColor))
                Button("Not now") { authService.dismissDriveAccessRequest() }
                    .buttonStyle(Clearcoat.QuietButton())
            }
            .disabled(isAsking)
            .padding(.top, 28)
        }
        .animation(Clearcoat.snappy, value: outcome)
    }

    private func ask() {
        isAsking = true
        Task {
            let result = await authService.grantDriveAccess()
            isAsking = false
            switch result {
            case .granted:
                viewedLibrary = StorageSource.googleDrive.rawValue
            case .cancelled:
                // Backing out of Google's screen changes nothing here — the
                // card is still the explanation.
                break
            case .stillMissing, .failed:
                outcome = result
            }
        }
    }
}

private struct DriveAccessPromptModifier: ViewModifier {
    @Environment(CloudAuthCoordinator.self) private var authService

    func body(content: Content) -> some View {
        // A tray (`DESIGN.md`). Its scrim is not a dismiss target: the way
        // out is "Not now", said on purpose, because out is a library that
        // doesn't work.
        content.clearcoatTray(isPresented: authService.driveAccessRequest != nil) {
            if let request = authService.driveAccessRequest {
                DriveAccessPopup(request: request)
                    // A new account is a new question, not the old card
                    // still saying "still unticked".
                    .id(request.id)
            }
        }
    }
}

extension View {
    /// Puts the Drive-access card up whenever a Google sign-in comes back
    /// without Drive. See `GoogleAuthService.driveAccessRequest`.
    func driveAccessPrompt() -> some View {
        modifier(DriveAccessPromptModifier())
    }
}

/// The Drive box on Google's consent screen, with Google's own words for it,
/// so the line here is the line there. Drawn in our ink, not Google's blue —
/// nothing we draw is blue (`DESIGN.md`) — as a surface inside the tray.
/// Shared by the card that catches a missed box (`DriveAccessPopup`) and the
/// one that says to tick it before Google asks (`GoogleHeadsUp`), so the two
/// can't show different boxes.
struct DriveConsentRow: View {
    /// Google's own words for the scope, so the line here is the line there.
    static let scopeLine = "See, edit, create, and delete all of your Google Drive files"

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(.white)
                .frame(width: 20, height: 20)
                .overlay {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black)
                }
            Text(Self.scopeLine)
                .typeRole(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Clearcoat.surface,
                    in: RoundedRectangle(cornerRadius: Clearcoat.insetRadius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Self.scopeLine)
    }
}
