// Runs the real install script, so it only does anything on macOS and Windows.
import 'dart:io';

import 'package:arrdeck/data/update_desktop.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('arr deck '));
  tearDown(() => root.deleteSync(recursive: true));

  test('rejects a download that doesn’t match its checksum', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(
      (r) => r.response
        ..write('new build')
        ..close(),
    );
    addTearDown(() => server.close(force: true));
    final url = 'http://127.0.0.1:${server.port}/file';
    final file = File('${root.path}/file');

    await expectLater(
      downloadVerified(url, file, sha256Hex: '00'),
      throwsA(isA<String>()),
    );
    expect(root.listSync(), isEmpty);

    await downloadVerified(
      url,
      file,
      sha256Hex: sha256.convert('new build'.codeUnits).toString(),
    );
    expect(file.readAsStringSync(), 'new build');
  });

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 300 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  test(
    'replaces the installed app',
    () async {
      final mac = Platform.isMacOS;
      ProcessResult run(String exe, List<String> args) {
        final r = Process.runSync(exe, args);
        expect(r.exitCode, 0, reason: '${r.stderr}');
        return r;
      }

      // A minimal "new release" and an older install of it.
      final src = Directory('${root.path}/src')..createSync();
      final download = File('${root.path}/update.${mac ? 'dmg' : 'zip'}');
      final target =
          '${root.path}${Platform.pathSeparator}${mac ? 'ArrDeck.app' : 'install'}';
      final marker = File(
        mac ? '$target/Contents/Resources/version' : '$target/version',
      );
      if (mac) {
        final macos = Directory('${src.path}/ArrDeck.app/Contents/MacOS')
          ..createSync(recursive: true);
        File('/usr/bin/true').copySync('${macos.path}/arrdeck');
        Directory('${src.path}/ArrDeck.app/Contents/Resources').createSync();
        File('${src.path}/ArrDeck.app/Contents/Resources/version')
            .writeAsStringSync('new');
        File('${src.path}/ArrDeck.app/Contents/Info.plist').writeAsStringSync(
          '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>'
          '<key>CFBundleExecutable</key><string>arrdeck</string>'
          '<key>CFBundleIdentifier</key><string>test.arrdeck</string></dict></plist>',
        );
        run('codesign', ['--force', '--sign', '-', '${src.path}/ArrDeck.app']);
        run('hdiutil', [
          'create',
          '-srcfolder',
          src.path,
          '-format',
          'UDZO',
          download.path,
        ]);
      } else {
        File('${src.path}/arrdeck.exe').writeAsStringSync('exe');
        File('${src.path}/version').writeAsStringSync('new');
        run('powershell.exe', [
          '-NoProfile',
          '-Command',
          "Compress-Archive -Path '${src.path}/*' -DestinationPath '${download.path}'",
        ]);
      }
      marker.parent.createSync(recursive: true);
      marker.writeAsStringSync('old');

      final app = await Process.run('dart', [
        'test/support/install_then_quit.dart',
        download.path,
        target,
      ], runInShell: true);
      expect(app.exitCode, 0, reason: '${app.stdout}${app.stderr}');
      await until(() => !download.existsSync());

      final log = File('${root.path}${Platform.pathSeparator}install.log');
      expect(
        marker.readAsStringSync(),
        'new',
        reason: log.existsSync()
            ? log.readAsStringSync()
            : 'no log; download still there: ${download.existsSync()}',
      );
      expect(Directory('$target.old').existsSync(), isFalse);
    },
    skip: Platform.isMacOS || Platform.isWindows ? false : 'desktop only',
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test('won’t update an app run from the disk image', () {
    expect(
      () => installTarget(
        '/Volumes/ArrDeck/ArrDeck.app/Contents/MacOS/arrdeck',
        mac: true,
      ),
      throwsA(isA<String>()),
    );
    expect(
      installTarget(
        '/Applications/ArrDeck.app/Contents/MacOS/arrdeck',
        mac: true,
      ),
      '/Applications/ArrDeck.app',
    );
  }, skip: Platform.isWindows ? 'uses macOS paths' : false);
}
