import 'package:arrdeck/data/player_pip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('arrdeck/player_pip');
  final messenger = binding.defaultBinaryMessenger;

  test('sends player ownership and playback state to Android', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'isSupported' || 'enter' => true,
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final pip = PlayerPictureInPicture.instance;

    expect(await pip.isSupported(), isTrue);
    await pip.setPlayback(42, playing: true);
    expect(await pip.enter(42), isTrue);
    await pip.release(42);

    expect(calls.map((call) => call.method), [
      'isSupported',
      'setPlayback',
      'enter',
      'release',
    ]);
    expect(calls[1].arguments, {'owner': 42, 'playing': true});
    expect(calls[2].arguments, {'owner': 42});
    expect(calls[3].arguments, {'owner': 42});
  });

  test('receives PiP mode and background playback events', () async {
    final pip = PlayerPictureInPicture.instance;
    addTearDown(() => pip.inPictureInPicture.value = false);
    Future<void> forward(MethodCall call) async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(call),
        null,
      );
    }

    await forward(const MethodCall('modeChanged', true));
    expect(pip.inPictureInPicture.value, isTrue);
    await forward(const MethodCall('modeChanged', false));
    expect(pip.inPictureInPicture.value, isFalse);

    final owner = pip.backgrounded.first;
    await forward(const MethodCall('backgrounded', 42));
    expect(await owner, 42);
  });
}
