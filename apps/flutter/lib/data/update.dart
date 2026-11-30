import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';

const _latest =
    'https://api.github.com/repos/ChromaBeast/arrdeck/releases/latest';

class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.url,
    required this.notes,
  });
  final String version;
  final String url;
  final String notes;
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

/// Looks for a newer GitHub release with an arm64 APK. Returns null when up to date.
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
    final tag = json['tag_name'] as String? ?? '';
    if (!isNewer(tag, current)) return null;
    for (final a in (json['assets'] as List? ?? const [])) {
      final name = (a as Map<String, dynamic>)['name'] as String? ?? '';
      if (name.endsWith('arm64-v8a.apk')) {
        return UpdateInfo(
          version: tag.replaceFirst('v', ''),
          url: a['browser_download_url'] as String,
          notes: (json['body'] as String? ?? '').trim(),
        );
      }
    }
    return null;
  } finally {
    client.close();
  }
}

/// Set by tool/build_play.sh (`--dart-define=PLAY=true`). Play delivers updates itself,
/// so the Play build never contacts GitHub or offers to install an APK.
const kPlayBuild = bool.fromEnvironment('PLAY');

bool get updatesSupported => !kPlayBuild && Platform.isAndroid;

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
