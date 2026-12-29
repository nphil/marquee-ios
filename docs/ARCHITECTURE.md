# Architecture

Marquee for iPhone is three layers and one external engine. Each boundary exists for a reason that shows up in how the work is built and tested; this file records those reasons so they are not rediscovered. Working rules are in `AGENTS.md`; the public API of the bottom layer is in `docs/core-api.md`.

```
App/                    SwiftUI screens, session, player model, theme      (iOS, CI only)
  |  uses
  +-- Packages/MarqueeLive   direct tuner playback: LiveEngine, MarqueeLive (iOS only)
  +-- VideoEngine            videoengine 3.3.0: on-device remux, FFmpeg (external)
  +-- Packages/MarqueeCore   Plex client, rules, decisions   (Foundation only, Linux-testable)
```

## MarqueeCore: everything that does not draw

MarqueeCore holds the Plex client, the choice of server address, library calls, audio and subtitle rules, and the playback and live route decisions. It imports Foundation (and Observation for `PagedLoader`); `Security` appears only in `KeychainStore`, which compiles on Apple platforms only.

Reasons:

- **No local Mac.** The App target builds and runs UI tests only on a GitHub Actions macOS runner, and the full UI test run takes about 30 minutes even split over 4 runners. Keeping logic out of it gives a 30-second loop: `swift test --build-system native` on Linux runs the whole Core suite. The package declares macOS only so the same tests run on the CI host too.
- **Decisions are pure functions.** `PlaybackRouteDecider.decide`, `LiveRouteDecider.route`, `TrackRules.pick`, `ConnectionRanking`, `HomeLayout.arrange` and `LiveRecordings.mark` take values and return values. The App performs the effect (start a stream, probe an address). A rule change is then a Linux test, and a route is explained in plain words (`RouteReason`) rather than reconstructed from logs.
- **Plex is lenient input.** Plex sends `"1"`, `1` or `true` for one field and omits others, and server versions differ. Models make every field optional and decode through `LenientDecoding`, so a bad field never drops an item.
- **No token in anything that persists.** `PlexError` carries no token or URL; image URLs are built without a token so they are stable cache keys; `URL.removingPlexToken` is the one way to put a URL in a log. Only playback and transcode URLs carry the token, because AVPlayer cannot send headers, and they are never logged or cached.
- **One address at a time, chosen by probing.** A server lists local, remote and relay addresses, and the right one changes with the network. `PlexServerConnection` probes them all in parallel (`/identity`, no token), ranks local over remote over relay and https over http, gives better tiers a short grace period, and reuses only a remembered local address without a probe. `PlexLibrary` moves a read to another address once when the chosen one stops answering and never repeats a write. A download that gets no answer from its address reports it, so the next transfer probes again.
- **Per-item work is async and `Sendable`.** `PlexHTTPClient` is an actor that adds identity and token headers and decodes off the actor; `PagedLoader` is the one `@MainActor @Observable` type, for grid paging, with generations so a late page from an old query is dropped.

## MarqueeLive: a second package for a different platform constraint

Live TV can bypass Plex and read an HDHomeRun-protocol tuner on the home network (`docs/LIVE-TV.md` §2). That needs FFmpeg decoding into sample-buffer layers, which the video engine ships for iOS only. So:

- `LiveEngine` (demuxer, decoders, timeshift buffer, playout servo, tuner connection) imports no AVFoundation, which keeps it testable without a device UI and portable to a scratch package.
- `MarqueeLive` adds the AVFoundation side: `LiveStreamPlayer`, the sample-buffer output and the Picture in Picture and Now Playing types.
- `LiveFixtures` is a synthetic tuner and transport stream used by the engine's tests and linked into Debug app builds, so the Live TV screenshots play something without a real tuner.
- Its tests run on an iOS simulator through `xcodebuild` (the `live` CI job), not `swift test`.

The direct path exists to avoid a server transcode for a one-tuner antenna feed; Plex stays the only source of guide and DVR data, and the fallback when the direct path fails, when away from home, or under AirPlay video.

## App: session, screens, player

### Session and server content

`AppSession` is the single `@Observable` owner of sign-in state, the chosen server, the active Home profile, per-profile settings and the player. The root view switches on its `state`. Secrets (account token, server list with per-server tokens) live in the Keychain; the chosen server, active profile, last working address, profile settings and integrations live in UserDefaults through `SessionStorage`. UI-test launches keep secrets in memory and wipe a dedicated defaults suite, so one test's settings never leak into the next screenshot.

Screens do not own fetch logic scattered across views:

- `Remote<Value>` and `RemoteContent` (`App/Browse/Remote.swift`) hold one screen's server content: nothing until the first answer, then the last good answer kept through later failures with an offline banner and its age. A load that a newer one overtook changes nothing.
- `LoadKey` makes a screen's task restart when the library instance changes (sign-in again, profile or server switch), on Retry, or on a screen-specific input.
- `LibraryChanges` is the record of what this app changed on the server. A confirmed watched, watchlist or deletion change bumps a revision, and every screen that shows the title refreshes it. Deletions are also held as `DeletedTitles`, because Plex lists a deleted title until its trash is emptied and a refetch would bring it back. A deleted title that was on the Watchlist is also kept off the Watchlist screen for the session.

### Navigation and page sound

`TabLayout` (Core) is the person's tab bar: every `Destination` in order and which are tabs, with the rules (Home always, at most five). `App/Navigation/Destinations.swift` gives each destination its title, icon and page; `MainTabs` builds the bar from the layout, and `openDestination` switches to a destination's tab or, when it has none, pushes the same page onto the current tab's stack. The profile's menu reads `tabSelection` to offer the places that are not tabs (DESIGN §7).

### Finding: Search, Refine and Moods

Each page that can be narrowed owns a `Finder` (`App/Discover/Finder.swift`): one `DiscoverChoice` and the `DiscoverResults` it leads to (both Core). `FinderTools` draws the three buttons, `.finds(with:in:)` holds the Refine sheet and starts a new read when the choice, the order or the services change, and the page shows `FinderResults` in place of its own rows while `finder.isActive`. A list opened from Discover is a `FinderPage` with a `FinderSeed`.

`ThemeMusicPlayer` (`AppSession.themeMusic`, one per session) plays a show's theme tune. Pages register the tune they want and the last one shown wins, so a season pushed over its show carries the tune on without a restart. `ThemeMusic.plays` (Core) decides from the setting, app state, other audio, the player and a trailer with sound; `ThemeFade` shapes the volume. The trailer preview mutes itself while the tune is heard, unless the viewer unmuted trailers.

`TrailerCenter` (`AppSession.trailers`, one per session) holds Core's `TrailerFinder`, the YouTube trailers settings and the mute choice of the run. A title page calls it as soon as its title is known, so the online lookup runs beside the page's own requests; `TrailerPreview` then asks for one source after another until one shows a picture. A trailer from YouTube is a video and an audio file joined in an `AVMutableComposition`.

### Caches

- `ImagePipeline` (actor): decoded bitmaps in memory, resized files on disk (256 MB, the least recently used go first), at the pixel size the view draws, so scrolling back and relaunching never refetch and no cell decodes while scrolling. Keys exclude the token and the address and include the server, so `forget(_:server:)` can evict a deleted title's art.
- `GuideCache` (actor, Core): the last Live TV guide per server and DVR, loaded re-anchored to now, so the tab draws at once and still shows something with the server away.
- Track memory (UserDefaults): audio and subtitle choices per server, profile and show, described by language and kind, because stream ids differ in every episode.

### Player

`PlayerModel` is one playback: route, stream, tracks, timeline, offers, play queue. It is separate from `PlayerView` because Picture in Picture, AirPlay, the Lock Screen and the queue must keep working after the screen closes; `PlayerCenter` holds the one active model and the presented one apart for that reason. The same split lets a playback leave the screen without ending: `PlayerCenter.docked` is the film or channel minimised to the mini bar (`MiniPlayer`, in each tab's bottom inset), which holds the playback's own layer view. Close, a sideways swipe on the bar, a new playback, signing out and the server list end it (DESIGN §8.6.1).

- **Route first.** The model calls `PlaybackRouteDecider`, then builds exactly one stream: direct play on AVPlayer, an on-device remux (`RemuxSession` from VideoEngine, for containers AVPlayer cannot open), or a server transcode (HLS). A `StreamKey` records what a track change can switch inside the running stream; anything else starts a new stream at the same position.
- **A remux passes through memory.** The engine holds the film's output around the playhead, a file only for what does not fit, so nothing of a film stays on the phone. The playlist still lists what was let go of: `move` sends a seek before `heldFromSeconds` to a new run, and `checkStall` does the same when Picture in Picture's own skip went there (`wantsReleased`).
- **Rest.** A remux left paused for 5 minutes, or for 20 s in the background, lets go of its output (`restLater`, `RemuxSession.rest`), and the item stays as a picture. `wake` makes the stream again at that position: under the picture when the app comes back to the front (`wakesQuietly`, without the loading ring), or when play is asked for from anywhere.
- **Start path.** The play queue is made beside the start, not before it. A remux run's playlist goes to AVPlayer once 32 s past the landing point are written, or at once when the run is paced or done (`RemuxHandOff`): AVPlayer joins a growing playlist three target durations before its end and otherwise waits for a later re-read. From 1.5 s on, enough listed past the landing point to play until that re-read, one target duration, is enough; a run that cannot give even that is handed over after 20 s. AVPlayer starts once it holds 3 s, and the engine's 15 s forward buffer applies only once it plays (`raiseBuffer`): with every listed segment loaded and the goal above that, AVPlayer waits for its next read of the playlist. Each start's steps show on the Start line of stats for nerds (`StartTiming`).
- **Stalls.** The model tells a remux when AVPlayer waits for data (`setPlayerWaiting`), so a paced run never waits for a playhead that waits for it. While playback waits in mid-play, outside a landing or a seek, the model asks `StallWatch` at once and then every 0.5 s. A remux run that neither read from its source nor added output for 1 s, or a player that waited 1 s with 30 s of output in hand, is stuck: the run restarts at the playhead on the same route, counted on the stats' Recovered line and logged as `stall.recovered`; stuck again within 1 s of that place, the route falls back to the server's conversion. Every other wait, and every wait on a server or direct stream, is the network's: "Waiting for the network" at 2 s, and at 10 s, at a fixed quality, the offer of a lower quality (`VideoQuality.lower`), a cap on the model for this playback that Settings never see. A new stream's wait counts from its own start, as a landing can end between two looks. A source waiting for the link has its own 30 s deadline.
- **Auto quality.** Under Auto (the default), the model keeps an `AdaptiveQuality` for the item, started from the link as recently measured (`LinkMemory`, or a `LinkProbe` read of the file's start) and under Save Data's cap on a metered network. Every 2 s while playing it passes in the link's speed (AVPlayer's access log, or the remux's source rate), the media in hand and the longest network wait; a rung change opens the new server stream on the backend's standby player and swaps it in at a movie time 8 s ahead, or restarts at the playhead where that cannot work. The same reading decides whether a file that needs the remux is read by the phone or streamed by the server (`RouteReach`). Design and rules: docs/adaptive-playback.md.
- **Timeline mapping.** Times are on the movie's timeline; a remux run or a server stream started part-way maps onto it through `origin`, which is why the lock-screen entry (`NowPlaying`) is published by hand. A server stream's origin is measured before it lands (`ServerStreamClock`): AVPlayer times it from the segment where it starts, as listed, while Plex fills that segment from the source's keyframe nearest the listing, up to a few seconds earlier for a copied picture; the first frame's timestamp, less Plex's 10 s base, gives the true start. The listed origin alone put subtitles 1.8 s early after a lost conversion was replaced (2026-11-20).
- **Backend seam.** `VideoBackend` hides AVPlayer. The simulator decodes no video, so UI tests use `StillFrameBackend` (a fixture picture and a clock that ticks like AVPlayer's observer, or never starts for a wait on data) and every player screen, gesture and offer is testable on CI while decoding stays a device-only check.
- **Server side effects.** The server chooses the audio through `selectStreams`, and burns in a picture subtitle only when the viewer picked it (text is never burned in); loudness normalisation and dialog boost are server transcode options, since AVPlayer offers no audio tap on HLS.
- **Subtitles are drawn by the app.** Text cues and image subtitles are drawn in an overlay so one style, timing and position apply to every source, except that a cue the file places itself (`{\an8}`, signs and songs) draws at the top. AVPlayer's own drawing remains only where the overlay cannot be seen (Picture in Picture, AirPlay), and there that cue stays at the bottom.
- **Chromecast.** `CastCenter` wraps the Google Cast SDK (`GoogleCastBackend`; `FakeCast` in UI tests) and searches only while the player or its Settings page is open. A cast moves the model's playback to the receiver: `CastRouteDecider` picks the file or a server stream, AVPlayer stops, and position, play state, Skip Intro, Up Next and timeline reports follow `CastProgress`. Back on the phone, the stream is rebuilt paused at the receiver's position.

### Live TV

`LiveSource` is one protocol with two implementations behind `LiveRouter`, which re-decides per tune using `LiveRouteDecider` (first matching rule of `docs/LIVE-TV.md` §2.2). A direct tune that fails before its first picture or while it plays carries on once through Plex; a tuner's own refusal does not, since Plex would be refused the same way. While the phone holds a one-tuner device, the router reads the recording schedule, warns a minute ahead and lets the tuner go 5 seconds before a recording starts. `LiveTVStore` owns the DVR, channels, guide, filters and recordings for the Live TV tab.

### Theme and design system

`Resources/themes.json` is the only source of colour: 40 themes of 20 roles. `ThemeStore` selects the theme (one per mode when following the system appearance) and views read `@Environment(\.theme)`, so a change repaints the whole app at once. The system parts take the theme's colour scheme and accent. `tools/check_themes.py` proves every theme's contrast on composited colours and that no two themes of a mode are recolours of each other; CI fails on any failure. Space, size and radius come from `App/DesignSystem/Tokens.swift`. The reasoning is in `docs/DESIGN.md` §5.

### Integrations

Integrations (SpeechDock, Bazarr, Radarr, Sonarr, M-Ray, YouTube trailers, Chromecast, the direct Live TV path, anything added later) are off until enabled in Settings, each with its own page and stored connection. They supply data to the core and never styling. Secrets such as an API key go to the Keychain, and an address that is not a viewing preference is kept per iPhone rather than per profile. Radarr and Sonarr are asked only by a title delete (`MediaDeletion`), which removes the title from them with its files and adds it to their import exclusion lists.

M-Ray's rules live in MarqueeCore (`MRayEngine`, `MRayTagLayout`), so the iPhone and Android apps behave alike: an app reports what its player does, measures its labels and draws the published state. On the iPhone `PlayerModel` reports each moment to `MRayCenter` (one per session, holding the settings and the engine), which hands the state back; `PlayerModel.showsMRay` decides whether `MRayLayer` stands in for `PlayerChrome`. VideoEngine does not report a stream's first keyframe, so none is sent for a remux.

The performer page is the same split: `PersonPage` in MarqueeCore decides who the person is, what is listed and which photos show, and each app draws its `PersonPageState` and `PersonPhotosState`, running the page for as long as it is on screen. On the iPhone that is `App/Browse/Person/`: `PersonModel` runs the page, `PersonView` draws it in SwiftUI, and the photos are a view controller of their own (`PersonGalleryController`) that the page presents, because only UIKit's zoom transition can be told which part of a photo is the portrait it grows out of. The photos, their strip and zooming are UIKit scroll views that recycle their pictures; words and buttons over them are SwiftUI. `PersonGalleryModel` holds which photo is in place, and `PersonGalleryPresenter` the portrait on the page, which is another view after the phone is turned.

### Seerr requests

`SeerrSettings` owns the optional connection and the client for the active profile. The address and Pulsarr preference are per phone; the API key and Plex-backed session cookie are kept with other secrets. The client is replaced when its connection or profile changes. `NZBGetSettings` and `MDBListSettings` are the same for their services; without a connection there is no client, so nothing is asked.

`SeerrClient` in MarqueeCore uses the shared transport but owns its cookies; its app session disables automatic cookie storage. Plex sign-in exchanges the profile token for a Seerr session, while API-key sign-in acts as the key’s owner. Session expiry triggers a shared sign-in and one retry. Core owns the request permissions, quality and season rules, status badges and Plex link checks. Requests and title screens display those results, submit through `SeerrSettings`, and reload after a successful request. A Plex link without a server identity is confirmed against the item’s TMDB identifier before use.

Seerr hears from Radarr and Sonarr every five minutes, so it can call a title available before Plex has a whole record of it. `SeerrPlexFinder`, one per app and shared by every title page, uses Seerr’s key when it answers and otherwise looks among the 40 items each movie or show library added last, by TMDB id and then by the `{tmdb-<id>}` folder name (a show’s from its latest episodes’ files). A title is looked for at most once in 20 s, for as long as its page is open. A record Plex added without its Guid list is refreshed, or matched when unmatched, once, and only on a server the account owns. `externalIDs` reads a film’s missing TMDB id from its folder, which covers Requests, delete clean-up and subtitle search.

`DiscoverFeed` loads Discover's rows, not the row views: each row asks Seerr as it nears the screen, in parallel with the others, and its answer survives a lazy stack dropping the view. An answer stays fresh for five minutes, a request sent from a title page reloads the rows quietly, and a row that fails or is empty is hidden.

`AppSession` holds what Discover's screens share: `DiscoverCenter` (the profile's watched and not-interested marks, and what they hide), `RequestCenter` (the profile's requests, followed through one `RequestMonitor` while a screen shows them) and `ScoreBook` (the scores under posters, asked in small batches for posters on screen and kept).

## Tests and seams

| Layer | How it is tested | Seam |
|---|---|---|
| MarqueeCore | Swift Testing on Linux (`PlexTransport` fakes, fixed clocks) | `PlexTransport` protocol, injected clocks and sleeps |
| MarqueeLive | simulator `xcodebuild test`, synthetic tuner | `LiveFixtures`, a simulated clock |
| App | XCUITest on the CI simulator (4 shards, one simulator each, split by `tools/ui-shards.py`), screenshots in dark, light and large text | `FakePlex` (a `URLProtocol` answering from `UITests/FakePlex/`, Debug only), `StillFrameBackend`, `FakeTuner`, a fixed Live TV clock |
| Playback and heat | by hand on an iPhone | `docs/DEVICE-TEST.md` |

Test-only types are `#if DEBUG`, so the Release IPA carries none of them.

## Build and release

XcodeGen builds the project from `project.yml`; the `.xcodeproj` is not stored. CI builds an unsigned Release IPA, runs UI tests in 4 parallel shards with accessibility checks on `main`, and merges screenshots into one `screens` artifact. Successful Core and Live tests plus the device build publish the GitHub release and update the Feather source (`apps.json`); full UI acceptance continues independently, with fixes shipped as a point release. The version is derived from the newest tag. Details are in `AGENTS.md` under CI and release.
