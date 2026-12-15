import Foundation

/// The shape of a drive's file and folder IDs, checked wherever an ID arrives
/// from outside the drive's own answers (a share link, a song link in a chat)
/// before it can reach a request.
///
/// Anyone can write a link, and Addit puts IDs into Drive queries
/// (`'<id>' in parents`) and into request paths (`/files/<id>`,
/// `/drives/<drive>/items/<item>`). An ID carrying a quote could add a clause
/// to a query; one carrying `/`, `?` or `#` could aim a request somewhere else
/// in the API. Either would still run as the user, on what the user can
/// already reach, but a link has no business doing either, so a link whose ID
/// isn't shaped like an ID isn't a link (CASA 5.1). IDs that Drive and Graph
/// hand back themselves are taken as they come.
nonisolated enum CloudID {
    /// Drive's are URL-safe base64: letters, digits, `-` and `_`.
    private static let driveCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
    )

    /// Graph's add `!`, `.` and `~`: a personal drive's items read
    /// `E1AB2E3DECE00678!s979ba93f…` (older ones `…!123`), a work drive's
    /// `b!…` in URL-safe base64.
    private static let graphCharacters = driveCharacters.union(CharacterSet(charactersIn: "!.~"))

    /// Longer than any ID either drive issues; short enough that a link
    /// can't hand a request an essay.
    private static let maxLength = 256

    static func isValid(_ id: String, for source: StorageSource) -> Bool {
        switch source {
        case .googleDrive:
            return consists(id, of: driveCharacters)
        case .oneDrive:
            // Addit's are `driveId|itemId` (`OneDriveService`): two Graph IDs
            // and one `|`. A bare item ID is still addressable, in the signed-in
            // user's own drive.
            let parts = id.split(separator: "|", omittingEmptySubsequences: false)
            return parts.count <= 2 && parts.allSatisfy { consists($0, of: graphCharacters) }
        case .localStorage:
            return false
        }
    }

    private static func consists(_ id: some StringProtocol, of allowed: CharacterSet) -> Bool {
        !id.isEmpty && id.utf8.count <= maxLength && id.unicodeScalars.allSatisfy(allowed.contains)
    }
}
