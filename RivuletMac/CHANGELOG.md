# Changelog

## Unreleased

## 0.85

- Films played directly no longer stall about five minutes in, when Plex took the stream for one paused too long.
- Your Plex sign-in is sent only to your own server: Reprise now checks which server answers at an address first.
- A picture that stops for 20 seconds is nudged, and if that doesn't help, played another way from the same spot.
- Titles open, and start, while the server's sleeping drive wakes up.
- Auto quality measures fast connections properly, so it no longer picks a lower quality than they can carry.
- A TV guide that is cut short, or has a damaged entry, keeps everything before the fault.
- Switching profile keeps your working sign-in when the server refuses the new one.
- Collections load from older Plex servers.

## 0.84

- Playback engine 7.83.1: jumping back to a part of a video that was already loaded no longer freezes later on, plus fixes for frame pacing at 60 fps and sound running ahead of the picture.
- Sparkle 2.11 for app updates.

## 0.83

- The pointer hides with the player controls while a video plays, and comes back when you move the mouse.
- Stereo with Subwoofer leaves stereo videos alone, so their sound plays as it is instead of being converted.
- Plex Live TV channels play when your Plex account has subtitles turned on.
- When a video can't play directly, the server sends it again instead of refusing.
- Your Plex sign-in is no longer sent along when a server redirects to another address.
- Playback engine 7.81: AirPlay from the Mac reaches the receiver, faster upscaling and deinterlacing, seeks no longer leave the sound behind the picture, and Atmos tracks that played silent fall back to 5.1.

## 0.81

- Music is laid out like Apple Music: each music library has its own sidebar section with Home, Artists, Albums, Songs, Favourites, Downloaded and History, and your playlists are listed by name beneath.
- The player bar floats over the page as a glass capsule.
- Music: Favourite and Dislike buttons in the bar, Now Playing and every right-click menu. They set five stars and one star, as Plexamp's love and thumbs down do.
- The player's Details pane has a Colour section: primaries, transfer, matrix, levels, chroma and pixel format, and the Dolby Vision profile and level. The Video section says how a picture is deinterlaced.
- Playback engine 7.73: Dolby Digital plays at full level on the software path, film on NTSC DVDs plays as film (no more judder), better deinterlacing, faster VC-1, and live channels that are still starting no longer flood the server.

## 0.80

- Videos start on the audio track Plex has chosen for you (your language, or a pick made in any Plex app), so Dolby Vision titles no longer drop to HDR10 at the start.
- A file that fails partway through now carries on as a server stream from where it stopped. Away from home, when the server won't send the file itself, Reprise plays its converted stream and says so.
- If a video's file is gone from the server, Reprise says so, and skips that version when another exists.
- Settings > Video: Stereo with Subwoofer, for 2.1 speakers on a stereo connection.
- Show pages include the selected season's extras.
- Reprise reaches your server on your home network when plex.tv is down, and finds servers that also act as players.
- Faster reopening of a title you just left, and longer read-ahead on direct play.
## 0.79

- Music: Favourites, the songs, albums and artists you've rated four stars or more, here, in Plexamp or anywhere else in Plex.
- Search now finds artists, albums, songs and playlists as well as movies and shows.

## 0.78

- Music: a new bottom bar, all in one row: the cover edge to edge, title, artist and album (click to go to them), the waveform to seek, your stars and a wider volume, tinted by the cover. The radio bar matches it.
- Music: Mixes for You, built from the artists you play most and lately with the artists like them in your library, then radio from there.
- Music: On This Day, the albums released on today's date in years gone by.
- Music: Compilations, Tracks and Downloaded lists beside Artists, Albums and Playlists. Downloaded shows the songs already kept on this Mac.
- Music: the library page, the artist and album pages and the bar take on Plex's colours for the cover, not just one tint.

## 0.77

- Fixed a crash that could happen soon after waking the Mac, when Siri or Shortcuts asked Reprise for its actions before the network was back.

## 0.76

- Music: Crossfade now listens to the songs it has downloaded, fading on a bar line, skipping silence at the end of one song and the start of the next.
- Now Playing, the media keys and headphone buttons use macOS's new Now Playing system, with proper details for episodes, movies, songs and radio stations.

## 0.75

- Music and radio: the AirPlay button no longer pulses while you're playing to a speaker; it turns blue, and dims when there's nothing to AirPlay to.
- Music: a new trial setting, AirPlay From Reprise Only (Settings > Music), sends just Reprise to the speaker instead of all your Mac's sound.

## 0.74

- Movies and TV: minimize the player into the bar at the bottom of the window and keep browsing while it plays. Click the picture to bring it back.

## 0.73

- No changes to the app; the project page now has screenshots.

## 0.72

- Rivulet is now Reprise, with a new icon. Your settings, sign-ins and updates carry over. After updating, the app file may still be called Rivulet.app; quit it and rename it in Finder if you like.

## 0.69

- Music: the waveform shows each song's quiet and loud parts instead of a solid block.

## 0.68

- Music: lyrics in Now Playing, following the song when Plex has them timed; click a line to jump to it.
- Music: Now Playing's seek bar shows the shape of the song.
- Music: Now Playing's background uses Plex's own colours from the cover.
- Music: a History tab lists every song you've played from the library, by day.
- Music: Sonic Path to Here, in a song's menu, fills Up Next with songs that drift from what's playing to that one.
- Music: Plex and its other apps see what's queued here.

## 0.67

- Music: tracks no longer stop for half a minute when the next one starts loading or downloading (0.66 fixed this only in part).
- Music: Download Ahead gives way to whatever is playing.

## 0.66

- Music: a large lossless track no longer starts, stops for half a minute, then carries on.

## 0.65

- Rows fit the window: tiles grow to fill the width and the last one is cut off on purpose, so it is clear there is more.
- Rows settle on a tile when you scroll, and arrows under the pointer move a row a screenful at a time.
- Music: Recently Played shows what you chose to play (the album, artist, playlist or song), newest first.

## 0.64

- Picture in Picture for Plex titles: the button beside Full Screen, or ⌃⌘P. Browse the app while the picture floats.
- On your home network, Rivulet now prefers your server's secure address over plain HTTP.
- Newer playback engine (AetherEngine 7.67.1).
- Music: your queue comes back after you quit, paused where you left it.
- Music: rate artists, albums and songs by clicking the stars, or from the right-click menu.
- Music: an artist's page groups releases into Albums, Singles & EPs, Live, Compilations and more, and lists Your Most Played.
- Music: play counts and when you last played something show on artist and album pages and in Now Playing. Sort a library by Last Played or Most Played.
- Music: optional crossfade between songs (Settings > Music). Album tracks that run together stay gapless.

## 0.63

- VoiceOver reads a name for every icon-only button.
- Download Ahead carries on after a download is cancelled, instead of stalling.
- M3U playlists that start with a byte order mark, or use Latin-1 text, now load.
- The log no longer includes stream addresses or sign-in tokens.
