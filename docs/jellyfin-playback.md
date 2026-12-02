# Jellyfin playback

What ArrDeck does with Jellyfin beyond "who is watching", how it maps to the Jellyfin API, and what
each feature needs from the server. Endpoints were checked against the published OpenAPI spec
(api.jellyfin.org, stable spec). Anything marked "10.9+" or "10.10+" is hidden or falls back on older
servers rather than failing.

## What existed before this work

- `crates/arr-core/src/jellyfin.rs`
  - `/Sessions` for the Overview "Now playing" list, `/Items/Counts` for stats.
  - `playback(title, year, episode)`: finds the movie or episode with `/Items?searchTerm=` and returns a
    static direct-play URL (`/Videos/{id}/stream?static=true`). Audio and subtitle tracks came from
    `MediaStreams` but were only labels.
  - `remote()`: PlayPause, Stop and Seek on another session (`/Sessions/{id}/Playing/{command}`).
- Flutter `screens/player.dart`: media_kit player, ±10/30 s, a seek slider, an audio/subtitle panel that
  listed mpv's own tracks, and a hard-coded "Original, direct play" quality row. Starts at the saved
  position but never tells the server anything, so watched state and "Continue watching" in other
  clients never moved.
- Flutter `screens/remote.dart`: play/pause, ±10/30 s, seek slider, stop.

## The user problem

Most Jellyfin per-user state (resume position, played, favourite, next up) needs a user. ArrDeck stores
one "API key or access token" per Jellyfin server:

- A **user access token** knows its user: `GET /Users/Me` works and every session report updates that
  user's data.
- An **API key** (Dashboard → API Keys) has no user. `/Users/Me` fails, and playback reports don't move
  anyone's watched state.

The core resolves a user once per server and caches it:

1. `GET /Users/Me` → that user (user token).
2. Otherwise `GET /Users` and pick the user named in the service's optional **User** field, else the
   first administrator, else the first user.

With an API key the core also writes the position straight to the user's data
(`POST /UserItems/{itemId}/UserData?userId=`) on progress and stop, and marks the item played past 90 %
(Jellyfin's default "max resume" percentage), so resume works either way.

## Features, in the order they were built

### 1. Resume and progress sync

| What | Endpoint |
| --- | --- |
| Pick the stream and get a play session | `POST /Items/{itemId}/PlaybackInfo?userId=` (body `PlaybackInfoDto` with a `DeviceProfile`) |
| Start | `POST /Sessions/Playing` (`PlaybackStartInfo`) |
| Every 10 s, and on pause/resume/seek | `POST /Sessions/Playing/Progress` (`PlaybackProgressInfo`) |
| Stop | `POST /Sessions/Playing/Stopped` (`PlaybackStopInfo`) |
| API-key fallback | `POST /UserItems/{itemId}/UserData?userId=` (`UpdateUserItemDataDto`) — 10.9+ |
| Continue watching | `GET /UserItems/Resume?userId=&mediaTypes=Video` — 10.9+ |
| Next up | `GET /Shows/NextUp?userId=&enableResumable=false` |

The player starts at `UserData.PlaybackPositionTicks`. Overview gets a "Continue watching" row (resume
items first, then next-up episodes) when a Jellyfin server is configured.

### 2. Audio and subtitle tracks

From `MediaSources[0].MediaStreams` in the PlaybackInfo response:

- **Direct play** (the normal case: mpv plays almost any container/codec): embedded audio and subtitle
  tracks are switched locally in mpv. The core gives each embedded track its position among tracks of
  the same type, which is how mpv numbers them.
- **External subtitles** (`IsExternal`) and, when transcoding, **text subtitles** are loaded by URL:
  `/Videos/{itemId}/{mediaSourceId}/Subtitles/{index}/0/Stream.{srt|ass|vtt}`.
- **Burn-in fallback**: an HLS transcode can't carry image subtitles (PGS, VobSub, DVB). Picking one while
  transcoding asks PlaybackInfo again with `SubtitleStreamIndex` and a device profile that has no profile
  for image formats, so the server encodes them into the video (`SubtitleMethod=Encode`). The panel says
  "burned in".
- Changing the audio track while transcoding asks for a new stream with `AudioStreamIndex`.

### 3. Quality

The panel offers Original and 20 / 8 / 4 / 1.5 Mbps. The choice goes to PlaybackInfo as
`MaxStreamingBitrate`. The device profile allows direct play of anything (empty container list), with
an HLS transcoding profile (`ts`, H.264/HEVC, AAC/AC3/EAC3/MP3/Opus). If the source fits, the server
answers direct play (`/Videos/{id}/stream?static=true`); otherwise it returns a `TranscodingUrl`
(`/videos/{id}/master.m3u8?...`). The player shows "Direct play" / "Direct stream" / "Transcoding" and
resumes at the same position after a switch.

### 4. Next episode, skip intro/credits

- Next episode: `GET /Shows/{seriesId}/Episodes?userId=&startItemId={id}&limit=2` (the second item is
  the next one). Near the end (credits segment, or the last 30 s) a card counts down 10 s and plays it;
  "Cancel" hides it.
- Media segments: `GET /MediaSegments/{itemId}` — **10.10+**. A "Skip intro" / "Skip recap" /
  "Skip credits" button appears while the position is inside an Intro / Recap / Outro / Preview segment.
  A 404 (older server) or an empty list just means no button.

### 5. Player controls

- Chapter ticks on the seek bar from the item's `Chapters` (`Fields=Chapters`).
- Trickplay thumbnails while dragging, from the item's `Trickplay` manifest (`Fields=Trickplay`, 10.9+)
  and the tile images `GET /Videos/{itemId}/Trickplay/{width}/{index}.jpg`. Each tile is a grid of
  `TileWidth × TileHeight` thumbnails, one every `Interval` ms. Hidden when the server hasn't generated
  any.
- Playback speed 0.5×–2× (local only).
- Double-tap the left/right third of the screen to seek −10 / +10 s on phones.
- Picture-in-picture: **not built.** media_kit has no PiP support on Android or iOS and adding it means a
  platform-view player, which is a separate project.

### 6. Remote control of other sessions

`POST /Sessions/{sessionId}/Playing/{command}` for `PlayPause`, `Stop`, `Seek`, `NextTrack`,
`PreviousTrack`, and `POST /Sessions/{sessionId}/Command` (`GeneralCommand`) for `SetVolume`
(`Arguments.Volume`), `ToggleMute`, `SetAudioStreamIndex` and `SetSubtitleStreamIndex`
(`Arguments.Index`, `-1` for off). The session's `PlayState` gives the current volume, mute, track
indexes and play method; the remote page lists the tracks from the item's `MediaStreams`. Controls the
session doesn't list in `SupportedCommands` are hidden (when the list is present).

### 7. Played / favourite on the title page

`POST`/`DELETE /UserPlayedItems/{itemId}?userId=` and `POST`/`DELETE /UserFavoriteItems/{itemId}?userId=`
(10.9+). The title page finds the movie or series in Jellyfin the same way Play does and shows
"Mark watched"/"Mark unwatched" and a favourite toggle, plus "Resume 23:10" on Play when there is a
saved position.

## Server version needs

- 10.9+: `/UserItems/*`, `/UserPlayedItems`, `/UserFavoriteItems`, Trickplay.
- 10.10+: media segments.
- Older servers: playback, tracks, quality and remote control still work. Continue watching, played /
  favourite and the API-key resume fallback show an error or stay hidden.

## Android picture in picture

While a video is playing, tap **Picture in picture** in the player or go Home. On Android 8.0 and later with picture-in-picture support enabled for ArrDeck, playback continues in a floating window. Expand it to return to the full player, or close it to stop background playback. PiP uses the existing Jellyfin session, so playback and resume reporting continue.

For a device smoke test, play a Jellyfin title and check manual entry, the Home gesture, expansion, and dismissal. Check that Home from a paused player and backgrounding with picture-in-picture disabled do not start floating playback.

## Demo mode

`lib/data/demo.dart` has fixtures for all of it: a resume position, chapters, intro and credits segments,
a next episode, audio/subtitle tracks including an external subtitle, quality changes, continue-watching
and next-up rows, played/favourite state and a remote session with volume and tracks. The demo stream
is a public HLS sample (Mux's Big Buck Bunny test stream), so it needs internet; trickplay has no demo images and stays hidden.

## Not tested against a real server

Everything above is covered by wiremock tests in `crates/arr-core/tests/mock_servers.rs` and widget tests,
and the player was checked in demo mode on macOS (resume, chapter ticks, the panel, switching to a 4 Mbps
transcode and burning in a PGS track). Skip intro, the up-next countdown and the external subtitle are
covered by tests but weren't clicked through by hand. Nothing here has been run against a live Jellyfin
server yet.
