# Handoff: work in progress

The current state of unfinished work, for an agent picking it up without the conversation. Update it whenever the state changes; delete a section once its work has shipped. What is still to build is in [PLAN.md](PLAN.md), what needs a phone in [DEVICE-TEST.md](DEVICE-TEST.md), and what is released in `gh release list -R nphil/marquee-ios`.

## Released, not yet tried by the owner

- **Nothing left on the phone's storage.** A repackaged film passes through a moving window in memory (VideoEngine 3.3.0), Live TV keeps 2 minutes in memory and writes files only while paused or behind live (`Packages/MarqueeLive/Sources/LiveEngine/TimeshiftBuffer.swift`), and saved artwork is capped at 256 MB (`App/Images/ImagePipeline.swift`). The released executable is stripped; its symbols are attached to the release (AGENTS.md "Release flow"). Next: his run of checks 54 and 55 and a report sent during a film.
- **Trivia and the report page.** M-Ray never repeats a fact (core-api.md "Trivia"; `MRayEngine`), and Report a Problem shows its result at the top of the page. Next: check 56. M-Ray's server confirms only a small share of the lines it finds, which limits the number of facts, not the app.
- **Resuming.** AVPlayer's large buffer waits until the film plays. Jumps of 25 to 50 minutes were seen to land in under 3 s; closing and reopening at several spots was not (check 53).
- **Automatic backup** was seen working except after a full restart of the iPhone (`App/Backup/BackupCenter.swift`, check 44).

## UI tests

The recent release pushes carried `[skip ui]`, so the four UI shards have not proved the released code. Next: before or with the next change to the player, navigation or a layout, run them (`gh workflow run iOS --ref main -f tests='.*'`) and read each failure's artifacts before calling it a flake.

## Profile Settings close button

Not built. The Settings sheet opened from Home's profile button still closes with a Done button (`App/RootView.swift`, `.sheet(isPresented: $session.showsSettings)`). Next: an X matching the profile button's size and corresponding position, keeping the Close label and an accessible touch target, so the sheet closes back into the round icon with no clipped ring or photo.

## Delivery

Test builds reach the owner's iPhone from a private install page; TestFlight takes only a version he approves (AGENTS.md "TestFlight"). Every push to `main` without `[skip ci]` releases to the Feather feed. The Android app pins a commit of this repo's `Packages/MarqueeCore`, so a shared change lands here first.
