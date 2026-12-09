# Title playback: ownership and transitions

A stream, a window and a title have different lifetimes. Losing a stream or a window is not permission to close a title or advance its queue. This contract covers on-demand titles, not live TV or trailers.

| Axis | States | Owner |
| --- | --- | --- |
| Title | loading → playing ↔ seeking / switching / reconnecting → finished or waiting for Retry; explicitly closed | PlayerModel; Android PlayerModel |
| Intent | play or pause; independent of the engine's observed rate | Transport controls, including the lock screen. An interruption suspends play without granting permission to resume over a later pause. |
| Presentation | full screen ↔ mini ↔ PiP; background / locked → foreground; external screen / glasses / AirPlay | Player presenter and PiP delegate; Android Activity, mini player and MediaSessionService. Changing visibility transfers presentation, never title ownership. |
| Stream | direct, local remux, server conversion; local or remote address | Backend and route selector. Replacing a route retains title position, intent and queue. Old item events cannot act on the replacement. |

## Terminal events

`PlaybackCloseReason.user` covers explicit Close, Stop or a replacement asked for by the user; `sessionEnded` covers sign-out, a profile switch and the hosting screens going away. Both cancel pending recovery and release the session once. `titleEnd` requires an end event belonging to the current item, outside a run replacement, from a source that is itself complete: a local remux's playlist is closed only after its run finishes, so an end before that is the run's and is recovered. The listed length is not a witness, since a file can be shorter than its listing. A confirmed end enters Finished or advances once under the autoplay setting; it need not dismiss the player. Up Next and explicit episode selection change the item, not the presentation. Credits alone never close the title.

System PiP `didStop` without a restore is the window's X unless the app itself is changing the stream (loading, a far seek's landing, a seek, a reconnect): the X closes the title as Close does (Nitin, 2026-12-09), as in Apple's apps. A window lost during the app's own stream change sends the title to the mini player or background audio instead; a player the system left paused stays paused. Restore brings the same model forward. Portrait belongs to the browsing surface; release the full-screen hold on minimising and re-apply browsing orientation on foreground.

## Recovery

The checkpoint is the current title key plus its pending **title-time** seek target, otherwise its last confirmed title time. A far seek of a remux replaces the run, not the title; the same player item remains installed where supported. A stream start or reconnect may change LAN / remote address or fall back from remux to server once. Never carry a stale checkpoint across an explicit title change. A relaunch resumes from the progress the server holds (reported every 10 seconds); a deliberate rewatch resumes the new playthrough, not the old watched position.

A premature end or failed item while play is wanted resumes at that checkpoint. Reuse the reconnect budget: 1, 2, 4, then at most 8 seconds between attempts, at most 30 seconds from the first failure; reset only after 20 seconds of sustained playback, manual Retry or a new title. Server startup has its existing two retries (2 and 5 seconds; 30 seconds to become ready), and the title's metadata load shares them when the server is unreachable. Permanent refusal or exhausted budget retains the player and checkpoint with Retry and Close. Log one `player heal reason=… at=…` per recovery attempt. No recovery overrides an explicit pause, a newer seek, or Close. A lost audio session is reactivated before play, twice more if refused, then the title stays paused. A frozen picture is logged (`picture.frozen`: five title seconds at 0 displayed frames with the local layer on screen), not healed: a layer in PiP or off screen and the first sample after a start or landing read 0 as well, and no frozen report carries the reading yet.

## Test matrix

Cross full screen, mini, PiP and background with marked intro, chapter named Intro, non-ending credits, ending credits, Up Next countdown and binge. Check the resulting **title and position** and not just button visibility. Test manual-only lower quality and cancelled countdown separately. Only offers already configured for automatic action may act without reachable controls. The final episode has no successor. Fixture families: `ApothecaryS2E24` (Part C), `OPMS1E9` (Preview between two credits), `OPMS3E4` (rejected audio), `PiPFarSeek` (r5f12/rfe15), `PiPOrientation` (ra6aa), `BluetoothInterruption` (read7), `FrozenPicture` (rb020/rf10b), `CrashResume` (r2f07), `LastEpisode` (r3f30) and `RewatchResume`. Replay events and values, not log strings. OS window dismissal, physical output routes and hardware decoder behaviour still need device evidence.
