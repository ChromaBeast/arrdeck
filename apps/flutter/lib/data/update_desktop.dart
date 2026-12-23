/// Downloading and installing desktop releases. The app can't overwrite itself
/// while it runs, so a small script waits for it to quit and swaps the files.
library;

import 'dart:io';

import 'package:crypto/crypto.dart';

/// Arguments: pid, disk image, path of the installed .app, "1" to reopen it.
/// The old app is kept until the new one is fully in place.
const macInstallScript = r'''
#!/bin/sh
while kill -0 "$1" 2>/dev/null; do sleep 0.3; done
mnt=$(mktemp -d)
new="$3.new"
rm -rf "$new" "$3.old"
if hdiutil attach "$2" -nobrowse -readonly -mountpoint "$mnt" >/dev/null; then
  if ditto "$mnt/ArrDeck.app" "$new" && codesign --verify --deep --strict "$new"; then
    if mv "$3" "$3.old"; then
      if mv "$new" "$3"; then rm -rf "$3.old"; else mv "$3.old" "$3"; fi
    fi
  fi
  hdiutil detach "$mnt" -quiet
fi
rm -rf "$new" "$2"
rmdir "$mnt" 2>/dev/null
if [ "$4" = 1 ]; then open "$3"; fi
''';

const windowsInstallScript = r'''
param($AppPid, $Zip, $Dir, $Relaunch)
if ($AppPid) { Wait-Process -Id $AppPid -ErrorAction SilentlyContinue }
$Error.Clear()
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('arrdeck-' + [guid]::NewGuid())
try {
  # .NET rather than Expand-Archive: a PowerShell 7 module path inherited from
  # the parent makes Windows PowerShell load a module it can't run.
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [IO.Compression.ZipFile]::ExtractToDirectory($Zip, $tmp)
  if (Test-Path -LiteralPath (Join-Path $tmp 'arrdeck.exe')) {
    # Keep a copy of every file about to be replaced, so a failure part way
    # through can't leave a mix of versions.
    $new = Join-Path $tmp '*'
    $old = "$tmp-old"
    New-Item -ItemType Directory -Path $old | Out-Null
    # Relative paths from inside the folder: the temp folder can be spelled two
    # ways (short and long names), so cutting full paths isn't safe.
    Push-Location -LiteralPath $tmp
    $files = @(Get-ChildItem -Recurse -File | Resolve-Path -Relative)
    Pop-Location
    foreach ($rel in $files) {
      $current = Join-Path $Dir $rel
      if (Test-Path -LiteralPath $current) {
        $keep = Join-Path $old $rel
        New-Item -ItemType Directory -Path (Split-Path $keep) -Force | Out-Null
        Copy-Item -LiteralPath $current -Destination $keep -ErrorAction Stop
      }
    }
    try {
      Copy-Item -Path $new -Destination $Dir -Recurse -Force -ErrorAction Stop
      Remove-Item -LiteralPath $Zip -Force
    } catch {
      Copy-Item -Path (Join-Path $old '*') -Destination $Dir -Recurse -Force
    } finally {
      Remove-Item -LiteralPath $old -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
} finally {
  if ($Error.Count) { $Error | Out-String | Set-Content (Join-Path $PSScriptRoot 'install.log') }
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  if ($Relaunch -eq '1') { Start-Process (Join-Path $Dir 'arrdeck.exe') }
}
''';

/// What the script replaces: the .app bundle on macOS, the program folder on Windows.
String installTarget(String executable, {required bool mac}) {
  final exe = File(executable);
  if (!mac) return exe.parent.path;
  final app = exe.parent.parent.parent.path;
  // Opened straight from the disk image, or quarantined and run from a
  // read-only copy: there is nothing we can replace.
  if (!app.endsWith('.app') ||
      app.startsWith('/Volumes/ArrDeck') ||
      app.contains('/AppTranslocation/')) {
    throw 'Move ArrDeck to your Applications folder, open it from there, then update.';
  }
  return app;
}

/// Downloads [url] to [to] and checks it against the release's SHA-256.
Future<void> downloadVerified(
  String url,
  File to, {
  required String sha256Hex,
  void Function(double)? onProgress,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  final part = File('${to.path}.part');
  try {
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set('User-Agent', 'ArrDeck');
    final res = await req.close().timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw HttpException('Download returned ${res.statusCode}');
    }
    await to.parent.create(recursive: true);
    final out = part.openWrite();
    var got = 0;
    try {
      await for (final chunk in res.timeout(const Duration(seconds: 60))) {
        out.add(chunk);
        got += chunk.length;
        if (res.contentLength > 0) onProgress?.call(got / res.contentLength);
      }
    } finally {
      await out.close();
    }
    final digest = await sha256.bind(part.openRead()).first;
    if (digest.toString() != sha256Hex.toLowerCase()) {
      throw 'The download didn’t match the release. Try again.';
    }
    await part.rename(to.path);
  } finally {
    client.close(force: true);
    if (part.existsSync()) part.deleteSync();
  }
}

/// Starts the script that installs [download] once this process has exited.
Future<void> startInstaller(
  File download, {
  required String target,
  required bool relaunch,
  required bool mac,
  int? waitFor,
}) async {
  // Fail now, while we can still say why, if the app's folder is read-only.
  final probe = File(
    '${mac ? File(target).parent.path : target}${Platform.pathSeparator}.arrdeck-update',
  );
  try {
    probe.writeAsStringSync('');
    probe.deleteSync();
  } on FileSystemException {
    throw 'ArrDeck can’t write to its folder. Download the update from GitHub instead.';
  }
  final script = File(
    '${download.parent.path}${Platform.pathSeparator}${mac ? 'install.sh' : 'install.ps1'}',
  )..writeAsStringSync(mac ? macInstallScript : windowsInstallScript);
  final args = [
    '${waitFor ?? pid}',
    download.path,
    target,
    relaunch ? '1' : '0',
  ];
  await Process.start(
    mac ? '/bin/sh' : 'powershell.exe',
    mac
        ? [script.path, ...args]
        : [
            '-NoProfile',
            '-NonInteractive',
            '-ExecutionPolicy',
            'Bypass',
            '-WindowStyle',
            'Hidden',
            '-File',
            script.path,
            ...args,
          ],
    // PowerShell exits without running anything when fully detached, which
    // has no console at all. Either way the script outlives the app.
    mode: mac ? ProcessStartMode.detached : ProcessStartMode.normal,
  );
}
