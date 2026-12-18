---
name: audio-playback
description: Deep internals of Addit's AudioPlayerService — the two-phase gapless pipeline, PlaybackAnchor atomic snapshot, user-queue splicing, the cancellable-Task pattern, how a failed load reports why (PlaybackFailure), the NowPlayingView UIKit pager, and PixelSortCoverView. READ THIS before editing playback, queue, gapless transitions, or now-playing UI; these invariants are subtle and easy to revert.
---

# Audio playback internals (Addit)

The most load-bearing, least-obvious code in the app. It is easy to "fix"
backwards. Read the relevant section here before changing
`Services/AudioPlayerService.swift` or the now-playing UI.

## Two-phase gapless pipeline

The design satisfies four constraints that fight each other:

1. Gapless transitions require **pre-scheduling** the next segment on
   `playerNode` before the current ends (the engine reads ahead).
2. The **user queue takes priority** over album order — a queue tap must
   override the next album track even if it's already pre-scheduled.
3. Background gapless must work **with the screen locked**.
4. Queue mutations must **not cause audible pauses** (`playerNode.stop()`
   buffer-flush is ~10–30ms of silence).

### The pipeline (two phases)

- **Phase 1 — Preload** (`scheduleNextTrackGapless`): loads the `AVAudioFile` +
  waveform into memory. **Does not touch the engine.** Runs at track start.
- **Phase 2 — Arm** (`armNextTrackOnEngineIfNeeded`): calls
  `playerNode.scheduleSegment`. Triggered by a **polling `Task`** (NOT
  `CADisplayLink`) watching `playerNode.lastRenderTime`, firing when the current
  track has `armLeadTime` (0.5s) remaining.

**Why polling, not CADisplayLink, for the arm trigger:** `CADisplayLink` stops
ticking when the screen is off. The audio engine keeps rendering in background
(`UIBackgroundModes = audio`), but the UI clock goes dark. Polling
`lastRenderTime` works because that timestamp is maintained on the **audio
thread** regardless of screen state.

### Queue mutations

`rebuildGaplessIfNeeded` branches on phase:
- **Still in Phase 1** (common — mutation >500ms before the boundary): cancel
  the load `Task` and re-preload. **Engine untouched, no pause.**
- **Already in Phase 2** (rare): fall back to `replaceCurrentScheduling`, which
  does the `stop()` rebuild dance with the brief audible pause.

### The album's order changing under its queue (`followAlbumOrder`)

The queue is the `Track`s as they stood when play began; renumbering the album
doesn't move it. `followAlbumOrder(of:)` re-sorts it, called by the album
page's sync once `.addit-data`'s order is applied (`syncAdditMetadata`). A
song link needs it: `ContentView` adds the album and starts the song before
the page has read the order, with the tracks numbered by file name, so the
songs after the shared one used to follow the file names (2026-12-12).

- Only a queue drawn from that album, unshuffled and with nothing spliced in,
  follows. Otherwise only `originalQueue` takes the new order, which is what
  shuffle-off goes back to.
- The playing track carries on; `currentIndex` moves to its new row.
- The follower is **re-stamped, not compared**: `nextTrackIndex` is a slot, and
  a reorder moves slots even when the follower is the same song.
  `rebuildGaplessIfNeeded` no-ops on a matching ID and would leave the boundary
  landing `currentIndex` on the wrong row. Same follower staged → new slot,
  engine untouched; a different one armed → `replaceCurrentScheduling`;
  otherwise cancel and preload again — except mid-load, when the track's own
  start stages the follower from the new order.
- Fetching ahead restarts from the new order, but not mid-load, where it would
  compete with the download the listener is waiting on.
- Edit mode calls it too, from `finishEditing()` — reached only by a save that
  went through — so a reorder saved while the album plays is what plays next.

## `PlaybackAnchor` — atomic snapshot (do not split)

`currentAudioFile`, `seekFrameOffset`, `playerTimeOffset` are bundled into one
`PlaybackAnchor` struct. Every mutation builds a new struct and swaps it in **one
statement**; every reader (esp. `updateCurrentTime`) captures the whole triple in
**one load**. DO NOT split these back into separate fields — the relationships
are now encoded in the type and partial-read races are eliminated by
construction.

- `playerTimeOffset` accumulates across gapless transitions (tracks
  `playerNode.sampleTime` cumulatively). Resets to 0 on `playerNode.stop()` and
  in `replaceCurrentScheduling`.
- A fourth field, **`nodeRate`**, is the rate the node's clock counts in
  (`playerNodeRate`, read from the node at construction). `seekFrame` and
  `totalFrames` count the *file's* frames and `playerTimeOffset` the *node's*;
  they differ only for a gapless follower of another sample rate (next
  section). Go through `fileFrame(forEngineSampleTime:)`,
  `nodeFrames(forFileFrames:)` and `elapsedSeconds`, never raw subtraction.
- `handleTrackEnd` uses the deterministic `framesJustPlayed = totalFrames -
  seekFrame` (NOT `lastRenderTime` at the boundary) because
  `playerTime(forNodeTime:)` can return `nil` exactly at segment boundaries.

## A follower of another sample rate stays gapless

`AVAudioPlayerNode` resamples a **file segment** whose rate isn't its own
(Apple's docs: "when playing file segments, the node makes sample rate
conversions, if necessary"; not true of buffers). So the preload schedules a
follower of any rate on the node as it stands, and refuses only a different
**channel count**, which the node would drop or add rather than mix.

- **Why** (2026-12-17): an album stopped dead, screen locked, where a 48 kHz
  MP3 was followed by a 44.1 kHz M4A. The preload used to
  refuse any rate change, so that boundary went to `next()` and a full reload:
  node stopped, rewired for the new rate, engine checked, with the phone
  asleep. That reload never produced sound and said nothing. Why it fails
  asleep is still unconfirmed (the user remembers an old "can't make a new
  engine while asleep" issue; the code has one engine and never remakes it).
  Making rate changes gapless keeps them off that path entirely.
- **The frame maths.** The node's clock runs at `nodeRate` through a resampled
  follower, so `elapsedSeconds` is `seekFrame / fileRate + nodeFrames /
  nodeRate`, the gapless boundary adds the outgoing track in *node* frames
  (`nodeFrames(forFileFrames:)`), and `replaceCurrentScheduling` reads the
  file frame through `fileFrame(forEngineSampleTime:)`. Without it the clock
  ran 9% fast through a 44.1 kHz follower on a 48 kHz node.
- **Checked offline** against the two real files (manual rendering, a 48 kHz
  node, the 3 s tail of one then the other): the follower sits at 0 frames
  lag, correlation 0.9999, against an independent `AVAudioConverter`
  resample. Confirmed on the phone the same day, screen locked: the MP3 from
  the top into the M4A and on into another 48 kHz track, every
  boundary `branch=gapless` in the `[Q]` log, the preload logging
  "resampled by the node".
- `loadAndPlay` no longer drops `play()`'s `false`: a start that fails throws
  `.audioUnavailable` (paused, alert with Try Again). It used to carry on with
  `isPlaying` still true from the last track, a lock-screen playhead over
  silence. **Except while a resume is owed** (see "A load meets a call").
- **The queue fixes are untouched by this** (audited 2026-12-17 at the user's
  ask). Nothing that decides the next track — `desiredNextTrack`, the
  NO-OP/RESTAMP/re-preload/`replaceCurrentScheduling` branches,
  `restageFollowerAfterReorder`, the generation and token checks — reads a
  format or a frame. A different rate only changes which followers get
  staged (more, now), and the frame maths. Checked with the shipping
  `PlaybackAnchor` compiled into a harness: same-rate anchors give the old
  results exactly (200k random cases), and a late queue change restarting a
  resampled follower 40 s in resumes 0.0 ms from where the clock said; the
  old maths would have jumped ~3.5 s ahead.
- Still on the reload path at a boundary: a channel-count change (a mono demo
  among stereo songs), a preload that failed, and anything after a
  `convertToCompatibleFormat`. If one of those stops asleep, the `[Q]` log of
  the reload is what's needed.

## `nextIsFromUserQueue` + queue splicing

When the gapless target came from `userQueue`, `handleTrackEnd`'s gapless branch
splices `userQueue.removeFirst()` into `queue` at `nextIndex` before advancing
`currentIndex`, so `queue[currentIndex]` reports the now-playing track. The flag
is checked then cleared in the same branch. The UI's `currentTrack` and queue
display depend on this exact splice — change it and both break.

## Two counters, two questions (do not conflate)

- **`scheduleGeneration`** — "are the engine's queued completions still
  valid?" Bumped by everything that touches the node: pause, seek,
  interruption, route change, `replaceCurrentScheduling`, `forget`.
- **`loadToken`** — "is this still the load anybody wants?" Bumped **only** by
  `beginLoadAndPlay`.

A load's staleness must be keyed on `loadToken`. Keying it on
`scheduleGeneration` means a pause *during a download* abandons the load, and
`currentIndex` is then left naming a track whose audio was never anchored.

Corollary that cost a silent stop: **stamp the generation for a segment
*after* the suspensions that precede scheduling it, not before.** `loadAndPlay`
used to capture `gen` at the top and hand it to the completion handler it
registered after the download. Any bump in between — one interruption, one
route change — orphaned that completion permanently, so the track played to its
end and nothing advanced. No error, no log; just silence at a boundary.

## `beginLoadAndPlay` is the only way in

Every transport entry point (`playAlbum`, `playTrack`, `next`, `previous`) calls
`beginLoadAndPlay()`. **Never `Task { await loadAndPlay() }` directly.** The
three statements it runs *synchronously*, before the Task body, are the point:

- `loadTask?.cancel()` — one load at a time. Two concurrent loads each schedule
  a segment, so the superseded track plays through *before* the requested one
  while `currentIndex` names the latter.
- `scheduleGeneration &+= 1` and `isLoadingTrack = true` — the outgoing track's
  completion is still armed until these run. A track that ends in the gap calls
  `handleTrackEnd` → `next()` and advances a second time (press next as a track
  ends, skip two).

Inside the load, bail on `token != loadToken` **without touching `isLoading` /
`isLoadingTrack`** — the live load owns them. Same in the `catch`, or every skip
through a downloading track raises a failure alert.

## `desiredNextTrack()` is the single definition of "next"

`scheduleNextTrackGapless` stages what it returns; `rebuildGaplessIfNeeded`
compares against it. They were once two hand-kept copies of the same branch and
had already drifted (`queue.first` vs `queue[0]` — same track, different
behaviour on an empty queue).

The comparison is on **`(trackID, fromUserQueue)`**, not the ID alone.
Provenance is half the staged identity: the same track can be next both as the
album's following track and as the head of `userQueue`, and only the latter
makes `handleTrackEnd` splice it in and pop the queue. ID-only comparison
no-op'd exactly there — queue the track already up next and it played twice,
with the queue entry never consumed. `nextIsFromUserQueue` is therefore staked
out beside `nextScheduledTrackID` when the load *starts*, not when it stages.

A provenance-only change on an already-staged track takes neither rebuild path.
The audio is the same file either way, so `rebuildGaplessIfNeeded` re-stamps
`nextIsFromUserQueue` / `nextTrackIndex` in place and returns — **engine
untouched**. Falling through to `replaceCurrentScheduling` would stop the node
to re-arm the segment already on it, costing the current track a buffer flush
in its last half second to change nothing but a `Bool`. The test is *staged*
(`nextAudioFile` and `nextTrackIndex` both set), not *armed*: past that point
the preload Task has left its staging block for the arm poll and can no longer
clobber these from the values it captured.

## Cancellable async `Task` pattern (mandatory for new async work)

Four `@ObservationIgnored private var task: Task<Void, Never>?` fields —
`loadTask`, `gaplessLoadTask`, `artworkTask`, `prefetchTask` — follow: `task?.cancel()`
before kicking off a new one, `try Task.checkCancellation()` after each `await`,
and compare-at-write checks before mutating state. This stops stale Tasks from
clobbering current state after the user moves on. Any new async work in this
service MUST follow it — **no fire-and-forget bare `Task { … }`** for anything
touching Observable state.

## NowPlayingView — UIKit-bridged horizontal pager

The horizontal swipe between album cover and EQ visualizer uses
`HorizontalPagerGesture` (a `UIViewRepresentable` wrapping
`UIPanGestureRecognizer`), NOT SwiftUI `DragGesture`/`TabView`. SwiftUI gestures
(even via `.simultaneousGesture`) latch the touch in a way that blocks the
vertical drag that closes the player. The UIKit pan's delegate sets
`gestureRecognizerShouldBegin` to refuse vertical motion, letting that drag
through unblocked. Do not "simplify" this back to SwiftUI gestures.

The dismiss recognizer this defers to used to be a sheet's; the player is now
`NowPlayingPill` — one glass card that is both the mini bar and the full player
— so it's `NowPlayingPill`'s own `DragGesture` instead. Same requirement on the
pager, different thing on the receiving end.

## Interruptions — stop the node, NOT the engine

`.began` calls `suspendPlayback(stopEngine: false)`. Both halves matter, and
they were each learned from a failed call test.

**Stop the node.** iOS does not reliably stop playback for you: through a call
the node goes on rendering into a dead session. Leave it and the sample clock
advances for the whole call, so the position jumps by the call's length when the
display link returns — and `play()` afterwards is a no-op on a node that was
never stopped, so the resume is silent while `isPlaying` is true, the button
shows "pause" over silence, the next tap pauses for real, and only the one after
that plays.

**Leave the engine running.** Stopping it as well costs the `.ended`
notification outright — it arrived while the engine kept running and stopped
arriving the moment we stopped it, so playback never resumed on its own again.
(iOS handing the session back, or suspending an app with no audio to render;
same remedy either way.) A running engine with a stopped node just renders
silence, so it costs nothing.

That combination is why `play()` keys off **`needsRescheduleOnPlay`** and not
`!engine.isRunning`. With the engine still up there is nothing in its state that
says the node was emptied. Every site that schedules the current segment
(`seek`, `replaceCurrentScheduling`, `loadAndPlay`, and `play()` itself) must
clear that flag — leave it set and the segment is queued twice, which plays the
track through and then plays it again from the top.

`pause()` is `suspendPlayback(stopEngine: true)` plus voiding the resume debt.
Only a *real* pause voids it; an interruption must not, because a call raises
`.began` twice (ring, then connect) and the second arrives with `isPlaying`
already false.

`.ended` goes through `resumeAfterInterruption()`, which retries (immediately,
+400 ms, +1200 ms) rather than trying once. The call is still tearing its session
down when the notification lands and the route is still settling, so
`engine.start()` throws on the first attempt — that's "it didn't come back on
its own, but pressing play worked", since a human takes longer than the hardware
to settle. Two deliberate choices in there: `.shouldResume` is **not** required
(it's an unreliable hint, and `setActive(true)` failing is the real gate on
whether we're allowed the session), and retrying is safe for the same reason.

`.AVAudioEngineConfigurationChange` is the second half of the same bug.
`setupEngine` connects with `format: nil`, so a call moving the route to the
receiver and back invalidates the connection; `engine.start()` then succeeds and
renders nothing. `handleEngineConfigurationChange` reconnects, and is written to
be correct in either delivery order relative to `.ended`.

**Nothing may activate the session while `isInterrupted` is set.** That flag
runs `.began` → `.ended`, and the reason it exists is that a configuration
change fires when the *call* takes the route — at the **start** of an
interruption, not only at the end. Resuming on it put music into a live call at
ducked volume, and cost us the `.ended` notification entirely: `setActive(true)`
mid-call tells the system the interruption is over, so there is nothing left for
it to end, and playback then never resumes on its own afterwards. A call also
raises `.began` more than once (ring, then connect), so the second one must find
the resume debt still standing rather than clearing it.

### A load meets a call (2026-12-17)

`loadAndPlay` stops the node first thing, so **while `isLoadingTrack` nothing
is playing**, whatever `isPlaying` still says from the track before. Three
places used to trust that stale `isPlaying` and resume the *outgoing* track:
at a boundary it sits at its end, so `play()` advanced again and skipped the
track that was loading; mid-track, its remainder went on the node and the new
track played straight after it. Now:

- **A load a call overtook is held.** `interruptionEpoch` counts `.began`s, and
  a load notes it when it starts. If it lands with `isInterrupted` set and the
  count moved, it leaves the track as `.began` leaves a playing one: nothing
  on the node, `needsRescheduleOnPlay` set, a resume owed. `.ended` plays it
  from the top (`[Q] loadAndPlay HELD`). Starting it would have activated the
  session mid-call.
- **A load started during the call is not held.** That's the listener asking
  for audio, as before. It's also why the test is the count and not
  `isInterrupted` alone: Apple doesn't promise an `.ended` for every
  `.began`, and a stuck flag must not silence every track tapped afterwards.
- **`resumeAfterInterruption` waits for a load in flight** (`continue`), and
  after its last attempt leaves the start to the load rather than stopping
  the engine under it.
- **`handleEngineConfigurationChange` doesn't pause/play during a load.** A
  call can raise it mid-load before its own `.began`; that pause also stopped
  the engine, which is what loses `.ended`.
- `loadAndPlay`'s failed-start alert is skipped while a resume is owed
  (`wasPlayingBeforeInterruption`), since the resume plays what it scheduled.

Not yet tested with a real call or Siri on the phone. The quick check: tap a
song that isn't downloaded, bring up Siri at once, dismiss it after the
download would be done; the song should start then, from the top.

## PixelSortCoverView — design intent

Shear-sort over a 96×96 luminance grid. Every swap is recorded into a flat array;
tapping the sorted state replays the log **in reverse** for the un-sort
animation — the swap log is the cheap reverse mechanism (no recursion, no
recomputation). Tap states: `idle → sorting → pausedMidSort → reverting →
pausedMidRevert → idle`. Throttled to ~400 swaps/frame.

## A failed load says why (`PlaybackFailure`)

Every failure in `loadAndPlay` used to land in one `catch` that reported
"Unable to play this audio format". The commonest real cause was nothing of the
kind: play a track that isn't downloaded, lock the phone, and with nothing
playing yet iOS suspended the app mid-download; on unlocking, the dead
connection was announced as a codec problem (reported 2026-10-02).

- **Each stage throws its own reason**: fetching (`Reason(downloadError:
  suspended:)` — connection, sign-in, 404/403, 429/5xx), a missing local file,
  decoding after conversion (`Reason(decodeError:)` — the only path to
  `.unsupportedFormat`), and starting the session/engine (`.audioUnavailable`).
  Anything else falls through as `.other` in its own words. Never map a
  non-decode failure to the format.
- **`LoadKeepAlive`** holds a background task for the length of a load, so a
  download started just before the phone locks usually finishes and starts
  playing on the lock screen (after which playing audio keeps the app alive).
  Its expiry is the signal that iOS suspended the load: a dropped connection
  *then* is `.interruptedInBackground`, otherwise `.offline`.
- `failure` drives the alert (cleared when dismissed); `playbackError` is its
  `summary` on the player's subtitle until a track plays. Retryable reasons get
  **Try Again** → `retry(_:)`, which reloads only if the queue is still on that
  track.
- The classification is checkable without a cloud account: run
  `PlaybackFailure.Reason(downloadError:suspended:)` over sample errors with
  Xcode's `RunCodeSnippet` (done 2026-10-02, all as intended).

## Fetching the next track: retried, shared, cut off when it stalls

From the hardening list left after the 2026-07-12 track 4→5 stop (done
2026-10-04). All three are about the network going bad near a boundary.

- **The preload retries its download** (`downloadForPreload`) when the failure
  can clear up by itself — `PlaybackFailure.Reason` says `.offline` or
  `.driveTrouble` — waiting 2, 5, 15, 30 and 60 s between attempts. It was one
  silent attempt, so a blip as a track began left the boundary to fetch the
  file cold, with the screen off. It needs no deadline: a boundary with nothing
  staged goes to `next()`, whose `clearGaplessState()` cancels it. It also stops
  on a generation change, safely, because every path that bumps the generation
  and voids a preload (seek, resume, shuffle, `replaceCurrentScheduling`)
  starts a new one.
- **One download per file** (`AudioCacheService.cacheTrack` through
  `SharedTasks`). The preload and the prefetch ask for the next track the
  moment one starts, and used to download it twice in parallel. A cancelled
  caller leaves at once with `CancellationError`; the download itself is
  cancelled only when nobody is left waiting, and only after a 2 s grace.
  **Don't take the grace out**: at a boundary the preload is cancelled and the
  boundary's own load asks for the same file in the same breath, and the grace
  is what lets that load carry on from the bytes already in instead of starting
  over. The same goes for a skip mid-preload, and for the prefetch of the track
  after next becoming the preload at a gapless advance. Each waiter is a
  continuation resumed exactly once, by whichever of finish or cancel reaches
  it first — both run on the main actor. A waiter left unresumed would be a
  load that never returns, a silent stop by a new route, so a change there
  wants the same check this got: a harness compiled against the shipping file
  (sharing, prompt cancel, cancel-and-re-ask inside the grace, failure, and
  300 randomized cancel rounds under a hang watchdog).
- **A download gives up after 20 s without a byte**
  (`CloudSession.downloadStallTimeout`), not URLSession's minute — see
  `skill://cloud-services`.

## Outstanding / verification queue

- **A track's length can cost a read of the whole file.** `AVAudioFile.length`
  comes from the header for FLAC, WAV, M4A and most MP3s, but an MP3 with no
  Xing/Info frame is measured by reading every frame. Tektra's thirteen
  320 kbps MP3s took well over 100 ms each on an iPhone 16 Pro (2026-10-21).
  The album page measured every on-device track that way on each open, on the
  main thread, and hung for well over a second; it now measures each track
  once, off the main actor, into `Track.durationSeconds`
  (`AlbumDetailView.measureTrackLengths`). Two spots in this service still
  read `length` on the main actor: `loadAndPlay`, and the gapless preload
  (`scheduleNextTrackGapless`) for the next track. Both run as a track starts, so files like these
  can hitch the UI there. That's unfixed, and nobody has reported it yet.

- The three audit suspects (queue race, artwork race, `handleTrackEnd` field
  race) are addressed via `PlaybackAnchor` + the cancellable-Task pattern. Fixes
  are recent and want a long real-world listening session to confirm no
  regressions.
- No test target — verify by building (`xcodebuild … build`) and reading
  `[Q]`/`[NP]` logs during a repro. A preload that had to retry logs
  `[Q] preload RETRY n/5`.
- Still unhandled: `AVAudioSession.mediaServicesWereResetNotification`. After
  iOS restarts its media services every audio object is dead and has to be
  rebuilt; `handleEngineConfigurationChange` only reconnects the engine it
  has. Reproducible on a phone: Settings → Developer → Reset Media Services.
