# Marquee iOS: design direction

**Answer first.** Marquee iOS is a calm, poster-first Plex client for iPhone. Apple's Liquid Glass (the see-through, blurred look of iOS 26 and 27) draws the bars, buttons and sheets. Marquee draws what sits inside them: posters, Manrope headings and 40 colour themes (20 dark, 20 light; Rosé Pine is the default). Every colour comes from one file, `themes.json`, and one script, `check_themes.py`, proves each theme is readable.

Status: the design direction behind the built app. The themes are checked by script in CI (§5.5) and the screens by UI-test screenshots in CI (§13); playback, gestures and heat are checked by hand on a device (`docs/DEVICE-TEST.md`).

Companion files: `behaviour-spec.md` (plain-words behaviour, cited as `B:`), `Resources/themes.json` and `tools/check_themes.py`. Citations below to `stashy-playbook.md` and `videoengine.md` refer to notes that are not in this repo.

Citation key:

- `L:n`: Lucent `LANGUAGE.md` line n; `T:key`: Lucent `tokens.json` (both in `/data/agent/managed-skills/design-language/languages/lucent/`).
- `S:path:n`: Stashy line n, under `/data/home/Stashy/ios/Stashy/`. Stashy is nphil's own code and reusable.
- `I:n`: `/data/home/.agents/skills/impeccable/reference/ios.md` line n.
- `B:§n`: `behaviour-spec.md` section n. `C:n`: `check_themes.py` line n.
- `W26-251` and similar: Apple WWDC sessions; URLs in §14. `[INFERENCE]`: not verified.
- Clean room: no PlxNative or Marquee TV code was read or used. Behaviour comes only from `B:`.

## 1. The short version

- **Tabs:** Home, Movies, TV Shows, Discover and Live TV by default; each place can be switched off or moved, up to five tabs, and one that is not a tab opens from the profile's menu on Home. Search, Refine and Moods are buttons at the top of the pages they narrow. System tab bar, system back swipe, system sheets.
- **Home:** one large Continue Watching card, then poster shelves. Posters carry the colour; everything else stays quiet.
- **Detail:** art that melts into the page, the title in Manrope, one wide Play button (it reads Resume on a part-watched title).
- **Player:** full-screen video. Controls fade after 3 seconds; one tap brings them back. Audio and subtitles share one native menu with plain track names.
- **Themes:** 40, chosen in Settings and applied instantly. By default the app follows the iPhone's light/dark setting: Rosé Pine Dawn by day, Rosé Pine at night.
- **Text size:** follows the iPhone's setting up to the largest accessibility sizes. Layouts reflow; nothing overlaps.
- **Proof so far:** 40 of 40 themes pass every required contrast rule, and no two themes of one mode are recolours of each other (§5.5).

### 1.1 Decisions already made (each is cheap to change)

| # | Decision | Why | Cost to change |
|---|---|---|---|
| 1 | Tabs by default: Home, Movies, TV Shows, Discover, Live TV, each changeable in Tab Bar (§7); Search is a button on every page; Watchlist, My Requests, Saved and Settings are in the profile's menu | the owner's pick of the Discover boards; Lucent allows 3 to 5 (`L:160`) | one default |
| 2 | "Match system appearance" is on by default | Apple expects both appearances to be supported (`W26-251`); `I:31` | one default |
| 3 | Every player control is a 56 pt circle; play/pause is marked by a solid white fill, not by size | Lucent: one button size per screen (`L:381`) | one size |
| 4 | Hero title 34 pt, not Lucent's 48 | A long film title takes about 4 lines at 48 pt and about 3 at 34 pt on a 390 pt screen [INFERENCE: estimated from average glyph width] | one size |
| 5 | Theme is saved per device, not per Plex profile | It is a look, not a viewing preference (`B:§1` saves settings per profile) | one key |
| 6 | Skip step defaults to 10 s | Stashy's value (`S:Features/Player/PlayerControlsView.swift:191-200`); the TV default is unconfirmed (`B:§0`) | one setting |
| 7 | Playback-speed menu in the More menu, 0.5x to 2x | `B:§0` lists it for the TV app; each new item starts at Normal | one menu |

## 2. Product context (inferred)

No PRODUCT.md interview was possible. This section is inferred from the brief, Lucent, Stashy and `B:`.

- **Purpose.** Watch the household's own Plex movies and TV on an iPhone: resume fast, find something quickly, get audio and subtitles right.
- **People.** nphil and the household, each a Plex Home profile. Couch, one hand, dim room; sometimes daylight.
- **Personality.** Composed, cinematic, unhurried.
- **Anti-references.** A website in an app shell. Autoplaying trailers beyond the title page's one hero preview (Settings turns it off) and busy carousels. Glass on everything. A dense Plex Web clone.
- **Principles.**
  1. Posters are the colour; chrome recedes (`L:382`).
  2. The system owns navigation; Marquee owns content, type and tint (`W26-251`, `I:5`).
  3. Every screen answers "what do I watch next?".
  4. Honest states: last good data, real reasons, no fake progress (`L:287`, `L:300`).
  5. Quiet motion; the room is dark.

## 3. Mode, scene and visual world

- **Mode:** Operate (get the person to a film fast), with Experience-leaning moments: the detail hero and the player.
- **Scene:** an evening on the couch, phone in one hand, lights low. One thumb, no glare, no animation for its own sake, no audio from the app until play is pressed, save the hero trailer and a show's theme tune, each with a switch in Settings.
- **Colour strategy:** Restrained. A tinted near-black (or soft paper) canvas, one accent on at most about 10% of a screen, and poster art as the only large colour. Dark is the first design target; light gets equal verification (`I:31`).
- **Signature:** Manrope headings; a 1 pt lit rim on panels; the theme as personality; poster-first shelves with very little text.
- **Craft floor:** no kicker lines above headings, no gradient text, no side stripes, no card inside a card, no hard offset shadows, no emoji or Unicode icons (SF Symbols only), no decorative glass. Gradients exist only as functional fades behind text (hero, player).

### 3.1 Borrowed from other media apps, and avoided

Patterns only, from the best-rated iPhone media apps: no assets, logos or trade dress.

- **Apple TV app.** Borrow: wide Continue Watching cards with the progress under the art, the profile button at the top of Home, the zoom from a tapped poster into a detail page whose backdrop runs under the status bar. Avoid: autoplaying previews (the room is dark and quiet, and Lucent's phone profile has no motion previews, `L:160`) and store shelves mixed into owned titles.
- **Infuse.** Borrow: technical honesty on the detail page: format chips read from the file, a Version menu only when there are several files, the full audio and subtitle lists with codecs. Avoid: walls of coloured badges; one row of solid chips is enough.
- **Netflix.** Borrow: shelf rhythm (one poster size per shelf, the next poster peeking), skeletons shaped like the page they become, results that change while typing. Avoid: a billboard hero that pushes Continue Watching off the first screen, autoplay, rank badges over the art.
- **Plex.** Borrow: the server's own hubs in its order, the library switch in the title menu, an A–Z jump. Avoid: streaming titles mixed into the library, nested sort and filter screens (one Refine sheet replaces them).
- **Channels.** Borrow: plain episode rows that scan fast (still, number and name, runtime, air date) and swipe to mark watched. Avoid: guide-grid density on a phone.
- **Letterboxd.** Borrow: the detail hierarchy: backdrop, title with one meta line, a synopsis that expands, cast as round photos, related titles as a shelf. Avoid: the social layer (reviews, friends' ratings, lists).

Apple TV and Netflix tint a page with colour taken from its artwork. Marquee does not: each theme's contrast is proved against its own roles (§5.5), and a colour taken from a poster would void that proof on every page. The art stays the only large colour and the hero fades into the theme's canvas.

## 4. Phone profile

### 4.1 Layout and touch

| Token | Value | Source |
|---|---|---|
| Reference size | 390 × 844 pt; reflows at narrower widths and at the largest text | `T:profile.phone`, `L:160` |
| Columns, gutter | 4 columns, 12 pt gutter | `T:profile.phone` |
| Screen inset | 16 pt plus the safe area, never instead of it | `L:134` |
| Space scale | 4, 8, 12, 16, 20, 24, 32, 40 | `L:132` |
| Touch target | 48 pt (Apple's floor is 44) | `T:target.min`, `I:20` |
| Row height | 56 pt minimum | `L:160` |
| Shelf spacing | 32 pt between shelves, 12 pt from header to content | derived |
| Poster | 2:3. Shelf poster 104 pt wide (three and a peek of the fourth at 390). Grid: adaptive, minimum 104 pt: 3 columns at 390 and 375, 2 at 320 | derived |
| Continue card | 16:9, about 82% of the screen width | derived |
| Safe areas | Text and controls stay inside. Canvas, hero art and video bleed to the edges. In landscape the notch side keeps its inset | `I:13` |
| Effects tier | T1: system glass on navigation only, flat fills in content, no per-cell blur, no autoplay previews. T0 (opaque fills, crossfades only) under Reduce Transparency, Reduce Motion or Low Power Mode | `L:154,160,402` |

### 4.2 Radii

| Token | pt | Use |
|---|---|---|
| sheet | 28 | custom panels over video |
| card | 24 | Continue card art, Up Next card, glass panels |
| tile | 20 | art whose short side is 96 pt or more (posters, backdrops in grids) |
| row | 18 | custom list rows (system inset-grouped rows stay system) |
| control | 14 | art with a short side under 96 pt (episode stills, search thumbnails), text fields |
| pill | 999 | buttons, chips, badges |

Inner radius = max(outer radius − inset, 6) (`L:132`). System bars, sheets and buttons keep their own shapes.

### 4.3 Type

Manrope for display and titles; the system font (SF) for everything else (`L:111`, `I:25`). Manrope ships as Medium 500 and SemiBold 600 (Lucent's label and title weights, `L:111`) plus Bold 700, used only when Bold Text is on. Sizes are at the default Large setting and scale with the iPhone's text size.

| Role | Lucent phone | Marquee | Scales as | Face | Use |
|---|---|---|---|---|---|
| display | 48 | 34 | Large Title (capped at accessibility 3) | Manrope Medium, tracking −0.02 em, line 1.0 | large titles, detail hero title |
| title | 24 | 24 | Title 2 | Manrope SemiBold, tracking −0.01 em, line 1.25 | shelf headers, sheet and page titles, empty-state titles |
| headline | none | 17 | Headline | SF Semibold | row titles, button labels |
| body | 16 | 17 | Body | SF Regular, line 1.45 | synopsis, descriptions |
| label | 14 | 15 | Subheadline | SF Medium, line 1.3 | meta lines |
| caption | 12 | 12 | Caption 1 | SF Regular, line 1.3 | poster titles, badges and format chips (Semibold), time stamps (floor 11, `I:26`) |

- Line heights and tracking follow Lucent (`L:113`); a hero title that wraps may need 1.1 [INFERENCE].
- Body and label take Apple's 17 and 15 so every Dynamic Type step matches the system. Apple's defaults at Large: Large Title 34, Title 2 22, Headline 17, Body 17, Subheadline 15, Caption 1 12; Body at accessibility 2 is 33, about 200% (HIG Typography).
- HIG: use Regular, Medium, Semibold or Bold, no light weights; custom fonts must scale with Dynamic Type, respond to Bold Text, and avoid truncation at large sizes (HIG Typography; `W26-251`).
- Time codes, remaining time and countdowns use tabular numerals (`L:113`).
- Lines stay under about 70 characters; important labels wrap; only secondary metadata truncates, with a full accessible name (`L:115`).

## 5. Themes

### 5.1 Model

One theme = Lucent's 20 colour roles (`L:85`) plus `id`, `name` and `mode`. Views read roles from one theme object; they never hold a hex value. `I:30` prefers the system's semantic colours; Marquee replaces them with theme roles on content and keeps system controls on system colours plus the accent tint. That is the price of 40 themes, which is why each theme proves its own contrast (§5.5).

| Role | Used on iPhone for |
|---|---|
| canvas | page background (opaque) |
| sheet | reading panels, custom overlays, grouped content (alpha about .91 over canvas) |
| scrim | dim behind custom overlays; a confirmation uses it at .97 or more (`T:scrim.hidesMin`, `L:103`) |
| glass, glassRaised | flat translucent fills for cards and raised controls; never per-cell blur |
| edge, edgeRaised | 1 pt lit rim on cards and panels. A highlight, not a boundary; field and chip outlines use ink2 |
| ink, ink2 | primary text; secondary text (still 4.5:1 or more) |
| ink3 | hints and disabled only, never information (2.68:1 on canvas in Dawn; lowest across themes 2.26, frost) |
| focus, focusInk | ring for Full Keyboard Access and Switch Control, selected rings, the scrubber thumb; text on a focus-filled element |
| trackOff | off and progress tracks: decoration, not a control boundary. Sliders and the scrubber use the readable track, ink mixed at .60 over the surface, which is 3:1 or more in all 40 themes (`L:98`, §5.5) |
| accent, accentInk | the one tint (an action or the current step); label on an accent fill |
| positive, warning, danger, info, live | meaning, never decoration (§5.2). `live` marks live sources (the Live TV guide's now line) |

### 5.2 Behaviour

- **Live switch.** One observable theme store; every view reads it, so a tap on a tile changes the whole app at once, never half old and half new (`L:94`). System parts follow the theme: colour scheme = the theme's `mode`, tint = `accent`. Same approach as Stashy (`S:Theme/Theme.swift:174`).
- **Match system appearance** (default on): two slots, Light (Rosé Pine Dawn) and Dark (Rosé Pine), each offering the 20 themes of its mode. Same pattern as Stashy: `S:Theme/Theme.swift:154-156,167,205-208`; `S:Features/Settings/SettingsView.swift:201-212`.
- **Bars stay translucent.** Only title and button colours come from the theme; an opaque themed bar "killed the native scroll-under-glass look" (`S:Theme/Theme.swift:233-236`).
- **Chips are solid, never glass**: glass on glass reads flat (`S:DesignSystem/FilterPill.swift:6-8`).
- **Tone means one thing** (`L:382`): danger = something is down or wrong; warning = slow or pending; info = ordinary news; positive = fine; accent = an action or the current step. Status always has an icon and words as well. Rating stars are ink2, not warning.
- **Poster art is never tinted by the theme** (`L:85`), and the theme is never derived from the art. That keeps every combination checkable.

### 5.3 Contrast, Increase Contrast, Reduce Transparency

Contrast is measured on composited colours: alpha laid over what is really behind it (`L:90-94`).

- **Text:** 4.5:1 for ink and ink2 on canvas and on sheet. **Non-text:** 3:1 for accent and focus against canvas (`T:contrast`).
- **Accent as text.** `accentText` is derived, not stored: the accent itself when it is 4.5:1 or more on canvas, otherwise the accent mixed toward ink in 5% steps until it is. Only Rosé Pine Dawn needs it (accent 3.47:1 becomes `#78658D`: 4.74:1 on canvas, 4.96:1 on the sheet). Tab labels, text buttons and links use `accentText`; fills and large glyphs use `accent`.
- **Increase Contrast** (iPhone setting): sheet and glass become opaque composites; ink2 is promoted to ink (ink is 8.99:1 or more on the opaque sheet, lowest fjord); edges rise to 3:1. No extra palettes (`L:92-93`).
- **Reduce Transparency:** translucent content fills resolve to opaque composites over canvas.
- **Over video:** glyphs and time codes are white on a black scrim of .55 or more (white against a pure-white frame behind that scrim: 4.76:1 at .55, 3.98:1 at .50). Panels use an opaque sheet; a translucent one fails the 4.5:1 check over a pure black or white frame in 9 themes (§5.5). Accent is never a thin line or glyph straight on the picture: 11 light themes have an accent under 3:1 against black (lowest snow 1.21, highest linen 2.88). Accent over video is a solid pill with an accentInk label.
- **Hero art:** the title sits where the art has faded to 85% canvas or more (ink on that fade: 6.59:1 or more).
- **Glass slider (iOS 27):** people can slide Liquid Glass between clear and opaque-tinted. Test the bars and the few custom glass buttons at both ends. Content fills do not follow it by design. [INFERENCE: first-beta reports only, §14.]

### 5.4 Rosé Pine: what follows the palette and what changed

Source: Lucent's palette file (`/data/agent/managed-skills/design-language/palettes/rose-pine/palette.json`, from rosepinetheme.com/palette). [INFERENCE: palette licence not checked; confirm before shipping the name and colours.]

- **Main (dark)** is the Lucent dark role set exactly.
- **Moon (dark)** has no role set in Lucent. It is built from the official Moon base colours with Main's recipe: canvas `#232136`, surface `#2A273F`, ink `#E0DEF4`, accent iris `#C4A7E7`, positive foam `#9CCFD8`, info pine `#3E8FB0`, warning gold `#F6C177`, danger and live love `#EB6F92`. (Main's info is foam, the same colour as its positive, so icons and words must carry the difference there.)
- **Dawn (light)** is the Lucent light role set with three changes, because the originals fail contrast:

| Role | Lucent | Marquee | Reason |
|---|---|---|---|
| accentInk | `#FFFFFF` | `#17131F` | white on iris `#907AA9` is 3.79:1; dark ink is 4.82:1 |
| focus, focusInk | `#FFFFFFF2`, dark | `#17131FF2`, `#FAF4ED` | a white ring on the cream canvas is 1.09:1 |
| warning | `#EA9D34` | `#BE7A0E` | 2.05:1 on canvas; now 3:1 or more |

Dawn's danger fill is `#B4637A`; accentInk on it is 4.36:1, so a custom danger button in Dawn sets its label Bold (large-text rule, 3:1). Confirmations use the system alert where possible.

### 5.5 Format and checker

`themes.json`: `{schema: "lucent-colour-roles/1", default: "rose-pine", roles: [20 names], themes: [{id, name, mode: "dark" or "light", colors: {20 roles}}]}`. Colours are `#RRGGBB` or `#RRGGBBAA`. There are no preview images: a picker tile is drawn from the roles. The app bundles this same file. CI runs `python3 -B tools/check_themes.py Resources/themes.json` (exit 0 on pass, 1 on a required failure) so a theme that fails breaks the build.

**Required rules**

- Schema: exactly 20 roles, unique ids and names, opaque canvas (`C:191`).
- Coverage: at least 20 dark and 20 light themes; `rose-pine`, `rose-pine-moon` and `rose-pine-dawn` present; default `rose-pine` (`C:47-49`).
- Contrast on composited colours, lowest value over all 40 themes (`C:50-53,117`): ink on canvas 10.60 and on sheet 9.13 (fjord); ink2 on canvas 4.60 (sand); ink2 on sheet 4.70, also at full opacity for panels over video (solar-day); ink on the hero fade 6.59 (fjord); accentInk on accent 4.82 (Dawn); accent on canvas 3.47 (Dawn); focus on canvas 9.30 (frost); the readable slider track (ink at .60) on canvas 3.49 and on sheet 3.60 (frost).
- Distinctness (`C:56-59,184`): hue is ignored. Every pair in a mode must differ by at least one tolerance in at least one of: canvas lightness (.03), canvas chroma (.02), surface step (.02), accent lightness (.06), accent chroma (.05), ink lightness (.03), ink chroma (.015), in OKLab units. A hue-rotated copy fails. Closest pairs now: dark lagoon~plum 1.16; light lavender~blush 1.18. The tolerances are a design choice, not a standard.

**Advisory notes** (printed, never fail): semantic roles 3:1 on canvas (none flagged); focusInk on focus (none); ink and ink2 on glass (none); ink on the .97 confirmation backdrop (none; lowest 10.71, frost); accent as small text (Dawn); accentInk on the danger fill (Dawn, 4.36); ink2 on a translucent sheet over a pure black or white frame (fjord and solar on white; sand, mint, sage, peach, lemon, solar-day and frost on black), which is why panels over video are opaque.

**Last run:** dark 20 of 20 pass, light 20 of 20 pass, required failures 0, distinctness violations 0, advisory 11 notes across 10 themes, `RESULT: PASS`.

### 5.6 Catalogue

Names are original. "Inspired" means a family resemblance only, with no endorsement and no copied palette: Fjord (Nord-like), Solar and Solar Day (Solarized-like). Rosé Pine, Moon and Dawn follow §5.4.

**Dark (20)**

| id | Name | Canvas | Accent | Character |
|---|---|---|---|---|
| `rose-pine` | Rosé Pine | `#191724` | `#A79BF5` | default; plum-black, lavender |
| `rose-pine-moon` | Rosé Pine Moon | `#232136` | `#C4A7E7` | softer and lighter; iris |
| `midnight` | Midnight Ink | `#020922` | `#6FADFD` | navy-black, azure |
| `noir` | Noir | `#000000` | `#E5E1D9` | true black (OLED), bone accent |
| `graphite` | Graphite | `#151618` | `#60E7B4` | neutral charcoal, mint |
| `hc-dark` | High Contrast Dark | `#000000` | `#FFD60A` | maximum contrast, yellow |
| `ember` | Ember | `#251109` | `#FC7A25` | warm brown, orange |
| `curtain` | Curtain | `#220109` | `#EBBD57` | velvet red-black, gold |
| `amber` | Amber | `#100A03` | `#FDAF23` | projector amber on near-black |
| `espresso` | Espresso | `#190C04` | `#7AC9BB` | coffee brown, teal |
| `forest` | Forest | `#000D05` | `#7DDA8C` | deep green-black, leaf |
| `moss` | Moss | `#151909` | `#C1E760` | olive-black, lime |
| `lagoon` | Lagoon | `#01232A` | `#FFA190` | teal-black, coral |
| `fjord` | Fjord | `#2B323D` | `#8DC4D8` | slate, ice blue (Nord-like) |
| `solar` | Solar | `#003039` | `#4DA6E9` | dark teal, cream ink (Solarized-like) |
| `indigo` | Indigo | `#16143F` | `#FD9FCB` | royal indigo, pink |
| `neon` | Neon | `#08011A` | `#2AE4F2` | ultraviolet black, cyan |
| `plum` | Plum | `#270E28` | `#FEC6A8` | aubergine, peach |
| `ash` | Ash | `#262421` | `#77BFFE` | warm grey, sky blue |
| `sakura` | Sakura | `#1B0F11` | `#F3A3BD` | dusky rose-black, blossom |

**Light (20)**

| id | Name | Canvas | Accent | Character |
|---|---|---|---|---|
| `rose-pine-dawn` | Rosé Pine Dawn | `#FAF4ED` | `#907AA9` | cream, iris; the default light |
| `paper` | Paper | `#FBFAF6` | `#2B50C7` | warm white, ink blue |
| `stock` | Stock | `#F2F2F7` | `#0863DC` | plain-iOS look, system blue |
| `snow` | Snow | `#FFFFFF` | `#1A1A1E` | pure white, monochrome |
| `sand` | Sand | `#F3E4CD` | `#A24112` | sandy cream, rust |
| `linen` | Linen | `#E0DED8` | `#4E5C26` | grey-beige, olive |
| `mint` | Mint | `#E3FAEF` | `#0B764D` | mint-white, green |
| `sage` | Sage | `#E3EBDD` | `#5A235A` | grey-green, plum |
| `sky` | Sky | `#EBF5FF` | `#1C64D7` | pale blue, blue |
| `overcast` | Overcast | `#C8D2DC` | `#1B3A6E` | blue-grey, navy; low glare |
| `lavender` | Lavender | `#EFE9FF` | `#502BB4` | pale violet, purple |
| `blush` | Blush | `#FFF6F8` | `#8E024D` | pale pink, berry |
| `peach` | Peach | `#FFDEC2` | `#046565` | peach, deep teal |
| `lemon` | Lemon | `#FDF6BF` | `#1A318A` | pale yellow, navy |
| `solar-day` | Solar Day | `#FFF6E1` | `#1B6CB0` | cream, blue (Solarized-like) |
| `stone` | Stone | `#D7D2C8` | `#8C2D2D` | warm grey, brick |
| `frost` | Frost | `#E7EDF5` | `#375F8F` | icy white, steel blue |
| `aqua` | Aqua | `#D8F5F7` | `#3B39A6` | pale cyan, indigo |
| `hc-light` | High Contrast Light | `#FFFFFF` | `#0033CC` | maximum contrast, blue |
| `dune` | Dune | `#E6D5B8` | `#1D5C63` | tan, deep teal |

## 6. Materials: Liquid Glass mapping

Apple's rule: Liquid Glass is the navigation layer, not the content layer; use regular glass for anything with text; use clear glass only over rich media with about 35% dimming (HIG Materials). Marquee follows the two-layer split (`W26-251`): the system draws the UI layer, Marquee draws the content layer.

| Lucent material (`L:52-59`) | On iPhone | How |
|---|---|---|
| Canvas, L0 | page background | `canvas` behind the scroll content, bleeding under the safe areas. Colour sits in the scroll content so system glass picks it up (`W26-251`) |
| Navigation layer | tab bar, navigation bar, toolbars, menus, alerts, partial sheets | System Liquid Glass, untouched. The theme supplies only tint and title colour. Never an opaque custom bar |
| Sheet, L1 | reading panels, grouped content | `sheet` fill (alpha about .91 over canvas) with a 1 pt `edge` rim. Partial system sheets keep the system glass (leave the sheet background unset); at full height iOS draws a sheet opaque (`W25-323`), so the content sits on `canvas` |
| Card, L2 | Up Next card, offline banner, grouped panels | `glass` flat fill, 1 pt `edge` rim, radius 24. Light themes add Lucent's soft rest shadow (2 pt offset, 4 blur, `L:61`). No blur, no card inside a card |
| Raised control, L3 | detail icon buttons, selected segment | `glassRaised` flat fill, or a system glass button |
| Well, L−1 | toggle and slider tracks | System controls tinted with accent; custom tracks use the readable track (§5.1) |
| Overlay, L4 | custom confirmations, panels over video, toasts | Opaque `sheet` (Lucent's floor is .96); a confirmation adds a `scrim` backdrop at .97 or more (`L:59,103,299`) |
| Picture | posters, hero art, video | Never tinted. Under text: a fade to canvas (hero) or a black scrim of .55 or more (player) |

- **Glass is counted by shapes, not buttons.** A cluster of buttons in one `GlassEffectContainer` is one shape; glass cannot sample other glass (`W25-323`). Content screens use at most 3 custom glass shapes; the player chrome at most 4 clusters.
- iOS 27 reportedly adds more defined glass borders in place of shadows, lighter dark glass, an ignored glass opt-out in Xcode 27 builds and a "hard" scroll-edge default (designfornative, 2026-06-10); Marquee's pages set their edge from the Header Style setting (§7.1). [INFERENCE: first-beta write-up; re-verify on the shipping release.]

## 7. Navigation model

- **Root:** a tab view of the tabs the person chose, by default Home, Movies, TV Shows, Discover and Live TV. The profile button at the top of Home opens a menu, not a page: **Watchlist, My Requests, Saved**, any other place that is not a tab, then Switch Profile and Settings, which opens in a sheet.
- **Tabs** are a setting, Appearance › Tab Bar, after Apollo's: Home, Movies, TV Shows, Discover, Live TV, Watchlist, My Requests and Saved, each switched on or off and dragged into order (VoiceOver: Move Up, Move Down), at most five on the bar. Home stays a tab, as its profile button opens everything that is not one, as the same page pushed onto the current tab. A bar arranged before Movies, TV Shows and Discover were tabs is carried over: Library becomes Movies and TV Shows in its place. Watchlist also gets a row on Home (§8.1) and a long press on Detail's bookmark (§8.3) while it is not a tab.
- **Search, Refine and Moods** are one group at the top right of Movies, TV Shows and Discover, and of every list opened from Discover (§8.5). Home keeps to its rows: no Search, Refine or Moods, and filters picked elsewhere never show there. They stand in the same place on each, and a dot on Refine or Moods says something is picked there.
- **Tab Bar While Scrolling** is a setting, Appearance › Tab Bar, after Apollo's: **Minimise** (the default) shrinks the bar to the current tab while a page scrolls down (`tabBarMinimizeBehavior(.onScrollDown)`, `W25-323`); **Hide** slides it away after 24 pt of scrolling down and brings it back after 24 pt up, within 32 pt of the top, and on every push or pop; **Always Show** keeps it. Search keeps the bar under every choice, as its results scroll while the keyboard comes and goes. Hide follows only a browse page's main scroll view and only a finger or a fling: a programmatic scroll, a sheet or the player never moves the bar, the bar stays as it is within three touch targets of a page's end (its coming and going changes the bottom inset by up to about 90 pt), and VoiceOver keeps it shown so the tabs stay reachable. The slide is the `tabBar` motion (§9).
- **Each tab owns a navigation stack.** Detail pushes with a zoom transition from the tapped poster (`W26-251`); Reduce Motion makes it a 120 ms crossfade. The left-edge back swipe is never disabled or overlaid (`I:15`). No custom back buttons, no hamburger menu (`I:14`).
- **Player:** a full-screen cover (`I:39`). The way out is a swipe down on the picture, the Close button, or the VoiceOver escape gesture; none depends on the chrome being visible.
- **Sheets** hold short self-contained tasks: Settings, profile switcher (over Settings), version picker, tracks info. Settings zooms out of the profile button on Home and back into it (§9); the TV remote does the same from its own button. Long tasks are full pages pushed inside the sheet (`L:160`). **Menus** hold short choices: sort, filter, season, tracks, more. The player's one subtitle sheet is Subtitle Style on an upright phone (§8.6). **Confirmation dialog** for sign-out and removals. **Alert** only for blocking errors.
- **Search** is not a tab: its button pushes the page with the field ready to type.
- **Rotation and size:** browse screens work in every orientation [INFERENCE: WCAG 1.3.4]; the player turns as Video Orientation says (§8.6), with the phone by default, and in portrait the picture is letterboxed on black with the same chrome over it. Tabs become a sidebar in iPhone landscape (`sidebarAdaptable`) [INFERENCE: first-beta]. Layout uses size classes, layout margins and safe areas, never device or `UIScreen.main` checks, so resizable windows and the foldable iPhone Duo (on sale 2026-10-23; the inner display can be regular width) work (`W26-269`, Apple developer news 2026-10-05).
- **Bottom accessory:** the optional TV-remote mini bar, only when its plugin is enabled, Mini Bar is selected (Button by Profile is the default) and home presence is confirmed, and not while a playback is minimised: that playback's bar sits in each tab's own inset instead (§8.6.1). Otherwise the accessory container is disabled, leaving no empty glass strip.

### 7.1 Headers

- **Titles:** the tab roots (Home, Movies, TV Shows, Discover, Live TV) and the Settings sheet carry a large leading title inside the bar (`toolbarTitleDisplayMode(.inlineLarge)`), so the header has one height and never collapses or moves as the page scrolls; pushed pages carry a centred inline title. A title that opens a menu (Movies or TV Shows with more than one library of the kind) is a button with a chevron in the title slot: display size while the page is at the top, headline size once it has scrolled and the bar centres it, one line that truncates before the trailing buttons. Live TV pins its chips and time strip under the bar as one header with it (`safeAreaBar`, docs/LIVE-TV.md §6.4).
- **Header Style** is a setting, Appearance › Header Style, after Apollo's: the edge where the page meets the bar as it scrolls under it. **Soft** (the default) is the system's soft scroll edge, which fades the page out under the bar; **Hard** is the system's hard edge, an opaque band with a dividing line; **Blur** frosts the page under the status bar, the bar and anything pinned under it in ultra-thin material under half-strength `canvas`, solid behind the bars and fading out over 24 pt below them, and fades in over the first 24 pt of scrolling. Under Reduce Transparency Blur's band is solid `canvas`.
- Every list and grid page takes the chosen style (`scrollHeader()`), with two exceptions: partial sheets on system glass keep Soft, as Blur's band is drawn in the canvas, and the detail page keeps its hero under a clear bar on the soft edge (§8.3). Loading skeletons and the landscape Live TV grid keep the system edge.

## 8. Screens, in words

Every screen: a large title in the bar where top-level (§7.1), canvas behind, 16 pt insets, one button size, hints as glyphs with accessible names (`L:121-127`, `L:381`).

### 8.0 Sign-in and server choice (brief)

Sign-in is Plex's PIN flow: the button opens plex.tv in a browser sheet and the app polls the PIN; if the sheet cannot be used, the screen shows a 4-character code to enter at plex.tv/link. One screen: the Marquee mark, one Sign in button, nothing else. After sign-in, a server list: one 56 pt row per server (name, owner, a connection glyph with a word); choosing one is remembered; only the user's own servers are listed (`B:§1`). Empty: "No servers found" with Retry. A failed or expired sign-in has its own state (§11).

### 8.1 Home

1. **Large title** "Home" in the bar (§7.1). Trailing: the TV remote's button when it is set up, and the profile button, the profile’s photo in a 2 pt `accent` ring, 36 pt across (`Size.barButton`, the height the bar gives the item; anything taller is cut) and without the bar’s glass capsule, so the ring is its edge. It opens the profile's menu (§7).
2. **Continue Watching** (hidden when empty, `B:§1`): a horizontal snap shelf of 16:9 cards, about 82% of the width so the next card peeks (33% from 600 pt wide, so a landscape card and its caption stay above the floating tab bar). Under each card, never over the art: a 3 pt progress bar (accent on `trackOff`), the title (Headline) and one line such as "S2 · E5 · 42 min left" in ink2 (the remaining time is the helpful context Apple asks for, `W26-250`). Tap resumes at once. Long-press opens a menu: Details, Mark watched, Remove from Continue Watching (with Undo).
   - **Rewatching.** Plex lists a show while it has a part-watched or unwatched next episode, so a show watched through again drops out as each episode ends. The app adds the next episode from the profile's own views of the last 16 weeks (the history endpoint is the server owner's alone): `/library/sections/{id}/all?type=4&sort=lastViewedAt:desc,season.index:desc,episode.index:desc&lastViewedAt>>=<16 weeks ago>` for each TV library not hidden in Home Rows, 50 a page, each further page leaving out the shows already met (`show.id!=`), up to four pages or 12 shows.
   - Per show, E is the latest view, a special too. A part-watched E is in Plex's row already. Otherwise N is the first episode after E by season, then number, across seasons and skipping specials, so after a special it is the show's first episode; none means the series ended and nothing is added. Against Plex's card P for the show, P stays when it is part-watched and viewed after E, or unwatched and after E; otherwise N takes its place, or is added when there is no P. Views with the same time, as Mark Watched leaves, make the later episode E. A show whose N cannot be found keeps P.
   - One card per show, newest activity first: an N card by the time of E, Plex's cards in their own order and never jumped. The row holds the larger of 12 cards and Plex's own count, from at most 10 next-episode reads made at once. An N card looks like any next-episode card, with no progress bar, and plays from the start. Home paints Plex's row after at most 400 ms (2 s when rows are already showing) and adds the N cards when they arrive; the saved first paint is merged from the saved responses.
   - Remove from Continue Watching on an N card takes it off for this profile, with the older card of Plex's it replaced, until the show has a newer view. The show's guid keys that choice; a show without a guid is off for the session only. Undo is offered, and Plex is not written to. A Plex card keeps its server removal.
   - A show's page offers the same N as Play, whenever the show was watched, when it is what Continue Watching would show: where Plex's own up next gives way as above, and where Plex has none.
3. **Hubs**, in server order, empty ones hidden (`B:§1`). Each is a title (Manrope SemiBold 24) with a trailing `chevron.right` (accessible name "See all …") over a poster shelf. Poster cell: 2:3 art, a 3 pt progress bar if part-watched, a one-line title (Caption). Badge on the art, top trailing: a solid canvas-coloured pill with ink text (unwatched episode count; a check for watched), never glass.
4. **Rows are the profile's choice.** Home shows the rows of Home Rows (§8.7) in its order: by default the server's Home hubs, with Continue Watching wherever it is placed. Long-press on a row's title (or its VoiceOver actions) offers Hide This Row (a toast with Undo) and Edit Home; Settings also opens Home Rows. With every row hidden the page is an empty state with Edit Home. Edit Home opens Home Rows in a sheet at half height, so Home above it follows each change.
5. **Watchlist:** while it is not a tab, a row of its latest 20 titles follows Continue Watching (or leads without it), with See all when there are more; a long press removes a title from the watchlist.
6. Pull to refresh. Home also refetches once the server has a watch-state change from this app: the player's stopped report and watched mark (the item, its season and its show), as well as Mark Watched and the rest (`LibraryChanges`). Before, Home loaded only at launch and its Continue Watching kept the episode watched before the app opened, however many followed (2026-11-20). The stopped report and the watched mark are held open with the app in the background, so closing Picture in Picture there no longer loses where the viewer stopped.

### 8.2 Movies and TV Shows

1. **Large title** in the bar (§7.1): a menu of the libraries when the server shares more than one of the kind (each with its glyph, `film` or `tv`, beside the checkmark), plain otherwise. Trailing: Search, Refine and Moods. Genre, Hide watched and the rest of what narrows the grid are in Refine (§8.5).
2. **Count and sort:** a line over the grid with the number of titles on the left and the order on the right, a menu of every sort field with its direction.
3. **Poster grid:** adaptive, minimum 104 pt, 12 pt gutters; 3 columns at 390. At the accessibility sizes the minimum is 156 pt, so 2.
4. **A–Z rail** on the trailing edge, only when sorted by title (`B:§1`): letters in Caption 2 Semibold, 16 pt apart. Touching it jumps letter by letter with a selection tick, and the letters around the finger swell and lean out over a lens, after Apollo's index but stronger, so the touched letter clears the thumb: the touched letter 3.6× and 46 pt out, its neighbours 2.5× and 32 pt, then 1.75× and 18 pt and 1.3× and 7 pt, the rest dimmed to 72%, blended between rows. The swollen letters part along the rail so that 4 pt of clear space stays between two capitals, and the rows beyond keep their 16 pt pitch. The lens is a `sheet` panel with an `edge` rim; the touched letter is `accentText`. Left of the lens, level with the finger and kept within the rail's height, a callout shows the touched letter in Manrope Bold 44 (Large Title, scaling to XXXL) in `accentText` on a square `sheet` panel with an `edge` rim and the card radius; it fades out after the finger lifts. Under Reduce Motion only the touched letter grows and nothing leans. VoiceOver and Switch Control adjust the rail a letter at a time, so it needs no separate menu.
5. Collections and Recommended (`B:§1`) are a system segmented control under the title (`L:269`).

### 8.3 The title page (movie or show, owned or not)

One page for a title wherever it stands: the library's copy with everything about playing it, or what gets it there. It turns from one into the other by itself when the title arrives.

```
+--------------------------------+
| <                              |   system back button on glass
|     backdrop art, 16:9         |
|     fades into the canvas      |
| Title, Manrope, up to 3 lines  |
| 2019  2 h 14 m  PG-13          |
| ★ 7.6 IMDb  88% Critics  82% … |
| [4K] [HDR] [Atmos]             |
| [ Resume ] (o) (o) (o) (o)     |   Play pill beside the round buttons
| 42 min left                    |
| Synopsis, three lines...    v  |
| Cast    (o) (o) (o) (o)        |
| Related [  ] [  ] [  ] [  ]    |
| Themes  (Heists) (Rivals) 5 more|
| About   Director, Released, …  |
+--------------------------------+
```

1. **Hero:** the backdrop at its natural 16:9 ratio, full width, starting below the navigation bar so the bars hide none of it, fading to canvas over its lower half on an eased ramp that reaches 85% where the title starts (§5.3). Above it the art runs on to the top edge as a blurred mirror of its top rows, the `backgroundExtensionEffect` look (`W25-323`), so the page still bleeds under the status bar. No portrait crop, so faces are not cut. With no backdrop: the poster, blurred, as the fallback [INFERENCE]. In landscape a full-width hero would be taller than the screen, so the backdrop becomes a rounded 16:9 card on the leading half with the title block and actions beside it, and Play stays on the first screen.
2. **Title block** on the faded part: for an episode, the show's name above the title as the link to the show (title role in `accentText` with a trailing chevron, no pill), then the title (display; wraps up to 3 lines), a meta line in ink2 (year, runtime, content rating), the scores with their names (IMDb, Critics, Audience; the line keeps its place while they load, and Plex's own star stands in without them), and solid format chips (4K, HDR, Atmos) as small Caption badges in ink2, so they never read as the Version or Season menus.
3. **Action row, one size (48):** the **Play** pill in accent ("Play" or "Resume") with the round buttons beside it, or above them where they do not fit: Watchlist (`bookmark`), watched (`checkmark.circle`), Save to iPhone, More (`ellipsis`: Play from beginning, Download in 4K, Share, Delete). What Play starts is the line under it ("42 min left", "S2 · E5 · Homecoming · 12 min left"). Watched and watchlist apply at once with a toast and Undo (`L:365`). While Watchlist is not a tab, a long press on the bookmark offers Watchlist.
   **Not in the library:** the one bright button is **Download**; a series first asks which seasons (All, or any of those missing; the ones there or on their way show their state). The seasons a show in the library lacks are under "More to download". Without Seerr the page says "Not on your servers".
   **On its way:** the button is a quiet capsule with one word: Requested, Downloading, Finishing or Problem. It fills to the real percentage and never to an estimate. One line under it says the rest ("62% · about 18 min left", "Waiting for a release"). Pressing it opens the details in the page in place of that line (220 ms, closing in 180): the steps to the library with their times, time left, left, speed and health, and which service says so. A problem quotes Radarr or Sonarr and offers "Look for another copy", which drops that download, blocks it and searches again.
4. **Version** menu ("4K HDR · 12 GB" with a chevron) only when the title has more than one version.
5. **Synopsis:** Body, 3 lines, then a `chevron.down` to expand; capped near 70 characters per line.
6. **Tracks** row opens a sheet with the full audio and subtitle list in technical terms: codec, channels, PCM and Dolby chips, and image-format chips (PGS, VOBSUB) only on image subtitles (`B:§3`). The sheet describes the file; the tracks that play come from the track rules (§8.6) and show in the player's Tracks menu.
7. **Cast** (circular photos, 72 pt, Caption names; the person's initials where there is no photo), each opening the performer's page (§8.11), and **Related** (poster shelf), when the server provides them. **Themes**, wrapping chips with the rest behind "5 more", each opening the titles that share it (§8.5). **About:** director, release and genres.
8. The navigation bar is transparent at rest and gains glass as the page scrolls under it (`scrollEdgeEffectStyle`, `W25-323`).
9. A title deleted, saved or marked here changes everywhere at once.
10. **Theme music:** a show's page and its seasons' play the show's theme tune from the server while the page is on screen, fading in over 1.5 s and out over 1 s (volume follows the gain squared, heard as an even fade). It waits while other audio plays, while the player holds the sound and while the trailer plays with sound; a trailer that starts while the tune plays stays muted. Covered by another page it pauses and resumes; after the player it starts over; it never repeats. It mixes with other apps and Silent mode silences it. Settings › Video & playback turns it off and sets its volume (50% by default).
11. **Trailer:** a film's or show's page, owned or in Discover (§8.8), plays its trailer in the hero after 2 s, once: the library's own, else the one Plex lists online, else, with **YouTube Trailers** on (§8.7), one from YouTube. A source without a picture in 8 s gives way to the next. While the trailer plays, a 44 pt mute button sits in the hero's upper trailing corner; the choice holds for every trailer until the app is closed. A tap on the picture opens the same playback full screen with sound, and closing it carries on in the hero. Without a trailer the page looks the same as before. Leaving the page stops it, and it never counts as watched. An episode's page has no preview.

### 8.4 Seasons and episodes (inside a show's detail)

1. **Season menu:** a pill "Season 2" with a menu chevron under the action row; the selected season has a check.
2. **Episode rows,** 56 pt minimum: a 16:9 still (128 × 72, control radius) with a 3 pt progress bar if part-watched; beside it the title "5 · Name" (Headline, wraps), runtime and air date (ink2) and two lines of synopsis (ink2). Trailing: a watched check and `ellipsis` (Mark watched or unwatched, Play from beginning, Details).
3. Tap plays and resumes (`B:§4`). Swipe actions mark watched or unwatched, each with Undo (`swipeActionsContainer` lets swipe actions work outside lists, `W26-269`).
4. At accessibility sizes the still moves above its text; nothing overlaps (`L:387`).
5. The unwatched count is total episodes minus watched (`B:§1`), shown on the show's poster and in the season menu rows.

### 8.5 Search, Refine, Moods and what they find

1. **Search** prompts "Search movies, shows and people". Empty, it shows the last 4 searches, swipe to remove, a Clear at the end; nothing else: no trending, no ads.
2. **Typing:** results as the text changes: the library's Movies, TV Shows, Episodes and People first, then **More to download**, what Seerr has and Plex does not (a title with a whole copy is left out). A scope control: All, Movies, TV Shows, Episodes. Result row: a 56 × 84 poster, the title (Headline), "Movie · 2019" (ink2). The library's results never wait for Seerr. A typed search is never filtered, so any film can be found by name. Without results: the magnifier, the typed text and one short line.
3. **Refine** is a half sheet on the opaque `sheet` colour over the page, whose results change above it with every choice while its subtitle counts them ("16 titles", "N+" when the count is a lower bound). Rows open their choices in the sheet: Genre, Years, Themes, Rating (TMDB; IMDb, Critics, Audience and Metacritic with MDBList), Language, Length for films, Streaming in Discover; then Hide watched, Not out yet and **Real films only** (on until turned off: leaves out films under 200 TMDB votes or 70 minutes and TV movies; series are never filtered). Home and Discover add Movies or TV Shows. "Clear all" is in every header of the sheet. Without Seerr the rows only it can answer are absent.
4. **Moods** is a menu of the 16 moods by family; one is picked at a time and picking it again lets it go. Without Seerr a mood that would not narrow the library is left out.
5. **Results** take the place of the page's own rows, under the same title and buttons, for as long as something is picked. Chips under the title name each choice with an x, then Clear all. Owned titles come first (four rows, then "Show all N" when there is something to download), then **More to download** with its own count; Discover shows only that part. Count and sort stand over the grid.
6. **Nothing found** offers the way back: "Without Heists 38 titles", one line per choice that would bring titles back.

### 8.6 Player

```
+---------------------------------------------------------------+
| (x)(v) Title                            S2 E5         (airplay) |
|                                                               |
|              (<<10)          (> / ||)          (10>>)         |
|                                                               |
| 0:42:10  =====================o--------------------  -1:03:22 |
|                                                (tracks) (...)  |
+---------------------------------------------------------------+
```

Round brackets are 56 pt glass buttons, (x) Close and (v) Minimise; the picture runs behind everything.

**Rules for a picture screen** (`L:248,296,404`)

- The picture is an AVPlayer layer; the chrome is custom, on the pattern Stashy already uses (`S:Features/Player/PlayerControlsView.swift`). It copies the system player's behaviour so it reads at once (HIG Playing video), keeps the video's original aspect ratio (HIG Playing video) and uses pure black bars. [INFERENCE: the Marquee-only offers below do not fit the system transport bar.]
- Chrome fades after 3 seconds without input, only while the picture moves: playing, not loading, waiting for data or landing a new stream, not scrubbing, with no menu open (the Stashy rule, `S:Features/Player/ScenePlayerView.swift:340-346`), and returns on the next touch. A still picture keeps the chrome whatever stopped it (a pause from the lock screen, a call, a lost route, a failed start, a new item), and a wait for a seek or a new stream brings it back after 2 seconds with the loading ring. Only a tap on the picture hides it from a paused frame, to look at the frame or zoom in; the next tap brings it back. While the picture loads or waits, a tap only shows the chrome.
- The first tap only reveals the chrome; hidden controls take no touch (`L:248`).
- The way out never depends on the chrome: swipe down on the picture, which minimises the player to the bar (§8.6.1), or the VoiceOver escape gesture, which does the same; Close ends the playback once its cover has left: the picture holds, paused and silent, while it slides down, so the stream's teardown does not run under the dismiss animation or the first scroll after it. With VoiceOver or Switch Control on, the chrome stays visible.
- The chrome is always in the dark colour scheme, so glass over video stays dark in every theme. Panels that open from the player use the theme's own mode.
- Subtitles lift above the bottom chrome while it shows; they are never hidden behind it.

**Chrome** (one control size: 56 pt circles, `Size.control`; every glyph, AirPlay's included, 22 pt semibold, `Size.controlGlyph`, 40% of the circle; play/pause is a solid white fill with a dark glyph). Glyphs grow with Dynamic Type to 28 pt (`Size.controlGlyphMax`) and stop there; the circles keep 56 pt so the chrome fits a 375 pt-tall phone on its side, and past the cap a long press shows the large content viewer. The top row carries at most four controls and the bottom row at most five; everything else is in More. Icon-only controls keep their accessibility labels and a 44 pt target.

1. **Scrims:** black gradients, .55 or more at the very top and bottom edges, fading to clear. Glass clusters sit on them (clear glass over media with at least 35% dimming, HIG Materials).
2. **Top row:** Close (`xmark`, labelled "Close") and Minimise (`chevron.down`, labelled "Minimise") leading; the title block in the middle (title, "S2 · E5" in white at 70%); trailing the route button, as in Apple's own player (`airplayvideo`), with Picture in Picture (`pip.enter`, when the video allows it and nothing is cast) before it where the row is wide enough. The glyph is drawn like the others and turns accent while sound and picture go to a receiver; the system route picker lies over it, tinted clear, and takes the tap. The row measures its own width rather than asking which device it is on: it carries Picture in Picture only where four buttons across still leave the title 150 pt, a row of 422 pt (`PlayerChrome.titleRoom`; a 454 pt screen, before any side safe area), as a phone on its side or an iPad has. A phone upright is 440 pt wide at most, so there Picture in Picture is the first row of More (item 6) and the title block keeps 154 pt on a 390 pt phone [INFERENCE: worked out from the control sizes, not measured].
3. **Centre transport:** skip back (`gobackward.N`), Play/Pause, skip forward (`goforward.N`), with N from the skip setting (5, 10, 15, 30 or 60 s, `B:§4`; default 10). Glyph names to check in the SF Symbols app.
4. **Scrubber:** a 6 pt readable track (§5.1) with a 56 pt-tall hit area and a white thumb; elapsed time leading, remaining time trailing (Caption, tabular). Dragging shows, at touch-down and without a fade, a 224 pt, 16:9 scene thumbnail with the time under it, 12 pt above the thumb and centred on it; it is clamped 16 pt inside the safe area at both ends of the track. It ticks once per preview frame, and moving the finger away vertically slows the scrub (`S:Features/Player/PlayerControlsView.swift:513-534`). Plex's BIF index supplies the frames; a title without one (or whose index fails to load, or a download) gets frames the player makes itself with `AVAssetImageGenerator` on the file it plays, every 10 s, 240 px, from the nearest keyframe, one for the thumb's place at once (newest request wins, 80 ms between frames while dragging). While the title plays on unmetered Wi-Fi without Low Data Mode (any time for a download), a low-priority fill makes the rest outward from the playhead, pausing on a stall, serious heat or a scrub. Frames are kept in memory and in a 20 MB disk cache per part, oldest evicted first. A remux (loopback HLS: VideoEngine has no frame API) and a server conversion show the time only. Intro and credits ranges from the server cut the track into segments, a 2 pt gap at each edge, with an accessible label (`B:§2`).
   A title with two or more chapters also cuts the track at each chapter start (the same 2 pt gap; cuts within 0.05% of each other or of an end are dropped), shows the chapter's name above the time in the preview, and gives a light tap when the scrub crosses a chapter start in place of the frame tick. The player has no chapter button or list.
5. **Bottom row:** Restart (`backward.end.fill`), Episodes (`rectangle.stack`) and Next (`forward.end.fill`) leading, icon only, for episodes and queues (a movie has none of them); Tracks (`captions.bubble`) and More (`ellipsis`) trailing. Restart works as a music player's previous: the first press goes to the start of the episode; a second within 3 s, or a press in the first 3 s, goes to the previous episode (`PreviousPress`, label "Previous episode" while that is next). Next is dimmed with no target. The menus take the theme's ink as their tint.
6. **More menu:** three groups read top down, each row with its current value under its title and its list in a submenu: Quality (Auto, the default, shown with the rung playing, "Auto · 8 Mbps 1080p", or a fixed preset; docs/adaptive-playback.md) and Aspect (Fit, Fill, Original, Zoom, Stretch, `B:§4`), headed by Picture in Picture (`pip.enter`) where the top row has no room for its button (item 2); Speed and Audio Enhancements (Boost dialog, Normalize loudness; Plex Pass servers only); Playback Info and Stats for Nerds.
   The More menu is a native popover over the button (`MorePanel`), not themed: the system draws its material and arrow, and the rows use system colours (`.primary`, `.secondary`, the tint for a selection's checkmark). 44 pt rows with a small icon, one-line `.subheadline` title, value and chevron in secondary, `.headline` page titles, 300 pt wide on its side and at most 70% of the width upright, scrolling only when taller than the room under the system's soft scroll edge; choices open in place under a back row.
   Enhance Picture (title player on AVPlayer only) sits with Quality and Aspect and opens `EnhancePanel` over the player, not a popover page: while Sharpen, Deband, Noise Reduction, Deblock or Vivid is dragged the rest of the panel and the chrome fade (0.2 s) so the picture is clear, and the chrome and panel stay up.
7. **Episodes panel,** from the Episodes button, over the playing video, which keeps playing and stays visible. On a landscape screen it is a compact panel on the trailing edge, about 40% of the width (340 pt at least), with rounded leading corners, closed by its Close button, a swipe right on it or a tap on the picture. On a portrait screen it is a half-height sheet (large on drag) with a drag indicator, and the picture above it stays live. On the panel the content runs to the screen's edge on the side away from the Dynamic Island and keeps clear of the safe inset on the side that holds it (the panel grows by that inset, so the content keeps its width); the header has no divider. Either way the header is pinned above the list: the season menu (the season's name when the show has one) and Close, so changing season never needs a scroll up. A lazy list of episode rows follows as in 8.4; the playing episode carries a raised-glass fill, an accent edge and an animated "Now playing" glyph (still under Reduce Motion), and is scrolled into view once the list loads. Stills of the next six rows are prefetched. At accessibility sizes the larger still moves above its text.

What moved where when the chrome went to three controls per edge:

| Control | Was | Now |
|---|---|---|
| Picture in Picture | top row | More, then top row beside the route button, and More again upright (item 2) |
| Previous, Episodes, Next | bottom row, leading | More, then bottom row, leading, icon only |
| Boost dialog, Normalize loudness | Tracks › Audio | More › Audio Enhancements |
| AirPlay glyph | the route picker's own, smaller and lighter | the player glyph |
| Glyph size | 26 pt, fixed | 22 pt, scaling to 28 pt |

On its side the phone has no top safe area, so the rows keep 16 pt from the top and bottom edges (8 pt upright, where the safe area adds to it) and 16 pt beyond the side safe areas.

On the smallest iPhones (375 × 667 pt), upright, the top row's three buttons leave the title 139 pt, the bottom row's two buttons take 124 of 343 pt (328 before), and the transport takes 248 pt.

**Stats for nerds:** More › Stats for Nerds, or a long press on the title, lays a glass panel over the top leading corner, refreshed twice a second: the route and why, the server address (local, remote or relay, then its IP, read out of a plex.direct name, and the port when it is not 32400), file, video, picture (dynamic range and whether this iPhone decodes it in hardware), audio (copied or converted), subtitles; then display size, network, buffer, dropped frames and stalls, player errors, the remux lead or the server's transcode (speed, throttling, decisions, GPU), the stuck remux runs restarted (how many; the last one's place, cause and output in hand), heat and memory. Two columns in landscape. Only its Copy button takes touches, so the picture's gestures still work through it, and it sits under the chrome and offers, so the controls stay legible over it. Copy sits at the top beside the lines, where the transport and bottom row never cover it, even when large text runs the panel down behind them. Copy, and Playback Info's Copy Diagnostics, put the same lines on the clipboard with the engine's recent measurements and this iPhone's hardware report, for bug reports.

**Tracks menu:** one native menu, read top down. Everything for subtitles is reached from it, and nothing covers the whole picture. One set of rules (Track rules, below) chooses the tracks, so the menu asks for no language.

- **Subtitles** section: **On** and **Off**, then **Subtitle Style** and one **Advanced** row. On puts the rules' English track on screen and is ticked while any subtitle shows; with no English track in the file it reads "None yet. Choose to find them." and runs Find Subtitles. Off is kept for the show or film.
- **Advanced** (subtitles): every subtitle track of the file, one per row, the chosen one ticked and kept for the show; **Find English Subtitles**; **Subtitle Timing**, with the offset under it, while a subtitle the phone draws is on; and **Anime**, the show's setting: Automatic (Plex's tags), Anime or Not Anime. Style and Timing dim, with the reason, while the server draws a subtitle into the picture.
- **Audio** section, when the file has more than one track: the playing track, ticked, and one **Advanced** row with every track, the language first and a plain channel word only where needed to tell rows apart ("English", "English, 5.1", "English (commentary)"). A pick is kept for the show. Codec names live only on the Tracks info sheet (`B:§3`).
- **Find Subtitles** is one action with no source or file to choose (`B:§3`). Bazarr, when set up, goes first and gets 20 s; Plex's own agents, asked at the same time, step in when Bazarr can't be reached, runs out of time or has nothing in the language. A banner over the picture names the source being asked, then the file put on screen and where it came from, or why nothing came. Asking again brings another file. Bazarr's providers took 15–18 s warm and 80–100 s cold per search (measured 2026-11), so the 20 s bounds the wait, not Bazarr.
- A subtitle generated on-device (iOS 27) carries `sparkles`. Apple's own example adds the word "Translated" to translated tracks; Marquee labels a track transcribed from the audio "Generated" [INFERENCE: Marquee's own wording]. Authored subtitles are preferred and rank first (`W26-256`). [INFERENCE: generated subtitles need the AVPlayer subtitle path; the video-engine plan serves text subtitles as WebVTT (`videoengine.md` §3.4), which should qualify.]
- **Subtitle Style** is the page Settings has (§8.7), over the player: beside a sideways picture, or a sheet at half height under an upright one. The picture stays in view and is the preview; its own subtitle shows the look, or a sample line when none is on screen. The controls stay away while it is open. Image subtitles (PGS, VOBSUB, DVB) take only Colour and Soften Brightness (`L:367`). Custom controls must offer subtitle choice (`W26-256`); this page does.
- Track labels are "English", "English (dub)", "English (on-screen text)", "(commentary)"; "Track N" tells identical rows apart; no codec names or file titles in the subtitle rows (`B:§3`).

**Track rules** (`TrackRules` in Core, the same on every platform; confirmed 2026-11-22): English subtitles only, on by default, English audio included, in the remembered style.

- Movies and non-anime TV play the original audio, never a dub (the main track in the language of the first production country that has one, `OriginalLanguage`; else the file's default track), with one English subtitle: the `.en.srt` beside the file, else its `.en.cc.srt`, else the file's own English text (full ahead of captions, text ahead of pictures). A picture subtitle is never picked automatically, and a track with no language is not picked.
- Anime (Plex genre Anime, or genres Animation and country Japan, on the title or its show) plays the English dub when the file has one, with the dub-matched subtitle (`.en.cc.srt`, which Plex flags `hearingImpaired`); otherwise the original audio with the original-matched one (`.en.srt`). Switching the audio switches the subtitle with it.
- A choice made in the menu wins and is kept: the audio and a subtitle track for the show, Off for the show or film, the anime setting for the show. Choosing On forgets a kept Off. A chosen subtitle does not follow the audio.
- Sidecars are SRT only. Signs and songs are merged into the full track as cues starting `{\an8}`, which draw at the top of the picture with the tag never shown; Picture in Picture and AirPlay keep them at the bottom.
- Text subtitles are never burned into the video. A sidecar draws on every route; the file's own English text draws when the phone plays the file itself and is not shown while the server converts the video; a Chromecast shows no text subtitle. A picture subtitle burns in only when the viewer picked it, or a kept pick while the video is re-encoded anyway.

**Offers** (bottom trailing, one at a time, 220 ms in travelling 16 pt, 180 ms out; not part of the auto-hiding chrome, they stay while their marker or wait lasts and take touch while visible). The countdown ring is drawn by Core Animation.

**Who decides an overlay:** the screen that holds an overlay reads what decides whether it shows and hands that down: the offer, the banners, and the transport's and the network caption's rules (the Live TV card's too). A long-lived view that watched the model itself stopped updating when its screen redrew in the same frame: Skip Intro stayed on screen after the skip, and the controls brought back after it did not draw (0.1.49–0.1.51; on the simulator, about one skip in four landing as the controls faded).

- **Skip intro:** a solid accent pill, 56 pt tall (the one control size), accentInk label, with a thin countdown ring when auto-skip is on. Manual by default; "Watch intro" cancels auto-skip for that episode (`B:§4`).
- **Up Next:** at a credits marker with a queued next episode, an opaque-sheet card (poster, "S2 · E6 · Name", a countdown ring around a play glyph, a text button "Watch credits"). Pause, buffering, menus and input stop the countdown (`B:§4`). With Autoplay Next Episode off the card only waits for a tap; with Skip Credits Instantly there is no card and the next episode starts at the marker. An episode with no credits marker plays the next one when it ends, if autoplay is on (not after "Watch credits"). On a phone on its side the card covers the middle of the screen, so while it shows the transport steps aside: the card carries play, and "Watch credits" brings the transport back.
- **Markers from chapters:** on an episode, a chapter named for the opening or ending ("Opening", "OP", "Ending", "ED", "Credits", "End Credits", a number allowed) joins every Plex intro or credits marker it overlaps into one, final if any of them is, or stands in where Plex has none (`PlexMetadata.markers(_:)`). Plex finds credits from the picture and misses animated endings; release chapters are exact. Plex also splits one ending into credits and final credits: on The Apothecary Diaries S1 E14 Up Next, which waits for the final credits, came 74 s after the Credits chapter began (0.1.60). Only a 10 s–4 min chapter in the right half of the episode counts, and "Intro"/"Outro" are ignored, since releases also use them for story scenes. The log's `offers markers` line tags such markers `chapter` and lists the file's chapter names.
- **Play at lower quality:** at a fixed quality, after 10 s of waiting on the network in mid-play, an accent pill like Skip intro; it goes when the wait ends. Taken, playback goes on at the highest preset at or below half the rate playing now, for this playback only: More › Quality shows it, and picking a quality there lifts it. Not offered under Auto, which steps down by itself, or Force Direct Play.
- **End of item:** the last frame stays, the chrome stays, one line "Finished" with Replay and Close [INFERENCE: `B:§1` lists an end-of-item notice without its wording].

**Gestures:** tap toggles the chrome; double-tap the left or right third skips back or forward, with the skip glyph flashing on that side. Video & playback › Skip Gesture picks the rule: Double-Tap only (the default), where a single tap always shows or hides the controls, or Double-Tap Then Keep Tapping (repeat taps within 1.5 s of a skip add up, the TV's skip rule, `B:§4`; `SkipTaps` in Core); swipe down minimises the player to the bar (§8.6.1). Each gesture is a shortcut for a visible control. Starting playback fades to black over 220 ms, then video. Loading shows a turning arc and, after 1 second, what the start waits for: "Connecting to Living Room", "Opening the file", "Living Room is preparing the video", "Buffering 42%", "Starting". While an on-device remux builds its start, the arc gives way to a ring that fills with the measured share of it; every other wait has no measure and keeps the turning arc, so no percentage is made up (`L:282`). Arc and ring cross-fade over 250 ms and the fill follows the share; the caption fades only when the stage changes. Under Reduce Motion the arc does not turn and the cross-fade is 120 ms linear. While playback waits on data in mid-play, a tap on the picture only brings the chrome: a still picture invites taps, which would otherwise read as skips. A wait on the network brings the chrome up with the arc round play and "Waiting for the network" under the transport after 2 s, and the lower-quality offer after 10 s; while an offer shows, the caption gives it the band below the transport. A stuck on-device remux restarts at the playhead without a word, keeping the audio and subtitle choices.

**Orientation:** Video & playback › Video Orientation sets how the screen turns while the film or live player is open. **Follow Device** (the default) leaves it to turn with the phone. **Start in Landscape** opens the player on its side and keeps it there until the phone has been turned on its side once; from then on the screen turns with the phone, upright included. **Lock to Landscape** keeps the screen on its side until the player closes. Closing the player gives the screen back to the app, upright if the phone is held upright; so does minimising it to the bar (§8.6.1) and the film player leaving for Picture in Picture, and opening it again from the bar or coming back from Picture in Picture applies the setting again. The rule is `OrientationHold` in Core. The Picture in Picture window and an AirPlay or external screen are iOS's own. [INFERENCE: with the iPhone's Portrait Orientation Lock on, iOS reports no turns, so Start in Landscape stays on its side and Follow Device stays upright.]

**Picture in Picture:** leaving the app while a film or a live channel plays moves the picture into the system's window, from the player upright or on its side (`canStartPictureInPictureAutomaticallyFromInline`; Settings › General › Picture in Picture on the iPhone can turn that off). A paused or finished picture stays in the app [INFERENCE: so does one still loading, which has no picture to move], and nothing else opens the window but the film player's button, in the top row or upright in More (items 2 and 6). The film player's screen closes under the window; the window's restore button opens it again at the same time, under the orientation setting, and closing the window ends the film. The live player has no button and keeps its screen, and the way it is turned, under the window, which hands the picture back to it; closing the window away from the app ends the tune (`docs/LIVE-TV.md` §3.3). A Chromecast and AirPlay video have no window: the picture is on the receiver. A playback in the mini bar (§8.6.1) moves into the window the same way, since the bar holds the same picture [INFERENCE: the start from the bar needs a phone check]: a film's restore button opens its player full screen, a channel's hands the picture back to the bar, and closing the window ends either.

**Which way a file plays:** direct play and the phone's own remux read the file from the server; a conversion reads only its stream. Where the phone is plays no part: Wi-Fi at home, Tailscale and 5G are all judged by the measured link to the server alone (the relay always converts). A reading under 30 minutes old, from this network, of at least 3 times the file's bitrate and 20 Mbps lets the phone read the file, and less sends it to the server. Without a reading, any start but direct play first reads the file's first 4 MB, for half a second at most, and that reading decides the route and Auto's start (`LinkProbe`, `RouteReach`, `LinkMemory`); if it fails, the server streams the file ("Connection to the server not measured"). Guessing home from the address converted the partner's first episode after each launch at home through Tailscale over a 160 Mbps link (2026-11-20). The server's own limits win: before the phone reads the original, Plex's decision on it is asked, and a picture it would make at under nine tenths of the file's rate (a remote quality limit) keeps the stream on the server (`ServerLimit`). A quality cap, Direct Play off and AirPlay convert whatever the link measures. A phone that fails to read the file over a measured link goes to the server, and ignores that link's readings until the network changes. **Save Data** (Settings, off by default) holds video to 720p at 4 Mbps, about 1.8 GB an hour, on mobile data, a personal hotspot or Low Data Mode; it follows the network as it changes mid-film. Playback info says why: "Server at 131 Mbps, fast enough for the original".

**Seeking in the remux:** the phone's remux is a live playlist until the whole file is written, and AVPlayer seeks a live playlist only up to about three segment lengths short of its end. A seek stays in the stream inside AVPlayer's seekable range and what is written; past either, the remux starts again at the target (`seek path=far`). Judged by what was written alone, a skip to 88.2 s with 59.1 s seekable was refused and the intro played on until the retry (0.1.51).

**Pausing the remux:** AVPlayer fails an item whose live playlist has not grown for some 49 s (-12888); a call or another app's sound pausing Picture in Picture ended the phone's remux that way twice in one evening, and the fallback to the server marked the link untrusted (2026-11-20). VideoEngine 3.3.0 adds one segment for each 25 s of a pause. Left paused for 5 minutes, or for 20 s in the background, the remux lets go of its stream and its memory, and the picture stays. It is made again at the same position as the app comes back to the front, without a ring over the picture, or once play is asked for (ARCHITECTURE Rest). A Picture in Picture paused by hand is suspended, and iOS takes the remux's loopback listener away: played 2.5 min later, AVPlayer could not connect and the window closed (0.1.59). VideoEngine 2.0.5 listens on the same port again as the app wakes.

**VideoEngine 2.2.0:** a far seek asks the engine first (`seekReusing`): a target the run has already written and still holds (3.3.0) moves the same item and the run goes on (`seek.reused` in the log), and only a target outside it restarts the run as before. The stall watch takes `RemuxProgress.isFinished` as a finished run. As the Up Next card appears on a phone remux over an unmetered link without Save Data, the next episode's opening bytes are read once (`EnginePrewarm`, the default 2 MiB) so its remux opens without a round trip. Audio & Subtitles › Text from picture subtitles (off by default) sets `RemuxOptions.bitmapSubtitleText`: the engine adds a text rendition of each picture subtitle for Picture in Picture and AirPlay, listed under its own name there; the app keeps drawing the overlay and never selects the rendition with it.

**VideoEngine 3.0.0 (Enhance picture):** Video & Playback › Enhance Picture (Off, Automatic or Line art, with Sharpen, Deband, Noise Reduction, Deblock and Vivid sliders while on; upscaler off by default, new installs start at Sharpen 0.25, Deband 0.3 and the rest 0) runs the engine's `PictureEnhancer` in the title player only, never in Live TV, trailers or the bar. Its `AVSampleBufferDisplayLayer` is a sublayer of `PlayerLayerView` above the player layer with the same frame and gravity, below the subtitles and controls; `EnhanceController` attaches it to every new item (restart, quality move, next episode) and detaches it on close. It runs only while the picture plays in the foreground in the full player on the phone: pause, the background, Picture in Picture (which keeps the plain `AVPlayerLayer`), the bar, AirPlay and a cast receiver call `setActive(false)`. HDR and Dolby Vision play unchanged. The state (`enhance.state`, `enhance-probe` once per item; the engine's own `engine.enhance-*` lines carry the per-scaler probe and `enhance-perf`) is in the log and on the stats screen's Enhance line. Not device-tested.

**Lost conversion:** Plex ends a transcode that sits idle, a paused one included, and every later segment of its stream answers 404. AVPlayer retries a missing segment for about 30 s before it fails the item, which froze the picture that long (2026-11-19). A server stream now watches the 404s in AVPlayer's error log (`ConversionWatch`): two within 6 s, one with under 10 s buffered, or the item failing with a 404 starts the conversion again at the playhead and logs `conversion.lost`. With 7 s or more buffered, the new stream is prepared beside the playing one and takes over before the buffer runs dry (`conversion.switched`); with less it starts at once (`conversion.restart`). A conversion lost a third time within a minute is left to the start recovery, which shows the error with Retry.

**Format badge:** when an item first starts, a small glass capsule in the top trailing corner, inside the safe area and the controls' own margins, names what plays. It waits for the controls to fade, so they never cover it (with VoiceOver or Switch Control, which keep the controls up, it shows at once), stays 1 s and fades; the controls coming back remove it. It fades in and out (opacity only under Reduce Motion): picture size by width (SD, 720p, 1080p, 1440p, 4K, 8K), range (HDR10, HDR10+, HLG, Dolby Vision; the HDR10 base layer for Dolby Vision profile 7; none when the server re-encodes) and sound (Dolby Atmos, 5.1, 7.1; only where the audio is passed through), decided by `FormatBadge` in Core. Glyphs are vectors drawn in `FormatBadgeView` (a lens for Dolby Vision and arcs for Atmos beside tracked wordmarks, outlined tags for size and HDR, the `speaker.wave.3.fill` symbol for 5.1/7.1), coloured by the theme; the text scales with Dynamic Type (up to 2.2x) and with the screen (1x to 1.5x), and the badge stacks vertically when it no longer fits. It shows once per item: seeks, stalls and restarts do not repeat it, and a file that says nothing known shows nothing. VoiceOver reads it as one label.

**System surfaces:** Picture in Picture and AirPlay (HIG Playing video); title and description supplied as external metadata so the system shows them without covering playback (HIG Playing video); Lock Screen and Control Center show the poster, title and skip commands through the system Now Playing integration [INFERENCE: API details to confirm]. The Now Playing entry is published only while the picture is out of sight (the app behind something, Picture in Picture or AirPlay), so the Dynamic Island shows no playing waveform over a picture on screen; headphone controls work throughout.

### 8.6.1 Mini player

```
+---------------------------------------------------------------+
|  (the tab's content)                                          |
| +-----------------------------------------------------------+ |
| | [picture]  Title                           (> / ||)   (x) | |
| |            S2 · E5 · Name                                 | |
| |   =======----------------------------------------------  | |
| +-----------------------------------------------------------+ |
|    Home      Movies     TV Shows    Discover     Live TV      |
+---------------------------------------------------------------+
```

A film, an episode or a live channel can leave the full-screen player for a bar above the tab bar and play on while the app is browsed (R43). There is one playback: the bar holds the player's own item and layer view, so minimising and opening again reload nothing and move no position. A playback started from anywhere replaces the one in the bar.

- **The bar** sits in the selected tab's own bottom inset, above the tab bar, in the system's Liquid Glass with 24 pt corners (one custom shape, §6; `miniBarInset`), and follows to the tab that is selected; the other tabs keep the same space empty, so a page's bottom inset and layout do not change with the tab. It is not the tab view's bottom accessory: that keeps its own 48 pt of glass whatever it holds (a 91 pt bar in it showed 48 pt of glass and was clipped, in CI on the simulator). So the accessory is off while a playback is minimised, and the TV remote's mini bar, which uses it, gives way and returns when the playback ends. When the tab bar minimises on scroll, the bar stays above it, as big. [INFERENCE: needs a phone check.]
- **Contents:** the live picture, 16:9, as tall as the bar less 6 pt above and below (`Size.miniMargin`, `Radius.control`, black behind it); the title (Label; the show for an episode, the programme for a channel) over a second line (Caption, ink2: "S2 · E5 · Name" for an episode, the year for a film, "2.1 · 8:00–9:00 PM" for a channel); one transport button; Close (`xmark`); and a 2 pt accent line along the bottom, on `trackOff`, for how far the playback or the programme has run. Buttons are 48 pt targets. Colour, type and radius come from the theme's tokens, so the bar follows the active theme live.
- **Size:** fixed; the bar is not resized. It is as tall as its width allows: the picture keeps 16:9 and takes at most 40% of the bar's width, and the bar is at most twice the 48 pt target, about 91 pt on a 390 pt phone and 93 pt on a 402 pt one, 96 pt in landscape (`MiniBarSize` in Core). The bar's width is the tab view's less 20 pt each side, measured before a bar shows, so the bar opens at its height.
- **Transport button:** Pause and Play; a spinner while the picture starts; Replay when the film has finished; a warning that opens the player when playback failed. A channel whose stream has ended (its Picture in Picture window was closed) tunes again with Play. While a Chromecast or AirPlay plays, a receiver glyph stands in for the picture and the second line says where ("Casting to Living Room", "Playing on AirPlay"); the button still pauses and plays.
- **Down:** the Minimise button in the player's top row (§8.6 item 2), a pull down on the picture of 140 pt or a flick, or the VoiceOver escape gesture. The player leaves and the screen is the app's again; under Lock to Landscape it turns upright with the phone (§8.6 Orientation).
- **Up:** a tap on the bar, or a swipe up of 30 pt or more, opens the player full screen with its controls up, at the position the playback has reached, under the orientation setting. The system's zoom transition grows it out of the bar's picture, and the player's pull down or Minimise shrinks it back into it; a playback's first minimise, from the ordinary opening, slides down like any cover. Reduce Motion keeps the plain cover both ways. A player opened from the bar is left only by its own buttons and gestures, never by the cover's own swipe.
- **Stop:** Close, or a swipe sideways of 90 pt or a flick. The bar follows the finger and fades; the film's playback is reported stopped, or the channel frees its tuner. A channel keeps its tuner while it is in the bar, on every tab. Signing out or leaving for the server list ends what is in the bar.
- **Glasses:** a film the glasses show is theirs, so the phone shows no bar for it; when the glasses go it returns paused in the player on the phone. A channel keeps its bar on the phone.
- **VoiceOver:** the bar is one container. The title and second line read as one button, "Opens the player"; the transport button and Close have their own names; the picture and the progress line are hidden. The swipes are shortcuts for those buttons.

### 8.6.2 M-Ray: the paused picture

With M-Ray on (§8.7), a pause names the faces on screen. Off, the paused player is the usual one and nothing leaves the phone. The rules are Core's (`MRayEngine`, `MRayTagLayout`); `App/Player/MRay/` draws them.

- **When:** 1 s after a pause M-Ray's screen takes the place of the usual controls, stays through seeks in the same pause and is gone the moment playback resumes. ⋯ or a tap on the picture brings the usual controls back, with a lightbulb in them that returns to M-Ray (in More on a phone held upright, beside an episode's queue controls); a tap with a card or panel open closes that first. A tap before M-Ray shows only hides or shows the controls. The first request of a pause asks for what the server already has, so the cast and the trivia do not wait for the faces. It never shows in the mini player, Picture in Picture or on the glasses, nor over AirPlay or a Chromecast. A film's offers (Skip Intro) wait behind it.
- **Play** is the only button on the picture, 56 pt, always one tap and never covered: 16 pt clear of cards and panels. It holds the middle of the screen from pause to resume whatever stands at the foot; only a person card that leaves it no room moves it sideways, and only the accessibility text sizes move it up, once per pause.
- **On its side:** a name tag beside each face (headshot 32, name, character) and one 48 pt row at the foot: time, bar, remaining, the cast (three photos and how many more), trivia (a lightbulb) and ⋯. The cast and trivia open above the row, the cast with its heading on top where that fits under Play, else in line with the people. The trivia opens by itself once per pause, except at the accessibility text sizes, where it takes the whole width; while M-Ray still looks, its note stands at the leading end. A face with no room for a tag is named in a row there. While M-Ray looks, or when it knows no face, the cast row shows by itself ("Voice cast" for a cartoon).
- **Upright:** the picture moves up under a small header and keeps short first-name chips; the time row, the people in the scene in two columns (one at accessibility sizes), the trivia and the cast follow in a list.
- **A person** (a tap on a face, tag or name): on its side a 360 pt card at the trailing edge with the rest of the picture dimmed by 30 %; upright a sheet as tall as its content, with everything behind it but Play dimmed by half. Both use the app's own theme and list the person's titles in the libraries; a title opens the app's page over the player and See all the performer page (§8.11), and Done comes back to the same spot. The tags fade while a card is open.
- **When the server fails:** the title's own cast, without trivia and without an error. A title without a cast of its own keeps the usual controls.
- **Trivia** names its source in small text under the fact, like a citation: Wikipedia, Fandom or Reddit. A line the owner wrote has none. A tap shows the next fact, up to 12. A fact in view for 3 s counts as read: it is gone from the next pause on, for good on this device, and M-Ray lets it rest for 14 days on every other screen. With nothing left to read there is no trivia and no lightbulb. M-Ray keeps only facts a second source confirms, one or two for most titles.
- **Motion:** 30 ms apart for the first six, a fade with a 16 pt rise; Reduce Motion fades only.

**A resting screen** (M-Ray on or off): a paused film picture nobody touches for 2 minutes dims to 20 % over 1 s, its controls with it, and the names go. Any touch brings it back in 150 ms and does nothing else. It never dims while playing, loading, casting, on AirPlay or in Picture in Picture, under an open panel or page, or with VoiceOver or Switch Control on.

### 8.7 Settings and the theme picker

Settings opens from Home's profile button in a sheet that closes with an X of the same size in the same corner (§7). It is a system inset-grouped list (`I:40`), rows 56 pt minimum. Top to bottom:

1. **Account:** profile name and server name; opens the profile switcher, as the profile's menu does.
2. **Appearance:** one row reading the active theme's name, opening a short list: Theme, Tab Bar, Header Style, each a row with its current value that opens its own page, and Scroll Indicators as a switch (below).
3. **Home:** Rows, reading Default or Custom, opens Home Rows: every row Home can show (the server's Home hubs, then each movie and TV library's hubs, named "Top Rated in Movies"), each with a small preview of its first posters, its first titles and a switch. The list is always in edit mode, so a row drags by its handle; VoiceOver offers Move Up and Move Down. A library's rows start off. Reset to Default restores the server's rows and order. Changes save at once for the profile, keyed by each hub's `hubIdentifier` (a library's prefixed with its uuid); a hub the server adds later shows at the end, and a library with no shown row is never asked for its hubs.
4. **Video & playback** (`B:§1`): skip interval (the live player's skips too), intro skip (manual or auto, countdown), **Autoplay Next Episode** (on by default; Credits: Countdown with 3, 5, 10, 15 or 30 s, or Skip Credits Instantly; §8.6), direct play mode (Auto, Disabled, Force; Force asks for confirmation with Cancel first), default quality (Auto or a fixed one) with **Save Data** (off by default; §8.6 Which way a file plays), default aspect (`B:§4`), **Video Orientation** (Follow Device, Start in Landscape, Lock to Landscape; §8.6), Play Trailers Automatically, **Play Theme Music** with its volume (§8.3); under **Live TV**, **Direct from Tuner** (on by default; off, every channel plays through Plex, docs/LIVE-TV.md §2.2).
5. **Audio & subtitles** (`B:§3`): **Subtitle style** with a live preview. The tracks follow one set of rules for every profile (§8.6 Track rules), so there is no audio language, subtitle mode, follow-the-audio or remember setting; a choice made in the player's Tracks menu is kept for that show or film.
   - **Presets** come first: "Your presets", newest first, then the built-in ones, each a small picture with a word in its look and its name under it. A tap applies every setting of it.
   - **Saving.** When the look differs from every preset, "Save as Preset" stands at the foot of the page. The name is prefilled from the look, has 1 to 24 characters, and a taken one offers to replace that preset. A profile keeps 10; with all taken the page says so and asks which one to replace.
   - **Changing.** A control moved while one of the profile's presets is in use marks it Changed and offers "Update <name>" and "Save as New". Nothing is overwritten on its own.
   - **Managing.** A press and hold, or the button beside the name, has Rename, Update with Current Look and Delete. Delete, update and replace offer Undo, which puts the presets back and leaves the look.
   - Presets are kept per profile, are in backups, and restore on the Android app too (§8.13).
6. **Integrations:** each is off until enabled and has its own page; plugins supply data, never styling (`/data/home/lgtv/CLAUDE.md`). Entries: the optional SpeechDock address (`B:§1`), Bazarr, **Chromecast**, the **LumaTV remote** and **Linked Phones** (§8.10). With Chromecast on, the player's route circle shows the Cast mark (accent while a Chromecast plays) and opens a popover: This iPhone, the Chromecasts found, and AirPlay & Bluetooth (the system picker). Every row has its icon in one fixed-width column (`Size.menuGlyph`, scaling with text) so the labels share one start line, and the check or spinner in a column of the same width at the trailing margin. The popover takes the room between the top row and the bottom controls and scrolls when the rows are taller, so a phone on its side never clips the first or last row. The phone looks for receivers only while the player or the Chromecast page is open. While casting, the picture area says "Playing on <name>", More hides Picture in Picture, Aspect and Speed, and the receiver plays the file itself when it can (MP4, video it decodes, AAC or MP3) or the server's HLS (a picture subtitle the viewer picked is burned in; text subtitles are not shown); it gets a transient token, never the account's. The LumaTV remote's page has the on switch, the Remote Access choice and the pairing entry. The remote's link to the TV, its pairing and its keys are LumaRemoteKit's (`github.com/nphil/LumaRemoteKit`); the panel is the app's own, drawn with the theme's canvas, glass, inks, accent and status roles, card and control radii, and Manrope for titles. Marquee registers `lumaremote://`, the link in the TV's pairing QR code: opening one turns the remote on and opens it at the pairing confirmation.
   **Seerr:** its page takes the service address and either the current Plex profile or an API key, tests the connection and identifies the account. Plain HTTP is limited to home-network addresses. A Pulsarr switch notes when adding a title to the Plex Watchlist also requests it; Forget removes the connection. Until one is saved, Discover shows "Set up Discover" with a button to this page.
   **NZBGet:** its page takes the address, user name and password, tests the connection, and Forget removes them. It adds the download speed to a title that is downloading; nothing is asked of it until an address is saved.
   **MDBList:** its page has the switch (off by default) and the key, kept in the Keychain, and says how much of the day's allowance is used. On, films in Discover get IMDb, Critics, Audience and Metacritic scores, and Rating in Refine gets those sources. While off, MDBList is never contacted.
   **HomeLabber Quality Map:** its page takes HomeLabber's address and a read-only Marquee token (it starts `hlmq_`), kept in the Keychain, tests the connection and says how many titles HomeLabber has measured and when it last ran. Plain HTTP is limited to home-network addresses; Forget removes both. With it, the Save to iPhone menu's Medium and Low use each measured title's video bitrate and height (High follows the tier's own), a title smaller than any conversion offers Original only, and Auto quality streams a measured title at the best-looking step of its curve that the link carries (docs/adaptive-playback.md); a phone uses the curve measured for a phone screen, an iPad the general one. Without it, for a title not measured yet, or one measured for another version of the file, downloads are estimated and Auto uses its presets.
   **M-Ray:** its page has the switch (off by default), the server's address and its token, kept in the Keychain, and says whether the server answers and how its optional Amazon lookups stand. Plain HTTP is limited to home-network addresses. What it shows is §8.6.2.
   **YouTube Trailers:** its page has the switch (off by default), the address of the person's own Yattee server, a user name and a password, kept in the Keychain, and says whether the server answers and accepts the login. Plain HTTP is limited to home-network addresses. While off, the server is never contacted. What it adds is §8.3.
7. **About:** version, open-source notices. **Sign out** is destructive: a confirmation dialog that names what is removed.

The LumaTV remote’s Remote Access setting selects Button by Profile (default) or Mini Bar. The button is an ordinary item in Home’s header, left of the profile button, drawn as it is (a ring in the theme’s accent around a disc, 48 pt, glyph `appletvremote.gen4.fill`); it shows whenever the remote is on and no XR glasses are connected, at home or not, and a tap opens the remote. The Mini Bar is the native tab-bar accessory: it shows the TV name and connection state in a compact glass capsule, adapting inline when the tab bar minimises; tap or swipe up opens the remote. The Mini Bar is hidden away from home or when presence is unknown, and while XR glasses or a TV are connected. A saved Floating Button choice (an earlier build’s orb) becomes Button by Profile. The integration page keeps pairing and opening the remote available regardless of presence. The remote is a system sheet at full height, opened as Settings is: from the Home button it zooms out of the button with the system’s zoom transition and back into it on Close or a swipe down (opened from the Mini Bar, a pairing link or Settings it is the plain sheet; Reduce Motion keeps the plain sheet). The sheet is not movable or resizable. It uses the theme’s remote fill (the opaque sheet colour over the canvas, as the button’s disc) and glass. Its header names the TV and its state (a tap lists the paired TVs) and holds Power, Arrange and Close. The face is the pad (D-pad, joystick or touchpad; the touchpad can follow the phone’s turns as an air mouse) with the strips of keys the room allows: back and home, volume, channel, playback, and the keyboard, apps and more launchers; they sit as a column when the sheet is tall, as a row when it is wide, and the pad stands alone when it is small. Arrange (or a long press on an empty spot) puts a badge on each group that hides it and a tray for the hidden or dropped groups; Reset restores the default layout and Done leaves. More, the TV list, pairing, the keyboard and the TV’s lists are pages pushed inside the sheet under the system’s inline bar, each with Close. The link to the TV belongs to the app, not the panel, so closing the panel does not reconnect and the mini bar’s status does not change.

**Theme picker** (Appearance › Theme)

1. **Match system appearance** toggle, on by default (`S:Features/Settings/SettingsView.swift:201`). On: two rows, Light and Dark, each showing a preview tile and the theme name and opening that mode's 20-theme grid. Off: one grid with a Dark | Light segmented control above it.
2. **Grid:** adaptive columns, minimum tile width 104 pt (3 at 390), 16 pt spacing (`S:Features/Settings/SettingsView.swift:213`). A tile is a rounded 3:4 preview drawn from the theme's own roles: canvas fill, two ink lines, a sheet-coloured panel holding an accent pill and three small poster blocks. The name sits under the tile (Caption). No images, no blur, no shadows, so scrolling stays smooth.
3. **Selecting:** the tile gets a ring in the theme's `focus` colour plus a check mark (never colour alone); the app re-themes instantly with a selection tick and no animation.
4. At the accessibility sizes the grid has 2 columns; names wrap.
5. The Appearance page holds what is not a theme. **Header Style** (§7.1) opens an inline picker with a one-line footer saying what its choices do. **Tab Bar** (§7) is a row reading "5 Tabs" that opens its page: each place with its tab icon, a line saying where it opens when it is not a tab, and a switch, in edit mode so a row drags by its handle (Search stays last and has none), then the Tab Bar While Scrolling choice. **Scroll Indicators**, on by default, shows the system's thin scroll bar beside every page and sheet while it scrolls; the A–Z rail shows either way. All apply at once, without rebuilding the page under them, and are kept with the theme, not per profile.
6. **Integrations › Diagnostic Logs (ntfy)** (§8.12): Server (plain http:// only on the home network), Topic, Access Token (Keychain) and this iPhone's name; Send Live Logs, Detail (Standard or Detailed) and Floating Report Button; Test Connection and Send Report Now. Kept per phone, not per profile.

### 8.8 Discover

What is not in the library: a tab like Movies, with the same buttons, posters and results (§8.5). Without Seerr it says "Set up Discover" and offers to connect it.

1. **Landing:** My requests first, as posters with how each stands ("Getting 62%", "Looking for a copy", "Not out yet", "Needs attention") and a bar only for a real percentage; See all opens the page the profile's menu holds. Then Trending, Popular Movies, Movie Genres, Upcoming Movies, Popular Series, Series Genres and Upcoming Series. A title row is Home’s shelf, its chevron opening the whole list; a genre row is one 16:9 backdrop card per genre. A row loads when it nears the screen, shows a skeleton until its titles arrive and leaves no gap when it fails or is empty; a complete failure offers a retry. A title without a poster is in no row or result.
   **Under a poster** there is a line of scores, the title and the year. The scores load a moment later, for posters on screen only, into a line that is there from the start, so nothing moves; they are kept.
   When Seerr stops answering, what was read stays, with "Seerr can't be reached. Shown as of 12 min ago" and Try again.
2. **A whole list**, opened by a row’s chevron, a genre card or a theme, is a page of results (§8.5) with that choice already picked: count, order (Popular, Top rated, Newest, Most voted) and Refine.
   **Press and hold** on a poster: Download, Add to Watchlist, Mark Watched and Not Interested. The last two take the title off every list at once, with Undo.
3. **A title's page** is §8.3. Seerr can call a title available before Plex lists it: without a working link the page looks among the library’s latest additions, checked again while it is open, and says “Waiting for Plex to list it”. A link without a server identity must first match the title’s TMDB identifier on the selected server.
4. **Download** asks Seerr, whose server decides approval and quota; "Download in 4K" is under More where the account may. If Seerr or Pulsarr downloads what is added to the Watchlist, the title page says so. The word Request appears only as a state.

### 8.9 Big screen: XR glasses and TV

A plugin, off until **Big Screen** is turned on in Settings › **XR Glasses & TV** (page title "Big Screen: XR Glasses & TV"). Its page holds the switch, **When a Display Connects** (Ask, Use Marquee's TV Screen, Mirror), **Display Type** (XR Glasses, TV), **Remembered Displays** and **Tilt While Holding**. XR glasses such as the Viture Pro, or a TV on USB-C video out or an HDMI adapter, reach the iPhone as an external display; with the plugin off or Mirror chosen, iOS mirrors the phone as before. AirPlay mirroring is out of scope: it is not a wired display and nothing here claims to handle it.

**What a display is.** iOS reports a display's pixel size and refresh rate, never whether it is glasses or a TV, and exposes no display name; the only name available is the audio route's port name over HDMI, used when it is more than the word "HDMI". A display is therefore identified by its size and refresh rate (`DisplayIdentity.key`), and Display Type says what it is. The first connection with the page on Ask asks on the phone "Use Marquee on "name"?" or, with no name, "Use Marquee on this 3840 × 2160 display?" (or "this display" if no size is known), with Use as XR Glasses, Use as TV and Mirror. The answer is kept for that display (`DisplayMemory`) and wins over the page's choice from then on; a display with no kept answer follows the page's choice, taken for the Display Type shown on the page while none is connected. While a display is connected, Display Type is that display's and is kept. Remembered Displays lists the kept answers; a swipe forgets one and the next connection asks again. A display answered Mirror hands itself back to iOS and stays off until it is unplugged.

1. **The screen** is Marquee's own canvas, always 1080 pt high, scaled to the display's pixels (`BigScreenLayout`, `GlassesCanvas`, `GlassesText`); every layout token is the same on glasses and a TV, so the proportions never change. **Glasses**: 1920 × 1080. The birdbath optics show black as see-through, so the canvas is pure black and surfaces with nothing behind them to blur are opaque; colours, radii and type otherwise come from the active theme's dark side and change with it. The edges look soft through the lenses, so content keeps 144 pt in from the sides and 88 pt from top and bottom. **TV**: the canvas takes the display's aspect (4:3 to 64:27; beyond that it is letterboxed), so a 16:9 TV, at 1080p or 4K alike, is 1920 × 1080 scaled up and drawn at the display's own pixels, and a 21:9 one is 2560 × 1080. The canvas is the theme's own dark canvas, not black; surfaces are made opaque over it as on glasses. Content keeps 5 % in from every edge for overscan: 96 pt and 54 pt on a 16:9 TV. Type runs from 24 pt (caption) to 76 pt (display); Bold Text applies, Dynamic Type does not. There is one highlight: the focused tile grows 8 % and takes a 6 pt ring in the theme's focus colour. The focused title is named large above the rows, so a glance says what a tap will do.
2. **Pages** read the session's own library, Seerr, downloads and Live TV. Home starts with a row of cards (Search, each movie and show library, Discover when Seerr is set up, Downloads once something is downloaded, Live TV), then Home's rows as arranged on the phone, with the focus on Continue Watching. A library or collection is a poster grid. A title opens on its backdrop, facts and overview, with Play or Resume and Play from Start, then a show's seasons; a season lists its episodes as 16:9 tiles. Search types on a letter board and shows results by kind, then Seerr titles to request. Requests has Seerr's Discover rows; a title's page offers Request for the permitted quality, or Play once it is on the server. Downloads and Live TV (channels on now, then recordings) are grids.
3. **The player** fits the picture to the canvas, with subtitles in the profile's style. While the controls show, the title sits at the top and a large timeline at the bottom. Options lists Subtitles and Audio, then Playback: Next Episode for an episode, and Use the Phone App; Live TV's Options offers Go Live. A volume bar shows while the buttons change the level. When the glasses go, what played carries on on the phone, paused. On a TV the video plays on the external screen at its own resolution: the stream is asked for the display's pixels (a 4K TV is not given 1080p), and HDR is decided by the TV, not the phone: an HDR title is direct-played only if the TV reports EDR headroom, else it is tone-mapped. Glasses decide as the phone does.
4. **The phone as remote.** When the display connects with Marquee in the foreground, the phone becomes their remote on its own; iOS cannot open an app from the background, so otherwise it happens when Marquee next comes forward. The remote is a window over the app: the whole screen is one touch surface with no targets, on the theme's dark canvas, with the focused title in large type for a glance and the gestures listed faintly. The screen dims to 15 % while it shows and gets its own level back when it goes or Marquee leaves the foreground. Every Options list includes **Use the Phone App**; while glasses are on, Home's TV remote button becomes a glasses button that brings the remote back. The volume buttons keep their job, and the phone stays awake while the glasses show Marquee.
5. **Gestures**, all usable without looking:

| Gesture | Does |
|---|---|
| Swipe | A row or grid follows the finger continuously, in proportion, at the display's refresh rate; focus moves to the next item at 52 pt across or 70 pt down (plus a small hysteresis so a still finger does not flicker), the first 12 pt lock the axis, and lifting settles the focus on the item nearest the page's position |
| Flick | Lifting above 200 pt/s hands the finger's velocity to a coast that slows like a scroll view (0.998 of its speed a millisecond) and settles on an item; a long row coasts up to 40 items and stops at its end |
| Tap | Chooses the focused thing |
| Swipe in from the left edge | Back: a touch starting within 20 pt of the edge that travels 80 pt right |
| Swipe down from the top edge | Leaves the remote for the phone app: a touch starting within 24 pt of the top edge that travels 80 pt down |
| Hold (450 ms) | Options for the focused title; in the player, starts a scrub |
| Hold and slide, in the player | Scrubs: the phone's width spans up to ten minutes, with a detent every 10 s |
| Hold still after a swipe (350 ms), with tilt on | Tilting keeps scrolling, up to 12 steps a second |
| Tilt while scrubbing, with tilt on | Fine-tunes, up to 30 s a second |
| Two fingers up or down | Volume: one step (a sixteenth of the range) per 36 pt, of this phone's own level, or of the linked phone's when the remote drives one (§8.10) |

On a page, a swipe is `PanScroll` (Core): the remote sends the finger's position once a frame from its coalesced touches, never more often, and the host applies it on the external display's own display link, smoothing the page's offset with critically damped springs (follow at 100 rad/s, settle at 24 rad/s); while the finger moves the position is extended one frame ahead from the last readings (at most 34 ms), and trusted as it is after 80 ms of silence. Focus changes at the tile boundary; nothing animates per 52 pt step. A panel, the player and Live TV have no scroll position to follow and step by 52 pt or 70 pt as before, with the older coast. Reduce Motion snaps without springs. The page clamps at its ends with the end buzz, with no rubber band.

Tilt reads Core Motion only while the thumb is down, counts from where the phone was when it went down, ignores the first 8 degrees so a hand's tremor moves nothing, and reaches its top rate at 34 degrees.

The way out is also on screen: a strip under the top edge holds a labelled **Phone App** button and a **Settings** gear, which leaves the remote and opens Marquee's Settings. They need a deliberate tap, and the gesture surface fills the rest. Leaving keeps the TV or glasses on their screen; Home's TV or glasses button brings the remote back, and the first time the remote is put away a toast says so. A linked phone's remote has the same Settings gear beside **Done** in its header, and the same swipe down closes it.

6. **Haptics** use Core Haptics, one distinct pattern per cue: focus step, a light crisp tap; end of a row or list, a short dull buzz; select, a full crisp tap; back, a strong dull tap and a softer one; scrub detent, a faint sharp tick; play or pause, two rising taps; error, three strong dull taps; volume step, a soft round thump; volume at silent or full, two firm thumps. A scroll plays a step for each tile it passes, a coast included.
7. **Input hook.** Every remote input is a `GlassesInput` (move, select, back, hold began, hold ended, slide, nudge, and for a finger on a page: pan began, pan, pan ended) handed to `GlassesNavigator.handle(_:)`, which returns the haptic cue to play. The iPhone's own touch surface sends it, and another phone's link maps its messages to it; the navigator knows nothing of the source and works the same on glasses and a TV. A pan carries the touch's own timestamp; a linked phone converts it to the host's clock from pings (five quick ones at the start, then one every 3 s; NTP-style, trusting the shortest round trip). The host records touch-to-apply delay for this phone's remote and for a linked one, shows the median and 95th percentile in Settings › XR Glasses & TV › Connected Display, and logs them in debug builds.
8. **VoiceOver.** The surface is one direct-interaction element, so the gestures still reach it with VoiceOver on. It reads the focused title and announces each change; its actions are Back, Options, Volume Up, Volume Down and Use the Phone App.

### 8.10 Linked phones

A plugin, off until **Linked Phones** is turned on in Settings. Two iPhones with Marquee, linked once, control each other when near each other: on the same Wi-Fi, or over peer-to-peer Wi-Fi (as AirDrop) with no shared network, as long as Wi-Fi is on: the one driving a TV or XR glasses, or playing on its own screen, is the host, and the other is its remote. Either can be either. The page holds the switch, this iPhone's name (by default the profile's name with "’s iPhone"), the linked phones with whether each is connected and a Control button while it has something to control, **Show Link Code** and **Scan Link Code**.

1. **Linking.** One phone shows a QR code, `marquee-link://pair?v=1&id=<id>&n=<name>&s=<secret>`, made when the screen opens, good for one phone and gone when the screen closes; it is dark on white whatever the theme, since scanners read only that reliably. The other phone reads it with Marquee's own camera and asks "Link with <name>?" first. It then calls the first phone, both prove they hold the secret with a Noise NNpsk0 handshake keyed from it, and each sends its id, name and a random 32-byte share. Both keep a link key derived from the secret, both ids and both shares (HKDF-SHA256, a label per use). This phone's id and the link keys stay in the Keychain.
2. **Finding each other.** While the plugin is on, Marquee is in front and a phone is linked or a code shows, each phone advertises `_marquee-link._tcp` under its id and browses for its linked phones. The phone with the larger id waits 1.5 s before calling, so usually one connection is made; when both call, both keep the one the smaller id made. Failed calls retry after 2, 4, 8 … s, at most a minute apart. A phone refused Local Network access says so on the page.
3. **The connection** is TCP with the same handshake keyed by a session key from the link key, so a phone that is not linked fails it, and each session gets keys of its own. Messages are JSON in sealed frames: the name, the remote's inputs, player commands, haptic cues and status. Status (the screen driven, the focused title, the player's title, playhead, play state, Next, subtitles and the volume) goes out when it changes, when the playhead strays a second from where the other phone runs it on to, and every 5 s; a link silent for 15 s is dropped and found again.
4. **Control.** While a linked phone has something to control, Home shows **Control <name>** in the place of the TV remote and glasses buttons. For a TV or glasses it opens §8.9's eyes-free remote over the app, the same surface, gestures and haptics, with each input sent to the other phone's navigator and its cue and focused title coming back. For a phone playing on its own screen it opens a few controls: the title and where it is, skip back and forward by the Skip Interval, play or pause, Next when there is one, and Subtitles. Done closes either. Both follow the active theme's dark side.
5. **Volume.** While a remote is open for a linked phone, it changes the volume of what that phone plays, over a big screen or on its own screen. The remote's own volume buttons do it, one step for each press, and so does two fingers swiping up or down on the eyes-free remote; the player controls also have − and + buttons with the level between them. Each step is a sixteenth of the range, and the remote answers with its volume haptic, firmer at silent or full. The remote reads a press from its own level moving, then puts that level back, so its own volume does not drift, and gives the level it had when the remote closes; its level is held a step from either end while the remote shows, so a press always registers. What the other phone changes depends on where its sound goes. On HDMI, DisplayPort, a line out or USB audio the system volume is fixed (a phone's buttons do nothing there), so it is the players' own volume (the film player's, and the live tuner's renderer): it starts at full, lasts the session so the next episode or channel plays at it, is applied squared since loudness is heard on a curve, and shows on the big screen's volume bar. The phone that plays has its own way to change it, the eyes-free remote's two-finger swipe and Volume Up and Volume Down in the player's Options list, since its buttons are dead there. On the speaker, headphones and Bluetooth it is the system output volume, set through a hidden system volume slider (`MPVolumeView`), which is acceptable for a sideloaded app; when the slider cannot be set, the players' own volume is used there too. Back on the speaker the players' own volume returns to full. A volume only quietens sound the phone decodes, and a Dolby stream (AC-3, E-AC-3, Atmos) sent undecoded to the TV cannot be quietened, so while the players' volume is below full on those routes the phone asks iOS for stereo content (`setSupportsMultichannelContent(false)`), which it decodes. The live tuner's audio is always decoded to PCM by the app; for a film, AVPlayer decides whether to pass Dolby through, and whether iOS honours the stereo request is untested.
6. **Unlinking** on either phone removes the link on both when they are connected; the other phone otherwise lists it until it is unlinked there too. Delete All Local Data unlinks the connected phones and forgets every link.

### 8.11 Performer page and photos

Opened by a face in a title page's cast, a person in Search, and See all on M-Ray's card, there over the player with Done. `PersonPage` (Core) decides everything that is shown; the page adds no rule. Without Seerr there is a portrait, the name and the titles in the libraries; without M-Ray no photo is asked for and the portrait is the only one.

1. **The page.** The portrait fills the width from the top edge, about 48% of the screen tall, cropped from the top and fading into the canvas as a title page's hero does, with the name (display) over its foot and a pill with the number of photos at its trailing edge. Then one line of facts, the biography, **In your libraries** and **Other titles**, both poster shelves; a title of the second opens its Discover page. An empty part is left out with its heading. Once the name scrolls under the bar, the bar shows it beside a small round portrait. The TMDB portrait replaces the Plex one with a 0.2 s dissolve.
2. **Biography.** Three lines, then a tap anywhere on it unfolds the rest in place, with "Biography from TMDB" under it; a second tap folds it, scrolling back to its start when that is above the screen. One that fits has no chevron.
3. **On its side** the name, facts and biography lie left of the portrait, which grows with an unfolded biography as far as the tab bar's buttons.
4. **The photos** open from the portrait: a row of photos at one height with 12 pt between them and the next one showing at the edge, "1 of 23" and Close above, the event, date and credit below, and at the foot a strip of small photos centred on their faces with the year under the first of each run. A swipe moves by one; the strip follows, and dragging or tapping it moves the row. A credit with a page opens it. Two photos have no strip.
5. **One photo.** A tap fits the photo to the whole screen on black; pinch or a double tap zooms. Close and the words fade after 3 s, a tap brings them back, and they stay while VoiceOver runs. A drag down or Close returns to the row. A single photo opens like this and closes to the page.
6. **Closing.** Close, or a drag down on the row, shrinks the photo in place into the portrait, and the page is where it was. From M-Ray each Close steps back one level, and the film stays paused at its spot.
7. **Large text.** The portrait gives its height to the words but keeps its middle below the bar, so it can be tapped. A photo's words keep every size and scroll under a fade once they outgrow their place, leaving the photo at least 200 pt; over a photo that fills the screen they stop at the third accessibility size.

### 8.12 Diagnostic logs

Each part of the app logs what it does through `Diag` (App) over `DiagHub` (Core): app life, screens and sheets, requests, playback (route, seeks, stalls, recoveries, offers), audio route and volume, subtitles, downloads, Live TV, linked phones, the remote and integrations. A line has a level, a category and named fields. Fields named like secrets are blanked and tokens stripped from URLs; playback and transcode URLs and the topic are never logged.

1. **Where it goes.** Always to the unified log (subsystem `com.nphil.marquee`, a category per area) and to a journal in Application Support, written off the main thread and bounded to about a day. With Diagnostic Logs set up and Send Live Logs on, batches go to the ntfy topic at most every 10 s, within a second of a warning or error, and once more as the app leaves the screen; unsent batches wait on disk. Messages are titled `Marquee <version> · <iPhone name>`; warning and error batches carry ntfy priority and tags.
2. **Detail.** Standard keeps info and above, well inside the server's rate limit. Detailed adds taps, successful requests, player state changes, a playhead sample every 10 s and the frame timing of each scroll (6).
3. **Next launch.** An unclean exit is reported with the previous journal's tail; `crash.previous` (`CrashRecorder`) names the signal, the frames of the thread that crashed and the ones that took the most stack, also when the stack ran out; MetricKit's crash, hang, CPU and disk-write diagnostics are summarised.
4. **Report a Problem.** From Diagnostic Logs, the player's More menu and the floating button (its own window above everything, draggable, on the phone's own screen only). It sends an optional note, a screenshot without the button, the app's state (with what its folders take on the phone) and the whole journal as an attachment, `marquee-<device>-<time>.log`; a server that takes no attachments gets the journal's last part as messages. What becomes of it (sending, sent, failed) stands in a banner over the list, in sight however far the page is scrolled.
5. **Skip intro.** A skip counts only once its seek is made. `SkipCheck` (Core) then watches the playhead: still short of the intro's end once it settles, the miss is logged as `offers skip.missed` with the stream's state and the seek is made once more; short again, `skip.gave-up` brings the Skip Intro button back without a countdown.
6. **Scroll telemetry.** On Detailed, each scroll gesture on a browse page is measured by a display link that runs only while the page moves (`ScrollMonitor`). During the gesture it stores numbers and writes no view state. Once the page settles, `ui scroll.end` (and `scroll.segment` for interacting and decelerating) logs the frames per second against the display's top rate, the 95th and 99th percentile and longest frame, frames of 50 ms or more, missed 120 Hz slots, the spread of frame times and the artwork and page loads that landed during it. A person's photos are measured the same way as they open, close, fill the screen and go back (`surface` PersonGallery, `phase` open, close, full, row). `player close.teardown` and `live close.teardown` log how long ending a playback took on the main thread.

### 8.13 Backup & Sync

Settings › Backup & Sync keeps the iPhone's settings in an encrypted file that Files can store anywhere. The format and the all-or-nothing restore are `MarqueeCore`'s (`Backup/`), shared with the Android app; `BackupScope.phone` names what is covered.

1. **What is in it.** Every profile's settings, themes and appearance, the tab layout, server choices, the remote's layout, the integrations' addresses and keys (Seerr, Radarr, Sonarr, Bazarr, SpeechDock, HomeLabber, Diagnostic Logs) and the paired TVs. Not in it: the Plex sign-in, downloads, caches and logs. A new setting is in by default, a new secret is out until the scope names it.
2. **The file.** `Marquee.marqueebackup`: `MQBK`, a version, a JSON header, then the payload sealed with ChaCha20-Poly1305 under a random 256-bit key and a random nonce, the header authenticated with it. The key is wrapped in up to two slots: the account slot (HKDF-SHA256 over a random 32-byte backup secret, bound to the Plex Home admin's id) and an optional passphrase slot (PBKDF2-HMAC-SHA256, 600,000 rounds, random salt; a header asking for more than 10 million rounds is refused). The header holds a SHA-256 of the account id, the date, the app and its platform, and no setting. A newer version is refused; unknown fields are ignored.
3. **The key.** The backup secret is one Keychain item per Plex account, made at the first backup, passphrase or automatic backup and not before, so a new iPhone does not overwrite one that iCloud Keychain is about to bring. It is synchronizable, which needs no entitlement: with iCloud Keychain on it reaches the account's other iPhones. If the Keychain refuses it, a device-only item is kept, the page says so, and automatic backup needs the passphrase. Sign Out and Delete All Local Data leave it, so backups already made stay openable. The recovery passphrase is what carries a backup to an Android phone or past a lost Keychain; a forgotten one cannot be recovered.
4. **Restore.** The file is read and checked (not a backup, damaged, newer, another Plex account, wrong passphrase: one plain sentence each), shown by date, maker and kinds of setting without values, then written all or nothing: every old value is held and any failure puts them back. The screen then asks to close Marquee, since the running models would write the old values back. From an Android backup only the integrations and the subtitle presets apply.
5. **Automatic backup.** One backup file in Files, kept as a security-scoped bookmark. Turning the switch on always saves a new `Marquee Automatic Backup` through the exporter, whose screen has folders and a confirm button (the file picker has no such button, so it read as a dead end); Use an Existing Backup… picks a `.marqueebackup` in place. All of it needs a copy whose bundle identifier is the App ID of its provisioning profile (TestFlight, the App Store, a wildcard profile): iOS gives any other lasting access to nothing outside the app, which is what stopped the folder picker too. `Signing` reads the profile; where the two differ the switch is off with the reason under it, and Back Up Now and Restore, which copy once, still work. 20 s after a setting changes, and once as the app leaves the screen, that file is rewritten in place under file coordination when a keyed fingerprint of the settings differs; the page shows its name and location. Another account's file is never replaced; a file newer than anything this iPhone wrote or restored waits for the person to choose Restore or Replace, and is offered when the file is first chosen.
6. **iCloud.** A free or sideloaded build cannot carry the iCloud key-value or CloudKit entitlements (the feed declares none), so there is no iCloud switch: the iCloud Drive file of automatic backup is the iCloud copy, and the synchronizable key lets another iPhone open it. Opening a `.marqueebackup` from Files goes to the same restore.
7. **Logging.** `backup.*` events carry counts and outcomes only; never values, secrets, names or paths.

## 9. Motion and haptics

Motion tokens come from Lucent (`T:motion`, `L:214-227`); native adapters use these values.

| Use | Token | Value |
|---|---|---|
| Press on poster, card or button | press | scale .97 over 90 ms; commits on release inside, cancels if the finger leaves (`L:72`) |
| Text or glyph swap (Play to Resume, bookmark fill) | label | 120 ms crossfade |
| Focus ring appears | focus | 150 ms |
| Custom overlay arrives (track panel, toast, Skip intro) | layer | 220 ms, travels 16 pt (toast 8 pt) |
| Overlay leaves; chrome fades out | exit | 180 ms |
| Chrome fades in | label | 120 ms |
| Programmatic scroll (A–Z jump, "go to current episode") | scroll | 300 ms at most; a drag follows the finger without easing (`L:222`) |
| Shelf posters first appear | stagger | 30 ms apart, at most 6 |
| Zoom to detail; a card that grows | spring | response 260 ms, critically damped, no overshoot (`T:motion.spring`) |
| Settings opens from the profile button on Home (§7) | system | the system's zoom transition grows the sheet out of the button; the X in the same corner or a swipe down shrinks it back into it; Reduce Motion keeps the plain sheet |
| The TV remote opens from its button on Home (§8.9 remote) | system | as Settings: the zoom transition grows the sheet out of the button; Close or a swipe down shrinks it back; from the Mini Bar or a link it is the plain sheet |
| The player minimises to the bar, and opens from it (§8.6.1) | system | the system's zoom transition grows the player out of the bar's picture and shrinks it back into it; a playback's first minimise slides down like any cover; Reduce Motion keeps the plain cover |
| Tab bar slides away or back (Hide, §7) | tabBar | spring, response 300 ms, critically damped; under Reduce Motion it goes and comes without sliding |
| Photos open from the portrait and close into it (§8.11) | system | the system's zoom transition with the portrait's crop of the photo as its alignment, so the picture grows and shrinks in one piece and a drag can catch it; the photo takes on or loses the portrait's fade over 160 ms; Reduce Motion fades over 120 ms |
| A photo fills the screen, and goes back to the row (§8.11) | spring | as above; black arrives and leaves with it |
| A–Z rail lens follows the finger (§8.2) | follow | interactive spring, response 150 ms, damping .86 |
| Reduce Motion | reduce | 120 ms linear opacity at most; no scale, parallax, zoom or travel; a press shows a wash (focusWash .07 dark, .06 light) in place of the scale (`L:235`) |

Theme change: instant and atomic. Nothing loops at rest; no autoplay; no motion previews (`L:160`). Poster art fades in over 120 ms when it lands and the cell keeps its shape meanwhile (`L:295`).

**Frame rate.** The app limits no frame rate. `CADisableMinimumFrameDurationOnPhone` is set, so on a 120 Hz iPhone animation runs at the display's rate, and the app holds no display link or frame-rate range of its own. iOS paces the picture: AVPlayer's layer for films and Live TV through Plex, and for Live TV read from the tuner a sample-buffer renderer on a clock that follows the stream's timestamps, with an interlaced station shown one picture per field. Two views redraw slower on purpose: Stats for Nerds twice a second, so its text is not composited over the video every frame, and a countdown ring once a second under Reduce Motion. One route rule concerns frame rate: video above 60 fps plays as it is on Direct Play, and is converted by the server where it would have to go out as HLS (`PlaybackRoute`). Smoothness itself is checked on an iPhone (`docs/DEVICE-TEST.md` check 19).

**Haptics.** Stashy's wrapper is reusable: shared generators kept warm, selection ticks rate-limited to one per 12 ms (`S:Services/Haptics.swift:11-55`).

| Moment | Feedback |
|---|---|
| Play or pause | medium impact (`S:Features/Player/PlayerControlsView.swift:70`) |
| Skip, track pick | light impact (`S:Features/Player/PlayerControlsView.swift:195`) |
| Scrub preview frame, A–Z letter, theme tile | selection tick (`S:Features/Player/PlayerControlsView.swift:527,533`) |
| Server confirms a watched, watchlist or settings change | success, only after the confirmation (`L:75`) |
| Failure and rollback | error |

No haptic on loads, countdowns or auto-skips. No interface sounds. [INFERENCE: haptics follow the iPhone's System Haptics setting.]

## 10. Accessibility

- **Text size:** every text uses a Dynamic Type style (§4.3). Test at default, XXL, accessibility 2 (about 200%) and the largest size; labels wrap, nothing clips (`L:115,387`). Text stops growing only where it would break a fixed shape or hide the picture: the hero title (accessibility 3), the PIN keys, the A–Z rail and the stats panel (XXXL).
- **Contrast:** 4.5:1 for text and 3:1 for non-text on composited colours in all 40 themes (§5.3, §5.5). Increase Contrast and Reduce Transparency follow §5.3.
- **Reduce Motion:** §9. **Bold Text:** Manrope steps up one cut (design choice; the HIG sets no step). **Differentiate Without Colour:** every status pairs a glyph with words; selection uses a check, not only a ring colour.
- **Targets:** 48 pt, at least 12 pt apart. A settings row with a text field is one target: a tap on its label brings the keyboard too (`FieldRowStyle`).
- **VoiceOver:** a poster reads "Title, movie, 2019, 42 minutes left". Shelf titles are headings (rotor). Swipe actions have accessible alternatives, and the A–Z rail is adjustable (swipe up or down a letter). The scrubber is adjustable (up and down step by the skip interval) and the magic tap toggles play/pause. The player's escape gesture minimises it to the bar (§8.6.1), whose Close button stops the playback. Toasts are announced politely; Undo stays reachable for at least 5 seconds (`L:278`). Every glyph button has a name that says what it does ("Skip forward 10 seconds", `L:126`). With Tab Bar While Scrolling set to Hide, the tab bar stays shown while VoiceOver runs (§7).
- **Captions:** the system caption style is respected by default; the in-app style is an override (`W26-256`).
- **Keyboard and Switch Control:** the focus ring uses `focus` (9.30:1 or more on canvas in every theme).

## 11. States

Little copy: a title and one short line, one action (`L:380`). Icons are SF Symbols. Skeletons are static fills with fixed geometry (`hoverWash` .04 per `L:288`; raise to `trackOff` if too faint on a device [INFERENCE]), swapped atomically when data lands. A blocking failure stays on screen, not as a toast alone, and keeps the last good content with its age (`L:287,300`).

| State | Look | Words | Action |
|---|---|---|---|
| Loading, first | static poster-shaped fills | after 1 s: "Loading" (`L:282`) | none |
| Loading, slow | the same, plus a stage word | "Still loading" | after a real timeout, Retry |
| Empty library | `film.stack` glyph, title | "No movies yet" and "Add some on the server." | Refresh |
| Empty watchlist | `bookmark` glyph | "Nothing saved" | none |
| Search, no results | magnifier kept, the typed text | "No results for 'x'" | none |
| Offline or server unreachable | last good content stays; a pinned banner row | "Can't reach Living Room. Showing 12 min ago." | Retry |
| Signed out or expired | its own state, not "offline" | "Sign in again" | Sign in |
| Image missing | `photo` glyph on `trackOff` | none | none |
| Playback failed | stays in the player | "Can't play this" and the reason in one line | Retry, Close |
| Undoable change | toast above the tab bar, one at a time | "Marked watched" | Undo (5 s or more) |
| Destructive | confirmation dialog in the system's destructive style, or the danger button | names what is removed | Cancel is the safe choice |

Home opens on its last content. The raw answers of Home's requests (the rows' hubs and libraries, and the Watchlist shelf's first page) are kept in Caches, one snapshot per server and profile, never keyed by token or address, bounded in size and age, and written off the main thread. A launch decodes them with the same code as a live answer while the refresh is already on its way; the answer then replaces the rows in one step, so a title deleted or watched meanwhile leaves and the scroll position stays. A snapshot shows no banner until a refresh fails, when the offline banner reports its age. Sign-out, Delete All Local Data and leaving a profile remove it, and a profile never reads another's.

## 12. Component map and icons

| Lucent (`L:259-300`) | iPhone |
|---|---|
| Home or dashboard | scroll view of shelves; do not fill every slot |
| Rail, bottom nav, tabs | system tab view (3 to 5 items) |
| Settings, rows, drill-in | system inset-grouped list and navigation push |
| Buttons, icon buttons | custom styles: accent pill 48, round 48; glass styles on a few controls only |
| Toggle, slider, segmented, stepper | system controls, tint = accent |
| Choice popup, context menu | system menu and context menu |
| Bottom sheet | system sheet with detents; a custom opaque panel only over video |
| Dialog, alert | system alert or confirmation dialog; the danger button only in a custom confirmation |
| Toast, Undo | custom overlay above the tab bar, one at a time, 5 s or more |
| Search field | system search on a pushed page, ready to type |
| Chip, badge | solid chip, never glass; meaning survives without colour |
| Empty, error, skeleton | system content-unavailable view; static skeleton |
| Picture grid | adaptive poster grid (§8.2) |
| Picture row with a strip | a person's photos (§8.11), UIKit scroll views |
| Full-screen media | the player (§8.6) |
| Mini player | the selected tab's bottom inset, in system Liquid Glass (§8.6.1) |

Icons: SF Symbols only. [INFERENCE: every name needs a check in the SF Symbols app.]

| Meaning | Symbol |
|---|---|
| Tabs and places | `house`, `film`, `tv`, `safari` (Discover), `antenna.radiowaves.left.and.right` (Live TV), `bookmark`, `tray.and.arrow.down` (My Requests), `iphone.and.arrow.forward.inward` (Saved) |
| Finding | `magnifyingglass`, `slider.horizontal.3` (Refine), `sparkles` (Moods) |
| Download, Save to iPhone | `arrow.down.circle` gets a title into the library; `iphone.and.arrow.forward.inward` keeps a copy on the phone |
| Profile, close, expand, more, see all | `person.crop.circle`, `chevron.down`, `chevron.down`, `ellipsis`, `chevron.right` |
| Watched, remove filter | `checkmark.circle`, `xmark` |
| Player | `play.fill`, `pause.fill`, `gobackward.N`, `goforward.N`, `backward.end.fill`, `forward.end.fill`, `captions.bubble`, `airplayvideo`, `pip.enter`, `chevron.down` (Minimise), `arrow.counterclockwise` (Replay in the bar) |
| Generated subtitle | `sparkles` |
| States | `film.stack`, `photo`, `wifi.slash`, `exclamationmark.triangle`, `arrow.clockwise` |

## 13. Verification plan

1. **Theme gallery in CI.** A UI test launched with a theme id screenshots Home, Detail, the player chrome and Settings for each of the 40 themes and uploads the PNGs, so nphil can review without a Mac [INFERENCE: feasible on the macOS runner].
2. **Dark and light, each at** default text, accessibility 2 (about 200%) and the largest size (`I:50`), on a 390 pt screen and a narrower one. Screenshots with `xcrun simctl io booted screenshot` (`I:49`); appearance with `xcrun simctl ui booted appearance dark` (`I:50`); text size and Increase Contrast through `xcrun simctl ui` [INFERENCE: option names to confirm with `xcrun simctl ui --help`]; Reduce Motion and Reduce Transparency by hand in Simulator settings.
3. **Overlap check at 100% and 200% text** on every screen (`L:387`).
4. **Glass slider:** both ends, on a build against the shipping iOS 27, because §5.3 and §6 rely on first-beta reports.
5. **A real iPhone, not the Simulator,** for gestures, haptics, scroll smoothness and Picture in Picture (`I:51`). No "faster" or "smoother" claim without a measured frame result (`/data/home/lgtv/CLAUDE.md`).
6. **Checker in CI:** `python3 -B tools/check_themes.py Resources/themes.json` prints `RESULT: PASS`.
7. Every case checked on the real device is recorded; the rest are listed as untested.

## 14. Sources and [INFERENCE] ledger

**Apple**

- `W26-251` Communicate your brand identity on iOS: https://developer.apple.com/videos/play/wwdc2026/251/
- `W26-250` Principles of great design: https://developer.apple.com/videos/play/wwdc2026/250/
- `W26-292` Design intuitive search experiences: https://developer.apple.com/videos/play/wwdc2026/292/
- `W26-256` Generated subtitles and subtitle styles: https://developer.apple.com/videos/play/wwdc2026/256/
- `W26-269` What's new in SwiftUI: https://developer.apple.com/videos/play/wwdc2026/269/
- `W25-323` Build a SwiftUI app with the new design: https://developer.apple.com/videos/play/wwdc2025/323/
- Adopting Liquid Glass: https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass
- HIG Materials: https://developer.apple.com/design/human-interface-guidelines/materials
- HIG Typography: https://developer.apple.com/design/human-interface-guidelines/typography
- HIG Playing video: https://developer.apple.com/design/human-interface-guidelines/playing-video
- iPhone Duo (Apple developer news, 2026-10-05): https://developer.apple.com/news/?id=kkphp5qo

**Third party, first beta (June 2026):** designfornative.com, "What Designers Need to Know About iOS 27" (https://designfornative.com/what-designers-need-to-know-about-ios-27); 9to5Mac, 2026-06-08 (https://9to5mac.com/2026/06/08/apple-updates-liquid-glass-ui-in-ios-27-with-new-slider-to-customize-how-it-looks).

**[INFERENCE] ledger (re-verify before building)**

1. iOS 27 glass details: the glass slider, lighter dark glass, hard scroll-edge default, ignored opt-out, sidebar in iPhone landscape (§5.3, §6, §7).
2. Reflow target: 375 pt with the largest text stands in for the 320 pt rule; real device widths were not checked.
3. Generated subtitles through the AVPlayer WebVTT path (§8.6).
4. SF Symbol names, including `gobackward.N` for N = 5, 10, 15, 30 and 60 (§8.6, §12).
5. Manrope in the system large title is set through the navigation-bar appearance and scales only if the font is built with `UIFontMetrics`; if it does not, the title falls back to SF. Manrope licence file to confirm when bundling.
6. Poster thumbnails should be requested at display size × scale from the server's photo transcoder; the endpoint is not in `B:`.
7. Haptics honouring the System Haptics setting; zoom-transition behaviour under Reduce Motion.
8. The launch screen is a static colour that follows the iPhone's appearance, not the chosen theme, so a mismatched theme shows one brief flash.
9. The 4-item recents limit and the 1.5 s tap accumulation are TV behaviours carried over (`B:§1`, `B:§4`); the phone may want different values.
10. Open behaviour gaps from `B:§0` that block layout: the phone sign-in flow, the server connection order and the default skip interval.
