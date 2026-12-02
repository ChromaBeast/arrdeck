import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps Android window state separate from the Jellyfin playback session.
class PlayerPictureInPicture {
  PlayerPictureInPicture._() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'modeChanged':
          inPictureInPicture.value = call.arguments == true;
        case 'backgrounded':
          if (call.arguments case final int owner) _backgrounded.add(owner);
      }
      return null;
    });
  }

  static final instance = PlayerPictureInPicture._();
  static const _channel = MethodChannel('arrdeck/player_pip');
  final inPictureInPicture = ValueNotifier(false);
  final _backgrounded = StreamController<int>.broadcast();

  Stream<int> get backgrounded => _backgrounded.stream;

  Future<bool> isSupported() => _invoke('isSupported');

  Future<void> setPlayback(int owner, {required bool playing}) async {
    await _invoke('setPlayback', {'owner': owner, 'playing': playing});
  }

  Future<bool> enter(int owner) => _invoke('enter', {'owner': owner});

  Future<void> release(int owner) async {
    await _invoke('release', {'owner': owner});
  }

  Future<bool> _invoke(String method, [Map<String, Object>? arguments]) async {
    try {
      return await _channel.invokeMethod<bool>(method, arguments) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
