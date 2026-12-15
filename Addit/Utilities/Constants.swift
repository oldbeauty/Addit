import Foundation

enum Constants {
    // Google Cloud → Credentials → OAuth client ID (type: iOS), bound to
    // `tv.hollowpoint.addit`. An iOS client has no secret, so Google identifies
    // the app by its bundle ID — which means a new bundle ID always needs a new
    // client, and the two must change together. Keep in sync with Info.plist:
    // both `GIDClientID` and the reversed-client-ID URL scheme
    // `com.googleusercontent.apps.<id>`.
    static let googleClientID = "234191398888-58jmohlpegd1mir5jivla9e579rp6uh7.apps.googleusercontent.com"

    static let driveAPIBase = "https://www.googleapis.com/drive/v3"
    static let driveScope = "https://www.googleapis.com/auth/drive"

    /// Google hasn't finished verifying the OAuth client, so its sign-in opens
    /// on "Google hasn't verified this app" first. The heads-up before
    /// Google's screens (`GoogleHeadsUp`) says how to get past it. Set false
    /// the day Google approves Addit, and the card drops that step.
    static let googleReviewPending = true

    // MARK: - Microsoft / OneDrive
    // Azure app registration (portal.azure.com → App registrations).
    // Replace with the real Application (client) ID once registered.
    // The registration needs a "Mobile and desktop applications" platform
    // with `microsoftAuthRedirectURI` below as a redirect URI — a fixed
    // custom scheme, deliberately NOT the MSAL msauth.<bundleId> pattern,
    // so every contributor's per-developer bundle ID works against the
    // same registration with zero Azure changes.
    static let microsoftClientID = "a6388f0b-72f0-419a-912e-e55205dfbecb"
    /// /consumers tenant: personal Microsoft accounts only (OneDrive
    /// personal). Switch to /common if org accounts should work too.
    static let microsoftAuthorityBase = "https://login.microsoftonline.com/consumers/oauth2/v2.0"
    static let microsoftAuthRedirectURI = "addit-msauth://callback"
    static let microsoftAuthRedirectScheme = "addit-msauth"
    /// Files.ReadWrite.All (not plain Files.ReadWrite) so shared folders
    /// other people own are writable — the collaborative-album use case.
    static let microsoftScopes = "Files.ReadWrite.All User.Read offline_access"
    static let graphAPIBase = "https://graph.microsoft.com/v1.0"

    // MARK: - Legal
    // The two policy pages, published with the website rather than bundled in
    // the app: App Store Connect requires the privacy URL to be reachable on
    // its own, and a wording fix shouldn't need a build. Source lives in
    // `HollowpointTv/addit/{privacy,terms}/`. Both are linked from Settings.
    static let privacyPolicyURL = URL(string: "https://hollowpoint.tv/addit/privacy/")!
    static let termsOfUseURL = URL(string: "https://hollowpoint.tv/addit/terms/")!

    static let audioMimeTypes = [
        "audio/mpeg",
        "audio/mp4",
        "audio/x-m4a",
        "audio/aac",
        "audio/ogg",
        "audio/flac",
        "audio/x-flac",
        "audio/wav",
        "audio/x-wav",
        "audio/aiff",
        "audio/x-aiff",
        "audio/alac",
        "video/mp4"
    ]
}

/// `UserDefaults` keys shared between views that can't reach each other
/// directly. A key used in one place should stay a local literal; these are
/// here precisely because more than one file depends on the exact string.
enum AppStorageKey {
    /// The user chose "Use without an account" on the sign-in screen. Read by
    /// `AccountContainerView` (which store to hand out) and `ContentView`
    /// (whether to show the library or the sign-in screen).
    static let usesLocalOnly = "usesLocalOnly"

    /// The library has had its first look: Find Music in Drive was offered
    /// on a new, empty library, or the library was first seen with albums
    /// already in it (unless a shared link put them there: that holds the
    /// first look for later, `LibraryView.firstRunOwed`). Written by
    /// `LibraryView`, which offers it; cleared by Developer settings' Replay
    /// First Run (`SettingsView.swift`).
    static let hasOfferedMusicScan = "hasOfferedMusicScan"

    /// Developer settings asked to see the first run again, over whatever is
    /// in the library. `LibraryView` opens Find Music in Drive as on a first
    /// run and clears it.
    static let replaysFirstRun = "replaysFirstRun"

    /// The sign-in screen is up because Developer settings asked to see it
    /// again, not because nobody is signed in. `ContentView` shows it in
    /// place of the library while this is set; `SignInView` clears it on the
    /// way out — "just use local", or a sign-in that goes through. Stored,
    /// so a replay outlives a relaunch, and "just use local" is still there
    /// to end it.
    static let replaysSignIn = "replaysSignIn"

    /// Which way the library grid's labels go with the scroll — a
    /// `LibraryLabelEffect.rawValue`, picked in Developer settings and read
    /// by `LibraryView`.
    static let libraryLabelEffect = "libraryLabelEffect"

    /// Which of the three parallel libraries is on screen — a
    /// `StorageSource.rawValue`. `LibraryView` owns it, but every sign-in
    /// entry point writes it, because signing into a cloud is a request to
    /// *see* that cloud. `SignInView` is one of those entry points and can't
    /// reach `LibraryView`, which is what puts the key here.
    ///
    /// The value stays `"storageSource"`: it is a live user selection in
    /// everybody's `UserDefaults`, and renaming the key would silently reset
    /// every installed app to Google Drive.
    static let viewedLibrary = "storageSource"
}
