# Open work

What is still to build or to check for the iPhone, XR glasses, wired TV and linked remote. The implemented features are in [PARITY.md](PARITY.md), the hardware procedures in [DEVICE-TEST.md](DEVICE-TEST.md), the state of work under way in [HANDOFF.md](HANDOFF.md). "Released" never means accepted on a device.

## To build

- **Profile Settings close button.** See HANDOFF.
- **Streaming quality presets.** Auto already streams a measured title by HomeLabber's quality curve ([adaptive-playback.md](adaptive-playback.md)). Open: High, Medium and Low choices for streaming as downloads have them, keeping Auto, Original, fixed qualities and Force Direct Play; showing the desired tier, the resolution actually played and whether it is measured or estimated, and saying so when the link cannot carry it. The tier is a goal: brief dips are absorbed by the buffer, only a sustained deficit reduces it, by as little as possible, and Wi-Fi and cellular are judged by what is measured, not by their names. No second download or streaming engine.
- **Captions and audio tracks on direct Live TV** ([LIVE-TV.md](LIVE-TV.md), LT17 and LT18).
- **Remux Picture in Picture shows LIVE.** Needs a finite playlist from VideoEngine, then a new pin here ([adaptive-playback.md](adaptive-playback.md)).
- **M-Ray on a repackaged film.** The app tells M-Ray no keyframe (`MRayCenter` in `App/Settings/MRayView.swift`), because VideoEngine does not report a remux's first one, so names can belong to a frame a little off. `MRayEngine` already takes it.
- **XR feature coverage.** Compare every phone feature (browse, search, title pages, requests, downloads, Live TV and DVR, playback and tracks, settings) with the glasses surface (DESIGN §8.9) and build the gaps.
- **Eyes-free remote for the LG TV app**, apart from the linked-iPhone remote: through LumaRemoteKit and the LumaTV phone-remote plugin, with touch navigation, haptics and optional motion. Establish what transport the TV supports and measure delay before promising any.
- **XR web mock-ups** of the glasses screens and the remote; not a release gate.

## Parked by the owner

- Official background downloads (`BGContinuedProcessingTask`) in place of `DownloadKeepAlive`, until the App Store launch.
- A swappable FFmpeg, before the app is sold.

Not asked for: quality-map controls inside HomeLabber's own Android and iOS apps. HDMI-CEC from an iPhone has no supported public route; software volume stands in for it.

## Released, waiting for a look on the phone

The numbers are checks in [DEVICE-TEST.md](DEVICE-TEST.md).

- Skip Intro, Up Next, autoplay and track rules: 5.
- Downloads, offline and quality tiers, including a second user's stuck downloads: 14, 15, 16, 20, 25.
- Away from home and the measured link: 20, 32. Lost server conversion: 31. Paused remux: 54.
- Picture in Picture: 7. Orientation: 18. Smoothness: 19, 37. Mini player: 33, 35.
- XR glasses, wired TV, linked phones and touchpad: 21, 22, 23, 24, 26, 27, 28.
- Diagnostic logs: 29. Home at launch: 30. Profile button and Settings sheet: 17.
- Subtitle Style beside the picture: 57. Chapter markers: 58. Rewatch and Continue Watching: 59. Server-stream subtitle timing and Save Data: 60. Scrub previews: 61.
