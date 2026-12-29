# Handoff: work in progress

The current state of unfinished work, for an agent picking it up without the conversation. Update it whenever the state changes; delete a section once its work has shipped. What is still to build is in [PLAN.md](PLAN.md), what needs a phone in [DEVICE-TEST.md](DEVICE-TEST.md), and what is released in `gh release list -R nphil/marquee-ios`.

## Released, not yet tried by the owner

- **Nothing left on the phone's storage.** A repackaged film passes through a moving window in memory (VideoEngine 3.3.0), Live TV keeps 2 minutes in memory and writes files only while paused or behind live (`Packages/MarqueeLive/Sources/LiveEngine/TimeshiftBuffer.swift`), and saved artwork is capped at 256 MB (`App/Images/ImagePipeline.swift`). The released executable is stripped; its symbols are attached to the release (AGENTS.md "Release flow"). Next: his run of checks 54 and 55 and a report sent during a film.
- **Trivia and the report page.** M-Ray never repeats a fact (core-api.md "Trivia"; `MRayEngine`), and Report a Problem shows its result at the top of the page. Next: check 56. M-Ray's server confirms only a small share of the lines it finds, which limits the number of facts, not the app.
- **Resuming.** AVPlayer's large buffer waits until the film plays. Jumps of 25 to 50 minutes were seen to land in under 3 s; closing and reopening at several spots was not (check 53).
- **The X in Settings** (`SettingsCloseButton`) stands where the profile button does and at its size. Next: check 17, that the sheet shrinks back into the round photo with nothing clipped.
- **Automatic backup** was seen working except after a full restart of the iPhone (`App/Backup/BackupCenter.swift`, check 44).

## UI tests

The 242 UI tests that run without a Mac passed on 29 December (`tools/ui-tests-linux/all.sh`), about 70 of them on 0.1.140, which differs from 0.1.141 only in the settings rows with a text field. The other 16, `Remote…` and `BackupPickerTests`, have not run on either: release pushes carry `[skip ui]`. Next: run those with the next change to the TV remote or the backup (`gh workflow run iOS --ref main -f tests='Remote|BackupPicker'`).

## Delivery

Test builds reach the owner's iPhone from a private install page; TestFlight takes only a version he approves (AGENTS.md "TestFlight"). Every push to `main` without `[skip ci]` releases to the Feather feed. The Android app pins a commit of this repo's `Packages/MarqueeCore`, so a shared change lands here first.
