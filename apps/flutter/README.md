# ArrDeck (Flutter)

One Flutter UI for iOS, Android, macOS and Windows on top of the shared Rust core (`crates/arr-core`),
connected with flutter_rust_bridge. Design: restrained neutral dark, one blue accent, Schibsted Grotesk.

```bash
cd apps/flutter
flutter run -d macos                    # or an iOS simulator / device
flutter run -d macos --dart-define=ARRDECK_DEMO=true   # fixture data, no servers needed
flutter test                            # widget tests (no native library needed)
SHOTS_DIR=/tmp/shots flutter test test/shots_test.dart  # render every screen to PNG
```

- Rust API: The async API lives in `rust/src/api/arr.rs`; model mirrors in `rust/src/api/models.rs`
  are generated from `crates/arr-core/src/model.rs` by `tool/gen_mirrors.py`.
- After changing the Rust API or model: `python3 tool/gen_mirrors.py && flutter_rust_bridge_codegen generate`.
- `ARRDECK_SCREEN=queue|library|detail|release|player|remote|...` (with demo mode, debug builds only) opens a screen directly.
- Service configs are stored with `flutter_secure_storage`; the demo mode (a debug-only link on the welcome screen) never touches them.

## Notifications, widgets and Live Activities

- `lib/data/background.dart` runs one refresh pass: new activity becomes notifications (`lib/data/notify.dart`),
  then the home-screen widget and Live Activity are updated (`lib/data/surfaces.dart`). It runs every minute while
  the app is open, and about every 15 minutes in the background on Android (WorkManager) and iOS (BGTaskScheduler,
  identifier `com.chromabeast.arrdeck.refresh`).
- Notifications come from each *arr's `/history/since`. The last-seen time and recent event ids are kept in
  SharedPreferences, so nothing is posted twice and turning notifications on never replays old history.
- Android widget: `android/app/src/main/kotlin/.../DownloadsWidgetProvider.kt` and `res/layout/downloads_widget.xml`.
- iOS widget and Live Activity: the `ArrDeckWidget` extension in `ios/ArrDeckWidget`. The app and the extension
  share data through the App Group `group.com.chromabeast.arrdeck`. Both targets need the App Groups capability
  enabled for that group in your Apple Developer account (Xcode's automatic signing adds it on the first device build).

## Android release signing

Create `android/key.properties` (git-ignored) to sign release builds with your own key:

```properties
storeFile=/absolute/path/to/arrdeck-release.jks
storePassword=...
keyAlias=arrdeck
keyPassword=...
```

Without it, release builds are signed with the debug key, as before. Android only installs an update that is
signed with the same key as the installed app, so after switching keys, existing installs have to be
uninstalled once before the new build (or an in-app update) will install.
