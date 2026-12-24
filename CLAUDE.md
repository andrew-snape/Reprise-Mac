# Reprise for Mac - Claude Context

Reprise for Mac is a macOS media client for Plex (video and music) and IPTV, for Apple silicon
Macs (arm64 only, macOS 27+). It is a port of Rivulet, a tvOS app; the tvOS and
iOS apps were removed from this repo, and their shared Plex and Live TV code
lives on in `RivuletCore/`. Views are SwiftUI with small AppKit bridges.

**Renamed from Rivulet in 0.72.** Only the user-facing name changed (display name,
`PRODUCT_NAME`, UI text, repo `andrew-snape/Reprise-Mac`). The bundle ID
`com.gstudios.rivulet.mac`, the Keychain service `com.rivulet.plex`, the Xcode project,
the `Rivulet Mac` scheme and the `RivuletCore` / `RivuletMac` folders keep the old name
on purpose: changing them would lose saved secrets and settings and break updates.
Never create a repo named `Rivulet-Mac` again: GitHub's redirect from it is what
older installs' update feed uses.

The video player is **AetherPlayer**, an adapter around AetherEngine (FFmpeg
demux + HLS-fMP4 remux + AVPlayer, with HDR10+ / HLG / EAC3+JOC Atmos, plus a
software backend for AV1 / VP9 / MPEG-2 / VC-1 / MPEG-4p2). It plays Plex video
on demand and Live TV. Video renders through the engine's own surface
(`AetherPlayer.surface`, the engine's `AetherPlayerSurface`), never an
AVPlayerLayer the app builds. Music does not use it: `MacMusicPlayer` wraps an
`AVQueuePlayer` (see Music below).

## Quick Reference

- **Platform**: macOS 27+ (Golden Gate), Apple silicon only (`EXCLUDED_ARCHS = x86_64`; Xcode's "recommended settings" strip an explicit `ARCHS = arm64`, so not that)
- **Language**: Swift 6 language mode, default actor isolation `MainActor`
- **UI**: SwiftUI (`NavigationSplitView` shell), AppKit where SwiftUI has no answer (key monitor, full screen, pasteboard)
- **AetherEngine**: upstream SwiftPM dependency (`superuser404notfound/AetherEngine`), `upToNextMajorVersion` from 7.76.0, kept current by Dependabot PRs to `Package.resolved` ( which itself requires macOS 15, below our 27 target). There is no fork: engine fixes need an upstream release or a host-side workaround. FFmpeg and libdovi arrive only through it, as embedded dynamic frameworks whose macOS minimum (14) must stay at or below the deployment target. Its LibTrueHD object-audio package is not even fetched: it sits behind a package trait, and Rivulet enables none. DTS:X decodes through FFmpeg's own `dca` decoder, so it needs no package of its own.
- **App icon**: `RivuletMac/Assets.xcassets/AppIcon.appiconset`, rendered from `Branding/logo_square_1024.png` on the macOS icon grid (824 pt squircle on a 1024 canvas).
- **Signing**: manual, with the free Personal Team's "Apple Development" certificate (`CODE_SIGN_IDENTITY = "Apple Development"`, `DEVELOPMENT_TEAM = LE2JMFSWAQ`). The team ID matters: macOS pins a keychain item to a *partition* (the team, or for teamless signatures the build's cdhash), and a self-signed or ad-hoc build gets a cdhash partition that mismatches on every update, so "Always Allow" never survives one. The certificate lasts a year, and its common name (with the person ID) stays the same when renewed. It chains through Apple's WWDR G3 intermediate, which must be in the keychain or `security find-identity -v -p codesigning` shows no valid identity. `KeychainHelper` keeps every secret in one keychain item (`vault`), folding in the older one-item-per-secret layout on first read. Sandboxed with outgoing and incoming network access, nothing else; hardened runtime on (`ENABLE_HARDENED_RUNTIME = YES`), so embedded frameworks must carry the same team signature.
- **Updates**: Sparkle (`upToNextMajorVersion`, updated by Dependabot), checking the latest GitHub release's `appcast.xml` and installing quietly on quit. Sandboxed, so the installer goes through Sparkle's launcher XPC service (`SUEnableInstallerLauncherService` plus the `-spks` / `-spki` mach-lookup entitlements). Sparkle compares `CURRENT_PROJECT_VERSION`: raise it every release. Publish with `scripts/release.sh <version>`; the EdDSA private key lives in the login keychain, and losing it strands installed copies.
- **About panel**: `MacAbout` adds the engine, FFmpeg, dav1d and Sparkle versions, all read at run time (`AetherEngine.version`, `dlsym` of `av_version_info` / `dav1d_version`, Sparkle's bundle). libdovi reports none, so it is left out rather than hard-coded.
- **Repo is public**: keep commit messages short and plain.

## Project Structure

```
RivuletCore/            # Plex and Live TV logic, no views. The ONE Plex client
│                       #   (PlexNetworkManager, PlexAuthManager, PlexUserProfileManager),
│                       #   Models/Plex, WatchProgressPolicy, Streaming/ (quality ladder,
│                       #   version ranking, stall tracker), LiveTV/ (LiveTVDataStore,
│                       #   Plex + IPTV providers, LiveTVSourceConnector), IPTV/ (M3U,
│                       #   XMLTV, Dispatcharr), Security/ (Keychain), CaptionAppearance,
│                       #   Music/ (MusicQueue, LoudnessLevelling, MusicAudioQuality, MusicNameMatch,
│                       #   MusicInfo/: MusicBrainz, Wikipedia and TheAudioDB lookups + cache).
RivuletMac/
├── RivuletMacApp.swift # App, Playback menu, MacAppDelegate (Space / arrows / Esc monitor,
│                       #   quit waits up to 3 s for Plex's stopped reports)
├── MacRootView.swift   # Sidebar shell: Home, Search, libraries, Live TV; VOD overlay
├── Settings/           # MacSettingsView (NavigationSplitView of MacSettingsPane: Plex, Video,
│                       #   Music, Live TV, Sidebar, General), one file per pane, Live TV source forms
├── MacSupport.swift    # MacArtworkCache, channel logo, CaptionStyle.font(ofSize:), MacWindowReader
├── Plex/               # MacPlexSession (+Content, +Account, +Playback): the content
│                       #   store, ported from the iOS app's IOSPlexSession; the views
│                       #   (Home, Library, See All, Search, Detail, sign-in, profiles)
├── Music/              # MacMusicPlayer (AVQueuePlayer), MacMusicCache / MacMusicPrecache
│                       #   (downloaded files, download ahead), MacAudioOutput (device sample
│                       #   rate), MacMusicPlayback (queue, radio,
│                       #   Plex reporting), library / artist / album pages, the bottom
│                       #   bar and Now Playing
├── Radio/              # RadioStore (playlists, single stations, hidden stations, last
│                       #   quality heard), MacRadioPlayback (AVPlayer, song title, quality),
│                       #   MacRadioView (list or grid) and the radio bar
├── LiveTV/             # MacLiveTVView: channel list + inline player; MacMultiview (up to
│                       #   four channels, sound follows the clicked tile)
├── Intelligence/       # App Intents for Siri, Spotlight and Shortcuts: entities (Plex video
│                       #   and music, channels, stations), play and transport intents,
│                       #   MacAppShortcuts (the Siri phrases), MacSpotlightIndex,
│                       #   MacSmartSearch (Foundation Models request → Plex filter)
└── Player/             # AetherPlayer (the only file naming engine types),
                        #   MacPlexPlayback (Plex reporting, markers, Up Next, quality),
                        #   MacPlayerPanes (Info, Chapters, Details, the Up Next card),
                        #   MacVideoBar (a minimized title in the bottom bar),
                        #   MacPlaybackController + MacVODPlayerView, MacLivePlayback,
                        #   MacPlayerView (live chrome), MacCaptionOverlay
```

`RivuletCore/` and `RivuletMac/` are `PBXFileSystemSynchronizedRootGroup`s: a
file joins the target by where it sits on disk and never needs a project edit.

**RivuletCore carries no `#if os(...)`** (lint-enforced). Where it needs a value
from the app, the app injects it at launch, before touching the stores:
`PlexAPI.platform` / `.deviceName`, `PlexAuthManager.onAuthenticated` /
`.onSignedOut` (set by `MacPlexSession.init`), `PlexUserProfileManager.onProfileChanged`
/ `.onInitialProfileSelected` (`installProfileHooks()`), and
`LiveTVDataStore.foregroundNotification` (AppKit's did-become-active).
`CaptionStyle` holds `CGColor`s and a font descriptor; the app builds the font.

**Reprise Terminal** (`andrew-snape/Reprise-Terminal`, locally `~/Developer/Reprise-Terminal`)
vendors an unedited copy of `RivuletCore/` and builds it with the same Swift settings.
Changes here reach it by rsync, so keep RivuletCore free of AppKit/SwiftUI and keep it
compiling as a plain SwiftPM target.

## Rules that look wrong until you know them

- **AetherPlayer is the only file allowed to name an AetherEngine type.** Map
  engine values to app types there and publish those. The engine's
  `SubtitleCue` cannot even be named in that file (module and class share a
  name), which is why cues are mapped inline.
- **The sandbox allows incoming connections.** AetherEngine hands AVPlayer
  its remuxed video through a local HTTP server (`HLSLocalServer`). Without
  `com.apple.security.network.server` that socket cannot listen, and Plex
  direct play and raw MPEG-TS never start. The engine's own demo app is not
  sandboxed, so its docs never mention this.
- **`macPlexActionHost` wraps the `NavigationSplitView`, not the detail
  `NavigationStack`.** The split view hosts the stack's pushed pages, and they
  miss environment values set inside its detail column: with the host on the
  stack, every button on a detail page (Play, episodes, watchlist, the item
  menu) read the default no-op `plexActions`.
- **Playback trusts the same certificates as the Plex API session.**
  `EngineTLS.serverTrustEvaluator` answers with
  `PlexCertificateDelegate.trustsUnverifiedCertificate` (IPv4 literal,
  `*.plex.direct`, port 32400). Never send a Plex server request through
  `URLSession.shared`: it fails on servers behind a raw-IP or private certificate.
- **Picture in Picture (Plex titles only)**: `MacPlaybackController` builds the
  `AVPictureInPictureController` from `AetherPlayer.pictureInPictureSource` (the engine's
  player layer, or its software display layer). While it is up, `MacVODPlayerView` stays
  mounted at zero opacity so the engine's surface lives; test `isPresented`, not
  `session != nil`, for anything about the window. The floating window's close button
  ends the title; starting music, a channel or a station does too.
- **Minimized player (Plex titles)**: `MacPlaybackController.minimize()` / `expand()` (top bar
  chevron, ⌃⌘M) moves the title into `MacVideoBar`, which takes the bottom bar's place and
  holds the engine's surface while `MacVODPlayerView` stays mounted without it. Like Picture in
  Picture, `isPresented` is false meanwhile, so the window browses and only Space is the title's.
  Starting music, a channel or a station ends the title, as ever.
- **Local connections prefer TLS**: `PlexAuthManager.prefersSecureLocalConnections` is set
  at launch, ranking a local plex.direct address above plain HTTP and moving a saved
  `http://` address onto one. A server with no working TLS address still uses HTTP.
- **Routing (VOD)**: `MacPlexSession.stream` picks Original (direct play through
  Aether) or a capped Plex transcode from the Home or Away quality setting and,
  for Auto, a throughput probe. One route switch per item: a direct-play file that
  fails (at start or mid-play) or that the server refuses away from home (the
  direct-play decision's `generalDecisionCode` ≠ 1000; a LAN refusal is ignored) plays
  as a transcode at `QualityDecision.fallbackStep` (Original takes the top step), with a
  notice; a quality transcode that fails plays the file instead. A version whose file
  is gone (`checkFiles=1`, `PlexMedia.isMissing`) is never picked while another exists,
  and no fallback is tried for it. Auto steps down after repeated stalls (`StallTracker`).
  A relay connection is always a capped transcode.
- **Direct play opens on Plex's selected audio** (`audioSourceStreamIndex`, the stream's
  container `index`): switching after the engine lists its tracks rebuilds the session
  and serves Dolby Vision as its HDR10 base.
- **A direct-play URL names its play session** (`X-Plex-Session-Identifier`), or Plex ends the
  stream as paused too long after about five minutes. The ID stays the same while a file is the last
  one played (`MacPlexSession.directPlaySessionID(for:)`): the engine reuses the segments kept after
  a stop only for the exact same URL.
- **Stuck playback** (`StuckPlaybackWatch`, ticked by `MacPlexPlayback`) is judged on the clock against
  `AetherPlayer.userIntendsToPlay`. Pauses made in the Picture in Picture window or on an AirPlay
  receiver bypass `pause()`, so `adoptOutsideTransport()` records them; without it they would resume.
- **Server probes carry no token**: `/identity` must answer with the server's machineIdentifier first.
- **Live TV**: HLS goes to AVPlayer natively; raw MPEG-TS through the engine's
  demux. A Plex `/livetv/sessions/` grant loads with `forceEngineDemux`, since
  AVPlayer cannot decode broadcast mp2 or teletext. `MacLivePlayback` waits
  250 ms before tuning, so arrowing through the list tunes only where it stops.
- **The window's search field** searches Plex everywhere but Live TV and
  Radio, where it filters that page: channels by name, number and anything in
  the guide from now on; stations by name and group. Radio shows the song a
  station sends (ICY StreamTitle, or ID3 in HLS) in its bar and Now Playing,
  or, for a Triton (StreamTheWorld) station, Triton's public now-playing feed
  (`RadioTritonNowPlaying`, mount read off the address after redirects): its HLS
  carries the song only in packed-AAC ID3, which AVPlayer drops. The feed's song
  is matched to the play head with `AVPlayerItem.currentDate()`,
  and its quality: the bitrate from the server's `icy-br` / `ice-audio-info`
  headers (a header-only request, cancelled before the sound), else the player's,
  and the codec from the decoded track. Each station's last quality is saved, so
  the lists show it before it plays again.
- **AU teletext captions** are on page 801 without being flagged; the
  `liveTeletextPage` setting overrides (0 is auto).
- **Now Playing and the mini player**: a station's Now Playing shows the song
  (ICY "Artist - Title" split at the first " - " into `RadioSong`), the artist, the
  station as the album, and a cover found through the iTunes Search API
  (`RadioCoverLookup`: a hit must name both artist and title, so a wrong cover is
  rarer than a missing one; the song text goes to Apple, as Settings > Music says). The station's logo, or
  a Live TV channel's, stands in on a square (`NSImage.centredOnSquare`). The system
  widget's `--:--` for a live stream and its title cropping are not ours to change.
  `MacMiniPlayerView` is the card in the optional menu bar extra (`menuBarPlayer`).
  With it on, closing the main window leaves music and radio playing (a Plex title,
  channel or Multiview stops, since they need the window) and the app stays;
  `hideDockIcon` then makes it an accessory app while the window is closed
  (`MacMiniPlayer.applyDockPolicy`). With it off, closing the window quits.
- **One stream at a time**, Multiview aside: starting a Plex title stops Live TV
  and every Multiview tile and internet radio, and pauses music (so do tuning a
  channel and starting a station; starting music stops Live TV and radio), and leaving the Live TV page stops its channel (and the tiles), unless the picture is popped out into
  its floating window (`MacLivePlayback.isPoppedOut`). The engine's surface can
  be on screen in one place only, so the page shows a stand-in meanwhile;
  closing the window off the Live TV page stops the channel.

### Siri, Spotlight and Shortcuts

- **Intents start playback through the views' own paths**: `MacPlaybackController.play(item:)`,
  `MacLivePlayback.play`, `MacRadioPlayback.play` (which stops Live TV and a Plex title
  itself), `MacMusicPlayback.perform`, and the media keys' `remotePlay` / `remotePause` / ….
  Never a second way to start a stream.
- Video and channels need the window: their intents call `MacAppDelegate.showMainWindow()`
  (reopening it through `openMainWindow` if closed), and a channel then
  `MacAppDelegate.navigate(.liveTV)`, since it plays only on that page.
- **Entity images travel as PNG data, never a URL**: Plex image URLs carry the server
  token, and Spotlight and Shortcuts keep what they are given. A station's identifier
  is a hash of its stream address for the same reason.
- Every Siri phrase names Reprise (`\(.applicationName)`), and no two share a pattern.
- **Spotlight holds Continue Watching and favourite channels only** (`MacSpotlightIndex`),
  replaced whenever either list changes. Continue Watching empties on sign-out and on a
  server or profile switch, so the index follows and one profile's titles never show for
  another. Choosing an item plays it (`OpenVideoIntent`, `OpenChannelIntent`).
- Intents and the Spotlight open intents keep the default MainActor isolation: `@Parameter`
  storage is mutable and non-Sendable, which a `nonisolated` struct cannot hold. The entity
  and query structs, all `let`s, are `nonisolated`.

### Smart search

- `MacSmartSearch` runs on the Search page beside the keyword search, never instead of it:
  only when `SystemLanguageModel.default` is available (it follows the system Apple
  Intelligence switch; there is no Rivulet setting) and the query has three words or more.
- The model only reads the request into `MediaRequest` (kind, genres, length, years,
  unwatched, order, title words). Plex finds the titles through
  `/library/sections/{key}/all` filters. Genres come from each library's
  `/library/sections/{key}/genre` (IDs differ per library), and any genre the model
  invents is dropped. The row is headed with how the request was read.
- A fresh `LanguageModelSession` per query: the context window is small.

### Music

- Music libraries (`type == "artist"`) are in `plex.libraries` for the sidebar
  but add no Home rows: anything reading `libraries` for video filters
  `isVideoLibrary`.
- **Laid out as Apple Music**: each music library is its own sidebar section (Home, then
  `MacMusicKind.sidebarPages`: Artists, Albums, Songs, Favourites, Downloaded, History, as
  `MacSection.musicPage`), then Playlists (All Playlists and each by name, `MacSection.playlist`).
  Home (`.library`) holds only the shelves; Compilations is a switch on the Albums page. Hiding
  the library in Settings > Sidebar hides its section.
- **The bottom bar floats** (`macFloatingBar`): a glass capsule overlaid on the detail column, so
  it covers pushed pages and never the sidebar. Scroll views keep clear of it through
  `.contentMargins(.bottom, …, for: .scrollContent)` on the split view (environment set on the
  stack misses pushed pages); Live TV, whose picture is no scroll view, is padded instead.
- `MacMusicPlayer` plays through `AVQueuePlayer`, with the next track already
  queued for gapless albums. It trusts Plex certificates through an
  `AVAssetResourceLoaderDelegate` (`MacMusicTrust`) answering with
  `PlexCertificateDelegate.trustsUnverifiedCertificate`. Files AVFoundation
  cannot open (Opus, Vorbis, WMA, DSD) and relay connections get an AAC 320
  transcode (`buildMusicTranscodeURL`); a direct file that fails retries once as one.
- Plex hears about tracks through the same timeline and scrobble calls as video.
  One `X-Plex-Session-Identifier` (`MacPlexSession.musicSessionID`, "unique per client
  playback session" in Plex's API docs) covers every track, the queued next one and the
  downloads, on each file URL and report, until music stops; only then is "stopped" sent and
  a new id made. Between tracks the next "playing" takes over. A new id per track ends the
  session whose file is still being read, and so does a "stopped" mid-queue ("Session ...
  terminated" / "Denying access to direct play of part ... due to terminated session"): the
  read drops (-1005 or 503) and AVPlayer waits 29 s to retry.
- Loudness levelling uses Plex's `gain` / `albumGain` / `peak` on the audio
  stream (only in full metadata, so each track's source fetches it). Album gain
  for an album in order, track gain otherwise; the player can only turn down.
  Plex's reference is about -18 LUFS; `LoudnessLevelling.preampDB` (+4) moves the target to -14.
- **Music pages read Plex first**, from `MacPlexSession.musicDetail` (`includeGuids`,
  `includeReviews`): summary, Genre / Style / Mood / Country, critic `rating` (0-10) and
  `userRating`, `Review`, `Similar`, and the artist and album hubs from `/related`.
  Track popularity is `ratingCount`, drawn log-scaled against the list's top track.
  The hero tint is the cover's dominant colour (`MacArtworkTint`), from a 120 px
  thumb, held in memory by `ratingKey|path`, never by URL (URLs carry the token).
- **Online details are opt-in** (`musicOnlineInfo`, default off). With it on, every artist and
  album is looked up (the cache keeps it cheap): it fills what Plex lacks (bio, artist photo,
  cover, genres) and always adds the "Elsewhere" links menu, MusicBrainz's url-rels kept as
  `MusicLink` (https only, max 8). Plex values are never overwritten. Only
  names or MusicBrainz IDs leave the Mac. The MBID comes from Plex's `mbid://` Guid, else
  one exact MusicBrainz name match (score 90+) or nothing. MusicBrainz is held to one
  request per 1.1 s with Rivulet's User-Agent. Hits cache 30 days and misses 7, in
  Caches/MusicInfo; transient failures are not cached; turning the setting off clears
  it. Wikipedia text always shows its "From Wikipedia" link (CC BY-SA). TheAudioDB uses
  its public free key `123`; if it stops answering the lookup just misses.
- **Downloaded music** is kept in Caches/MusicFiles, named `ratingKey-partID-size.ext`
  (never a URL or token), least-recently-used first by modification date, capped by
  `musicCacheLimitMB` (Off to 100 GB). Off keeps only the playing and upcoming files.
  Transcodes are never kept. A cached file plays as `file://` (no Plex trust delegate),
  even on relay, and a failing one is evicted and retried from the server. Cleared on
  sign-out.
- **Download Ahead** (`musicPrecacheCount`) fetches the next N tracks (then the playing
  one, Home only) one at a time, through its own `URLSession` with
  `PlexCertificateDelegate` and no `URLCache`, only while the player is playing or
  paused. Upcoming files carry `download=1`, which Plex serves behind playback; the playing
  track's own file does not. While the playing track is starting or stalled only its own file downloads, and
  once it lands `playCurrentFromFile` reloads the track from the file at the same place
  (AVPlayer's own stream of a big lossless file can sit waiting for half a minute). Nothing downloads on an away path or relay. Log `URLError`
  codes only: their user info carries the token-bearing URL.
- **Output sample rate** (`musicOutputSampleRate`: Don't Change, Match Each Track, or a
  fixed rate) sets the default output device's nominal rate through CoreAudio. Only
  built-in, USB, FireWire, Thunderbolt, PCI, HDMI and DisplayPort outputs are touched
  (Bluetooth can drop to its call mode); transcodes never change it. Originals are
  restored on stop and quit (not after a crash) and when the default output changes.
  With a rate set, the stream's physical format is also raised to the deepest linear PCM
  depth at that rate (24-bit and up, never lowered) and put back with the rate. Now Playing
  shows the chain, "ALAC · 24-bit · 96 kHz → 96 kHz · 24-bit" (`MacAudioOutput.describe`).
  Tracks at different rates have a short gap. Unverified on hardware: whether the
  sandbox allows the call (no entitlement is added).
- **Listening history and ratings**: `viewCount` and `lastViewedAt` are the profile's own
  plays (`MacMusicHistory.line`); `ratingCount` is every Plex listener's and draws the
  popularity bar. Stars are set through `/:/rate` and held for the session in
  `MacMusicRatings`, since open lists are not refetched. Favourite and Dislike (bar, Now Playing,
  item menus) are ratings too, as Plexamp's love and thumbs down: five stars and one star, a second
  click clears. Any rating above three stars shows as a favourite, one star or less as a dislike.
- **Release types**: an artist's albums are grouped by `MusicReleaseGroup`, read from Plex's
  `Format` / `Subformat` tags. Album lists usually omit the tags, so
  `MacPlexSession.releaseGroups` fetches each untagged album's own metadata (six at a time,
  at most sixty, remembered for the session).
- **Recently Played is local**: `MacMusicRecents` keeps what was chosen to play here (the
  artist, album, playlist or song, not each track that followed), at most 40, in
  Application Support/MusicRecents.json with the same server and profile owner as the
  queue. Recorded in `MacMusicPlayback.perform` (play, shuffle, radio), a track tile, and
  `MacMusicTrackList` (its `container`, else the row's song). While it has anything, the
  library page drops Plex's own recently played hub. Plays from other apps are not in it.
  Cleared on sign-out.
- **The queue survives a quit**: `MacMusicQueueStore` keeps the current track and Up Next
  (not history, at most 500) in Application Support/MusicQueue.json, with the server name
  and profile id it belongs to; the position is `musicQueuePosition`. It comes back paused
  and fetches nothing until Play (`resumeTime`). Stop forgets it; quitting and a locked
  profile keep it.
- **Crossfade** (`musicCrossfadeSeconds`, default off): `MacMusicPlayer` holds the next track
  on a second `AVQueuePlayer` and swaps the two near the end of the playing one. Never
  between consecutive tracks of one album, tracks shorter than three fades, or while the
  output sample rate follows the music. With it off the second player is never made and
  the gapless path is unchanged. Downloaded songs are analysed by Music Understanding
  (`MacMusicCues`, loudness and rhythm, utility priority, held for the session by file name):
  the fade ends where the outgoing song's sound ends (trailing silence dropped), starts on
  the nearest bar line, and the next song comes in at its first sound. Without cues
  (a stream, a transcode, analysis not done) the fade runs on the file's length as before.
- **Plex extras** (`PlexNetworkManager+MusicExtras`, `MacPlexSession+MusicExtras`), each held for
  the session in `MacMusicExtrasCache` by rating key, cleared on sign-out:
  - Lyrics: the lyric stream (`streamType` 4) in a track's full metadata, fetched from its `key`,
    parsed by `MusicLyrics` (LRC or plain). Now Playing's side pane offers Up Next / Lyrics only
    when the track has some; timed lines follow the song and click to seek.
  - Waveform: `/library/streams/{id}/levels?subsample=110` (dB every 100 ms) drawn as the seek
    bar in Now Playing (white) and the bottom bar (accent), sharing one cache entry, scaled to
    the song's own range (10th percentile to peak, min 6 dB, curved); the plain slider until then.
  - UltraBlur: `/services/ultrablur/colors?url=<library path>` gives four corner colours, drawn
    as a `MeshGradient` behind Now Playing (note Plex's order: TL, TR, BR, BL). Cached by art
    path, not rating key, so an album's songs share one request. Plex sends them already dark.
  - History: `/status/sessions/history/all` for the library, newest first, as the library's
    History tab. `accountID` is 1 for the server owner, the Home member's plex.tv ID otherwise,
    and left out on a server the account does not own (Plex limits it to the caller anyway).
  - Sonic path: `/library/sections/{id}/computePath` from the playing track to a chosen one
    replaces Up Next ("Sonic Path to Here" in a track's menu); empty means not analysed.
  - Play queue: the queue (current + Up Next, max 100) is mirrored 2 s after it settles into a
    server play queue (`POST /playQueues`, `server://<machine>/com.plexapp.plugins.library/...`),
    and every timeline carries `containerKey` and `playQueueItemID`. The local queue stays the
    one that plays; the server copy is rebuilt, never edited, and dropped when music stops.
- **Browse lists Plex does not send** (`MacPlexSession+MusicBrowse`). `/hubs/sections` has no
  Mixes for You or On This Day, with or without `includeStations` (measured on PMS 1.43); Plexamp
  builds both itself, and so do we:
  - Mixes: seeds are the artists played lately (local recents, then Plex's recently played row)
    and most (`type=8&sort=viewCount:desc`), at most six, never Various Artists. Each adds
    `/library/metadata/{id}/similar` (library artists). Playing takes popular tracks of the
    artist and five similar ones (`startMix`), then radio. Plex's own artist station
    (`.../station/{uuid}`) needs a server play queue, so it is not used.
  - On This Day: albums whose `originallyAvailableAt` is today's month and day in any year since
    1950, as `push=1&…&pop=1` groups joined by `or=1`, 25 years a request.
  - Favourites: songs (paged, toolbar sort), albums and artists rated above three stars, the
    same rule as `PlexUserRating.isFavorite`, through `PlexUserRating.favoriteFilter`
    (`userRating>>=6`), so Plexamp's loved items are among them. A rating lowered this session
    drops the item at once (`MacMusicRatings.isFavourite`); a new one shows on the next load.
  - Compilations: albums by Various Artists OR `subformat=Compilation`. `compilation=1` is ignored
    by Plex (it returns every album).
  - Downloaded: `MacMusicCache.keptTracks()` reads rating key and part from the file names, then
    `/library/metadata/k1,k2,…`; a file whose part id or library does not match is left out.
- **Colour**: `MacMusicWash` is the one source of cover colour (UltraBlur, else the single tint):
  the bar, the top of the library page (what is playing) and the artist and album heroes.
- Radio refills Up Next below 5 tracks: sonically similar (`/nearest`) when the
  server has analysed the library, else random tracks from it.
- Now Playing and the media keys: Plex title first, then music when it is
  playing or no channel is on (`MacAppDelegate.musicInFront`), then Live TV.
  `MacPlaybackController` owns all of it, through the Now Playing framework (macOS 27), not
  `MPNowPlayingInfoCenter` / `MPRemoteCommandCenter`: one `MacNowPlayingModel`
  (`content`, `playbackSnapshot`, `commands`, all stored and set from the controller's
  observations, never a getter reading the clock) and a `MediaSession` that exists only while
  something is loaded, made the app's primary on each new item and on activation
  (`requestToBecomeSystemPrimary` is unavailable on macOS). Radio with a song is
  `MusicContent` with `.live` duration (`RadioContent` has no song fields). Artwork ids never
  hold a URL. Command closures are explicitly `@MainActor`.

### Rows

`MacShelfRow` hands each tile its width: tiles grow from `base` (up to `MacTile.growth`)
so a row ends `MacTile.peek` of the way through a tile, unless everything already fits.
A tile must draw at the width it is given. Rows snap to tiles (`viewAligned`) and page by
the number of whole tiles showing, from arrows shown on hover. Artwork URLs round up to
120 px steps, so resizing the window refetches little.

### Watch state

`WatchProgressPolicy` is the **only** definition of "has a resume point" and
"how far in" (2% floor, 90% ceiling). A resume point outranks the watched flag:
`PlexMetadata.isWatched` reports false while a rewatch is in progress. Drawing a
partial progress bar is a different rule (`0 < fraction < 1`) at the render
sites. After a watched-state change, `MacPlexSession.watchStateDidChange()`
bumps `watchStateRevision` so open pages reload.

### Settings keys

A settings control is wired to nothing by existing. When you add or touch one,
grep its key: a single hit means it is dead. Keys read today:
`homeStreamingQuality`, `awayStreamingQuality`, `autoSkipIntro`,
`autoSkipRecap`, `autoSkipCredits`, `autoSkipAds`, `useIntroDB`,
`liveTeletextPage`, `macLibrarySort.<key>`, `macChannelFilter`,
`musicLoudnessLevelling`, `menuBarPlayer`, `hideDockIcon`, `autoPlayNextEpisode`, `skipBackSeconds`,
`skipForwardSeconds`, `radioLayout`, `radioSort`, `musicOnlineInfo`, `sidebarOrder`,
`sidebarHidden`, `settingsPane` (the selected Settings pane), `macChannelSort`,
`macLiveTVLayout`, `macLiveTVShowsList`, `musicOutputSampleRate`, `musicCacheLimitMB`,
`musicPrecacheCount`, `musicCrossfadeSeconds`, `musicAirPlayFromPlayer`, `stereoWithSubwoofer`, `binauralHeadphones`, `musicQueuePosition` (not a control: where the
saved queue resumes). Some are reached through a constant
(`StereoWithSubwoofer.key`, `BinauralHeadphones.key`, `MusicInfoStore.enabledKey`, `MacSettingsPane.storageKey`, `MacMusicCache.limitKey`, `MacMusicPlayback.crossfadeKey`, `MacAirPlayRoute.fromPlayerKey`, `MacMusicQueueStore.positionKey`), so grep both. Sparkle keeps
its own (Settings > General).

Settings is a sidebar of panes (`MacSettingsPane`, iPad-style icon tiles in system
colours). A new setting goes in the pane for its subject as a one-line row, with any
explanation in the section footer. No new pane for one or two controls, and no search.

### AirPlay

`MacAirPlayButton` wraps `AVRoutePickerView`. Video hands it
`AetherPlayer.airPlayPlayer`, which is set only while AVPlayer reads the
stream straight from its server (a Plex transcode, a native HLS channel): the
engine puts its local relay on the LAN for a receiver on iOS only, so on the
Mac a direct-play file or an engine-demuxed channel would hand an Apple TV a
127.0.0.1 address. With no player the button picks the Mac's sound output.

Music and radio pass no player by default (bound to an audio player, the system button
never stops pulsing). The system button then pulses anyway while the output is AirPlay, so
it is drawn clear, still taking the clicks, under Apple's `airplay.audio` symbol: accent
while the default output's transport is AirPlay, dimmed while `AVRouteDetector` sees no
other route (detection runs only while a button shows). `musicAirPlayFromPlayer` (Settings >
Music, on trial) binds the button to the music or radio player instead: only Reprise goes to
the speaker, with AirPlay 2's enhanced buffering (Apple's "Supporting AirPlay in your app"),
the system button shows as is, and crossfade is off, since it swaps players.

## Plex Metadata Hierarchy

Show (`grandparentRatingKey`) → Season (`parentRatingKey`) → Episode
(`ratingKey`). Episodes have `index` (episode number) and `parentIndex`
(season). Hub items may lack parent metadata; fetch full metadata when needed.

## Plex Discover API

Three hosts: `discover.provider.plex.tv` (watchlist CRUD),
`metadata.provider.plex.tv` (matches), `metadata-static.plex.tv` (images). Use
the account `authToken`, not `selectedServerToken`; pass `includeGuids=1`;
`X-Plex-Container-Size` is rejected on the watchlist endpoint; resolve an
external GUID to a discover `ratingKey` before PUT actions.

## Plex server API gotchas

- **`X-Plex-Container-Size` is ignored unless `X-Plex-Container-Start` is sent
  with it** (measured on PMS 1.43.4). A limit that only sets the size does
  nothing.
- **Neither `updatedAt` nor `scannedAt` on `/library/sections` detects new
  content.** The working signal is the newest item on `/library/recentlyAdded`.

- **Library filter operators**: `>>=` is "greater than" and `<<=` "less than"
  (`year>>=1989`, `duration<<=5400001`, in ms). Send them pre-encoded (`%3E%3E=`,
  `%3C%3C=`) in a hub key: `hubItemsURL` parses the key with `URLComponents`.

## Plex Live TV

| Tuner Type | URL Source | Notes |
|------------|-----------|-------|
| HDHomeRun | `PlexLiveTVChannel.streamURL` | Direct stream |
| DVB / cloud-EPG | Tune → decision handshake in `PlexLiveTVProvider.resolveStreamURL` | See below |

1. **Tune**: `POST /livetv/dvrs/{dvr}/channels/{id}/tune`. Parse the first
   `/livetv/sessions/` key as the session path. HTTP 200 with
   `MediaContainer.status: -1` is a failed tune.
2. **Decision**: `GET /video/:/transcode/universal/decision` with the shared
   param set. `mdeDecisionCode == 1000` → play the returned Part key verbatim
   (load with `forceEngineDemux: true`); otherwise `start.m3u8` with the
   identical params.
3. **Keepalive**: PMS releases the tuner on a 300 s timer.
   `PlexLiveTimelineKeepalive` pings every 10 s (first ping delayed 3 s) and
   sends `state=stopped` on teardown.

`X-Plex-Client-Profile-Extra`: clauses joined by raw `+`, comma lists
pre-encoded `%2C`, whole value percent-encoded once. Do not "fix" it.

## Build & Run

```bash
xcodebuild -scheme "Rivulet Mac" -destination 'platform=macOS,arch=arm64' build
```

Or open `Rivulet.xcodeproj`, pick the **Rivulet Mac** scheme and Run.

CI: `swiftlint.yml` runs the one custom lint rule on Linux. There is no CI
compile (GitHub's runners lag the Xcode the project needs), so build locally in
Xcode. There are no unit tests yet (the tvOS suite went with the tvOS app).

There is no crash or analytics reporting. Never log stream URLs: IPTV paths embed credentials and Plex URLs carry
tokens; use `SensitiveDataRedactor.safeURLString`.

## Design Philosophy

- **Simplicity first**: remove rather than add. The interface should feel calm.
- **Mac-native**: sidebar, menus, keyboard shortcuts, Settings window, full screen.
- No "just in case" features, no redundant icons or labels, no aggressive animation.
