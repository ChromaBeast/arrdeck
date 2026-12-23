import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'update_desktop.dart';

const _latest =
    'https://api.github.com/repos/ChromaBeast/arrdeck/releases/latest';

class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.url,
    required this.notes,
    this.sha256,
  });
  final String version;
  final String url;
  final String notes;

  /// Required to install on desktop.
  final String? sha256;
}

/// True when [a] is a newer dotted version than [b] ("0.1.10" > "0.1.9").
bool isNewer(String a, String b) {
  List<int> parts(String v) => [
    for (final p
        in v.replaceFirst(RegExp(r'^v'), '').split('+').first.split('.'))
      int.tryParse(p) ?? 0,
  ];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final p = i < x.length ? x[i] : 0, q = i < y.length ? y[i] : 0;
    if (p != q) return p > q;
  }
  return false;
}

/// The file in a release that this platform installs.
String get releaseAsset => Platform.isMacOS
    ? 'macos-unsigned.dmg'
    : Platform.isWindows
    ? 'windows-x64-unsigned.zip'
    : 'arm64-v8a.apk';

/// Null when [release] isn't newer than [current] or has nothing for us.
UpdateInfo? parseRelease(
  Map<String, dynamic> release, {
  required String current,
  required String asset,
}) {
  final tag = release['tag_name'] as String? ?? '';
  if (!isNewer(tag, current)) return null;
  for (final a in (release['assets'] as List? ?? const [])) {
    final name = (a as Map<String, dynamic>)['name'] as String? ?? '';
    if (!name.endsWith(asset)) continue;
    final digest = a['digest'] as String? ?? '';
    return UpdateInfo(
      version: tag.replaceFirst('v', ''),
      url: a['browser_download_url'] as String,
      notes: (release['body'] as String? ?? '').trim(),
      sha256: digest.startsWith('sha256:') ? digest.substring(7) : null,
    );
  }
  return null;
}

/// Looks for a newer GitHub release for this platform. Returns null when up to date.
Future<UpdateInfo?> fetchUpdate({String? currentVersion}) async {
  final current = currentVersion ?? (await PackageInfo.fromPlatform()).version;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.getUrl(Uri.parse(_latest));
    req.headers.set('Accept', 'application/vnd.github+json');
    req.headers.set('User-Agent', 'ArrDeck');
    final res = await req.close().timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw HttpException('GitHub returned ${res.statusCode}');
    }
    final json =
        jsonDecode(await utf8.decoder.bind(res).join()) as Map<String, dynamic>;
    return parseRelease(json, current: current, asset: releaseAsset);
  } finally {
    client.close();
  }
}

/// Set by tool/build_play.sh (`--dart-define=PLAY=true`). Play delivers updates itself,
/// so the Play build never contacts GitHub or offers to install an APK.
const kPlayBuild = bool.fromEnvironment('PLAY');

bool get updatesSupported => !kPlayBuild && (Platform.isAndroid || isDesktop);

bool get isDesktop => Platform.isMacOS || Platform.isWindows;

/// Checked once per launch; invalidate to check again. Errors count as "no update" here.
final updateProvider = FutureProvider<UpdateInfo?>((ref) async {
  if (!updatesSupported) return null;
  try {
    return await fetchUpdate();
  } catch (_) {
    return null;
  }
});

final currentVersionProvider = FutureProvider<String>(
  (ref) async => (await PackageInfo.fromPlatform()).version,
);

/// Downloads the APK and hands it to the system installer. Emits 0..1 while downloading.
Stream<double> installUpdate(UpdateInfo u) async* {
  await for (final e in OtaUpdate().execute(
    u.url,
    destinationFilename: 'ArrDeck-${u.version}.apk',
  )) {
    switch (e.status) {
      case OtaStatus.DOWNLOADING:
        yield (double.tryParse(e.value ?? '') ?? 0) / 100;
      case OtaStatus.INSTALLING:
        yield 1;
        return;
      case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
        throw 'Allow ArrDeck to install apps in Android settings, then try again.';
      case OtaStatus.ALREADY_RUNNING_ERROR:
        return;
      default:
        if (e.status.name.endsWith('ERROR')) {
          throw 'The download failed. Check your connection and try again.';
        }
    }
  }
}

/// Desktop only: fetch new versions in the background and install them on quit.
class AutoUpdate extends AsyncNotifier<bool> {
  static const _key = 'autoUpdate';

  @override
  Future<bool> build() async =>
      (await SharedPreferences.getInstance()).getBool(_key) ?? false;

  Future<void> set(bool on) async {
    state = AsyncData(on);
    await (await SharedPreferences.getInstance()).setBool(_key, on);
  }
}

final autoUpdateProvider = AsyncNotifierProvider<AutoUpdate, bool>(
  AutoUpdate.new,
);

class DesktopUpdateState {
  const DesktopUpdateState({this.progress, this.ready, this.error});

  /// Download progress, 0..1, while downloading.
  final double? progress;

  /// The verified download, waiting to be installed.
  final File? ready;
  final String? error;
}

class DesktopUpdate extends Notifier<DesktopUpdateState> {
  @override
  DesktopUpdateState build() => const DesktopUpdateState();

  /// Set once an installer is launched, so there is never a second one.
  bool _installing = false;

  Future<void> download(UpdateInfo u) async {
    if (state.progress != null || state.ready != null) return;
    state = const DesktopUpdateState(progress: 0);
    try {
      final hash = u.sha256;
      if (hash == null) {
        throw 'This release can’t be verified. Download it from GitHub instead.';
      }
      final dir = await getTemporaryDirectory();
      final sep = Platform.pathSeparator;
      final file = File(
        '${dir.path}${sep}arrdeck-update$sep${u.version}-$releaseAsset',
      );
      await downloadVerified(
        u.url,
        file,
        sha256Hex: hash,
        onProgress: (p) {
          // Whole percents are enough to redraw for.
          if (((state.progress ?? 0) * 100).floor() != (p * 100).floor()) {
            state = DesktopUpdateState(progress: p);
          }
        },
      );
      state = DesktopUpdateState(ready: file);
    } catch (e) {
      state = DesktopUpdateState(
        error: e is String
            ? e
            : 'The download failed. Check your connection and try again.',
      );
    }
  }

  /// Hands over to the install script. The caller then quits the app.
  Future<bool> startInstall({required bool relaunch}) async {
    final file = state.ready;
    if (file == null || _installing) return false;
    _installing = true;
    try {
      await startInstaller(
        file,
        target: installTarget(
          Platform.resolvedExecutable,
          mac: Platform.isMacOS,
        ),
        relaunch: relaunch,
        mac: Platform.isMacOS,
      );
      return true;
    } catch (e) {
      _installing = false;
      state = DesktopUpdateState(ready: file, error: '$e');
      return false;
    }
  }
}

final desktopUpdateProvider =
    NotifierProvider<DesktopUpdate, DesktopUpdateState>(DesktopUpdate.new);
