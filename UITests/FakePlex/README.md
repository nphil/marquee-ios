# Fake Plex fixtures

The UI tests launch the app with `MARQUEE_FAKE_PLEX` set to this folder. `App/Testing/FakePlex.swift` (debug builds only) then answers every Plex request from the files here, so screenshots never touch a real account or server. Everything in this folder is synthetic.

## Rules

- A request reads `<prefix>/<path>.json`: prefix `plextv` for plex.tv, `discover` for discover.provider.plex.tv, `mdblist` for api.mdblist.com, `bazarr`, `speechdock`, `seerr`, `radarr`, `sonarr`, `nzbget`, `homelabber`, `mray`, `yattee` or `ntfy` for hosts beginning with those names, and `pms` for any other host. `GET /library/metadata/12` on the fake server reads `pms/library/metadata/12.json`.
- Seerr's lists, searches, titles, requests and themes, and MDBList's scores, come from the one list in `seerr/catalogue.json` (`App/Testing/FakeSeerr.swift`), so a filter answers with the titles that pass it and a true count. A `movie/<id>.json` or `tv/<id>.json` adds to the title's own answer. NZBGet's answer to a call is `nzbget/<method>.json`.
- A request carrying a `uri` (a play queue made from an item) reads `<path>@item=<last part of the uri>.json` before the other query variants; `pms/playQueues@item=311.json` is the queue of The Apothecary Diaries S2E24.
- `<path>@<name>=<value>.json` wins over `<path>.json` when the request has that query item, e.g. `plextv/api/v2/home/users/<uuid>/switch@pin=1234.json`. `://` in the value reads as `-`; a value with any other slash has no variant.
- After a write (any method but GET) to `/a/b`, `<path>@after=a_b.json` wins over every other fixture of the path; of several, the one for the latest write. `pms/library/metadata/212@after=api_providers_episodes.json` is the episode once Bazarr has downloaded a subtitle for it.
- `/:/scrobble` and `/:/unscrobble` are remembered for the run: afterwards every list reads as the server would show it, a title taking the latest write for itself, its season or its show (`viewCount`, `viewedLeafCount`, no `viewOffset`), and a title marked watched leaves the `home.continue` hub. The fixture files themselves never change.
- Elephants Dream (`105`) has one trailer, `pms/library/metadata/105/extras.json`, an H.264 MP4 the page previews in its hero; the preview shows the `-marquee.uitest.frame` picture.
- A GET without a JSON fixture serves `<path>.srt` as text when that file exists, as `pms/library/streams/21217.srt` does for an external subtitle.
- A PMS GET with a matching `<path>.bin` serves binary bytes; a single byte range returns 206 or 416 with a Content-Range header.
- `"__status": 401` at the top of a fixture answers with that status.
- `hosts.json` maps a host to the machine identifier its `/identity` reports, or to `null` for a host that cannot be reached. Unlisted hosts report `fake-server`.
- Lists under `MediaContainer.Metadata` are filtered, sorted and paged like a server does for `type`, `guid` (Plex's or an external one), `genre`, `year` and `duration` ranges, `unwatched`, `unwatchedLeaves`, `sort` and `X-Plex-Container-Start`/`-Size`. `/hubs/search` keeps the entries whose title contains the query.
- `/library/metadata/1,2` joins the items' own fixtures.
- Without a fixture, `firstCharacter` is counted from the `all` list beside it, and `/library/all` joins the `all` lists of the sections in `pms/library/sections.json`.
- `/photo/:/transcode` serves the file at its `url` item, and any URL ending in `.jpg` or `.png` serves the file at its own path, so `/art/sintel-poster.jpg` and `https://metadata-static.plex.tv/art/sintel-poster.jpg` both read `art/sintel-poster.jpg`.
- TMDB images at `image.tmdb.org/t/p/<size>/art/...` read the corresponding file under `art/`.
- Resized Wikimedia pictures at `upload.wikimedia.org/thumb/art/...` read the file named after `/thumb/`.
- A write, or a path with `/:/` in it (`/:/timeline`, `/video/:/transcode/universal/stop`) or under `/actions/`, without a fixture answers 200 `{}`. Any other missing fixture answers 404. A `DELETE` always answers 200 and the title stays in the fixtures, as a server lists a deleted title until its trash is emptied.
- A download converted while it downloads reads `pms/video/:/transcode/universal/decision.json`, a 720p H.264 conversion of Big Buck Bunny at 2600 kbit/s, then `start.m3u8.bin` beside it, which leads to a 20-second playlist of three segments of null transport stream packets under `session/fake/base/`. Every conversion and session reads the same files.
- The server root `/` reads `pms/root.json`: Living Room allows deleting media from the apps.
- Every channel's tune, `POST /livetv/dvrs/<dvr>/channels/<channel>/tune`, reads `pms/livetv/tune.json`: a rolling grab holding a 720p MPEG-2 session, the shape PMS 1.43.5 answers with. The player shows the `-marquee.uitest.frame` picture for every channel.
- Scene thumbnails, `GET /library/parts/<id>/indexes/sd`, read the BIF file `pms/library/parts/<id>/indexes/sd.bif`. Part 2121 (Caminandes episode 2) has 15 frames, one per 10 s, cut from the fixture artwork.
- Part 99011 has no scene index. The player generates a preview from the 20-second synthetic video at `pms/library/parts/99011/file.mkv.bin`, served with the same byte-range support as other binary fixtures. The fixture is made with `ffmpeg -f lavfi -i 'testsrc=size=160x90:rate=24:duration=20' -c:v libx264 -pix_fmt yuv420p -g 24 -bf 0 -threads 1 -fflags +bitexact -flags:v +bitexact -f matroska file.mkv.bin`.
- `"__anchor": T` at the top of a fixture moves every `beginsAt` and `endsAt` in it by 9 PM today minus T. The app draws the Live TV guide at 9:41 PM today while the fake Plex is active, so the guide fixtures, written around T = 1800000000, always air at the same times.
- `live.json` holds the Live TV favourites and recent channels each profile starts with.

`-marquee.uitest.latency` delays every answer, `-marquee.uitest.serverLatency` (milliseconds) only the server's and the watchlist's, so Home can be opened on a slow server while plex.tv answers at once.

The fake server is "Living Room", `fake-server`, at `http://192.0.2.10:32400`.

plex.tv lists four servers of the account and its Home: Living Room (reached locally), Cabin (remote only), Office (relay only) and Studio (Alex's, offline), then Sam's server shared with the account. The browser sign-in code is approved at once; the plex.tv/link code never is. The Home has three profiles: Jordan (the account), Alex (PIN 1234) and Kids (restricted). Their photos, `users/<uuid>/avatar.png`, are generated silhouettes.

Living Room has two libraries, and a third, Family Films, with `-marquee.uitest.moreLibraries YES`. Movies holds eleven Blender open movies: Sintel is half watched and has two versions (4K Dolby Vision with Atmos, and 1080p) and a full set of tracks, Tears of Steel is part watched, Big Buck Bunny and Elephants Dream are watched. TV Shows holds Caminandes, with three episodes in season one and a synthetic episode in season two; the second episode is in progress. One collection, Blender Open Movies, gathers the films. The watchlist on plex.tv holds Wing It! (not on the server), Spring, Caminandes, Cosmos Laundromat and Elephants Dream. Titles, years and credits are real except the synthetic episode; summaries, dates, ratings, files and watch state are invented.

Living Room has an antenna DVR with one four-tuner HDHomeRun and eight channels, 2.1 Metro 2 to 46.1 Music 46, guided from 7 PM to 11 PM the next day. The provider groups them into News, Sports, Movies and Kids. News 7 Tonight is recording, Harbour Lights failed to record at 8 PM, City Desk (new airings only) and Wild Coasts record as series, and Open Movie Night's Sintel as a single episode. Record offers every airing as This Episode or All Episodes. Asked for episodes, TV Shows lists five past recordings. Movies 5 and Public 13 are favourites; News 7, Metro 2 and Sports 9 were watched last. Music 46 has no logo, so its call sign stands in. Channels, programmes and logos are invented; Open Movie Night airs the Blender films with their frames.

The player tests play Caminandes episode 2, Gran Dillama (`212`): an intro from 0:05 to 0:35, final credits from 2:10, Spanish audio beside the English, and English, English SDH and Spanish subtitles. `pms/playQueues@continuous=1.json` queues the season around it.

Bazarr, at `http://bazarr.local:6767` when a test passes `-marquee.uitest.bazarr`, finds Caminandes by its title search, knows its episodes, and offers three English subtitles and a Spanish one for episode 2. Downloading one adds it to the episode in Plex as an external English subtitle (`21217`). `http://bazarr-offline.local:6767` cannot be reached. Plex's own agents offer three English subtitles for episode 2; adding the best one lists it as `21218`.

SpeechDock, at `http://speechdock.local:8765` when a test passes `-marquee.uitest.speechDock`, answers its health check as version 1.0.0 and times every cue of a window, its words spread evenly over the time the cue shows.

Seerr, at `http://seerr.local:5055` when a test passes `-marquee.uitest.seerr`, knows 35 titles: the Blender films in the library, Wing It!, and invented ones for the Heists and Cosy moods. Five are asked for: The Lantern Thief downloads at 62 %, Salt and Smoke could not be imported, Small Hours is being looked for, The Long Tunnel is not out yet and The Mountain Workshop has four of six episodes. Those states come from Radarr, Sonarr and NZBGet, at `http://radarr.local:7878`, `http://sonarr.local:8989` and `http://nzbget.local:6789` with `-marquee.uitest.radarr`, `.sonarr` and `.nzbget`; `-marquee.uitest.mdblist YES` adds MDBList's scores. A request write makes its title Requested. `-marquee.uitest.seerrLeaves YES` has Seerr stop answering once it is asked for something a second time. `-marquee.uitest.servicesOff YES` stops the app at the first request to Seerr, Radarr, Sonarr, NZBGet or MDBList. The probe `uitest.playback` counts what each service was asked.

The cast of Cosmos Laundromat (`104`) are four invented people, for their page: Milo Vale (`3021`, TMDB `9501`: a long biography, 23 photos, six titles in the libraries and others outside them), Ada Quill (`3022`, `9502`: a short biography, two photos), Jonas Pell (`3023`, `9503`: no biography, one photo) and Nora Finch (`3024`, `9504`: nothing at all). Seerr knows them (`person/<id>.json` and its `combined_credits.json`) by the film's `tmdb://9104`. Their photos, `mray/v1/photos@person=<id>.json`, are the films' frames under the films' own names, dates, makers and licences; `9001` has some for the page opened from M-Ray.

HomeLabber, at `http://homelabber.local:3000` when a test passes `-marquee.uitest.homelabber`, has measured 812 of 1,204 titles. Big Buck Bunny's map entry (`servers/fake-server/items/101.json`) puts High at 4800 kbit/s in 1080p, Medium at 2600 and Low at 1500 in 720p.

M-Ray, at `http://mray.local:8080` when a test passes `-marquee.uitest.mray`, recognises two faces in Tears of Steel (`mray/v1/scene@item=111.json`, boxes measured on its backdrop), knows only the voices of Sprite Fright (`110`), is still looking at 5:00 of any other title (`scene@t=300000.json`) and answers 500 for the rest. The faces' photos, `art/people/`, are cut from the films' frames; the voices, the facts and the ids are invented. `-marquee.uitest.dimSeconds` shortens the two minutes before a paused picture dims.

Wing It! has a trailer in Plex's online catalogue: `discover/library/metadata/matches@guid=tmdb-9101.json` finds the title and its `extras.json` lists the trailer; the preview shows the `-marquee.uitest.frame` picture. No other title has one there.

Yattee, at `https://yattee.local` when a test passes `-marquee.uitest.yattee`, answers the login check only. It has no videos.

ntfy, at `https://ntfy.local` as the Diagnostic Logs tests type it, needs no fixtures: every message and log upload is a write, answered 200.

## Artwork

`art/` holds frames from the films, cropped and resized to posters (400 × 600), backdrops (960 × 540) and episode stills (640 × 360). Each film's licence applies to its frames; the frames from the two CC BY-SA films are shared under CC BY-SA 3.0 as well. The source videos are on Wikimedia Commons.

- Big Buck Bunny (2008), Blender Foundation, CC BY 3.0. `File:Big_Buck_Bunny_4K.webm`
- Elephants Dream (2006), Orange Open Movie Team, Blender Foundation, CC BY 2.5. `File:Elephants_Dream_(2006).webm`
- Sintel (2010), Durian Open Movie Team, Blender Foundation, CC BY 3.0. `File:Sintel_movie_4K.webm`
- Tears of Steel (2012), Mango Open Movie Team, Blender Foundation, CC BY 3.0. `File:Tears_of_Steel_in_4k_-_Official_Blender_Foundation_release.webm`
- Cosmos Laundromat: First Cycle (2015), Gooseberry Open Movie Team, Blender Foundation, CC BY-SA 3.0. `File:Cosmos_Laundromat_-_First_Cycle_-_Official_Blender_Foundation_release.webm`
- Glass Half (2015), Blender Foundation, CC BY 4.0. `File:Glass_Half_-_Blender_Open_Movie-full_movie.webm`
- Caminandes: Llama Drama (2013), Pablo Vazquez, Beorn Leonard and Francesco Siddi, CC BY 3.0. `File:Caminandes-_Llama_Drama_-_Short_Movie.ogv`
- Caminandes: Gran Dillama (2013), Pablo Vazquez, Beorn Leonard and Francesco Siddi, Blender Foundation, CC BY-SA 3.0. `File:Caminandes_-_Gran_Dillama_-_Blender_Foundation's_new_Open_Movie.webm`
- Caminandes: Llamigos (2016), Blender Foundation, CC BY 3.0. `File:Caminandes_3_-_Llamigos_-_Blender_Animated_Short.webm`
- Hero (2018), Blender Foundation, CC BY 4.0. `File:HERO_-_Blender_Open_Movie-full_movie.webm`
- Spring (2019), Andy Goralczyk, Blender Foundation, CC BY 4.0. `File:Spring_-_Blender_Open_Movie.webm`
- Coffee Run (2020), Blender Foundation, CC BY 4.0. `File:Coffee_Run_-_Blender_Open_Movie-full_movie.webm`
- Sprite Fright (2021), Blender Studio, CC BY 4.0. `File:Sprite_Fright_-_Blender_Open_Movie-full_movie.webm`
- Charge (2022), Blender Studio, CC BY 4.0. `File:Charge_-_Blender_Open_Movie-full_movie.webm`
- Wing It! (2023), Blender Studio, CC BY 4.0. `File:WING_IT!_-_Blender_Open_Movie-full_movie.webm`

The playback matrix tests (`PlaybackMatrixTests`) play four more files, after real ones: The Apothecary Diaries S2E24 (`311`, 1424.021 s, chapters Opening, Part A, Part B, Ending 1234.44-1322.78 and Part C, Plex credits 1234.44-1322.78 not final), One-Punch Man S1E9 (`411`, 1462.06 s, Plex credits 1323.9-1363.9 and the final 1443.9-1462.1, chapters End Credits 1320-1409 and Preview) with S1E10 (`412`, the same markers, last in its queue), and One-Punch Man S3E3 (`421`, 1473.152 s, no intro marker and a chapter called "Intro" at 0-100.974). `312` follows `311`. Their queues are `pms/playQueues@item=<ratingKey>.json`.
