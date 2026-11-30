# ArrDeck

One fast, native app to run your media server stack from any device: **Sonarr, Radarr and Lidarr** (TV, movies, music), **qBittorrent and SABnzbd** (downloads), and **Jellyfin** (what's playing, library stats).

All the logic lives in one Rust core. Each platform gets a native UI on top of it, with no Electron and no bundled browser.

| Platform | UI | How it uses the core |
|---|---|---|
| iOS, iPadOS | SwiftUI | UniFFI → Swift package (XCFramework) |
| macOS | SwiftUI (same codebase as iOS) | UniFFI → Swift package |
| Android | Jetpack Compose | UniFFI → Kotlin + `.so` via cargo-ndk |
| Windows (and Linux) | Rust-native UI | links `arr-core` directly, no FFI |

## MVP scope

- **Dashboard**: active and waiting downloads, total speed, next releases, Jellyfin now playing, library counts.
- **Library**: every series, movie and artist across all *arr instances, with completion and size.
- **Queue**: one list for every download. Torrents and NZBs are matched to the *arr that grabbed them, so rows show "Severance · S02E03" instead of the release name. You can pause, resume, remove, or remove and blocklist.
- **Calendar**: upcoming episodes, movie releases (cinema, digital, physical) and albums.
- **Search and add**: look up new titles and add them with a quality profile, root folder and "search now".

If one server is down, the rest of the screen still loads. Every aggregate response carries `errors` for the UI to show.

## Layout

```
crates/
  arr-core/         shared Rust core (clients, unified model, aggregation, UniFFI export)
  arr-cli/          `arrdeck` dev CLI: drive the core against real servers
  uniffi-bindgen/   generates Swift/Kotlin bindings
apps/               platform UIs (coming next)
```

### Core design

- `ArrDeck` is the single entry point. It holds the configured services, and every call fans out concurrently.
- Sonarr (v3), Radarr (v3) and Lidarr (v1) share one client. Only field names differ.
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

Other CLI commands: `library [--kind series|movie|artist]`, `queue [--all]`, `calendar [--days N]`, `search <service-id> <term>`, `pause|resume <queue-id>`, `remove <queue-id> [--blocklist] [--delete-files]`. Add `--json` to any command to see exactly what the apps receive.

### Bindings

```bash
cargo build -p arr-core --features ffi --release
```

```bash
cargo run -p uniffi-bindgen -- generate --library target/release/libarr_core.dylib --language swift --out-dir build/swift
```

## Roadmap

1. ~~Rust core + CLI~~
2. Apple app (iOS + macOS, SwiftUI): build script for the XCFramework, onboarding, the five screens
3. Android app (Compose)
4. Windows app (Rust-native UI)
5. After the MVP: Prowlarr indexers, Jellyseerr requests, push notifications for grabs and imports, widgets and Live Activities, Jellyfin playback
