# ArrDeck

One fast app to run your media server stack from any device: **Sonarr, Radarr and Lidarr** (TV, movies, music), **Prowlarr** (indexers), **qBittorrent and SABnzbd** (downloads), **Jellyfin** (playback, what's playing, library stats) and **Jellyseerr / Overseerr** (requests).

All the logic lives in one Rust core. A single Flutter app (`apps/flutter`) runs on iOS, iPadOS, Android, macOS and Windows and calls the core through flutter_rust_bridge, with no Electron and no bundled browser. The core also exports a UniFFI surface for native Swift/Kotlin apps.

## Features

- **Home**: one screen with active and waiting downloads, total speed, next releases, Jellyfin now playing, and a row each of recommended movies and TV shows. Search and add is one tap away in the tab bar.
- **Library**: every series, movie and artist across all *arr instances, with completion and size.
- **Queue**: one list for every download. Torrents and NZBs are matched to the *arr that grabbed them, so rows show "Severance · S02E03" instead of the release name. You can pause, resume, remove, or remove and blocklist.
- **Calendar**: upcoming episodes, movie releases (cinema, digital, physical) and albums.
- **Discover**: browse trending, popular, upcoming and genre rows of movies and shows, with titles you already have or are downloading marked. Send one to Sonarr or Radarr (monitored, searching straight away), or request it in Jellyseerr if that's all you use. With Jellyseerr / Overseerr you get trending, popular, upcoming and genre rows for movies and shows; with Radarr you get its own Discover lists (trending, popular, recommended and your import lists), and with Sonarr you also get popular and new TV shows from TVmaze's public schedule. Either way no extra API key is needed. Open it from the Recommended section on Home.
- **Search and add**: look up new titles and add them with a quality profile, root folder and "search now". Interactive search lets you pick a specific release.
- **Jellyfin**: play movies and episodes in the app, and remote-control other sessions.
- **Indexers (Prowlarr)**: every indexer with its health and stats, switch indexers on and off, test them all, and run a manual search across them.
- **Requests (Jellyseerr / Overseerr)**: approve, decline or delete requests, and search for new movies and shows to request.
- **Notifications**: grabs, finished downloads and failures from Sonarr, Radarr and Lidarr. Phones check in the background about every 15 minutes; desktops check every minute while the app is open.
- **Widgets**: a home-screen widget on Android and iOS with active downloads, speed and the next release, plus a Live Activity on iOS (Lock Screen and Dynamic Island) while something is downloading.

If one server is down, the rest of the screen still loads. Every aggregate response carries `errors` for the UI to show.

## Layout

```
crates/
  arr-core/         shared Rust core (clients, unified model, aggregation, UniFFI export)
  arr-cli/          `arrdeck` dev CLI: drive the core against real servers
  uniffi-bindgen/   generates Swift/Kotlin bindings
apps/flutter/       the app (iOS, Android, macOS, Windows); see its README
```

### Core design

- `ArrDeck` is the single entry point. It holds the configured services, and every call fans out concurrently.
- Sonarr (v3), Radarr (v3) and Lidarr (v1) share one client. Only field names differ. Prowlarr (v1) and Jellyseerr (v1) have their own small clients.
- JSON is read leniently through `serde_json::Value`, so *arr version drift doesn't break the app.
- The core never stores secrets. Apps keep them in the Keychain, Keystore or Credential Manager and pass `ServiceConfig`s in.
- Posters use the public TMDB/TVDB URLs when the *arr provides them, so phones load images without proxying through the server.

## Develop

Requires Rust stable (1.82+).

```bash
cargo test
```

```bash
cp arrdeck.example.json arrdeck.json   # fill in your servers; arrdeck.json is git-ignored
```

```bash
cargo run -p arr-cli -- test
```

```bash
cargo run -p arr-cli -- dashboard
```

Other CLI commands: `library [--kind series|movie|artist]`, `queue [--all]`, `calendar [--days N]`, `search <service-id> <term>`, `pause|resume <queue-id>`, `remove <queue-id> [--blocklist] [--delete-files]`, `indexers [--test]`, `requests`, `activity [--hours N]`. Add `--json` to any command to see exactly what the apps receive.

### Bindings

```bash
cargo build -p arr-core --features ffi --release
```

```bash
cargo run -p uniffi-bindgen -- generate --library target/release/libarr_core.dylib --language swift --out-dir build/swift
```

## Roadmap

See the [2027 UI and usability roadmap](docs/ui-usability-roadmap-2027.md) for the proposed design and workflow improvements.

1. ~~Rust core + CLI~~
2. ~~Flutter app for iOS, Android, macOS and Windows: onboarding and the five MVP screens~~
3. ~~Jellyfin playback, Prowlarr indexers, Jellyseerr requests, notifications for grabs and imports, widgets and Live Activities~~
4. Next: true push notifications (needs a relay server or *arr webhooks), a macOS widget, and a Windows tray icon
