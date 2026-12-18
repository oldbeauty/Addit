import Foundation
import AVFoundation
import MediaPlayer
import SwiftUI
import SwiftData
import Accelerate
import UIKit

enum RepeatMode {
    case off, all, one
}

@Observable
final class AudioPlayerService {
    var cacheService: AudioCacheService?
    var albumArtService: AlbumArtService?

    var queue: [Track] = []
    var currentIndex: Int = 0
    var isPlaying: Bool = false
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var isShuffleOn: Bool = false
    var repeatMode: RepeatMode = .off
    var isLoading: Bool = false
    var isSeeking: Bool = false
    var hideNowPlayingBar: Bool = false
    var userQueue: [Track] = []
    /// The player's subtitle line while the last load has failed: the
    /// failure in a few words. Cleared when a track plays.
    var playbackError: String? = nil
    /// Why the last track failed (`PlaybackFailure`), for the alert in
    /// `ContentView`. Cleared once it's been seen.
    var failure: PlaybackFailure? = nil

    /// Downsampled waveform amplitudes (0…1) for the current track, used by the mini scrubber.
    var waveformSamples: [Float] = []

    /// How many samples in `waveformSamples` correspond to one second of audio.
    /// Used by zoomed views (e.g. the centered live waveform) to map the
    /// current playback time to an index range.
    var waveformSamplesPerSecond: Double = 0

    var currentTrack: Track? {
        guard !queue.isEmpty, currentIndex >= 0, currentIndex < queue.count else { return nil }
        return queue[currentIndex]
    }

    /// Exposed for AudioAnalyzerService to install taps
    @ObservationIgnored let engine = AVAudioEngine()
    @ObservationIgnored private let playerNode = AVAudioPlayerNode()
    /// Atomic snapshot of the three interdependent fields needed to map
    /// the audio engine's render-time clock back into "how far into the
    /// current audio file are we." Bundling them into a struct means any
    /// reader (most importantly `updateCurrentTime`) captures the whole
    /// triple in a single load and computes its result from a
    /// self-consistent view — there's no possibility of, say, reading
    /// the new track's `seekFrame` while still seeing the old track's
    /// `audioFile` and `playerTimeOffset`. The single-statement
    /// `anchor = PlaybackAnchor(...)` reassignment is the atomic swap
    /// that replaces what used to be three separate field mutations.
    private struct PlaybackAnchor {
        /// The file currently being decoded by `playerNode`.
        let audioFile: AVAudioFile
        /// Frame within `audioFile` that playback was last "anchored"
        /// at — i.e., the position the engine started reading from
        /// after the last `scheduleSegment`. Updated on seek, reset to
        /// 0 on a fresh track load or after a gapless advance.
        let seekFrame: AVAudioFramePosition
        /// `playerNode.sampleTime` value that corresponds to
        /// `seekFrame` of `audioFile`. Subtract this from the current
        /// `playerTime.sampleTime` to get the node's frames elapsed within
        /// the current audio file. Grows monotonically across gapless
        /// transitions; resets to 0 on every `playerNode.stop()`.
        let playerTimeOffset: AVAudioFramePosition
        /// The rate `playerNode` renders at (`playerNodeRate`), which its
        /// sample clock counts in. Usually the file's own, since
        /// `loadAndPlay` connects the node at the file's format. Not for a
        /// gapless follower of another sample rate: the node resamples a file
        /// segment that doesn't match it, so the node's frames and the file's
        /// differ, and everything here converts between the two. Equal rates
        /// convert nothing.
        let nodeRate: Double

        init(audioFile: AVAudioFile, seekFrame: AVAudioFramePosition, playerTimeOffset: AVAudioFramePosition, nodeRate: Double) {
            self.audioFile = audioFile
            self.seekFrame = seekFrame
            self.playerTimeOffset = playerTimeOffset
            // A node with no format yet reports 0, which would divide by
            // zero below. Its file's rate is the honest guess.
            self.nodeRate = nodeRate > 0 ? nodeRate : audioFile.processingFormat.sampleRate
        }

        var sampleRate: Double { audioFile.processingFormat.sampleRate }
        var totalFrames: AVAudioFramePosition { audioFile.length }
        var duration: TimeInterval { Double(totalFrames) / sampleRate }

        /// The file's frames that take `nodeFrames` of the node's to play.
        func fileFrames(forNodeFrames nodeFrames: AVAudioFramePosition) -> AVAudioFramePosition {
            guard nodeRate != sampleRate else { return nodeFrames }
            return AVAudioFramePosition((Double(nodeFrames) * sampleRate / nodeRate).rounded())
        }

        /// The node's frames that `fileFrames` of the file take to play.
        func nodeFrames(forFileFrames fileFrames: AVAudioFramePosition) -> AVAudioFramePosition {
            guard nodeRate != sampleRate else { return fileFrames }
            return AVAudioFramePosition((Double(fileFrames) * nodeRate / sampleRate).rounded())
        }

        /// The frame of the file playing at a `playerNode` sample-time
        /// reading.
        func fileFrame(forEngineSampleTime engineSampleTime: AVAudioFramePosition) -> AVAudioFramePosition {
            seekFrame + fileFrames(forNodeFrames: engineSampleTime - playerTimeOffset)
        }

        /// Map a `playerNode` sample-time reading to the corresponding
        /// elapsed-time-in-file. Returned value is monotonic in
        /// `engineSampleTime` for as long as the anchor doesn't change.
        func elapsedSeconds(forEngineSampleTime engineSampleTime: AVAudioFramePosition) -> TimeInterval {
            let elapsedFrames = engineSampleTime - playerTimeOffset
            return Double(seekFrame) / sampleRate + Double(elapsedFrames) / nodeRate
        }
    }

    /// The rate `playerNode` renders at: its output format's. `loadAndPlay`
    /// sets it to the file it loads, and a gapless follower of another rate
    /// keeps it, the node resampling the follower. Every `PlaybackAnchor`
    /// takes its `nodeRate` from here, never from its file.
    private var playerNodeRate: Double {
        playerNode.outputFormat(forBus: 0).sampleRate
    }
    @ObservationIgnored private var anchor: PlaybackAnchor?
    @ObservationIgnored private var timeTimer: CADisplayLink?
    @ObservationIgnored private var originalQueue: [Track] = []
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    /// Incremented each time we load or seek; the completion handler checks this to ignore stale callbacks
    @ObservationIgnored private var scheduleGeneration: UInt64 = 0
    @ObservationIgnored private var isLoadingTrack = false

    // Gapless playback
    @ObservationIgnored private var nextAudioFile: AVAudioFile?
    @ObservationIgnored private var nextTrackIndex: Int?
    @ObservationIgnored private var nextFileURL: URL?
    @ObservationIgnored private var nextWaveform: [Float]?
    @ObservationIgnored private var nextWaveformSamplesPerSecond: Double = 0
    @ObservationIgnored private var isGaplessTransition = false
    /// True when the pre-scheduled gapless next track came from `userQueue`
    /// rather than the album's natural ordering. Used by `handleTrackEnd`
    /// to know whether it needs to splice `userQueue.first` into `queue`
    /// before advancing `currentIndex`.
    @ObservationIgnored private var nextIsFromUserQueue = false
    /// Track identity (Drive file ID) of whatever is currently
    /// pre-scheduled as the gapless next track. Used as a comparison key
    /// in `rebuildGaplessIfNeeded`: if the desired-next based on current
    /// queue state matches this ID, the existing schedule is still
    /// correct and no rebuild is needed. `nil` means nothing is scheduled.
    @ObservationIgnored private var nextScheduledTrackID: String?
    /// In-flight Task that's loading the next track's audio file and
    /// scheduling it on the player. Cancelled when we need to tear down
    /// and rebuild the gapless schedule due to a queue mutation.
    @ObservationIgnored private var gaplessLoadTask: Task<Void, Never>?

    /// In-flight `loadAndPlay` — the *current* track's load, as opposed to
    /// `gaplessLoadTask`'s next-track preload. Cancelled by the next transport
    /// action, so only one load is ever allowed to reach the engine.
    ///
    /// Every transport entry point goes through `beginLoadAndPlay()`, never
    /// `Task { await loadAndPlay() }` directly. Skips are the one thing a user
    /// can issue faster than a load completes — a lock-screen next button on a
    /// track still downloading — and an unserialised load is two tracks racing
    /// to schedule themselves on the same node.
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    /// Identifies the current `loadAndPlay`. Bumped **only** by
    /// `beginLoadAndPlay`, so `token == loadToken` asks exactly one question:
    /// "is this still the load anybody wants?"
    ///
    /// Deliberately not `scheduleGeneration`, which answers a different one —
    /// "are the engine's queued completions still valid?" — and is bumped by
    /// every pause, seek and interruption. Keying a load's staleness on it
    /// meant a pause during a download abandoned the load outright, leaving
    /// `currentIndex` naming a track whose audio was never anchored.
    @ObservationIgnored private var loadToken: UInt64 = 0

    /// In-flight Task that's fetching the current track's album artwork
    /// for the lock-screen Now Playing display. Cancelled when the
    /// current track changes so that a slow artwork fetch for track N
    /// can't complete and overwrite the lock-screen display for track
    /// N+1 (or worse, N+5 after several skips).
    @ObservationIgnored private var artworkTask: Task<Void, Never>?

    // Waveform extraction
    @ObservationIgnored private var waveformTask: Task<Void, Never>?

    /// Counter for throttling periodic now-playing info sync (see updateCurrentTime)
    @ObservationIgnored private var nowPlayingSyncCounter: Int = 0

    /// Tracks whether we were playing when an audio-session interruption
    /// began, so we only auto-resume on `.ended` if the user hadn't paused
    /// manually before the interruption. Read it as "we owe a resume":
    /// `pause()` voids the debt, `.began` records it.
    @ObservationIgnored private var wasPlayingBeforeInterruption = false

    /// The in-flight retry of an interruption resume. Cancellable-Task pattern,
    /// as required of anything async in here: cancelled by `pause()`, and by the
    /// next interruption before a new one starts.
    @ObservationIgnored private var interruptionResumeTask: Task<Void, Never>?

    /// Set when the player node was stopped and nothing has been scheduled on
    /// it since, so `play()` knows it must re-schedule the current segment
    /// before starting.
    ///
    /// This used to be inferred from `!engine.isRunning`, which forced the
    /// engine to be stopped for the inference to hold — and stopping the engine
    /// is what costs us `.ended`. The two facts are simply different: an
    /// interruption stops the *node* while leaving the engine up, and there is
    /// no reading of `engine.isRunning` that describes it. Cleared by every
    /// site that schedules the current segment; get that wrong in the other
    /// direction and the segment is queued twice, which plays the track through
    /// and then plays it again from the top.
    @ObservationIgnored private var needsRescheduleOnPlay = false

    /// True from `.began` until `.ended`. While it's set, **nothing** here may
    /// activate the audio session.
    ///
    /// A phone call raises more than one interruption (the ring, then
    /// connecting) and fires an engine configuration change at the *start* of
    /// each, when the route moves to the call. Treating that as a cue to resume
    /// put music into a live call at ducked volume — and appears to cost the
    /// `.ended` notification altogether, since `setActive(true)` mid-call tells
    /// the system the interruption is over and there's nothing left to end.
    @ObservationIgnored private var isInterrupted = false

    /// Counts `.began`s, so a load can tell whether an interruption started
    /// while it was in flight (`loadAndPlay` holds such a load rather than
    /// starting it into the call). `isInterrupted` alone can't say that, and
    /// it can't be trusted to clear either: Apple doesn't promise an `.ended`
    /// for every `.began`, so holding every load while it's set could leave
    /// every track tapped afterwards silent.
    @ObservationIgnored private var interruptionEpoch: UInt64 = 0

    init() {
        configureAudioSession()
        setupEngine()
        setupRemoteCommands()
        registerAudioSessionObservers()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Playback Controls

    /// Loads the track that failed again, if the queue is still on it —
    /// anything played since is what the user wants now.
    func retry(_ failure: PlaybackFailure) {
        if self.failure?.id == failure.id { self.failure = nil }
        guard currentTrack?.persistentModelID == failure.track.persistentModelID else { return }
        beginLoadAndPlay()
    }

    /// - Parameter index: which track to begin on. `nil` means "no particular
    ///   one" — ordered playback starts at the top, and a shuffled start is
    ///   drawn at random like every other position.
    ///
    ///   Passing an index alongside `shuffled: true` means "shuffle the album
    ///   but begin *here*", which is why that track is lifted out and pinned
    ///   to the front. That used to be unconditional against a default of `0`,
    ///   so hitting shuffle on a stopped album always opened with track one
    ///   and only randomised from the second track on.
    func playAlbum(_ album: Album, startingAt index: Int? = nil, shuffled: Bool = false) {
        userQueue.removeAll()
        let sorted = album.tracks.sorted { $0.trackNumber < $1.trackNumber }.filter { !$0.isHidden }
        originalQueue = sorted
        let startIndex = index.flatMap { sorted.indices.contains($0) ? $0 : nil }

        if shuffled {
            if let startIndex {
                var rest = sorted
                let startTrack = rest.remove(at: startIndex)
                rest.shuffle()
                queue = [startTrack] + rest
            } else {
                queue = sorted.shuffled()
            }
            currentIndex = 0
            isShuffleOn = true
        } else {
            queue = sorted
            currentIndex = startIndex ?? 0
            isShuffleOn = false
        }

        #if DEBUG
        print("[Q] playAlbum \"\(album.name)\" shuffled=\(shuffled) start=\(startIndex.map(String.init) ?? "random") first=\"\(queue.first?.name ?? "nil")\" queueLen=\(queue.count)")
        #endif

        beginLoadAndPlay()
    }

    func playTrack(_ track: Track, inQueue tracks: [Track]) {
        userQueue.removeAll()
        originalQueue = tracks
        queue = tracks
        currentIndex = tracks.firstIndex(where: { $0.googleFileId == track.googleFileId }) ?? 0
        if isShuffleOn {
            applyShuffle()
        }
        // The only transport entry point that wasn't logged, which made a
        // tapped track indistinguishable from a track that started itself when
        // reading a `[Q]` trace back.
        #if DEBUG
        print("[Q] playTrack picked track=\"\(track.name)\" newIndex=\(currentIndex) queueLen=\(queue.count) shuffled=\(isShuffleOn)")
        #endif
        beginLoadAndPlay()
    }

    /// Returns whether audio is actually going now. Callers that can do
    /// something about a failure — the interruption resume, which retries —
    /// need to know; the ones driven by a user tap can ignore it, since a
    /// failed tap leaves the button showing "play" and the user simply taps
    /// again.
    @discardableResult
    func play() -> Bool {
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            if !engine.isRunning {
                try engine.start()
            }

            // Whatever was scheduled on the node was discarded when it was
            // stopped — by pause(), by an interruption, or by a graph rebuild.
            if needsRescheduleOnPlay, let snapshot = anchor {
                needsRescheduleOnPlay = false
                let trackDuration = snapshot.duration
                if currentTime >= trackDuration - 1.0 {
                    // We're within 1 s of the end (or past it).  Replaying those
                    // last dying frames would sound like the track repeated —
                    // especially if a route-change pause fired just as the track
                    // was finishing and invalidated the pending completionFired
                    // dispatch.  Advance to the next track instead.
                    handleTrackEnd()
                    return true
                } else {
                    rescheduleFromCurrentTime()
                }
            }

            playerNode.play()
            isPlaying = true
            startTimeTracking()
            updateNowPlayingPlaybackInfo()
            return true
        } catch {
            #if DEBUG
            print("[Q] play() failed: \(error.localizedDescription)")
            #endif
            return false
        }
    }

    func pause() {
        suspendPlayback(stopEngine: true)

        // Whatever the reason we're stopping, an outstanding promise to resume
        // from an earlier interruption is void — most importantly when the
        // reason is the user pressing pause during the retry window.
        interruptionResumeTask?.cancel()
        wasPlayingBeforeInterruption = false
    }

    /// Stop producing audio and freeze the position, optionally leaving the
    /// engine itself running.
    ///
    /// `stopEngine: false` exists for one caller — an audio-session
    /// interruption. See `handleInterruption(_:)` for why the engine has to
    /// stay up there.
    private func suspendPlayback(stopEngine: Bool) {
        // Snapshot position before we tear anything down
        updateCurrentTime()

        // Invalidate ALL pending completion handlers BEFORE stopping
        // the node.  playerNode.stop() immediately fires every queued
        // completion (current track + gapless next track).  Without
        // bumping the generation first, those callbacks see a valid
        // generation, call handleTrackEnd(), and silently advance to
        // the next song.
        scheduleGeneration &+= 1
        clearGaplessState()

        playerNode.stop()
        if stopEngine { engine.stop() }
        needsRescheduleOnPlay = true

        isPlaying = false
        // Deliberately DON'T stop the display link here.  updateCurrentTime()
        // early-returns as soon as `playerTime(forNodeTime:)` goes nil, which
        // it does the moment the node stops — engine still running or not — so
        // currentTime stays frozen at the paused position.  Keeping the display
        // link alive means that on resume, the centered waveform starts
        // scrolling the instant the node is playing again, instead of waiting
        // for the next CADisplayLink creation + first tick.
        updateNowPlayingPlaybackInfo()
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    /// Re-sort a queue drawn from `album` into the album's order as it stands
    /// now: the playing track carries on, and only its place in the list moves.
    ///
    /// A song link adds its album and starts the song at once, with the tracks
    /// numbered by file name. The album's own order (`.addit-data`) arrives
    /// moments later, when its page syncs and renumbers them. The queue is the
    /// tracks as they stood when play began, so without this the songs after
    /// the shared one followed the file names. An album reordered on another
    /// phone while it plays here comes in through the same sync.
    ///
    /// Only a queue that's still the album, in order, follows. Shuffled, or with
    /// queued songs spliced in at a boundary, it's the listener's order now —
    /// though shuffle off goes back to the new order, read from `originalQueue`.
    func followAlbumOrder(of album: Album) {
        let albumID = album.persistentModelID
        guard !originalQueue.isEmpty,
              originalQueue.allSatisfy({ $0.album?.persistentModelID == albumID })
        else { return }
        let ids = { (tracks: [Track]) in tracks.map(\.googleFileId) }
        let reordered = originalQueue.sorted { $0.trackNumber < $1.trackNumber }
        guard ids(reordered) != ids(originalQueue) else { return }
        let wasInAlbumOrder = !isShuffleOn && ids(queue) == ids(originalQueue)
        originalQueue = reordered
        guard wasInAlbumOrder,
              let playingId = currentTrack?.googleFileId,
              let newIndex = reordered.firstIndex(where: { $0.googleFileId == playingId })
        else { return }

        #if DEBUG
        print("[Q] followAlbumOrder album=\"\(album.name)\" currentIndex=\(currentIndex)→\(newIndex) queueLen=\(reordered.count) loading=\(isLoadingTrack) armed=\(isGaplessTransition)")
        #endif
        queue = reordered
        currentIndex = newIndex
        restageFollowerAfterReorder()
        // What was fetched ahead was the old order's. Mid-load, leave it: the
        // track's own start fetches ahead from the new order, and fetching now
        // would only compete with the download the listener is waiting on.
        if !isLoadingTrack { prefetchUpcoming() }
    }

    /// The follower is staged by slot as well as by song (`nextTrackIndex`), and
    /// a reorder moves the slots even when the follower stays the same song.
    /// `rebuildGaplessIfNeeded` calls that a match and keeps the old slot, so
    /// the boundary would land `currentIndex` on the wrong row.
    private func restageFollowerAfterReorder() {
        let desired = desiredNextTrack()
        let sameFollower = desired?.track.googleFileId == nextScheduledTrackID
            && (desired?.fromUserQueue ?? false) == nextIsFromUserQueue
        if sameFollower, let desired, nextAudioFile != nil, nextTrackIndex != nil {
            // Staged, maybe armed: the same file either way, so only the slot
            // changes and the engine is left alone, as in the rebuild's re-stamp.
            nextTrackIndex = desired.idx
        } else if isGaplessTransition {
            // A different song armed in the last half second: the same rare,
            // briefly audible path as any queue change that late.
            replaceCurrentScheduling()
        } else {
            // Not staged yet (a preload in flight holds the old slot), or a
            // different song: preload again, which the engine never sees. While
            // the playing track is still loading there's nothing to redo — its
            // start stages the follower from the new order.
            clearGaplessState()
            if !isLoadingTrack {
                scheduleNextTrackGapless(afterGeneration: scheduleGeneration)
            }
        }
    }

    /// Drop every reference to `trackIds` from the player's queues.
    ///
    /// **Call this before deleting the records, while they are still valid.**
    /// The player holds `Track` *model objects*, so the moment SwiftData
    /// deletes them — a cascade from deleting their album, say — every one of
    /// those references is detached from its context, and reading a faulted
    /// attribute off a detached model traps the process outright. The player's
    /// own machinery does precisely that within a tick: the gapless preloader
    /// reaches for `waveformData` on the next track and the app dies.
    ///
    /// If the track under the playhead is among them, playback stops and the
    /// queue empties. There's nothing to continue into, and an emptied queue is
    /// what takes the mini player off screen — rather than leaving it offering
    /// Play for a record that no longer exists.
    func forget(trackIds: Set<String>) {
        guard !trackIds.isEmpty else { return }
        let isDoomed = { (track: Track) in trackIds.contains(track.googleFileId) }
        guard queue.contains(where: isDoomed)
                || userQueue.contains(where: isDoomed)
                || originalQueue.contains(where: isDoomed)
        else { return }

        // Whatever is staged or armed for a gapless hand-off may be one of the
        // doomed tracks, and `stop()` fires queued completions — so invalidate
        // them before anything else moves.
        scheduleGeneration &+= 1
        clearGaplessState()

        let playingTrackId = currentTrack?.googleFileId
        queue.removeAll(where: isDoomed)
        userQueue.removeAll(where: isDoomed)
        originalQueue.removeAll(where: isDoomed)

        if let playingTrackId, trackIds.contains(playingTrackId) {
            pause()
            queue.removeAll()
            userQueue.removeAll()
            originalQueue.removeAll()
            currentIndex = 0
            anchor = nil
            currentTime = 0
            duration = 0
            waveformSamples = []
            waveformSamplesPerSecond = 0
            // Or the lock screen keeps offering transport controls for a track
            // that isn't there any more.
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        } else if let playingTrackId,
                  let movedTo = queue.firstIndex(where: { $0.googleFileId == playingTrackId }) {
            // Removals shifted the playing track; keep the index on it, and
            // re-stage a gapless follower since the old one was just voided.
            currentIndex = movedTo
            scheduleNextTrackGapless(afterGeneration: scheduleGeneration)
        }
    }

    func next() {
        guard !queue.isEmpty else { return }
        #if DEBUG
        print("[Q] next() entry currentIndex=\(currentIndex) userQueueLen=\(userQueue.count) isGapless=\(isGaplessTransition) nextTrackIndex=\(nextTrackIndex.map(String.init) ?? "nil") scheduleGen=\(scheduleGeneration)")
        #endif
        clearGaplessState()

        if repeatMode == .one {
            seek(to: 0)
            play()
            return
        }

        // Play from user queue first
        if !userQueue.isEmpty {
            let nextTrack = userQueue.removeFirst()
            queue.insert(nextTrack, at: currentIndex + 1)
            currentIndex += 1
            #if DEBUG
            print("[Q] next() path=userQueue track=\"\(nextTrack.name)\" newIndex=\(currentIndex) remainingUserQueue=\(userQueue.count)")
            #endif
            beginLoadAndPlay()
            return
        }

        if currentIndex < queue.count - 1 {
            currentIndex += 1
        } else if repeatMode == .all {
            currentIndex = 0
        } else {
            pause()
            return
        }
        #if DEBUG
        let advTrack = (currentIndex >= 0 && currentIndex < queue.count) ? queue[currentIndex].name : "?"
        print("[Q] next() path=regular newIndex=\(currentIndex) track=\"\(advTrack)\"")
        #endif
        beginLoadAndPlay()
    }

    func previous() {
        guard !queue.isEmpty else { return }
        clearGaplessState()

        if currentTime > 3.0 {
            seek(to: 0)
            return
        }

        if currentIndex > 0 {
            currentIndex -= 1
        } else if repeatMode == .all {
            currentIndex = queue.count - 1
        } else {
            seek(to: 0)
            return
        }
        beginLoadAndPlay()
    }

    func seek(to time: TimeInterval) {
        guard let snapshot = anchor else { return }
        let audioFile = snapshot.audioFile
        clearGaplessState()
        currentTime = time
        let sampleRate = snapshot.sampleRate
        let targetFrame = AVAudioFramePosition(time * sampleRate)
        let totalFrames = snapshot.totalFrames

        guard targetFrame < totalFrames else { return }

        // Invalidate any pending completion
        scheduleGeneration &+= 1
        let gen = scheduleGeneration

        let wasPlaying = isPlaying

        // Ensure engine is running so we can schedule + play
        if !engine.isRunning {
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                try engine.start()
            } catch {
                #if DEBUG
                print("Engine start error during seek: \(error.localizedDescription)")
                #endif
                return
            }
        }

        playerNode.stop()

        anchor = PlaybackAnchor(audioFile: audioFile, seekFrame: targetFrame, playerTimeOffset: 0, nodeRate: playerNodeRate)
        let remainingFrames = AVAudioFrameCount(totalFrames - targetFrame)

        playerNode.scheduleSegment(audioFile, startingFrame: targetFrame, frameCount: remainingFrames, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            self?.completionFired(generation: gen)
        }
        // The node has the current segment again; a later `play()` must not
        // schedule a second copy of it.
        needsRescheduleOnPlay = false

        if wasPlaying {
            playerNode.play()
        }
        updateNowPlayingPlaybackInfo()
        scheduleNextTrackGapless(afterGeneration: gen)
    }

    /// Re-schedules playback of the current audio file from `currentTime`.
    /// Used after the engine has been stopped (pause, interruption) and
    /// all previously-scheduled segments have been invalidated.
    private func rescheduleFromCurrentTime() {
        guard let snapshot = anchor else { return }
        let audioFile = snapshot.audioFile
        let sampleRate = snapshot.sampleRate
        let targetFrame = AVAudioFramePosition(currentTime * sampleRate)
        let totalFrames = snapshot.totalFrames
        guard targetFrame < totalFrames else { return }

        scheduleGeneration &+= 1
        let gen = scheduleGeneration

        anchor = PlaybackAnchor(audioFile: audioFile, seekFrame: targetFrame, playerTimeOffset: 0, nodeRate: playerNodeRate)
        let remainingFrames = AVAudioFrameCount(totalFrames - targetFrame)

        playerNode.scheduleSegment(audioFile, startingFrame: targetFrame, frameCount: remainingFrames, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            self?.completionFired(generation: gen)
        }

        clearGaplessState()
        scheduleNextTrackGapless(afterGeneration: gen)
    }

    func beginSeeking() {
        isSeeking = true
    }

    func endSeeking(to time: TimeInterval) {
        seek(to: time)
        isSeeking = false
    }

    func toggleShuffle() {
        isShuffleOn.toggle()
        if isShuffleOn {
            applyShuffle()
        } else {
            restoreOriginalOrder()
        }
        // The next track changed — re-do gapless pre-scheduling
        clearGaplessState()
        let gen = scheduleGeneration
        scheduleNextTrackGapless(afterGeneration: gen)
    }

    func cycleRepeatMode() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    // MARK: - Queue Management

    func addToQueue(_ track: Track) {
        userQueue.append(track)
        #if DEBUG
        print("[Q] addToQueue track=\"\(track.name)\" userQueueLen=\(userQueue.count) isGapless=\(isGaplessTransition) nextScheduledTrackID=\(nextScheduledTrackID ?? "nil") scheduleGen=\(scheduleGeneration)")
        #endif
        rebuildGaplessIfNeeded()
    }

    func removeFromUserQueue(at index: Int) {
        guard userQueue.indices.contains(index) else { return }
        userQueue.remove(at: index)
        rebuildGaplessIfNeeded()
    }

    func moveUserQueueTrack(from source: IndexSet, to destination: Int) {
        userQueue.move(fromOffsets: source, toOffset: destination)
        rebuildGaplessIfNeeded()
    }

    /// The not-yet-played tail of `queue` — what the queue screen lists under
    /// "Next from …". Empty once the last track is playing.
    var upcomingQueue: [Track] {
        let start = currentIndex + 1
        guard start < queue.count else { return [] }
        return Array(queue[start...])
    }

    /// Reorder that tail. Offsets are relative to `upcomingQueue`, not to
    /// `queue`, because that is what the list rendered.
    ///
    /// Only the tail is ever rewritten. `currentIndex` has to keep naming the
    /// playing track — `handleTrackEnd`'s user-queue splice, `currentTrack`,
    /// and every gapless decision are indexed off it, so shifting the played
    /// portion would desync all of them at once. Splicing in place leaves the
    /// index untouched by construction.
    func moveUpcomingQueueTrack(from source: IndexSet, to destination: Int) {
        let start = currentIndex + 1
        guard start < queue.count else { return }
        var upcoming = Array(queue[start...])
        upcoming.move(fromOffsets: source, toOffset: destination)
        queue.replaceSubrange(start..., with: upcoming)
        #if DEBUG
        print("[Q] moveUpcomingQueueTrack → next=\"\(upcoming.first?.name ?? "nil")\" queueLen=\(queue.count) currentIndex=\(currentIndex)")
        #endif
        // The moved-to-front track may now differ from what's pre-loaded or
        // already armed; this picks the right branch for either phase.
        rebuildGaplessIfNeeded()
    }

    func removeUpcomingQueueTrack(at offsets: IndexSet) {
        let start = currentIndex + 1
        guard start < queue.count else { return }
        var upcoming = Array(queue[start...])
        upcoming.remove(atOffsets: offsets)
        queue.replaceSubrange(start..., with: upcoming)
        #if DEBUG
        print("[Q] removeUpcomingQueueTrack → queueLen=\(queue.count) currentIndex=\(currentIndex)")
        #endif
        rebuildGaplessIfNeeded()
    }

    // MARK: - Gapless rescheduling

    /// What track *should* play next given the current state of
    /// `userQueue`, `queue`, `currentIndex`, and `repeatMode`. `nil` means
    /// "nothing — playback ends after the current track."
    ///
    /// **The single definition of "next".** `scheduleNextTrackGapless` stages
    /// whatever this returns and `rebuildGaplessIfNeeded` compares against it,
    /// so the decision to preload a track and the decision that the preloaded
    /// track is still the right one can't disagree. They used to be two
    /// hand-kept copies of the same branch — the comparison read `queue.first`
    /// where the scheduler read `queue[0]`, which is the same track and a
    /// different behaviour on an empty queue (one is `nil`, the other traps).
    ///
    /// The user queue ALWAYS wins over the album's natural ordering — the
    /// queue is the user's explicit "play this next" intent, and the album
    /// track only fills in when the queue is empty. `idx` is where the track
    /// will sit in `queue` once it is playing: for a queued track that's the
    /// slot `handleTrackEnd` splices it into.
    private func desiredNextTrack() -> (track: Track, idx: Int, fromUserQueue: Bool)? {
        if !userQueue.isEmpty {
            return (userQueue[0], currentIndex + 1, true)
        } else if currentIndex < queue.count - 1 {
            return (queue[currentIndex + 1], currentIndex + 1, false)
        } else if repeatMode == .all, let first = queue.first {
            return (first, 0, false)
        }
        return nil
    }

    /// Called after any mutation that could change what the gapless next
    /// track should be (queue additions, removals, reorders, repeat-mode
    /// changes, etc.). If the currently pre-scheduled track is still the
    /// correct one, this is a no-op. Otherwise tears down the current
    /// playback pipeline, re-schedules the current track from its current
    /// playback frame, and lets `scheduleNextTrackGapless` pick the new
    /// gapless target. The brief audio interruption from `stop()` happens
    /// at the moment of the user's queue action (where a tiny blip is
    /// expected and unobjectionable), so the eventual transition into the
    /// queued track is truly gapless.
    private func rebuildGaplessIfNeeded() {
        let desired = desiredNextTrack()
        let desiredID = desired?.track.googleFileId
        // Identity is not enough — **where the track came from** is half of
        // what's staged. The same track can be the desired next both as the
        // album's own following track and as the head of the user queue, and
        // those stage differently: only the user-queue one makes
        // `handleTrackEnd` splice the track into `queue` and pop `userQueue`.
        //
        // Comparing IDs alone therefore no-op'd exactly when it mattered.
        // Queue the track that was already up next and this returned "still
        // correct" against a schedule staged as an album track, so the
        // boundary never consumed the queue entry: the track played, the
        // entry stayed at the head of `userQueue`, and it played again as the
        // queued track immediately afterwards.
        let desiredFromUserQueue = desired?.fromUserQueue ?? false
        if desiredID == nextScheduledTrackID, desiredFromUserQueue == nextIsFromUserQueue {
            #if DEBUG
            print("[Q] rebuildGaplessIfNeeded NO-OP desired=\(desiredID ?? "nil") fromUserQueue=\(desiredFromUserQueue) matches scheduled")
            #endif
            return
        }

        // Same track, only its provenance changed — and it is already staged.
        //
        // Nothing about the *audio* is wrong here: the file held in memory
        // (and, if armed, the segment sitting on the player node) is the same
        // file either way, because it is the same track. All that is stale is
        // the bookkeeping the boundary reads — whether `handleTrackEnd` should
        // splice this track into `queue` and pop `userQueue`, and which slot
        // it lands in. So correct those two fields in place and leave the
        // engine entirely alone.
        //
        // Worth the special case because the general paths below are both
        // wasteful here and one of them is audible: `replaceCurrentScheduling`
        // would stop the node to re-arm the very segment already on it,
        // costing the current track a buffer flush in its final half second
        // to change nothing but a `Bool`. Re-preloading would re-decode a file
        // already in memory.
        //
        // Staged is the right test rather than armed: once `nextAudioFile` and
        // `nextTrackIndex` are set, the preload Task has left its staging
        // block for the arm poll, so it can no longer overwrite what we write
        // here from the values it captured. Before that point it still can,
        // and the re-preload path below is free anyway.
        if desiredID == nextScheduledTrackID,
           let desired,
           nextAudioFile != nil,
           nextTrackIndex != nil {
            #if DEBUG
            print("[Q] rebuildGaplessIfNeeded RESTAMP track=\(desiredID ?? "nil") fromUserQueue=\(nextIsFromUserQueue)→\(desired.fromUserQueue) idx=\(nextTrackIndex.map(String.init) ?? "nil")→\(desired.idx) armed=\(isGaplessTransition) — engine untouched")
            #endif
            nextIsFromUserQueue = desired.fromUserQueue
            nextTrackIndex = desired.idx
            return
        }

        if isGaplessTransition {
            // The next track has already been scheduled on the player
            // node. Removing a scheduled segment requires `stop()`, which
            // flushes the audio buffer and causes a brief audible pause.
            // This branch only fires when the queue is mutated within
            // ~`armLeadTime` seconds of the current track ending — a
            // narrow window.
            #if DEBUG
            print("[Q] rebuildGaplessIfNeeded MISMATCH desired=\(desiredID ?? "nil") scheduled=\(nextScheduledTrackID ?? "nil") armed=true → replaceCurrentScheduling (brief pause)")
            #endif
            replaceCurrentScheduling()
        } else {
            // Pre-loaded but not armed on the engine yet. Just cancel the
            // pending load and start a new one with the corrected target.
            // The engine never sees this — playback continues uninterrupted.
            #if DEBUG
            print("[Q] rebuildGaplessIfNeeded MISMATCH desired=\(desiredID ?? "nil") scheduled=\(nextScheduledTrackID ?? "nil") armed=false → re-preload (no pause)")
            #endif
            gaplessLoadTask?.cancel()
            gaplessLoadTask = nil
            nextAudioFile = nil
            nextTrackIndex = nil
            nextFileURL = nil
            nextWaveform = nil
            nextIsFromUserQueue = false
            nextScheduledTrackID = nil
            scheduleNextTrackGapless(afterGeneration: scheduleGeneration)
        }
    }

    /// Stop the player, re-schedule the current track from its current
    /// playback frame, and call `scheduleNextTrackGapless` to set up the
    /// new gapless target. Only the engine's segment queue is reset —
    /// `currentIndex`, `currentTrack`, `duration`, and `currentTime` all
    /// remain coherent across this call.
    private func replaceCurrentScheduling() {
        guard let snapshot = anchor else { return }
        let currentFile = snapshot.audioFile

        // Snapshot the current playback frame BEFORE stop() blows away
        // the playerNode's render-time clock. Falls back to the most
        // recent seek baseline if lastRenderTime isn't yet valid (e.g.
        // we're called immediately after a load, before the engine has
        // rendered anything).
        let currentFrame: AVAudioFramePosition = {
            guard let nodeTime = playerNode.lastRenderTime,
                  nodeTime.isSampleTimeValid,
                  let playerTime = playerNode.playerTime(forNodeTime: nodeTime) else {
                return snapshot.seekFrame
            }
            return snapshot.fileFrame(forEngineSampleTime: playerTime.sampleTime)
        }()
        let remaining = AVAudioFrameCount(max(0, snapshot.totalFrames - currentFrame))
        guard remaining > 0 else {
            // Already past the end of the current track — nothing useful
            // we can do here; the existing handleTrackEnd flow will pick
            // up the new gapless target on its own.
            return
        }

        let wasPlaying = playerNode.isPlaying

        // Cancel any in-flight load Task and reset all gapless state.
        gaplessLoadTask?.cancel()
        gaplessLoadTask = nil
        playerNode.stop()
        nextAudioFile = nil
        nextTrackIndex = nil
        nextFileURL = nil
        nextWaveform = nil
        nextWaveformSamplesPerSecond = 0
        isGaplessTransition = false
        nextIsFromUserQueue = false
        nextScheduledTrackID = nil

        // Bump generation so any callback from the previous schedule that
        // hasn't fired yet sees a stale generation and bails.
        scheduleGeneration &+= 1
        let gen = scheduleGeneration

        // Re-anchor the time-tracking baseline. playerNode.lastRenderTime
        // resets to 0 after stop(); we treat currentFrame as the new
        // "where in the file we're at" anchor.
        anchor = PlaybackAnchor(audioFile: currentFile, seekFrame: currentFrame, playerTimeOffset: 0, nodeRate: playerNodeRate)

        playerNode.scheduleSegment(
            currentFile,
            startingFrame: currentFrame,
            frameCount: remaining,
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            self?.completionFired(generation: gen)
        }
        needsRescheduleOnPlay = false

        if wasPlaying {
            playerNode.play()
        }
        #if DEBUG
        print("[Q] replaceCurrentScheduling re-anchored at frame=\(currentFrame) remaining=\(remaining) newGen=\(gen) wasPlaying=\(wasPlaying)")
        #endif
        scheduleNextTrackGapless(afterGeneration: gen)
    }

    // MARK: - Engine Setup

    private func setupEngine() {
        engine.attach(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: nil)
        engine.prepare()
    }

    // MARK: - Private

    private func completionFired(generation: UInt64) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            #if DEBUG
            print("[Q] completionFired (regular) expectedGen=\(generation) currentGen=\(self.scheduleGeneration) isLoadingTrack=\(self.isLoadingTrack) → \(generation == self.scheduleGeneration && !self.isLoadingTrack ? "handleTrackEnd" : "bail")")
            #endif
            guard generation == self.scheduleGeneration, !self.isLoadingTrack else { return }
            self.handleTrackEnd()
        }
    }

    /// Start playing `queue[currentIndex]`, superseding any load already in
    /// flight. **The only way to call `loadAndPlay`.**
    ///
    /// The two statements before the Task have to run *synchronously*, on the
    /// caller's turn of the main actor, and that is the whole point of this
    /// function existing. `loadAndPlay` is `async` and suspends on its first
    /// download, so everything it does — including bumping the generation —
    /// happens some time after the transport action that asked for it. Two
    /// gaps open in that interval:
    ///
    /// - The outgoing track's scheduled completion is still valid, so a track
    ///   that ends in the gap calls `handleTrackEnd`, which falls through to
    ///   `next()` and advances a second time. Press next as a track is ending
    ///   and you skip two.
    /// - A second transport action starts a second `loadAndPlay` that
    ///   interleaves with the first at its `await`s. Both then schedule a
    ///   segment on the node, so the superseded track plays through *before*
    ///   the one that was asked for, while `currentIndex` and the anchor name
    ///   the latter. That is the wrong-track-plays / two-tracks-back-to-back
    ///   failure, and it is likeliest exactly where it is least visible: a
    ///   slow cloud download with the screen off.
    ///
    /// Bumping the generation closes the first gap and `isLoadingTrack` closes
    /// it twice over (`completionFired` checks both). Cancelling `loadTask`
    /// closes the second, together with the staleness guards inside the load.
    private func beginLoadAndPlay() {
        loadTask?.cancel()
        scheduleGeneration &+= 1
        loadToken &+= 1
        isLoadingTrack = true
        let token = loadToken
        loadTask = Task { await loadAndPlay(token: token) }
    }

    private func loadAndPlay(token: UInt64) async {
        guard let track = currentTrack else {
            // `beginLoadAndPlay` set this on our behalf, and nothing else will
            // clear it if we leave without having loaded anything — unless a
            // newer load has started, in which case the flag is now its.
            if token == loadToken { isLoadingTrack = false }
            return
        }

        isLoadingTrack = true
        isLoading = true
        // Whether a call starts while this loads (the hold further down).
        let interruptionsAtStart = interruptionEpoch
        // Time to finish if the phone locks mid-load — see `LoadKeepAlive`.
        let keepAlive = LoadKeepAlive()
        defer { keepAlive.end() }

        // Invalidate any pending completion from the previous track. This is
        // the *outgoing* half of the bookkeeping; the segment this load will
        // eventually schedule gets its own stamp further down, after the
        // suspensions, because this one will be stale by then.
        scheduleGeneration &+= 1
        #if DEBUG
        print("[Q] loadAndPlay track=\"\(track.name)\" currentIndex=\(currentIndex) token=\(token) gen=\(scheduleGeneration) userQueueLen=\(userQueue.count)")
        #endif

        playerNode.stop()

        do {
            let fileURL: URL
            if let localURL = track.localFileURL {
                fileURL = localURL
                let exists = FileManager.default.fileExists(atPath: localURL.path)
                #if DEBUG
                print("[Player] Local track: \(track.name), path: \(localURL.path), exists: \(exists)")
                #endif
                guard exists else { throw PlaybackFailure.Reason.missingFile }
            } else {
                guard let cacheService else { throw PlaybackFailure.Reason.other("Addit's downloads weren't set up yet.") }
                do {
                    fileURL = try await cacheService.cacheTrack(track)
                } catch {
                    #if DEBUG
                    print("[Q] download failed track=\"\(track.name)\" suspended=\(keepAlive.wasSuspended) error=\(error)")
                    #endif
                    throw PlaybackFailure.Reason(downloadError: error, suspended: keepAlive.wasSuspended)
                }
            }

            // A newer transport action has superseded this load. Bail before
            // the first write: everything below here — the anchor, the graph
            // reconnect, the scheduled segment — belongs to the live load now,
            // and a stale one reaching the node is what queues two tracks.
            // The flags belong to it too, so they are deliberately left alone.
            try Task.checkCancellation()
            guard token == loadToken else { return }

            var audioFile: AVAudioFile
            // Waveform extraction must read whatever AVAudioFile can — the
            // converted copy when the original format needed converting.
            var waveformSourceURL = fileURL
            do {
                audioFile = try AVAudioFile(forReading: fileURL)
            } catch {
                // AVAudioFile can't read this format — try converting via AVAssetExportSession
                #if DEBUG
                print("AVAudioFile failed, attempting conversion: \(error.localizedDescription)")
                #endif
                do {
                    let convertedURL = try await convertToCompatibleFormat(fileURL)
                    audioFile = try AVAudioFile(forReading: convertedURL)
                    waveformSourceURL = convertedURL
                } catch {
                    #if DEBUG
                    print("[Q] decode failed track=\"\(track.name)\" error=\(error)")
                    #endif
                    throw PlaybackFailure.Reason(decodeError: error)
                }
            }

            // Checked again: a format conversion is the longest suspension in
            // here by far, and the user is not going to wait through it.
            try Task.checkCancellation()
            guard token == loadToken else { return }

            // Stamp the generation **here**, after every suspension, and use
            // this value for the segment below.
            //
            // The stamp taken before the download describes a world that has
            // since moved: a pause, a seek, a route change or an interruption
            // each bump the generation while the bytes are still arriving. A
            // segment scheduled with that stale stamp carries a completion
            // handler whose `generation == scheduleGeneration` check can never
            // pass again — so the track plays all the way through and then
            // nothing advances. Silent stop at a track boundary, no error, and
            // the likeliest way to reach it is a long cloud download with the
            // screen off, which is where interruptions go unnoticed.
            scheduleGeneration &+= 1
            let gen = scheduleGeneration

            // Reconnect with the file's format, before the anchor, which
            // takes its rate from the node.
            engine.disconnectNodeOutput(playerNode)
            engine.connect(playerNode, to: engine.mainMixerNode, format: audioFile.processingFormat)

            anchor = PlaybackAnchor(audioFile: audioFile, seekFrame: 0, playerTimeOffset: 0, nodeRate: playerNodeRate)

            duration = Double(audioFile.length) / audioFile.processingFormat.sampleRate
            currentTime = 0

            // Generate waveform asynchronously from the file URL
            generateWaveform(from: waveformSourceURL, for: track)

            // A call (or Siri, an alarm) began while this was loading and is
            // still on. Starting now would activate the session mid-call,
            // which plays into the call and costs the `.ended` notification
            // (`isInterrupted`). So leave the track exactly as `.began` leaves
            // a playing one, ready and silent: nothing on the node,
            // `needsRescheduleOnPlay` set, a resume owed. `.ended` then plays
            // it from the top through `resumeAfterInterruption`, and so does a
            // tap on play, or the retry's give-up, which stops the engine.
            //
            // A load *started* during the call isn't held. That's the
            // listener asking for audio now, as before, and it keeps a stuck
            // `isInterrupted` (no `.ended` ever came) from silencing every
            // track tapped afterwards.
            if isInterrupted, interruptionEpoch != interruptionsAtStart {
                needsRescheduleOnPlay = true
                wasPlayingBeforeInterruption = true
                isPlaying = false
                playbackError = nil
                isLoading = false
                isLoadingTrack = false
                updateNowPlayingInfo()
                prefetchUpcoming()
                #if DEBUG
                print("[Q] loadAndPlay HELD track=\"\(track.name)\" — a call began mid-load; .ended starts it")
                #endif
                return
            }

            playerNode.scheduleSegment(audioFile, startingFrame: 0, frameCount: AVAudioFrameCount(audioFile.length), at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                self?.completionFired(generation: gen)
            }
            // The node is loaded, so the `play()` below must not re-schedule.
            // Miss this and it bumps the generation and schedules Track A a
            // SECOND time — audio plays Track A, then plays it again from the
            // start before finally advancing. (Classic "audio replays after
            // full playthrough" bug; this flag is what guards against it now
            // that starting the engine first no longer implies anything.)
            needsRescheduleOnPlay = false

            if !engine.isRunning {
                do {
                    try AVAudioSession.sharedInstance().setActive(true)
                    try engine.start()
                } catch {
                    #if DEBUG
                    print("[Q] audio start failed track=\"\(track.name)\" error=\(error)")
                    #endif
                    throw PlaybackFailure.Reason.audioUnavailable
                }
            }

            playbackError = nil
            isLoading = false
            isLoadingTrack = false
            // `play()` reports a start that fails by returning false, and
            // this used to drop it: the load carried on as if it had worked,
            // and with `isPlaying` still true from the track before, the lock
            // screen ran its playhead over silence. At a track boundary with
            // the phone asleep that's a silent stop. Now it fails like any
            // other start: paused, with an alert that offers Try Again.
            //
            // Not while a resume is owed, though: a track tapped mid-call
            // while something was playing, or a load landing while the
            // resume after a call is still retrying. The resume plays the
            // segment scheduled here, so an alert then would be a false
            // alarm. (A load a call overtook never gets here: it's held
            // above.)
            guard play() || wasPlayingBeforeInterruption else { throw PlaybackFailure.Reason.audioUnavailable }
            updateNowPlayingInfo()
            prefetchUpcoming()
            scheduleNextTrackGapless(afterGeneration: gen)
        } catch {
            // A superseded load owns none of this state any more — the live
            // one does — and must not report anything either, or every skip
            // through a downloading track raises a failure alert for a track
            // nobody is waiting on.
            guard !Task.isCancelled, token == loadToken else { return }

            isLoading = false
            isLoadingTrack = false
            // Without this the transport is left claiming to play a track that
            // never started. `isPlaying` staying true is what leaves the lock
            // screen extrapolating its playhead at rate 1.0 through silence —
            // the "stopped at the end of track 4, lock screen showing halfway
            // through track 5" failure, which is a load that threw at the
            // boundary and said nothing.
            isPlaying = false
            // Each stage above throws the reason it failed for; anything that
            // gets here otherwise says what it is in its own words — never
            // that the format is to blame, which was this alert's one answer
            // for everything.
            let failure = PlaybackFailure(
                track: track,
                reason: error as? PlaybackFailure.Reason ?? .other(error.localizedDescription)
            )
            self.failure = failure
            playbackError = failure.summary
            updateNowPlayingPlaybackInfo()
            #if DEBUG
            print("[Q] loadAndPlay FAILED track=\"\(track.name)\" token=\(token) reason=\(failure.reason) error=\(error)")
            #endif
        }
    }

    private func convertToCompatibleFormat(_ sourceURL: URL) async throws -> URL {
        let convertedURL = sourceURL.deletingPathExtension().appendingPathExtension("converted.m4a")
        let fm = FileManager.default
        if fm.fileExists(atPath: convertedURL.path) {
            return convertedURL
        }

        let asset = AVURLAsset(url: sourceURL)

        // Check if the asset has any playable audio before attempting conversion
        #if DEBUG
        print("[Convert] Loading tracks for: \(sourceURL.lastPathComponent)")
        #endif
        let tracks: [AVAssetTrack]
        do {
            tracks = try await asset.loadTracks(withMediaType: .audio)
            #if DEBUG
            print("[Convert] Found \(tracks.count) audio track(s)")
            #endif
        } catch {
            #if DEBUG
            print("[Convert] loadTracks failed: \(error)")
            #endif
            throw error
        }
        guard let audioTrack = tracks.first else {
            #if DEBUG
            print("[Convert] No audio tracks found")
            #endif
            throw NSError(domain: "AudioPlayer", code: -1, userInfo: [NSLocalizedDescriptionKey: "No audio track found"])
        }

        // Log track format details
        if let descriptions = try? await audioTrack.load(.formatDescriptions) {
            for desc in descriptions {
                let mediaSubType = CMFormatDescriptionGetMediaSubType(desc)
                let fourCC = String(format: "%c%c%c%c",
                    (mediaSubType >> 24) & 0xFF,
                    (mediaSubType >> 16) & 0xFF,
                    (mediaSubType >> 8) & 0xFF,
                    mediaSubType & 0xFF)
                #if DEBUG
                print("[Convert] Track format: \(fourCC)")
                #endif
                if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc) {
                    #if DEBUG
                    print("[Convert] Sample rate: \(asbd.pointee.mSampleRate), channels: \(asbd.pointee.mChannelsPerFrame), bitsPerChannel: \(asbd.pointee.mBitsPerChannel)")
                    #endif
                }
            }
        }

        // First try AVAssetExportSession (fast path) with timeout
        #if DEBUG
        print("[Convert] Trying AVAssetExportSession...")
        #endif
        if let exportSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) {
            exportSession.outputURL = convertedURL
            exportSession.outputFileType = .m4a

            let exportResult: Bool = await withCheckedContinuation { continuation in
                var resumed = false
                let timeout = DispatchWorkItem {
                    guard !resumed else { return }
                    resumed = true
                    #if DEBUG
                    print("[Convert] Export session timed out")
                    #endif
                    exportSession.cancelExport()
                    continuation.resume(returning: false)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timeout)

                Task {
                    for await state in exportSession.states(updateInterval: 0.1) {
                        switch state {
                        case .pending, .waiting, .exporting:
                            continue
                        @unknown default:
                            break
                        }
                        break
                    }
                    timeout.cancel()
                    guard !resumed else { return }
                    resumed = true
                    let success = fm.fileExists(atPath: convertedURL.path)
                    #if DEBUG
                    print("[Convert] Export session finished, success: \(success)")
                    #endif
                    if !success {
                        #if DEBUG
                        print("[Convert] Export session failed")
                        #endif
                    }
                    continuation.resume(returning: success)
                }
            }

            if exportResult {
                return convertedURL
            }
            try? fm.removeItem(at: convertedURL)
        } else {
            #if DEBUG
            print("[Convert] Could not create export session")
            #endif
        }

        // Fallback: use AVAssetReader + AVAssetWriter for more codec support
        #if DEBUG
        print("[Convert] Trying AVAssetReader/Writer fallback...")
        #endif
        let convertedWAV = sourceURL.deletingPathExtension().appendingPathExtension("converted.wav")
        if fm.fileExists(atPath: convertedWAV.path) {
            return convertedWAV
        }

        nonisolated(unsafe) let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            #if DEBUG
            print("[Convert] AVAssetReader init failed: \(error)")
            #endif
            throw error
        }
        nonisolated(unsafe) let readerOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        reader.add(readerOutput)

        let writer = try AVAssetWriter(outputURL: convertedWAV, fileType: .wav)
        nonisolated(unsafe) let writerInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        writer.add(writerInput)

        guard reader.startReading() else {
            #if DEBUG
            print("[Convert] AVAssetReader startReading failed: \(reader.error?.localizedDescription ?? "unknown")")
            #endif
            try? fm.removeItem(at: convertedWAV)
            throw reader.error ?? NSError(domain: "AudioPlayer", code: -3, userInfo: [NSLocalizedDescriptionKey: "Cannot read audio data"])
        }
        #if DEBUG
        print("[Convert] AVAssetReader started reading")
        #endif

        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writerInput.requestMediaDataWhenReady(on: DispatchQueue(label: "audio.convert")) {
                while writerInput.isReadyForMoreMediaData {
                    if let buffer = readerOutput.copyNextSampleBuffer() {
                        writerInput.append(buffer)
                    } else {
                        writerInput.markAsFinished()
                        if reader.status == .failed {
                            #if DEBUG
                            print("[Convert] Reader failed during read: \(reader.error?.localizedDescription ?? "unknown")")
                            #endif
                        }
                        continuation.resume()
                        return
                    }
                }
            }
        }

        await writer.finishWriting()
        #if DEBUG
        print("[Convert] Writer finished, status: \(writer.status.rawValue)")
        #endif

        guard writer.status == .completed else {
            #if DEBUG
            print("[Convert] Writer failed: \(writer.error?.localizedDescription ?? "unknown")")
            #endif
            try? fm.removeItem(at: convertedWAV)
            throw writer.error ?? NSError(domain: "AudioPlayer", code: -2, userInfo: [NSLocalizedDescriptionKey: "Audio conversion failed"])
        }

        return convertedWAV
    }

    /// How close to the end of the current track (in seconds) we'll wait
    /// before actually scheduling the next track on the player node.
    /// Anything ≥ this and we keep the next track only in memory; below
    /// this, `updateCurrentTime` arms the engine schedule. Tuned to give
    /// the audio engine comfortable lead time without arming so early
    /// that queue mutations late in the track would require a pause.
    private static let armLeadTime: TimeInterval = 0.5

    /// The waits between the gapless preload's download attempts once the
    /// first has failed (`downloadForPreload`). The preload starts at the top
    /// of a track minutes long, so there's time to sit out a dead spot: a
    /// little under two minutes of waiting in all, each attempt itself cut
    /// off by `CloudSession.downloadStallTimeout`.
    private static let preloadRetryDelays: [Duration] = [
        .seconds(2), .seconds(5), .seconds(15), .seconds(30), .seconds(60),
    ]

    /// Two-phase gapless pipeline:
    ///   1. PRELOAD — load the desired next track's audio file and
    ///      waveform into memory. No engine interaction. Idle state.
    ///   2. ARM (`armNextTrackOnEngineIfNeeded`) — take the pre-loaded
    ///      file and `playerNode.scheduleSegment` it. Triggered by
    ///      `updateCurrentTime` when the current track has less than
    ///      `armLeadTime` remaining.
    ///
    /// Splitting these means queue mutations that happen before arming
    /// don't need to touch the engine at all — they just cancel the
    /// in-flight load and start a new one, with zero audible disruption.
    /// Only mutations in the last `armLeadTime` of a track require the
    /// `replaceCurrentScheduling` pause-rebuild path, which is rare.
    private func scheduleNextTrackGapless(afterGeneration gen: UInt64) {
        // Clear any previous gapless state
        nextAudioFile = nil
        nextTrackIndex = nil
        nextFileURL = nil
        nextWaveform = nil
        isGaplessTransition = false
        nextIsFromUserQueue = false
        nextScheduledTrackID = nil

        // Pick the next track from the one definition of "next", so that what
        // gets staged here and what `rebuildGaplessIfNeeded` later checks the
        // staging against can never be two different opinions.
        guard let (nextTrack, nextIdx, fromUserQueue) = desiredNextTrack() else {
            #if DEBUG
            print("[Q] scheduleNextTrackGapless BAIL reason=endOfQueue currentIndex=\(currentIndex) queueLen=\(queue.count) repeat=\(repeatMode) scheduleGen=\(gen)")
            #endif
            return
        }

        #if DEBUG
        print("[Q] scheduleNextTrackGapless QUEUED nextIdx=\(nextIdx) track=\"\(nextTrack.name)\" fromUserQueue=\(fromUserQueue) currentIndex=\(currentIndex) scheduleGen=\(gen)")
        #endif

        gaplessLoadTask?.cancel()
        let trackID = nextTrack.googleFileId
        // Stake out what we're loading immediately so rebuildGaplessIfNeeded's
        // comparison check sees it before the load completes — otherwise
        // a queue mutation that arrives mid-load would needlessly cancel
        // and restart against an identical desired target.
        //
        // Provenance is staked here with the ID rather than at staging time
        // below, because it is half of that comparison. Setting it early is
        // safe: the only reader is `handleTrackEnd`'s gapless branch, which
        // runs solely when `isGaplessTransition` is set, and nothing is armed
        // until the load has staged an audio file.
        nextScheduledTrackID = trackID
        nextIsFromUserQueue = fromUserQueue
        gaplessLoadTask = Task {
            do {
                let fileURL: URL
                if let localURL = nextTrack.localFileURL {
                    fileURL = localURL
                } else {
                    guard let cs = self.cacheService else { return }
                    fileURL = try await downloadForPreload(nextTrack, using: cs, generation: gen)
                }

                // Check generation + cancellation. A queue mutation that
                // happened during loading would have cancelled this task
                // *and* bumped the generation, so either guard catches it.
                try Task.checkCancellation()
                guard gen == scheduleGeneration else { return }

                var audioFile: AVAudioFile
                // As in loadAndPlay: extract the waveform from the converted
                // copy when the original format needed converting.
                var waveformSourceURL = fileURL
                do {
                    audioFile = try AVAudioFile(forReading: fileURL)
                } catch {
                    let convertedURL = try await convertToCompatibleFormat(fileURL)
                    audioFile = try AVAudioFile(forReading: convertedURL)
                    waveformSourceURL = convertedURL
                }

                try Task.checkCancellation()
                guard gen == scheduleGeneration else { return }

                // A follower of another sample rate stays gapless. The node
                // resamples a file segment that doesn't match its own rate
                // (AVAudioPlayerNode's docs: "when playing file segments, the
                // node makes sample rate conversions, if necessary"), so it's
                // scheduled on the node as it stands, and the anchor counts
                // its frames at both rates (`PlaybackAnchor.nodeRate`).
                //
                // A different rate used to be refused here, which sent the
                // boundary to `next()` and a full reload: the node stopped,
                // rewired for the new rate, the engine checked, all with the
                // phone asleep. It stopped there: a 48 kHz MP3 into a 44.1 kHz
                // M4A, 2026-12-17. A different channel count still reloads, since
                // the node drops or adds channels rather than mixing them.
                guard anchor != nil else { return }
                let nodeFormat = playerNode.outputFormat(forBus: 0)
                let nextFormat = audioFile.processingFormat
                guard nextFormat.channelCount == nodeFormat.channelCount else {
                    #if DEBUG
                    print("[Q] preload SKIPPED track=\"\(nextTrack.name)\" channels=\(nextFormat.channelCount) node=\(nodeFormat.channelCount) — the boundary reloads")
                    #endif
                    return
                }
                #if DEBUG
                if nextFormat.sampleRate != nodeFormat.sampleRate {
                    print("[Q] preload track=\"\(nextTrack.name)\" at \(Int(nextFormat.sampleRate)) Hz on a \(Int(nodeFormat.sampleRate)) Hz node — resampled by the node")
                }
                #endif

                // Pre-generate waveform for seamless visual transition,
                // reusing the track's cached copy when one exists.
                let nextDuration = Double(audioFile.length) / audioFile.processingFormat.sampleRate
                let nextBarCount = Self.waveformSampleCount(for: nextDuration)
                let precomputedWaveform: [Float]?
                if let cached = nextTrack.cachedWaveform(expectedCount: nextBarCount) {
                    precomputedWaveform = cached
                } else {
                    // Off the main actor, exactly as `generateWaveform` does
                    // it. This whole Task is main-actor isolated, so calling
                    // the `nonisolated` extractor directly ran a full read of
                    // the next track's audio file on the main thread — while
                    // the current track was playing. Anything that stalls the
                    // main actor here stalls `completionFired`'s hop onto it,
                    // and that hop is the track boundary.
                    let source = waveformSourceURL
                    precomputedWaveform = await Task.detached(priority: .utility) {
                        Self.extractWaveform(from: source, barCount: nextBarCount)
                    }.value
                    if let extracted = precomputedWaveform {
                        await MainActor.run {
                            nextTrack.storeWaveform(extracted)
                            try? nextTrack.modelContext?.save()
                        }
                    }
                }
                let nextSps: Double = {
                    guard let w = precomputedWaveform, nextDuration > 0 else { return 0 }
                    return Double(w.count) / nextDuration
                }()

                try Task.checkCancellation()
                guard gen == scheduleGeneration else { return }

                // Stage in memory but DO NOT arm the engine yet.
                nextAudioFile = audioFile
                nextTrackIndex = nextIdx
                nextFileURL = fileURL
                nextWaveform = precomputedWaveform
                nextWaveformSamplesPerSecond = nextSps
                // `nextIsFromUserQueue` was staked out with the track ID above.
                // isGaplessTransition stays false until armed.
                #if DEBUG
                print("[Q] preload LOADED track=\"\(nextTrack.name)\" fromUserQueue=\(fromUserQueue) — staged, not armed")
                #endif

                // Poll the audio engine's own clock until we're within
                // `armLeadTime` of the current track's end, then arm.
                // This must NOT be driven by `CADisplayLink` because
                // display-link ticks stop firing when the screen is off
                // — the audio engine keeps rendering in background but
                // the UI clock doesn't. Reading
                // `playerNode.lastRenderTime` directly works because the
                // audio thread keeps that timestamp current regardless
                // of screen state.
                while !Task.isCancelled {
                    try Task.checkCancellation()
                    guard gen == scheduleGeneration else { return }
                    let remaining = self.remainingTimeInCurrentTrack()
                    if remaining <= Self.armLeadTime {
                        self.armNextTrackOnEngineIfNeeded()
                        return
                    }
                    // Sleep until we're close to the boundary, with a
                    // 100 ms floor so we don't spin and a generous
                    // ceiling so we re-check periodically even if the
                    // user paused (in which case `remaining` won't
                    // decrease and we want occasional wake-ups in case
                    // playback resumed).
                    let sleepSeconds = max(0.1, min(remaining - Self.armLeadTime, 5.0))
                    try? await Task.sleep(nanoseconds: UInt64(sleepSeconds * 1_000_000_000))
                }
            } catch {
                // Pre-loading failed (a download, only once `downloadForPreload`
                // has run out of retries) — the normal non-gapless transition will
                // happen via handleTrackEnd, which reaches for the track at the
                // boundary instead. Logged because a swallowed reason here is
                // exactly what makes a stalled boundary unreadable after the
                // fact: this is the one line that distinguishes "the user
                // skipped" from "the download never arrived".
                #if DEBUG
                print("[Q] preload FAILED track=\"\(nextTrack.name)\" gen=\(gen) error=\(error)")
                #endif
            }
        }
    }

    /// Seconds remaining in the currently playing track, computed from
    /// the audio engine's render-time clock (not the published
    /// `currentTime`, which is only refreshed by the screen-bound
    /// `CADisplayLink` and so goes stale when the device is locked).
    /// Returns `.infinity` if we can't read the clock yet — callers
    /// treat that as "wait, not time to arm yet."
    private func remainingTimeInCurrentTrack() -> TimeInterval {
        guard let snapshot = anchor,
              let nodeTime = playerNode.lastRenderTime,
              nodeTime.isSampleTimeValid,
              let playerTime = playerNode.playerTime(forNodeTime: nodeTime) else {
            return .infinity
        }
        let elapsedSeconds = snapshot.elapsedSeconds(forEngineSampleTime: playerTime.sampleTime)
        return max(0, snapshot.duration - elapsedSeconds)
    }

    /// The preload's download, tried again while what failed was the network.
    ///
    /// It used to be one attempt. A blip as a track started — Wi-Fi handing
    /// over to cellular, a lift — and nothing asked again for the rest of the
    /// track, though the connection was usually back within seconds; the
    /// boundary then had nothing staged and had to fetch the file itself, with
    /// the screen off, where a stall is least likely to be noticed. A retry
    /// gets a fresh connection now (`CloudSession` retires a dead one), which
    /// is what makes waiting and asking again worth something.
    ///
    /// Only failures that clear up on their own are retried: no connection, a
    /// stall, the drive erroring or rate-limiting. A file that's gone or
    /// refused, or a lapsed sign-in, fails at once as before. There's no
    /// deadline of its own: reaching the boundary with nothing staged sends
    /// `handleTrackEnd` to `next()`, which cancels the preload, and the
    /// boundary's load joins any download still in flight (`SharedTasks`).
    private func downloadForPreload(_ track: Track, using cs: AudioCacheService, generation gen: UInt64) async throws -> URL {
        var retries = 0
        while true {
            do {
                return try await cs.cacheTrack(track)
            } catch {
                try Task.checkCancellation()
                guard gen == scheduleGeneration,
                      retries < Self.preloadRetryDelays.count,
                      Self.clearsUpOnItsOwn(error) else { throw error }
                let delay = Self.preloadRetryDelays[retries]
                retries += 1
                #if DEBUG
                print("[Q] preload RETRY \(retries)/\(Self.preloadRetryDelays.count) in \(delay) track=\"\(track.name)\" gen=\(gen) error=\(error)")
                #endif
                try await Task.sleep(for: delay)
                // A pause, seek or reschedule moved the generation on while
                // this waited, and started a preload of its own.
                guard gen == scheduleGeneration else { throw CancellationError() }
            }
        }
    }

    /// A download failure worth trying again unprompted: the connection, or
    /// the drive having trouble. Classified by the failure alert's own rules,
    /// so the two can't disagree about what a failure was.
    private static func clearsUpOnItsOwn(_ error: Error) -> Bool {
        switch PlaybackFailure.Reason(downloadError: error, suspended: false) {
        case .offline, .driveTrouble: true
        default: false
        }
    }

    /// Take the in-memory pre-loaded next track and actually schedule it
    /// on the player node. After this returns, `isGaplessTransition` is
    /// true and the engine will play the next track immediately when the
    /// current segment ends. Idempotent — called from `updateCurrentTime`
    /// every display tick once we're inside `armLeadTime` of the end.
    private func armNextTrackOnEngineIfNeeded() {
        guard !isGaplessTransition,
              let audioFile = nextAudioFile,
              nextTrackIndex != nil else { return }
        let expectedGen = scheduleGeneration
        isGaplessTransition = true
        playerNode.scheduleSegment(
            audioFile,
            startingFrame: 0,
            frameCount: AVAudioFrameCount(audioFile.length),
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                #if DEBUG
                print("[Q] gaplessCompletion fired expectedGen=\(expectedGen) currentGen=\(self.scheduleGeneration) isGapless=\(self.isGaplessTransition) → \(self.isGaplessTransition && expectedGen == self.scheduleGeneration ? "handleTrackEnd" : "bail")")
                #endif
                guard self.isGaplessTransition, expectedGen == self.scheduleGeneration else { return }
                self.handleTrackEnd()
            }
        }
        #if DEBUG
        print("[Q] arm ARMED on engine expectedGen=\(expectedGen)")
        #endif
    }

    private func clearGaplessState() {
        if isGaplessTransition {
            // Bump generation by 2 to invalidate both the current track's
            // and the pre-scheduled next track's completion handlers
            scheduleGeneration &+= 2
        }
        gaplessLoadTask?.cancel()
        gaplessLoadTask = nil
        nextAudioFile = nil
        nextTrackIndex = nil
        nextFileURL = nil
        nextWaveform = nil
        isGaplessTransition = false
        nextIsFromUserQueue = false
        nextScheduledTrackID = nil
    }

    private func prefetchUpcoming() {
        prefetchTask?.cancel()
        prefetchTask = Task {
            guard let cacheService else { return }

            var tracksToPrefetch: [Track] = Array(userQueue.prefix(2))
            if tracksToPrefetch.count < 2 {
                let remaining = 2 - tracksToPrefetch.count
                let indices = upcomingIndices(count: remaining)
                tracksToPrefetch.append(contentsOf: indices.map { queue[$0] })
            }

            for track in tracksToPrefetch {
                guard !Task.isCancelled else { return }
                if track.isLocal { continue } // Local tracks don't need prefetching
                do {
                    _ = try await cacheService.cacheTrack(track)
                } catch {}
            }
        }
    }

    private func upcomingIndices(count: Int) -> [Int] {
        guard !queue.isEmpty else { return [] }
        var indices: [Int] = []
        for offset in 1...count {
            let next = currentIndex + offset
            if next < queue.count {
                indices.append(next)
            } else if repeatMode == .all {
                indices.append(next % queue.count)
            }
        }
        return indices
    }

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            #if DEBUG
            print("Audio session error: \(error.localizedDescription)")
            #endif
        }
    }

    // MARK: - Time Tracking

    private func startTimeTracking() {
        // Idempotent — if a display link is already running (e.g. we paused
        // but kept the link alive so the centered waveform can resume
        // instantly), don't tear it down and recreate it.
        if timeTimer != nil { return }
        let displayLink = CADisplayLink(target: DisplayLinkTarget { [weak self] in
            self?.updateCurrentTime()
        }, selector: #selector(DisplayLinkTarget.tick))
        // Every tick redraws everything reading `currentTime`, for as long as
        // anything plays; 60 is what it has always had.
        displayLink.preferredFrameRateRange = .sixtyHertz
        displayLink.add(to: .main, forMode: .common)
        timeTimer = displayLink
    }

    private func stopTimeTracking() {
        timeTimer?.invalidate()
        timeTimer = nil
    }

    private func updateCurrentTime() {
        // Capture the anchor in a single atomic load. Everything below
        // operates on this self-consistent snapshot — even if a gapless
        // advance swaps in a new anchor between now and the next tick,
        // we'll just compute against the old one this frame and the new
        // one next frame. No possibility of mixing fields across tracks.
        guard !isSeeking,
              let nodeTime = playerNode.lastRenderTime,
              nodeTime.isSampleTimeValid,
              let playerTime = playerNode.playerTime(forNodeTime: nodeTime),
              let snapshot = anchor else { return }

        let time = snapshot.elapsedSeconds(forEngineSampleTime: playerTime.sampleTime)
        if time >= 0 && time <= snapshot.duration {
            currentTime = time
        }

        // Periodically push elapsed-time to the Now Playing info center so
        // the lock-screen scrubber stays in sync over long tracks.  The
        // system extrapolates from elapsed + rate, but small clock drift
        // accumulates; ~15-second updates prevent visible desync.
        nowPlayingSyncCounter += 1
        if nowPlayingSyncCounter >= 900 {  // ~15 s at 60 fps
            nowPlayingSyncCounter = 0
            updateNowPlayingPlaybackInfo()
        }

    }

    private func handleTrackEnd() {
        #if DEBUG
        print("[Q] handleTrackEnd entry currentIndex=\(currentIndex) isGapless=\(isGaplessTransition) nextTrackIndex=\(nextTrackIndex.map(String.init) ?? "nil") nextIsFromUserQueue=\(nextIsFromUserQueue) userQueueLen=\(userQueue.count) repeat=\(repeatMode) scheduleGen=\(scheduleGeneration)")
        #endif
        if repeatMode == .one {
            seek(to: 0)
            play()
            return
        }

        // If the next track was pre-scheduled gaplessly, just update state
        if isGaplessTransition, let nextIndex = nextTrackIndex, let nextFile = nextAudioFile {
            // If the pre-scheduled track came from the user queue, splice
            // it into the album `queue` at `nextIndex` and pop it off the
            // user queue. The advance below then sets `currentIndex` to
            // that slot. After this, `queue[currentIndex]` correctly
            // reports the now-playing track to anything that reads it
            // (currentTrack, the queue UI, Now Playing info, etc.).
            if nextIsFromUserQueue && !userQueue.isEmpty {
                let queuedTrack = userQueue.removeFirst()
                queue.insert(queuedTrack, at: nextIndex)
                #if DEBUG
                print("[Q] handleTrackEnd spliced userQueue track=\"\(queuedTrack.name)\" into queue at idx=\(nextIndex) remainingUserQueue=\(userQueue.count)")
                #endif
            }
            #if DEBUG
            let nextName = (nextIndex >= 0 && nextIndex < queue.count) ? queue[nextIndex].name : "?"
            print("[Q] handleTrackEnd branch=gapless advancing to nextIndex=\(nextIndex) track=\"\(nextName)\" userQueueLen=\(userQueue.count)")
            #endif
            let precomputedWaveform = nextWaveform
            let precomputedSps = nextWaveformSamplesPerSecond
            isGaplessTransition = false
            nextAudioFile = nil
            nextTrackIndex = nil
            nextFileURL = nil
            nextWaveform = nil
            nextWaveformSamplesPerSecond = 0

            // Compute the new anchor deterministically from the outgoing
            // track's bookkeeping. Querying lastRenderTime at the exact
            // track boundary is unreliable — playerTime(forNodeTime:) can
            // return nil right as one segment ends and the next begins.
            // Using `outgoing.totalFrames - outgoing.seekFrame` is always
            // correct regardless of whether the render thread is at a
            // segment boundary, because both values are known statically
            // from our own bookkeeping rather than the engine's clock.
            //
            // The whole anchor (audioFile / seekFrame / playerTimeOffset)
            // is updated in a single struct assignment — `updateCurrentTime`
            // can never see a mix of new-track and old-track fields.
            //
            // In the node's frames, which the offset counts: a follower the
            // node resampled took a different number of them than it has of
            // its own (`PlaybackAnchor.nodeRate`).
            let outgoing = anchor
            let framesJustPlayed = outgoing.map { $0.nodeFrames(forFileFrames: $0.totalFrames - $0.seekFrame) } ?? 0
            let newOffset = (outgoing?.playerTimeOffset ?? 0) + framesJustPlayed

            currentIndex = nextIndex
            anchor = PlaybackAnchor(audioFile: nextFile, seekFrame: 0, playerTimeOffset: newOffset, nodeRate: playerNodeRate)
            duration = Double(nextFile.length) / nextFile.processingFormat.sampleRate
            currentTime = 0

            // Swap in the pre-computed waveform instantly (no regeneration delay)
            waveformTask?.cancel()
            waveformSamples = precomputedWaveform ?? []
            waveformSamplesPerSecond = precomputedSps

            updateNowPlayingInfo()
            prefetchUpcoming()

            // Pre-schedule the next-next track
            let gen = scheduleGeneration
            scheduleNextTrackGapless(afterGeneration: gen)
            return
        }

        #if DEBUG
        print("[Q] handleTrackEnd branch=fallthrough calling next() userQueueLen=\(userQueue.count)")
        #endif
        next()
    }

    private func applyShuffle() {
        // Keep everything up to and including the current track in place.
        // Only shuffle the upcoming portion of the queue.
        guard currentIndex < queue.count else { return }
        let played = Array(queue[...currentIndex])
        var upcoming = Array(queue[(currentIndex + 1)...])
        upcoming.shuffle()
        queue = played + upcoming
    }

    private func restoreOriginalOrder() {
        // Put the upcoming tracks back in their original (album) order
        // while keeping the current track where it is.
        guard currentTrack != nil else { return }

        // Figure out which tracks have already been played (up to current)
        let playedIds = Set(queue[...currentIndex].map { $0.googleFileId })

        // Upcoming tracks in their original order, excluding already-played ones
        let upcomingOriginal = originalQueue.filter { !playedIds.contains($0.googleFileId) }

        queue = Array(queue[...currentIndex]) + upcomingOriginal
        // currentIndex stays the same — we only changed what comes after
    }

    // MARK: - Now Playing Info Center

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.addTarget { [weak self] _ in
            self?.play()
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
        // Explicitly disable `togglePlayPauseCommand`. iOS dispatches both
        // `pauseCommand` AND `togglePlayPauseCommand` for a single Control
        // Center tap; if both are registered, the second delivery flips our
        // state right back, which is what produced the lock-screen flicker
        // loop before. `playCommand` / `pauseCommand` alone are enough —
        // iOS routes based on current playback rate.
        center.togglePlayPauseCommand.isEnabled = false
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.next()
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.previous()
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(to: event.positionTime)
            return .success
        }
    }

    // MARK: - Audio Session Observers

    private func registerAudioSessionObservers() {
        let nc = NotificationCenter.default

        nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            self?.handleInterruption(note)
        }

        nc.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            self?.handleRouteChange(note)
        }

        nc.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            self?.handleEngineConfigurationChange()
        }
    }

    private func handleInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }

        switch type {
        case .began:
            let owesResume = isPlaying
            #if DEBUG
            print("[Q] interruption began wasPlaying=\(owesResume)")
            #endif
            if isPlaying {
                // Stop the node, and *leave the engine running*.
                //
                // Stopping the node is what fixes the two original bugs: iOS
                // does not reliably stop playback for us here — through a call
                // the node goes on rendering into a dead session — so without
                // this, the sample clock advances for the whole call and the
                // position jumps by its length, and `play()` afterwards is a
                // no-op on a node that was never stopped, leaving a pause icon
                // over silence.
                //
                // Stopping the *engine* as well, though, costs us the `.ended`
                // notification entirely — verified across three call tests: it
                // arrived while the engine kept running and stopped arriving
                // the moment we stopped it, so playback never resumed on its
                // own afterwards. Whether that's iOS handing our session back
                // or suspending the app once it has no audio to render, the
                // remedy is the same, and the engine costs nothing while it's
                // up with a stopped node: it renders silence.
                //
                // This is why `play()` tracks `needsRescheduleOnPlay` rather
                // than reading `engine.isRunning` — with the engine still up,
                // there is nothing in its state that says the node was emptied.
                suspendPlayback(stopEngine: false)
            } else {
                // Nothing to stop, but anything pre-scheduled for a gapless
                // hand-off is invalid regardless.
                scheduleGeneration &+= 1
                clearGaplessState()
            }
            stopTimeTracking()
            // A call raises `.began` more than once — ring, then connect — and
            // the second one finds us already paused, so the debt has to carry
            // forward rather than be recomputed from `isPlaying`. Only `pause()`
            // (a real pause, by the user or by a route going away) voids it.
            wasPlayingBeforeInterruption = owesResume || wasPlayingBeforeInterruption
            isInterrupted = true
            interruptionEpoch &+= 1
        case .ended:
            let rawOptions = info[AVAudioSessionInterruptionOptionKey] as? UInt
            let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions ?? 0)
            #if DEBUG
            print("[Q] interruption ended shouldResume=\(options.contains(.shouldResume)) owesResume=\(wasPlayingBeforeInterruption)")
            #endif
            isInterrupted = false
            guard wasPlayingBeforeInterruption else { return }
            // `.shouldResume` is deliberately not required. It's a hint, it's
            // absent often enough to be unreliable, and the real gate is one
            // step further down anyway: if something else legitimately owns
            // audio now, `setActive(true)` fails and we stay paused. Gating on
            // the hint only adds a way to stay silent when we could have played.
            resumeAfterInterruption()
        @unknown default:
            break
        }
    }

    private func handleRouteChange(_ notification: Notification) {
        guard let info = notification.userInfo,
              let rawReason = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason) else { return }

        // Old device went away (headphones unplugged, Bluetooth disconnected).
        // Apple's convention is to pause rather than switch to the speaker.
        if reason == .oldDeviceUnavailable, isPlaying {
            pause()
        }
    }

    /// Resume after an interruption, retrying across the next second or so.
    ///
    /// One attempt at the moment `.ended` lands is not enough. The call is
    /// still tearing its own session down right then, and the route is still
    /// settling, so `setActive(true)` or — more often, now that `.began` really
    /// does stop the engine — `try engine.start()` throws. `play()` reports
    /// that as a failure and we'd otherwise just stay paused, which is exactly
    /// "it didn't come back on its own, but pressing play worked": by the time
    /// a human reaches the button, the hardware has settled.
    ///
    /// Retrying can't resume against a session we're not entitled to. Activation
    /// failing *is* the gate — if the call is somehow still up, or another app
    /// has taken over, every attempt fails and we stay paused.
    private func resumeAfterInterruption() {
        interruptionResumeTask?.cancel()
        interruptionResumeTask = Task { [weak self] in
            // Immediately, then twice more while the route settles.
            for wait: Duration in [.zero, .milliseconds(400), .milliseconds(1200)] {
                if wait > .zero {
                    do { try await Task.sleep(for: wait) } catch { return }
                }
                guard !Task.isCancelled, let self else { return }
                // The debt is void, or someone beat us to it.
                guard self.wasPlayingBeforeInterruption else { return }
                // A fresh interruption landed mid-retry — a call ringing, then
                // connecting, does exactly this. Activating the session now
                // would play into it.
                guard !self.isInterrupted else { return }
                if self.isPlaying {
                    self.wasPlayingBeforeInterruption = false
                    return
                }
                // A track still loading starts itself when it lands, now that
                // `isInterrupted` is clear. Resuming here would resume the
                // track it replaces: at a boundary that one is at its end, so
                // `play()` advanced again and skipped the loading track;
                // mid-track, the old one's remainder went on the node and the
                // new one played straight after it. So wait for the next
                // attempt. If the load lands in between, it's playing, and the
                // check above pays the debt.
                if self.isLoadingTrack { continue }
                if self.play() {
                    self.wasPlayingBeforeInterruption = false
                    #if DEBUG
                    print("[Q] interruption resume succeeded")
                    #endif
                    return
                }
            }
            guard let self else { return }
            // Still loading after the last attempt: the load starts the track
            // itself when it lands, and starts the engine for it, so there's
            // nothing to give up on. A start that fails then says so (the
            // debt is paid, so `loadAndPlay` raises its alert).
            if self.isLoadingTrack {
                self.wasPlayingBeforeInterruption = false
                #if DEBUG
                print("[Q] interruption resume left to the load in flight")
                #endif
                return
            }
            #if DEBUG
            print("[Q] interruption resume gave up; left paused at \(currentTime)")
            #endif
            self.wasPlayingBeforeInterruption = false
            // Nothing is going to resume now, so stop idling the engine we
            // deliberately left running through the interruption. `play()` will
            // restart it, and `needsRescheduleOnPlay` is still set, so a manual
            // resume from here behaves exactly like one from a normal pause.
            self.engine.stop()
        }
    }

    /// Rebuild the graph after the engine's hardware format changes underneath
    /// it.
    ///
    /// `setupEngine` connects with `format: nil` — "whatever the output is
    /// running at". A call is the textbook way for that to stop being true: the
    /// route moves to the receiver at one sample rate and comes back at
    /// another, and the engine drops the connection when it happens. Without
    /// remaking it, `engine.start()` afterwards can succeed and still render
    /// nothing, which looks identical to the interruption bug above and is a
    /// second, independent cause of it.
    ///
    /// The order this arrives in relative to the interruption notification
    /// isn't guaranteed, so it has to be right either way: first, and we
    /// reconnect while already paused and `.ended` resumes into a good graph;
    /// second, and we stop the silent playback, reconnect, and resume it here.
    private func handleEngineConfigurationChange() {
        // Not while a track loads: `loadAndPlay` stopped the node first thing,
        // so nothing is playing, whatever `isPlaying` still says from the
        // track before. Pausing and playing here would resume *that* track —
        // at a boundary it's at its end, so `play()` advanced again and
        // skipped the one loading; mid-track, both played back to back. A
        // call can raise this mid-load, before its own `.began`. The load
        // reconnects the node itself when it lands.
        let wasPlaying = isPlaying && !isLoadingTrack
        if wasPlaying { pause() }
        engine.connect(playerNode, to: engine.mainMixerNode, format: nil)
        engine.prepare()
        #if DEBUG
        print("[Q] engine configuration changed; graph reconnected wasPlaying=\(wasPlaying) owesResume=\(wasPlayingBeforeInterruption) interrupted=\(isInterrupted)")
        #endif
        if wasPlaying {
            // `play()` re-schedules from `currentTime` because the engine is
            // stopped, so this picks up where it left off rather than
            // restarting the track.
            play()
        } else if wasPlayingBeforeInterruption, !isInterrupted {
            // A resume we still owe, where a stale graph is why `.ended`
            // couldn't honour it — that ordering would otherwise leave the
            // track paused for good.
            //
            // The `isInterrupted` half is not belt-and-braces. This
            // notification fires when the *call* takes the route, at the start
            // of an interruption, not only at the end of one; without the
            // guard this is the line that plays music into a live call.
            resumeAfterInterruption()
        }
    }

    private func updateNowPlayingInfo() {
        var info = [String: Any]()
        info[MPMediaItemPropertyTitle] = currentTrack?.displayName ?? ""
        info[MPMediaItemPropertyArtist] = currentTrack?.album?.artistName ?? ""
        info[MPMediaItemPropertyAlbumTitle] = currentTrack?.album?.name ?? ""
        info[MPMediaItemPropertyPlaybackDuration] = duration
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info

        // Cancel any in-flight artwork fetch from a previous track —
        // otherwise its `await` can complete after the user has skipped
        // ahead and overwrite the lock-screen artwork with the wrong
        // album's image. After ~20 minutes of an album auto-advancing,
        // multiple stale Tasks could otherwise stack up and the last one
        // to finish would win.
        artworkTask?.cancel()
        artworkTask = nil

        if let album = currentTrack?.album, album.isLocal, let albumArtService,
           let path = album.resolvedLocalCoverPath {
            // Through the same task, cancellation and staleness check as the
            // cloud branch below — the local one used to be a *synchronous*
            // `UIImage(contentsOfFile:)` right here, which decoded a full
            // camera-roll photo on the main thread on every track change, with
            // the audio engine's own work already on that thread. The path
            // stands in for `coverFileId` as the identity to verify against,
            // since a local album has no file id.
            let expectedPath = path
            #if DEBUG
            print("[NP] artworkTask START localPath=\(path)")
            #endif
            artworkTask = Task {
                do {
                    let image = await albumArtService.thumbnail(
                        atPath: path, pixelSize: AlbumArtService.displayPixels
                    )
                    try Task.checkCancellation()
                    guard let image else { return }
                    guard currentTrack?.album?.resolvedLocalCoverPath == expectedPath else {
                        #if DEBUG
                        print("[NP] artworkTask STALE expected=\(expectedPath) — dropping")
                        #endif
                        return
                    }
                    let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                    var updatedInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                    updatedInfo[MPMediaItemPropertyArtwork] = artwork
                    MPNowPlayingInfoCenter.default().nowPlayingInfo = updatedInfo
                    #if DEBUG
                    print("[NP] artworkTask APPLIED localPath=\(expectedPath)")
                    #endif
                } catch {
                    // Cancellation — drop quietly.
                }
            }
        } else if let coverFileId = currentTrack?.album?.coverFileId, let albumArtService {
            // Snapshot the expected coverFileId at launch time. When the
            // async fetch completes, we verify the current track's
            // coverFileId still matches before writing — a belt-and-
            // suspenders check on top of cancellation in case the
            // cancellation propagation lost a race.
            let expectedCoverFileId = coverFileId
            #if DEBUG
            print("[NP] artworkTask START coverFileId=\(coverFileId)")
            #endif
            artworkTask = Task {
                do {
                    let image = await albumArtService.image(for: coverFileId)
                    try Task.checkCancellation()
                    guard let image else { return }
                    // Final safety check: the current track must still
                    // be the one we were fetching for. If the user has
                    // advanced, drop the result silently — the new
                    // track's `updateNowPlayingInfo` will have already
                    // kicked off its own artwork fetch.
                    guard currentTrack?.album?.coverFileId == expectedCoverFileId else {
                        #if DEBUG
                        print("[NP] artworkTask STALE expected=\(expectedCoverFileId) current=\(currentTrack?.album?.coverFileId ?? "nil") — dropping")
                        #endif
                        return
                    }
                    let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                    var updatedInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                    updatedInfo[MPMediaItemPropertyArtwork] = artwork
                    MPNowPlayingInfoCenter.default().nowPlayingInfo = updatedInfo
                    #if DEBUG
                    print("[NP] artworkTask APPLIED coverFileId=\(expectedCoverFileId)")
                    #endif
                } catch {
                    // Cancellation — drop quietly.
                }
            }
        }

    }

    private func updateNowPlayingPlaybackInfo() {
        // Use `?? [:]` instead of a guard — on the very first play(),
        // nowPlayingInfo is still nil (updateNowPlayingInfo() hasn't
        // run yet), so a guard would silently skip the rate update
        // and the system would never learn we're playing.
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info

    }

    // MARK: - Waveform

    /// Floor on sample count for very short tracks.  The mini/full scrubbers
    /// peak-downsample to fit available width, so more samples is never
    /// visually worse — but for zoomed views (centered window) we want
    /// enough resolution to show a meaningful 2-second slice.
    private static let waveformMinSamples = 120
    /// Target sample rate for the extracted waveform (samples per second of
    /// audio).  30/s means a 2-second window contains ~60 bars.
    private static let waveformSamplesPerSecond: Double = 30

    /// Computes how many bars to extract for a track of the given duration.
    private static func waveformSampleCount(for duration: TimeInterval) -> Int {
        max(waveformMinSamples, Int(duration * waveformSamplesPerSecond))
    }

    /// Publishes `track`'s cached waveform instantly when one exists;
    /// otherwise reads the audio file at `url` on a background thread,
    /// downsamples into peak-amplitude buckets (0…1), publishes the result
    /// on the main thread, and stores it on the track for next time.
    private func generateWaveform(from url: URL, for track: Track?) {
        waveformTask?.cancel()
        waveformSamples = []
        waveformSamplesPerSecond = 0

        let trackDuration = duration
        let barCount = Self.waveformSampleCount(for: trackDuration)

        if let cached = track?.cachedWaveform(expectedCount: barCount) {
            #if DEBUG
            print("[Player] waveform cache hit bars=\(cached.count)")
            #endif
            waveformSamples = cached
            waveformSamplesPerSecond = trackDuration > 0 ? Double(cached.count) / trackDuration : 0
            return
        }

        waveformTask = Task.detached(priority: .utility) { [weak self] in
            guard let samples = Self.extractWaveform(from: url, barCount: barCount) else { return }
            guard !Task.isCancelled else { return }
            let sps = trackDuration > 0 ? Double(samples.count) / trackDuration : 0
            await MainActor.run { [weak self] in
                self?.waveformSamples = samples
                self?.waveformSamplesPerSecond = sps
                track?.storeWaveform(samples)
                try? track?.modelContext?.save()
            }
        }
    }

    /// Pure function — reads an audio file and returns an array of normalised
    /// peak amplitudes (one per bar).  Returns nil on error.
    private nonisolated static func extractWaveform(from url: URL, barCount: Int) -> [Float]? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }

        let totalFrames = file.length
        guard totalFrames > 0 else { return nil }

        let framesPerBar = Int(totalFrames) / barCount
        guard framesPerBar > 0 else { return nil }

        // Use the file's processing format (deinterleaved float, possibly multi-channel)
        let format = file.processingFormat
        let channelCount = Int(format.channelCount)

        // Process in chunks to keep memory low
        let chunkSize = min(framesPerBar, 65536)
        var peaks = [Float](repeating: 0, count: barCount)
        var globalMax: Float = 0

        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(chunkSize)) else { return nil }

        for barIndex in 0..<barCount {
            if Task.isCancelled { return nil }

            let barStart = AVAudioFramePosition(barIndex) * AVAudioFramePosition(framesPerBar)
            let barEnd = min(barStart + AVAudioFramePosition(framesPerBar), totalFrames)
            var barPeak: Float = 0

            file.framePosition = barStart

            var pos = barStart
            while pos < barEnd {
                let toRead = AVAudioFrameCount(min(Int(barEnd - pos), chunkSize))
                buffer.frameLength = 0
                do {
                    try file.read(into: buffer, frameCount: toRead)
                } catch {
                    break
                }
                guard buffer.frameLength > 0, let channelData = buffer.floatChannelData else { break }

                // Peak amplitude across all channels
                for ch in 0..<channelCount {
                    var chunkPeak: Float = 0
                    vDSP_maxmgv(channelData[ch], 1, &chunkPeak, vDSP_Length(buffer.frameLength))
                    barPeak = max(barPeak, chunkPeak)
                }

                pos += AVAudioFramePosition(buffer.frameLength)
            }

            peaks[barIndex] = barPeak
            globalMax = max(globalMax, barPeak)
        }

        // Normalise to 0…1
        guard globalMax > 0 else { return [Float](repeating: 0, count: barCount) }
        var scale = 1.0 / globalMax
        vDSP_vsmul(peaks, 1, &scale, &peaks, 1, vDSP_Length(barCount))

        return peaks
    }
}

/// Bridging helper so a `CADisplayLink` (which needs an `@objc` selector)
/// can call a plain Swift closure on every display refresh.
private final class DisplayLinkTarget: NSObject {
    private let callback: () -> Void
    init(_ callback: @escaping () -> Void) { self.callback = callback }
    @objc func tick() { callback() }
}

/// A track's load, kept running for a while after Addit leaves the screen.
///
/// Play a track that isn't downloaded yet, lock the phone, and with nothing
/// playing yet iOS suspended Addit with the download half done: no music, and
/// on unlocking, a dead connection reported as an unplayable format. A
/// background task buys the load the time iOS gives any app finishing up —
/// usually enough for a track, which then starts on the lock screen, and from
/// then on playing audio keeps Addit running. When even that time runs out,
/// `wasSuspended` is how the failure that follows knows to say so rather than
/// blame the network.
private final class LoadKeepAlive {
    private var task: UIBackgroundTaskIdentifier = .invalid
    private var granted = false
    private var ranOutOfTime = false
    private var wentToBackground = false
    private var observer: NSObjectProtocol?

    /// iOS took the time back before the load was done — or, having granted
    /// none, sent Addit into the background with the load still running.
    var wasSuspended: Bool {
        ranOutOfTime || (wentToBackground && !granted)
    }

    init() {
        task = UIApplication.shared.beginBackgroundTask(withName: "Load track") { [weak self] in
            self?.ranOutOfTime = true
            self?.end()
        }
        granted = task != .invalid
        wentToBackground = UIApplication.shared.applicationState == .background
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.wentToBackground = true }
        }
    }

    /// Gives the time back. Called when the load finishes either way, and by
    /// iOS's deadline if that comes first; the second call does nothing.
    func end() {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}
