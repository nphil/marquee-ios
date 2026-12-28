import Foundation
import Testing
@testable import MarqueeCore

struct PlaybackRouteTests {
    /// A player with an on-device remux that does everything except draw picture subtitles.
    static let remuxer = DeviceCapabilities(
        dolbyVisionProfiles: [5, 8], canRemux: true, remuxConvertsAudio: true, remuxKeepsDolbyVision: true,
        remuxCarriesTextSubtitles: true
    )
    static let playerOnly = DeviceCapabilities()

    struct File {
        var media: PlexMedia
        var part: PlexPart
        var tracks: MediaTracks
    }

    static func file(
        _ container: String,
        video: [String: Any] = Fixture.video(),
        streams: [[String: Any]] = [Fixture.audio(2, "eng", isDefault: true)],
        bitrate: Int = 10_000
    ) throws -> File {
        let media = try decode(PlexMedia.self, [
            "id": 1, "container": container, "bitrate": bitrate,
            "Part": [["id": 7, "container": container, "Stream": [video] + streams]],
        ])
        let part = try #require(media.parts.first)
        return File(media: media, part: part, tracks: MediaTracks(part: part))
    }

    static func route(
        _ file: File,
        audio: Int? = nil,
        subtitle: SubtitleDecision = SubtitleDecision(track: nil, source: .rules),
        capabilities: DeviceCapabilities = PlaybackRouteTests.remuxer,
        limits: RouteLimits = RouteLimits(),
        sampleEntry: String? = nil
    ) -> PlaybackRoute {
        PlaybackRouteDecider.decide(
            media: file.media, part: file.part, tracks: file.tracks,
            audio: audio.flatMap(file.tracks.audioTrack(id:)) ?? file.tracks.audio.first,
            subtitle: subtitle, capabilities: capabilities, limits: limits, hevcSampleEntry: sampleEntry
        )
    }

    static func subtitle(_ id: Int, in file: File, _ source: SubtitleDecision.Source) -> SubtitleDecision {
        SubtitleDecision(track: file.tracks.subtitle(id: id), source: source)
    }

    // MARK: Video and container

    @Test func playableMP4PlaysDirectly() throws {
        let hevc = try Self.file("mp4", video: Fixture.video("hevc", bitDepth: 10, colorTrc: "smpte2084"))
        let av1 = try Self.file("mp4", video: Fixture.video("av1", bitDepth: 10))

        let plain = Self.route(try Self.file("mp4"), capabilities: Self.playerOnly)
        #expect(plain.kind == .directPlay && plain.reasons.isEmpty && !plain.reencodesVideo)
        #expect(Self.route(hevc, sampleEntry: "hvc1").kind == .directPlay)
        #expect(Self.route(try Self.file("mov", video: Fixture.video("hevc"))).kind == .directPlay)
        #expect(Self.route(av1, capabilities: DeviceCapabilities(av1: true)).kind == .directPlay)
    }

    @Test func untaggedHEVCInMP4IsRemuxed() throws {
        let hevc = try Self.file("mp4", video: Fixture.video("hevc"))

        let route = Self.route(hevc)
        #expect(route.kind == .remux && route.reasons == [.hevcTag])
        #expect(Self.route(hevc, sampleEntry: "hev1").reasons == [.hevcTag])
    }

    @Test func otherContainersRemuxOnThePhoneOrCopyOnTheServer() throws {
        let mkv = try Self.file("mkv", video: Fixture.video("hevc", bitDepth: 10, colorTrc: "smpte2084"))

        let remux = Self.route(mkv)
        let server = Self.route(mkv, capabilities: Self.playerOnly)

        #expect(remux.kind == .remux && remux.reasons == [.container("mkv")])
        #expect(server.kind == .serverTranscode && !server.reencodesVideo && server.reasons == [.container("mkv")])
    }

    @Test func aPlayerThatOpensMatroskaPlaysItDirectly() throws {
        let opens = DeviceCapabilities(directContainers: DeviceCapabilities.playerContainers.union(["mkv"]))
        let mkv = try Self.file("mkv", video: Fixture.video("hevc", bitDepth: 10, colorTrc: "smpte2084"))

        let route = Self.route(mkv, capabilities: opens)

        // The MP4 sample-entry tag does not apply to Matroska, and a container outside the set still needs a route.
        #expect(route.kind == .directPlay && route.reasons.isEmpty)
        #expect(Self.route(try Self.file("avi"), capabilities: opens).reasons == [.container("avi")])
        #expect(Self.route(try Self.file("mp4", video: Fixture.video("hevc")), capabilities: opens).reasons == [.hevcTag])
    }

    @Test func aPlayerThatListsDolbyVisionSevenPlaysItsBaseLayerDirectly() throws {
        let p7 = try Self.file("mkv", video: Fixture.video("hevc", bitDepth: 10, dolbyVision: (7, 6)))
        let opens = DeviceCapabilities(dolbyVisionProfiles: [7], directContainers: ["mkv"], canRemux: true)
        let without = DeviceCapabilities(directContainers: ["mkv"], canRemux: true)

        #expect(Self.route(p7, capabilities: opens).kind == .directPlay)
        let copied = Self.route(p7, capabilities: without)
        #expect(copied.kind == .remux && copied.reasons == [.dolbyVisionBaseLayer])
    }

    struct Undecodable: Sendable, CustomTestStringConvertible {
        var codec: String
        var bitDepth = 8
        var chroma = "4:2:0"
        var reason: RouteReason
        var testDescription: String { reason.description }
    }

    @Test(arguments: [
        Undecodable(codec: "vc1", reason: .videoCodec("vc1")),
        Undecodable(codec: "mpeg2video", reason: .videoCodec("mpeg2video")),
        Undecodable(codec: "h264", bitDepth: 10, reason: .videoFormat("10-bit H.264")),
        Undecodable(codec: "hevc", chroma: "4:2:2", reason: .videoFormat("HEVC 4:2:2")),
        Undecodable(codec: "hevc", bitDepth: 12, reason: .videoFormat("12-bit HEVC")),
        Undecodable(codec: "av1", reason: .videoCodec("av1")),
    ])
    func videoThePhoneCannotDecodeIsReencoded(_ video: Undecodable) throws {
        let file = try Self.file("mkv", video: Fixture.video(video.codec, bitDepth: video.bitDepth, chroma: video.chroma))

        let route = Self.route(file)

        #expect(route.kind == .serverTranscode && route.reencodesVideo)
        #expect(route.reasons.first == video.reason)
    }

    // MARK: HDR

    @Test func dolbyVisionPlaysOnlyWhereItsProfileSurvives() throws {
        func dolbyVision(_ profile: Int, compatibility: Int, in container: String, codec: String = "hevc") throws -> File {
            try Self.file(container, video: Fixture.video(codec, bitDepth: 10, dolbyVision: (profile, compatibility)))
        }
        let keepsNothing = DeviceCapabilities(canRemux: true, remuxConvertsAudio: true)

        let p5 = try dolbyVision(5, compatibility: 0, in: "mp4")
        #expect(Self.route(p5, sampleEntry: "dvh1").kind == .directPlay)
        #expect(Self.route(p5, capabilities: Self.playerOnly, sampleEntry: "dvh1").reasons == [.dolbyVision(profile: 5)])

        let p5mkv = try dolbyVision(5, compatibility: 0, in: "mkv")
        #expect(Self.route(p5mkv).kind == .remux)
        let lost = Self.route(p5mkv, capabilities: keepsNothing)
        #expect(lost.kind == .serverTranscode && lost.reencodesVideo && lost.reasons.first == .dolbyVision(profile: 5))

        let p7 = Self.route(try dolbyVision(7, compatibility: 6, in: "mkv"))
        #expect(p7.kind == .remux && p7.reasons == [.container("mkv"), .dolbyVisionBaseLayer])

        #expect(Self.route(try dolbyVision(8, compatibility: 1, in: "mkv")).reasons == [.container("mkv")])
        #expect(Self.route(try dolbyVision(9, compatibility: 2, in: "mp4", codec: "h264")).reasons == [.dolbyVision(profile: 9)])
    }

    @Test func dolbyVisionFiveIsNeverCopiedByTheServer() throws {
        let p5mkv = try Self.file("mkv", video: Fixture.video("hevc", bitDepth: 10, dolbyVision: (5, 0)))

        let remote = Self.route(p5mkv, limits: RouteLimits(reach: .relay))

        #expect(remote.kind == .serverTranscode && remote.reencodesVideo && remote.reasons.contains(.dolbyVision(profile: 5)))
    }

    @Test func hdrOnAnSDRScreenIsToneMappedOnlyWhenTheVideoIsCopiedToHLS() throws {
        let sdrScreen = DeviceCapabilities(hdrDisplay: false, canRemux: true)
        let hdr10 = Fixture.video("hevc", bitDepth: 10, colorTrc: "smpte2084")

        let copied = Self.route(try Self.file("mkv", video: hdr10), capabilities: sdrScreen)
        let direct = Self.route(try Self.file("mp4", video: hdr10), capabilities: sdrScreen, sampleEntry: "hvc1")

        #expect(copied.kind == .serverTranscode && copied.reencodesVideo && copied.reasons.first == .hdrOnSDRScreen)
        #expect(direct.kind == .directPlay)
    }

    @Test func hlsLimitsApplyOnlyToCopiedVideo() throws {
        let highLevel = Self.route(try Self.file("mkv", video: Fixture.video("hevc", level: 156)))
        let highFrameRate = Self.route(try Self.file("mkv", video: Fixture.video(frameRate: 119.88)))
        let direct = Self.route(try Self.file("mp4", video: Fixture.video(level: 52, frameRate: 119.88)))

        #expect(highLevel.kind == .serverTranscode && highLevel.reasons.first == .levelOrFrameRate)
        #expect(highFrameRate.reencodesVideo)
        #expect(direct.kind == .directPlay)
    }

    // MARK: Audio

    @Test func unplayableAudioIsSwappedForASameLanguageTrackFirst() throws {
        let dtsAndAC3 = try Self.file("mp4", streams: [
            Fixture.audio(2, "eng", codec: "dts", channels: 6, isDefault: true),
            Fixture.audio(3, "eng", codec: "aac", channels: 2),
            Fixture.audio(4, "eng", codec: "ac3", channels: 6),
        ])
        let route = Self.route(dtsAndAC3, audio: 2, capabilities: Self.playerOnly)

        #expect(route.kind == .directPlay && route.audio?.id == 4 && route.audioIsStandIn)
    }

    @Test func audioWithoutAStandInIsConvertedOnThePhoneOrByTheServer() throws {
        let noMatch = try Self.file("mp4", streams: [
            Fixture.audio(2, "eng", codec: "truehd", channels: 8),
            Fixture.audio(3, "eng", title: "Commentary", codec: "aac"),
            Fixture.audio(4, "eng", title: "English Dub", codec: "aac"),
            Fixture.audio(5, "jpn", codec: "aac"),
        ])

        let remux = Self.route(noMatch, audio: 2)
        let server = Self.route(noMatch, audio: 2, capabilities: Self.playerOnly)

        #expect(remux.kind == .remux && remux.convertsAudio && remux.audio?.id == 2 && !remux.audioIsStandIn)
        #expect(remux.reasons == [.audio("truehd")])
        #expect(server.kind == .serverTranscode && !server.reencodesVideo)
    }

    /// Apple's decoder refuses an MP4 sample made of several E-AC-3 frames, which 5.1 above 1,024 kbit/s always is.
    @Test func dolbyInShortFramesIsConvertedWhereTheDecoderRefusesIt() throws {
        var phone = Self.remuxer
        phone.playsShortDolbyFrames = false
        func film(_ kbps: Int, channels: Int = 6, companion: Bool = false) throws -> File {
            try Self.file("mkv", streams: [Fixture.audio(2, "eng", codec: "eac3", channels: channels, bitrate: kbps)]
                + (companion ? [Fixture.audio(3, "eng", codec: "ac3", channels: 6, bitrate: 640)] : []))
        }

        let short = Self.route(try film(1_536), capabilities: phone)
        #expect(short.kind == .remux && short.convertsAudio && !short.reencodesVideo)
        #expect(!Self.route(try film(1_024), capabilities: phone).convertsAudio)
        // 7.1 passes that rate with full frames.
        #expect(!Self.route(try film(1_664, channels: 8), capabilities: phone).convertsAudio)
        #expect(!Self.route(try film(1_536), capabilities: Self.remuxer).convertsAudio)
        let companion = Self.route(try film(1_536, companion: true), capabilities: phone)
        #expect(companion.audio?.id == 3 && companion.audioIsStandIn && !companion.convertsAudio)

        // The server repackages the same frames, so it converts them too.
        let item = try decode(PlexMetadata.self, ["ratingKey": "12", "Media": [["id": 1, "Part": [["id": 7]]]]])
        func copiesAudio(_ route: PlaybackRoute) -> String? {
            TranscodeRequest(item: item, route: route).queryItems(location: "lan").first { $0.name == "directStreamAudio" }?.value
        }
        #expect(copiesAudio(short) == "0")
        #expect(copiesAudio(Self.route(try film(640), capabilities: phone)) == "1")
    }

    @Test func audioTheDecoderRefusedIsConvertedFromThenOn() throws {
        let film = try Self.file("mp4", streams: [Fixture.audio(2, "eng", codec: "eac3", channels: 6, bitrate: 640)])
        #expect(Self.route(film).kind == .directPlay)
        var phone = Self.remuxer
        phone.refusedAudio = [2]
        let converted = Self.route(film, capabilities: phone)
        #expect(converted.kind == .remux && converted.convertsAudio)
    }

    // MARK: Subtitles

    @Test func onlyAPictureSubtitleIsBurnedAndOnlyForAHandPick() throws {
        let mkv = try Self.file("mkv", streams: [
            Fixture.audio(2, "eng"),
            Fixture.subtitle(3, "eng", codec: "pgs"),
            Fixture.subtitle(4, "eng", title: "Forced", codec: "ass", forced: true),
            Fixture.subtitle(5, "fra", external: true),
            Fixture.subtitle(6, "spa", codec: "pgs", external: true),
        ])

        let handPick = Self.route(mkv, subtitle: Self.subtitle(3, in: mkv, .handPick))
        #expect(handPick.kind == .serverTranscode && handPick.reencodesVideo)
        #expect(handPick.reasons.first == .burnsSubtitle && handPick.subtitle == .burnedIn(mkv.tracks.subtitles[0]))

        let remembered = Self.route(mkv, subtitle: Self.subtitle(3, in: mkv, .remembered))
        #expect(remembered.kind == .remux && remembered.subtitle == .notShown(mkv.tracks.subtitles[0]))
        #expect(Self.route(mkv, subtitle: Self.subtitle(3, in: mkv, .rules)).subtitle == .notShown(mkv.tracks.subtitles[0]))

        #expect(Self.route(mkv, subtitle: Self.subtitle(4, in: mkv, .rules)).subtitle == .inStream(mkv.tracks.subtitles[1]))
        #expect(Self.route(mkv, subtitle: Self.subtitle(5, in: mkv, .rules)).subtitle == .sidecar(mkv.tracks.subtitles[2]))
        #expect(Self.route(mkv, subtitle: Self.subtitle(6, in: mkv, .handPick)).subtitle == .burnedIn(mkv.tracks.subtitles[3]))
        var draws = Self.remuxer
        draws.drawsImageSubtitles = true
        #expect(Self.route(mkv, subtitle: Self.subtitle(6, in: mkv, .handPick), capabilities: draws).subtitle
            == .sidecar(mkv.tracks.subtitles[3]))
    }

    @Test func rememberedSubtitleBurnsWhenTheVideoIsReencodedAnyway() throws {
        let vc1 = try Self.file("mkv", video: Fixture.video("vc1"), streams: [
            Fixture.audio(2, "eng"),
            Fixture.subtitle(3, "eng", codec: "pgs"),
        ])

        let remembered = Self.route(vc1, subtitle: Self.subtitle(3, in: vc1, .remembered))
        let automatic = Self.route(vc1, subtitle: Self.subtitle(3, in: vc1, .rules))

        #expect(remembered.subtitle == .burnedIn(vc1.tracks.subtitles[0]))
        #expect(!remembered.reasons.contains(.burnsSubtitle))
        #expect(automatic.subtitle == .notShown(vc1.tracks.subtitles[0]))
    }

    @Test func captionsInTheVideoLastOnlyWhileTheVideoIsCopied() throws {
        func file(_ video: [String: Any]) throws -> File {
            try Self.file("mkv", video: video, streams: [Fixture.audio(2, "eng"), Fixture.subtitle(3, "eng", codec: "eia_608", inVideo: true)])
        }
        let copied = try file(Fixture.video())
        let reencoded = try file(Fixture.video(bitDepth: 10))

        #expect(Self.route(copied, subtitle: Self.subtitle(3, in: copied, .rules)).subtitle == .inStream(copied.tracks.subtitles[0]))
        #expect(Self.route(reencoded, subtitle: Self.subtitle(3, in: reencoded, .rules)).subtitle
            == .notShown(reencoded.tracks.subtitles[0]))
    }

    @Test func textInsideTheFileIsNeverBurnedIn() throws {
        // VC-1 sends the file through the server, which has no way to put embedded text on the screen.
        let vc1 = try Self.file("mkv", video: Fixture.video("vc1"), streams: [
            Fixture.audio(2, "eng"),
            Fixture.subtitle(3, "eng"),
            Fixture.subtitle(4, "eng", codec: "ass", external: true),
        ])

        for source in [SubtitleDecision.Source.handPick, .remembered, .rules] {
            let route = Self.route(vc1, subtitle: Self.subtitle(3, in: vc1, source))
            #expect(route.kind == .serverTranscode && !route.reasons.contains(.burnsSubtitle))
            #expect(route.subtitle == .notShown(vc1.tracks.subtitles[0]))
        }
        // A separate file is drawn by the app on any route.
        #expect(Self.route(vc1, subtitle: Self.subtitle(4, in: vc1, .handPick)).subtitle == .sidecar(vc1.tracks.subtitles[1]))
    }

    @Test func aConvertedDownloadBurnsOnlyAPictureSubtitleTheServerSelected() throws {
        func request(_ subtitle: [String: Any]) throws -> TranscodeRequest {
            let item = try decode(PlexMetadata.self, [
                "ratingKey": "12",
                "Media": [["id": 1, "Part": [["id": 7, "Stream": [Fixture.video(), Fixture.audio(2, "eng"), subtitle]]]]],
            ])
            return TranscodeRequest(download: item, mediaIndex: 0, target: DownloadTarget(videoKbps: 3400, height: 720), session: "s-1")
        }

        #expect(try request(Fixture.subtitle(3, "eng", codec: "pgs", selected: true)).burnsSubtitles)
        #expect(try !request(Fixture.subtitle(3, "eng", selected: true)).burnsSubtitles)
        #expect(try !request(Fixture.subtitle(3, "eng", codec: "pgs")).burnsSubtitles)
    }

    // MARK: Limits

    @Test func aQualityBelowTheFileConvertsItToFit() throws {
        let large = try Self.file("mp4", bitrate: 20_000)
        let small = try Self.file("mp4", bitrate: 3_000)

        let limited = Self.route(large, limits: RouteLimits(quality: .mbps8))
        let shrunk = Self.route(small, limits: RouteLimits(quality: .mbps4))

        #expect(limited.kind == .serverTranscode && limited.reencodesVideo && limited.reasons == [.bitrateLimit(kbps: 8_000)])
        #expect(limited.maxVideoBitrateKbps == 8_000 && limited.videoResolution == nil)
        // Within a 720p quality's rate, but a larger picture than it allows.
        #expect(shrunk.reasons == [.bitrateLimit(kbps: 4_000)] && shrunk.videoResolution == "1280x720")
        #expect(Self.route(small, limits: RouteLimits(quality: .mbps8)).kind == .directPlay)
        #expect(Self.route(large, limits: RouteLimits(phoneOnly: true, quality: .mbps8)).kind == .directPlay)
    }

    @Test func aQualityMapsTargetStandsInForTheQualitysCapAndFrame() throws {
        let large = try Self.file("mp4", bitrate: 20_000)
        let target = DownloadTarget(videoKbps: 3_000, height: 720)

        // The target is the limit though the quality names a higher rung, and the slow-link cap, 3200 here, does not
        // lower the cap the target needs to get its size from Plex.
        let route = Self.route(large, limits: RouteLimits(quality: .mbps8, target: target, linkKbps: 4_000))

        #expect(route.kind == .serverTranscode && route.reencodesVideo)
        #expect(route.reasons.contains(.bitrateLimit(kbps: 3_192)))
        #expect(route.maxVideoBitrateKbps == target.maxVideoBitrateKbps && target.maxVideoBitrateKbps > 3_200)
        #expect(route.videoResolution == "1280x720")
        // A file the target does not save on plays as it is, and the phone-only setting still wins.
        let lean = try Self.file("mp4", bitrate: 3_000)
        #expect(Self.route(lean, limits: RouteLimits(target: DownloadTarget(videoKbps: 5_000, height: 1080))).kind == .directPlay)
        #expect(Self.route(large, limits: RouteLimits(phoneOnly: true, target: target)).kind == .directPlay)
    }

    @Test func aLowerQualityHalvesTheRatePlayingNow() {
        #expect(VideoQuality.original.lower(mediaKbps: 11_200) == .mbps4)
        #expect(VideoQuality.original.lower(mediaKbps: 40_000) == .mbps20)
        // Under a ceiling the file is above, the ceiling is the rate playing.
        #expect(VideoQuality.mbps8.lower(mediaKbps: 40_000) == .mbps4)
        #expect(VideoQuality.mbps4.lower(mediaKbps: 3_000) == nil)
        #expect(VideoQuality.original.lower(mediaKbps: nil) == nil)
    }

    @Test func serverReasonsStreamFromTheServerCopyingTheVideo() throws {
        let file = try Self.file("mp4", bitrate: 20_000)

        for reason in [RouteReason.onDeviceFailed, .directPlayOff, .airPlay] {
            let route = Self.route(file, limits: RouteLimits(serverReason: reason))
            #expect(route.kind == .serverTranscode && !route.reencodesVideo && route.reasons == [reason])
        }
    }

    @Test func anUnmeasuredLinkOrTheRelayStreamsRemuxFilesFromTheServer() throws {
        let mkv = try Self.file("mkv")
        let mp4 = try Self.file("mp4")

        let unmeasured = Self.route(mkv, limits: RouteLimits(reach: .unmeasured))
        let relay = Self.route(mkv, limits: RouteLimits(reach: .relay))

        #expect(unmeasured.kind == .serverTranscode && !unmeasured.reencodesVideo)
        #expect(unmeasured.reasons == [.unmeasuredLink, .container("mkv")])
        #expect(relay.reasons == [.relay, .container("mkv")])
        #expect(Self.route(mp4, limits: RouteLimits(reach: .relay)).kind == .directPlay)
    }

    /// The first start after a launch has no reading: it measures the link unless the file simply plays as it is.
    @Test func theLinkIsProbedForAnyStartThatIsNotDirectPlayWithoutAReading() throws {
        let mkv = try Self.file("mkv")
        let mp4 = try Self.file("mp4")

        #expect(LinkProbe.isNeeded(route: Self.route(mkv, limits: RouteLimits(reach: .unmeasured)), reach: .unmeasured))
        #expect(!LinkProbe.isNeeded(route: Self.route(mp4, limits: RouteLimits(reach: .unmeasured)), reach: .unmeasured))
        #expect(!LinkProbe.isNeeded(route: Self.route(mkv, limits: RouteLimits(reach: .relay)), reach: .relay))
        let measured = RouteReach.nearByLink(kbps: 160_000)
        #expect(!LinkProbe.isNeeded(route: Self.route(mkv, limits: RouteLimits(reach: measured)), reach: measured))
    }

    /// A read cut short by its window still measures a slow link; a fast one ending early on too little does not.
    @Test func aProbeReadNeedsEnoughDataOrItsWholeWindow() {
        #expect(LinkProbe.kbps(bytes: 4 << 20, seconds: 0.2) == 167_772)
        #expect(LinkProbe.kbps(bytes: 125_000, seconds: 0.5) == 2_000)
        #expect(LinkProbe.kbps(bytes: 64 << 10, seconds: 0.01) == nil)
    }

    @Test func aFastLinkLetsThePhoneRemuxAwayFromHome() throws {
        let mkv = try Self.file("mkv", bitrate: 1_800)

        let route = Self.route(mkv, limits: RouteLimits(reach: .nearByLink(kbps: 130_800)))

        #expect(route.kind == .remux && !route.reencodesVideo)
        #expect(route.reasons == [.container("mkv"), .fastLink(kbps: 130_800)])
        #expect(route.reasons.map(\.description) == ["MKV file", "Server at 131 Mbps, fast enough for the original"])
    }

    @Test func aShortLinkHasTheServerRepackageTheFile() throws {
        let mkv = try Self.file("mkv", bitrate: 1_800)

        let route = Self.route(mkv, limits: RouteLimits(reach: .remoteByLink(kbps: 12_000, needs: 20_000)))

        #expect(route.kind == .serverTranscode && !route.reencodesVideo)
        #expect(route.reasons == [.shortLink(kbps: 12_000, needs: 20_000), .container("mkv")])
        #expect(route.reasons[0].description == "Server at 12 Mbps, short of the 20 Mbps the phone needs to read the file")
    }

    @Test func theServersLimitStreamsFromTheServerWhateverTheLinkCarries() throws {
        let route = Self.route(try Self.file("mkv"), limits: RouteLimits(reach: .remoteByServer))

        #expect(route.kind == .serverTranscode && !route.reencodesVideo)
        #expect(route.reasons == [.serverLimit, .container("mkv")])
    }

    @Test func reachDoesNotMoveDirectPlay() throws {
        let mp4 = try Self.file("mp4")

        for reach in [RouteReach.nearByLink(kbps: 130_800), .remoteByLink(kbps: 5_000, needs: 30_000), .remoteByServer] {
            let route = Self.route(mp4, limits: RouteLimits(reach: reach))
            #expect(route.kind == .directPlay && route.reasons.isEmpty)
        }
    }

    @Test func aQualityCapStillConvertsOverAFastLink() throws {
        let mkv = try Self.file("mkv", bitrate: 8_000)

        let route = Self.route(mkv, limits: RouteLimits(quality: .mbps4, reach: .nearByLink(kbps: 130_800)))

        #expect(route.kind == .serverTranscode && route.reencodesVideo && route.maxVideoBitrateKbps == 4_000)
        #expect(route.reasons == [.bitrateLimit(kbps: 4_000), .container("mkv")])
    }

    @Test func theFastLinkNoteIsLeftOffWhenTheServerEncodesForAnotherReason() throws {
        let highLevel = try Self.file("mkv", video: Fixture.video("hevc", level: 156))

        let route = Self.route(highLevel, limits: RouteLimits(reach: .nearByLink(kbps: 130_800)))

        #expect(route.kind == .serverTranscode)
        #expect(!route.reasons.contains(.fastLink(kbps: 130_800)))
    }

    @Test func aSlowLinkHasTheServerEncodeUnderIt() throws {
        let file = try Self.file("mkv", bitrate: 4_349)

        let slow = Self.route(file, limits: RouteLimits(linkKbps: 5_000))
        let fast = Self.route(file, limits: RouteLimits(linkKbps: 5_500))

        #expect(slow.kind == .serverTranscode && slow.reencodesVideo && slow.maxVideoBitrateKbps == 4_000)
        #expect(slow.reasons == [.slowLink(kbps: 5_000), .container("mkv")])
        #expect(fast.kind == .remux && fast.maxVideoBitrateKbps == nil)
    }

    @Test func audioEnhancementStreamsFromTheServerCopyingTheVideo() throws {
        let mp4 = try Self.file("mp4")

        let enhanced = Self.route(mp4, limits: RouteLimits(audioEnhancements: .boostDialog))
        let forced = Self.route(mp4, limits: RouteLimits(phoneOnly: true, audioEnhancements: .boostDialog))

        #expect(enhanced.kind == .serverTranscode && !enhanced.reencodesVideo && enhanced.reasons == [.audioEnhancement])
        #expect(enhanced.audioEnhancements == .boostDialog)
        #expect(forced.kind == .directPlay && forced.audioEnhancements.isEmpty)
    }

    @Test func forcedDirectPlayNeverUsesTheServer() throws {
        let mkv = try Self.file("mkv", video: Fixture.video("vc1"), streams: [Fixture.audio(2, "eng"), Fixture.subtitle(3, "eng", codec: "pgs")])
        let mp4 = try Self.file("mp4", video: Fixture.video("vc1"))

        let remuxed = Self.route(mkv, subtitle: Self.subtitle(3, in: mkv, .handPick), limits: RouteLimits(phoneOnly: true))
        let direct = Self.route(mp4, limits: RouteLimits(phoneOnly: true))

        #expect(remuxed.kind == .remux && !remuxed.reencodesVideo && remuxed.reasons == [.container("mkv")])
        #expect(remuxed.subtitle == .notShown(mkv.tracks.subtitles[0]))
        #expect(direct.kind == .directPlay && direct.reasons.isEmpty)
    }
}
