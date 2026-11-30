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
