---
name: first-run
description: The empty library and the first run — Find Music in Drive (FindMusicView — the Yours/Shared selector, Select all, adding what's picked), its one intro page (FindMusicIntro — the shelf of covers, WelcomeCovers, the glowing button, the wave into the list, AlbumWave.metal), when it opens by itself (LibraryView.firstRunDue), the welcome held for someone who arrives by a shared link until they reach the library (firstRunOwed; a page while the mini player is up), and the empty state (LibraryEmptyState). READ THIS before editing FindMusicView, FindMusicIntro, AlbumWave.metal, LibraryEmptyState, or the first-run logic in LibraryView.
---

# The empty library and the first run (Addit)

Split out of `skill://library-screen` on 2026-12-15, so work on the first run
doesn't load the grid's internals. Around it: the library itself is
`skill://library-screen`; finding the folders across a drive
(`listAudioEverywhere`, `MusicFolderScan`) and the heads-up before Google's
screens are `skill://cloud-services`; a shared link's side of the held welcome
is `skill://share-links`. The look follows `DESIGN.md`; the first run is where
Clearcoat was tried first.

**No card deck.** Until 2026-12-11 a first trip to the library got four
cards of text over it ("Folders in the cloud are treated as albums…"), then
an empty library whose first step was + → Add Existing → a folder tree that
doesn't say which folders hold music. The user called it boring, vibecoded,
and no help. NN/g's test of card-deck tutorials (70 people, four apps) found
readers did no better than skippers and rated the apps harder, and the cards
were also drawn over everything, so someone arriving from a shared link
tapped through them with their song playing behind the dim. Don't bring
cards back; teach where the thing happens.

**One page, inside Find Music** (`FindMusicIntro`, 2026-12-13, at the
user's ask: the list "cements" the idea, so something should show it
straight up first). A first run of Find Music opens on a picture and one
sentence: rows of folders, each with its album's cover rising out of a
Liquid Glass front (the covers rise as the page arrives; stand-ins, since a
first run has no albums: since 2026-12-14 nine pictures the user picked,
`WelcomeCovers` in the asset catalog, the drawn `SleeveArt` kept unused —
they're real albums' art and real people, so replace them before the App
Store), fading down the page, and "Addit treats
your Drive folders as albums. Edit, share, and collaborate." over "Find my
albums", with no fine print under it (the user: it "looks like we're hiding
something"; the list's footer keeps the trust line). The button glows, the
covers' colours turning around it (`ButtonAura`, 60 Hz, still with Reduce
Motion), and tapping it sends a ring of colour up the sheet from the button
that brings the list in: libraries.dev's "Distortion waves" as the user
screen-recorded it, our own drawing. The page leans toward the button, a
dome of colour rises from it, stretching, blurring and splitting the old page
into colour as it nears, a dark violet wash trailing it; the list arrives
underneath blurred and sharpens; light climbs the sheet's edges
(`ConcentricRectangle`) and lingers ~1.6 s. **No layer effect on a live
screen**: the old page is a snapshot taken at the tap by UIKit
(`ScreenSnapshot`, `drawHierarchy` of the window cropped to the page's
`.global` frame), and the shader (`albumWaveOld`, `AlbumWave.metal`) runs on
that picture; the new screen is the live list, blurred by Core Animation
(`.blur`), which works on anything. Two cuts went wrong first (2026-12-13):
the wave as a layer effect on the live list came out black (a scroll view is
UIKit underneath and can't be drawn into one; nor can Liquid Glass), and a
plain ring of colour with a hole was "NOT the one from the demo". Animations
start a frame after the snapshot is on screen (in the same pass they have no
0 to animate from), and a timer ends the wave if its completion never comes.
About 1.35 s; a fade with Reduce Motion. The app's one glow (`DESIGN.md`). Picked by the user as E2 from a canvas of
mockups ("Addit welcome intro, mockups", rounds 1 and 2). It's Find Music's
own first page (`showsIntro`), not a screen in front of it: the search runs
behind it from the moment the sheet opens, and Skip still closes the whole first look. Opened
from + it doesn't show. Sheet or pushed page alike.

**The first run is Find Music in Drive** (`FindMusicView`): the folders in
the account's Drive that have songs directly inside — what Addit can add as
an album — found for you (`MusicFolderScan`, `skill://cloud-services`) and
offered as rows to pick, newest change first, behind a Yours / Shared
selector (`Clearcoat.Segmented`, 2026-12-12 at the user's ask, replacing two
headed groups). Switching is a push: the two lists cross the whole screen
together on `Clearcoat.slide` (`FindMusicView.pages`: both lists live, the
hidden one offset a screen's width to its own side with no height, so nothing
is inserted mid-slide and the page's height follows the list shown). Select all picks the side shown, and picks on the other side stay picked.
Not Add Existing's Select mode: every row here carries its mark already, so
the screen is always picking (tried 2026-12-13, put back 12-15 at the user's
ask). With nothing of your own but some shared, the list moves to
Shared once the search is done — never mid-search, and never over a choice
the person made. One line does the teaching: "Each one can be an album. Pick the
ones you want." Nothing is pre-ticked: stems folders and sample packs hold
audio too. The count of folders found is the screen's hero number
(`DESIGN.md`), rolling up as pages arrive under a shimmering "Reading your
Drive · N songs" line, so a big drive is never a blank wait; each row has its
song count on the right, like an amount. (Its first cut, 2026-12-11, was a
pixel readout in the old ice-cyan with a stepped ticker; the user called the
styling really bad, and it was the first thing redrawn to `DESIGN.md`.)
Adding lists each folder again (`listAudioFiles`; the search counted songs,
it didn't keep them) and inserts with `AlbumImporter`, one at a time,
stamped like Add Existing's. Its "Choose a folder" closes it and opens Add
Existing from the library (`chooseFolderAfterFindMusic`): two sheets can't be
up at once. It's also in + for good, which is where the empty state points.

**When it opens by itself** (`LibraryView.firstRunDue`): a cloud library
whose drive can search itself (`supportsMusicScan` — Google only for now),
empty, never had its first look (`hasOfferedMusicScan`), with nothing in the
way — not while the Drive-access card is up (the search would fail), not
while a shared link is on its way in (that album is the first thing to see,
and the library won't stay empty), not while a link that failed still has
its alert up (`shareLinks.failure`: the link is let go before the alert is
read, so the library was due under "Can't Open Album"; 2026-12-12), not
over another sheet. A 450 ms beat
late, so the empty library is seen first and the sheet isn't presented in
the pass that swaps the sign-in screen for the library. A library first
seen with albums in it marks the first look done, so emptying it later
doesn't open one, and current testers never see it unasked. Developer
settings' Replay First Run (`replaysFirstRun`) opens it over any library.

**After a shared link** (2026-12-12/13, at the user's ask): someone new who
taps a link again after installing, as the site asks, signs in with the link
waiting, and its album was the library's first sight with albums, so the
welcome never came. Now an empty library with a link on its way in holds its
first look (`linkHoldsFirstRun` → `firstRunOwed`, which also stops the album
the link adds from marking it done), and it comes **as soon as they're out of
the link's album and on the library** (`owedFirstRunDue`: `libraryPath`
empty), 0.6 s after, so the album's 0.26 s slide away is done first. Song
links and album links alike: the user's rule is "as long as they are in the
album they won't see it, but as soon as they go out into our greater
ecosystem, they are welcomed". (For a day song links brought it over the album
2.5 s into the song; the user moved them to the same rule.)

How it's shown follows the mini player (`showOwedFirstRun`): while it's up —
after a song link it always is — **pushed** as `LibraryRoute.findMusic`
(`FindMusicView(isPushed:)`, its own navigation left out and back hidden
behind Skip), because the mini player stands in front of pages and a sheet
would cover it, and the point is that a playing song stays in reach, never a
screen with music on and no way to pause it. Without it, the usual sheet. The
owed look is stored (`@AppStorage("firstRunOwed")`), so someone who leaves the
app on the album and comes back another day is met at the library as it
appears. Find Music closing in any way while one is owed, opened by itself or
from +, is the welcome (`findMusicClosed`): it doesn't come again on top. The
page's close runs from the path (`.findMusic` leaving it), as the sheet's does
from its dismissal. A link that fails leaves the library empty and gets the
ordinary first look, after its alert.

**The empty state** (`LibraryEmptyState`, since 2026-12-16): the old stock
view's words — "No albums yet", "Tap + to add folders from Google Drive" (or
"Tap + to import songs from your iPhone" for Local) — centred over the
library's own grid, waiting: its columns (`LibraryView.gridColumnCount`), its
gutters and its first row's place (`gridPadding`) as bare covers' edges in
`hairline`, cleared in an ellipse around the words and fading out before the
dock. No buttons: + holds every way in (Find Music for good), and signing in
from Local is the account menu's Add Account. It fills the visible height
exactly and sits in a scroll view that never scrolls, because switching
libraries slides in the new page's scroll view (`slideArrival`).

History, so it isn't redone: a stock `ContentUnavailableView` ("Tap +") until
2026-12-11; for a day a centred ornament over a title over two buttons; then
(2026-12-12) a two-tone statement over glass tiles that did the steps (Find
music, Choose a folder, Import from Files, Sign in to a drive) and a
"Sent a link to an album?" tile with Apple's `PasteButton`. The user wasn't a
fan (2026-12-16): they liked the old one more, "but a modern twist is not a
bad idea", with no gimmicky text and far simpler than the welcome. Ten options
were drawn (canvas "Addit empty library, mockups"); this is G, "the grid,
waiting". The paste tile went with the others and has no home yet.
