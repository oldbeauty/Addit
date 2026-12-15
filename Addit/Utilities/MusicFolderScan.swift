import Foundation

/// Find Music in Drive's search: every audio file the account can see,
/// newest change first, grouped by the folder it sits in. A folder with songs
/// directly inside is exactly what Addit adds as an album, so the groups are
/// the albums on offer — found for you rather than browsed for.
///
/// Drive is read a page (1,000 files) at a time and what's known is shown as
/// it arrives: the readout's counts climb and folders land while the rest is
/// still being read, so a big drive is never a blank wait. Folders are looked
/// up in the order their newest song turns up, which is newest first, so the
/// list is already in order as it grows and nothing on it moves. Reading stops
/// at `pageLimit` pages; sorted newest first, what's left unread is the
/// drive's oldest audio.
@Observable
final class MusicFolderScan {
    struct Found: Identifiable, Equatable {
        let info: MusicFolderInfo
        /// Songs counted directly inside it so far. Climbs while pages are
        /// still arriving.
        var songCount: Int
        /// When its newest song changed: what the list is in order of, since
        /// music in progress is music somebody touched lately.
        let latestChange: Date?
        var id: String { info.folder.id }
    }

    enum Phase: Equatable {
        case reading
        case done
        case failed(String)
    }

    private(set) var phase: Phase = .reading
    /// Audio files read so far.
    private(set) var filesRead = 0
    /// Folders on offer, newest change first.
    private(set) var found: [Found] = []
    /// Reading stopped at `pageLimit` with more of the drive left.
    private(set) var stoppedEarly = false

    /// 10,000 files.
    static let pageLimit = 10
    /// Folders looked up and offered at most; past it, Choose a Folder.
    static let folderLimit = 150
    /// Waits before asking again for a page that failed for a passing reason.
    private static let retryDelays: [Double] = [1, 2, 4]

    /// Bumped by each run. A run writes only while it's the latest, so one
    /// that has been replaced can't paint its ending over the one on screen.
    @ObservationIgnored private var generation = 0

    func run(on service: any CloudDriveService) async {
        generation += 1
        let run = generation
        phase = .reading
        filesRead = 0
        found = []
        stoppedEarly = false

        var counts: [String: Int] = [:]
        var newest: [String: Date] = [:]
        // Folders seen and not yet looked up, in the order seen.
        var waiting: [String] = []
        var lookedUp = 0
        var pageToken: String?
        var pages = 0
        #if DEBUG
        let started = Date()
        #endif
        do {
            repeat {
                let page = try await Self.page(after: pageToken, on: service)
                guard run == generation else { return }
                for file in page.files where Self.isSong(file) {
                    filesRead += 1
                    guard let folder = file.parents?.first else { continue }
                    if counts[folder] == nil {
                        waiting.append(folder)
                        newest[folder] = file.modifiedTime.flatMap(Self.date(from:))
                    }
                    counts[folder, default: 0] += 1
                }
                for index in found.indices {
                    found[index].songCount = counts[found[index].id] ?? found[index].songCount
                }
                let batch = Array(waiting.prefix(max(0, Self.folderLimit - lookedUp)))
                waiting.removeFirst(batch.count)
                lookedUp += batch.count
                try await lookUp(batch, on: service, counts: counts, newest: newest, run: run)
                guard run == generation else { return }
                pageToken = page.nextPageToken
                pages += 1
            } while pageToken != nil && pages < Self.pageLimit
            stoppedEarly = pageToken != nil
            phase = .done
            #if DEBUG
            print("[Scan] \(filesRead) files, \(counts.count) folders, \(found.count) offered, "
                + "\(pages) pages\(stoppedEarly ? " (stopped early)" : ""), "
                + String(format: "%.2f s", Date().timeIntervalSince(started)))
            #endif
        } catch {
            // Stopped isn't failed. The sheet went away mid-read, or a newer
            // run took over — and a stopped request comes back as a URL error,
            // not a `CancellationError`, which is how the first cut put
            // "Couldn't read your Drive" over a search still running
            // (2026-12-12).
            guard run == generation, !Self.isCancellation(error) else { return }
            #if DEBUG
            print("[Scan] failed: \(error)")
            #endif
            phase = .failed(Self.message(for: error))
        }
    }

    /// One page, asked for again when the failure was a passing one — a
    /// connection that dropped, Drive busy or briefly refusing, a token that
    /// expired on the way. The first request of a launch meets all of those
    /// most (cold connections, everything else syncing), and a search that
    /// gives up on its first page is a failure screen where the person
    /// expected to wait. The page is read-only, so asking twice is safe.
    private static func page(after token: String?, on service: any CloudDriveService) async throws -> DriveFileListResponse {
        var tries = 0
        while true {
            do {
                return try await service.listAudioEverywhere(pageToken: token)
            } catch {
                guard tries < retryDelays.count, isTransient(error), !isCancellation(error) else { throw error }
                #if DEBUG
                print("[Scan] page failed (\(error)); asking again in \(retryDelays[tries]) s")
                #endif
                try await Task.sleep(for: .seconds(retryDelays[tries]))
                tries += 1
            }
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled || Task.isCancelled
    }

    /// Worth asking again: the network, or Drive in a moment it'll get over.
    /// A 403 is on the list because Drive sends its per-user rate limit as
    /// one as often as a 429.
    private static func isTransient(_ error: Error) -> Bool {
        if let urlError = error as? URLError {
            return [.timedOut, .networkConnectionLost, .notConnectedToInternet,
                    .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
                    .secureConnectionFailed, .resourceUnavailable].contains(urlError.code)
        }
        switch error as? DriveError {
        case .rateLimited?, .serverError?, .invalidResponse?, .unauthorized?, .forbidden?:
            return true
        default:
            return false
        }
    }

    /// Looks `ids` up four at a time and adds the ones to offer, in order.
    private func lookUp(
        _ ids: [String], on service: any CloudDriveService,
        counts: [String: Int], newest: [String: Date], run: Int
    ) async throws {
        var start = 0
        while start < ids.count {
            try Task.checkCancellation()
            guard run == generation else { return }
            let chunk = Array(ids[start..<min(start + 4, ids.count)])
            // Four, not more: enough to keep a big drive moving, few enough
            // to stay clear of Drive's per-user rate limit.
            async let first = Self.folder(at: 0, of: chunk, on: service)
            async let second = Self.folder(at: 1, of: chunk, on: service)
            async let third = Self.folder(at: 2, of: chunk, on: service)
            async let fourth = Self.folder(at: 3, of: chunk, on: service)
            let infos = await [first, second, third, fourth]
            guard run == generation else { return }
            for info in infos {
                guard let info else { continue }
                found.append(Found(
                    info: info,
                    songCount: counts[info.folder.id] ?? 0,
                    latestChange: newest[info.folder.id]
                ))
            }
            start += chunk.count
        }
    }

    /// The folder at `index` of `chunk` — or `nil` past its end, for one this
    /// account can't see into (a shared file's folder that isn't shared), or
    /// for one not to offer. A lookup that fails loses one row, not the list.
    private static func folder(
        at index: Int, of chunk: [String], on service: any CloudDriveService
    ) async -> MusicFolderInfo? {
        guard index < chunk.count else { return nil }
        return try? await service.musicFolder(id: chunk[index])
    }

    /// A file the search counts: audio an album would play, less video. Drive
    /// files some `.m4a`s as `video/mp4`, which is why albums take that type
    /// at all, but an `.mp4` in a drive is nearly always a video, and a folder
    /// of phone videos isn't an album to offer.
    static func isSong(_ file: DriveItem) -> Bool {
        file.isAudio && !(file.mimeType == "video/mp4" && file.fileExtension == "mp4")
    }

    private static func date(from string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }

    private static func message(for error: Error) -> String {
        if let urlError = error as? URLError,
           [.notConnectedToInternet, .networkConnectionLost, .timedOut].contains(urlError.code) {
            return "Couldn't reach Google Drive. Check the connection and try again."
        }
        switch error as? DriveError {
        case .rateLimited?:
            return "Google Drive is busy. Try again in a minute."
        case .unauthorized?, .forbidden?:
            return "Google Drive didn't let Addit look. Try again, or choose a folder instead."
        default:
            return "Couldn't read your Drive. \(error.localizedDescription)"
        }
    }
}
