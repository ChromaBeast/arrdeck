import 'package:arrdeck/data/demo.dart';
import 'package:arrdeck/data/download_links.dart';
import 'package:arrdeck/data/notify.dart';
import 'package:arrdeck/data/surfaces.dart';
import 'package:arrdeck/src/rust/api/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ActivityEvent ev(int id, ActivityKind kind, int at, {String? sub}) =>
    ActivityEvent(
      id: 'sonarr:h$id',
      serviceId: 'sonarr',
      kind: kind,
      mediaKind: MediaKind.series,
      title: 'Harbor Lights',
      subtitle: sub,
      quality: 'WEBDL-1080p',
      at: at,
      posterUrl: null,
    );

/// Demo backend that returns a fixed activity list and records the `since` it was asked for.
class _Activity extends DemoBackend {
  _Activity(this.events);
  List<ActivityEvent> events;
  DateTime? asked;
  @override
  Future<ActivityResponse> activity(DateTime since) async {
    asked = since;
    return ActivityResponse(
      events: events
          .where((e) => e.at * 1000 > since.millisecondsSinceEpoch)
          .toList(),
      errors: const [],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('notesFor', () {
    test('links an event to its service and title', () {
      final note = notesFor([
        ev(1, ActivityKind.imported, 10),
      ], const NotifyPrefs(enabled: true)).single;
      expect(note.link?.host, 'downloads');
      expect(note.link?.queryParameters, {
        'service': 'sonarr',
        'title': 'Harbor Lights',
        'kind': 'series',
      });
    });

    test('titles each kind and skips switched-off kinds', () {
      final notes = notesFor([
        ev(1, ActivityKind.grabbed, 10, sub: 'S01E05 · Breakwater'),
        ev(2, ActivityKind.imported, 11),
        ev(3, ActivityKind.failed, 12),
      ], const NotifyPrefs(enabled: true, grabbed: false));
      expect(notes.map((n) => n.title), [
        'Downloaded Harbor Lights',
        'Download failed: Harbor Lights',
      ]);
      expect(notes.first.body, 'WEBDL-1080p');
    });

    test('formats the episode line like the rest of the app', () {
      final n = notesFor([
        ev(1, ActivityKind.imported, 10, sub: 'S01E05 · Breakwater'),
      ], const NotifyPrefs(enabled: true)).single;
      expect(n.body, 'S1 E5, Breakwater, WEBDL-1080p');
    });

    test('collapses a burst into one summary', () {
      final notes = notesFor([
        for (var i = 0; i < 4; i++) ev(i, ActivityKind.imported, i),
        ev(9, ActivityKind.grabbed, 9),
      ], const NotifyPrefs(enabled: true));
      expect(notes.single.title, '5 new download events');
      expect(notes.single.body, '4 downloaded, 1 grabbed');
    });

    test('nothing when disabled', () {
      expect(
        notesFor([ev(1, ActivityKind.imported, 1)], const NotifyPrefs()),
        isEmpty,
      );
    });
  });

  test('only accepts ArrDeck download links', () {
    pendingDownloadLink.value = null;
    addTearDown(() => pendingDownloadLink.value = null);
    receiveDownloadLink(Uri.parse('https://downloads?item=wrong'));
    receiveDownloadLink(Uri.parse('arrdeck://other?item=wrong'));
    expect(pendingDownloadLink.value, isNull);

    final link = downloadLink(
      serviceId: 'sonarr',
      queueId: 'sonarr:q42',
      fromWidget: true,
    );
    receiveDownloadLink(link);
    expect(pendingDownloadLink.value?.queryParameters['item'], 'sonarr:q42');
  });

  group('checkActivity', () {
    late SharedPreferences prefs;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      await const NotifyPrefs(enabled: true).write(prefs);
    });

    test('first run starts from now, then posts new events once', () async {
      final now = DateTime.fromMillisecondsSinceEpoch(1000 * 1000);
      final b = _Activity([ev(1, ActivityKind.imported, 900)]);
      final posted = <Note>[];
      Future<void> post(Note n) async => posted.add(n);

      expect(await checkActivity(b, prefs, now: now, post: post), 0);
      expect(b.asked, isNull, reason: 'no history replay on first run');

      b.events = [
        ev(1, ActivityKind.imported, 900),
        ev(2, ActivityKind.imported, 1010),
      ];
      expect(await checkActivity(b, prefs, post: post), 1);
      expect(posted.single.title, 'Downloaded Harbor Lights');
      // Reads from just before the cursor so same-second events aren't lost...
      expect(b.asked!.millisecondsSinceEpoch, (1000 - 1) * 1000);

      // ...but an event already posted is never posted twice.
      expect(await checkActivity(b, prefs, post: post), 0);
      b.events = [...b.events, ev(3, ActivityKind.failed, 1010)];
      expect(await checkActivity(b, prefs, post: post), 1);
      expect(posted.last.title, 'Download failed: Harbor Lights');
    });

    test('does nothing while disabled', () async {
      await const NotifyPrefs().write(prefs);
      final b = _Activity([ev(1, ActivityKind.imported, 900)]);
      expect(await checkActivity(b, prefs, post: (_) async {}), 0);
      expect(b.asked, isNull);
    });
  });

  test(
    'widget snapshot has counts, top downloads and the next release',
    () async {
      final b = DemoBackend();
      final d = await b.dashboard();
      final q = await b.queue();
      final data = widgetData(d, q.items, DateTime.now());
      expect(data['active'], d.activeDownloads);
      expect(data['headline'], '${d.activeDownloads} downloading');
      expect(data['item0_title'], isNotEmpty);
      expect(data['item0_progress'], inInclusiveRange(0, 100));
      expect(data['next_title'], isNotEmpty);
      expect(data['problems'], d.errors.length);
    },
  );
}
