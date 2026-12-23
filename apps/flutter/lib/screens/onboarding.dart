import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/notify.dart';
import '../theme.dart';
import '../ui/widgets.dart';

const _seenKey = 'onboarded';

/// Whether the introduction has been shown. [preload] reads it at launch;
/// until then it counts as seen, so it never flashes over a returning user.
class Onboarded extends Notifier<bool> {
  static bool _stored = true;

  static Future<void> preload() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _stored = prefs.getBool(_seenKey) ?? false;
    } catch (_) {}
  }

  @override
  bool build() => _stored;

  Future<void> finish() async {
    state = true;
    _stored = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_seenKey, true);
  }
}

final onboardedProvider = NotifierProvider<Onboarded, bool>(Onboarded.new);

const _steps = [
  (
    'All your servers,\none remote',
    'Sonarr, Radarr, Lidarr, Jellyfin and your download clients in one place.',
  ),
  (
    'Watch it happen',
    'Live progress from every client. Pause, retry or remove with a swipe.',
  ),
  (
    'Find it, add it',
    'Search and discover titles, choose quality and seasons, or pick the '
        'release yourself.',
  ),
  (
    'Know when it’s ready',
    'Get a notification when something is grabbed, finished or fails. '
        'You can change this later.',
  ),
];

/// First run: four short pages, then the welcome screen to connect a server.
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _pages = PageController();
  int _page = 0;
  bool _asking = false;

  bool get _last => _page == _steps.length - 1;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _finish() => ref.read(onboardedProvider.notifier).finish();

  Future<void> _next() async {
    if (!_last) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _pages.jumpToPage(_page + 1);
      } else {
        await _pages.nextPage(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }
    setState(() => _asking = true);
    try {
      await ref
          .read(notifyPrefsProvider.notifier)
          .set(const NotifyPrefs(enabled: true));
    } catch (_) {
      // A platform without notifications just moves on.
    }
    if (mounted) _finish();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
            child: Column(
              children: [
                Expanded(
                  child: PageView(
                    controller: _pages,
                    onPageChanged: (i) => setState(() => _page = i),
                    children: [
                      for (var i = 0; i < _steps.length; i++)
                        _Step(
                          art: switch (i) {
                            0 => const _FanArt(),
                            1 => const _QueueArt(),
                            2 => const _GridArt(),
                            _ => const _NoticeArt(),
                          },
                          title: _steps[i].$1,
                          body: _steps[i].$2,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < _steps.length; i++)
                      AnimatedContainer(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: i == _page ? 22 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: i == _page ? C.accent : C.raised,
                          borderRadius: BorderRadius.circular(R.pill),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 28),
                Btn(
                  _last ? 'Allow notifications' : 'Next',
                  kind: BtnKind.primary,
                  expand: true,
                  loading: _asking,
                  onTap: _next,
                ),
                const SizedBox(height: 8),
                Btn(
                  _last ? 'Not now' : 'Skip',
                  kind: BtnKind.text,
                  onTap: _finish,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Art above, words below. The art scales down on short screens.
class _Step extends StatelessWidget {
  const _Step({required this.art, required this.title, required this.body});
  final Widget art;
  final String title, body;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ExcludeSemantics(
              child: SizedBox(
                height: (box.maxHeight - 180).clamp(160.0, 340.0),
                child: FittedBox(
                  child: SizedBox(
                    width: 340,
                    height: 340,
                    child: MediaQuery.withNoTextScaling(child: art),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 32),
            Text(title, style: T.heading, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            Text(
              body,
              style: T.sec.copyWith(fontSize: 16),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _poster(String seed, double w, double h) => ClipRRect(
  borderRadius: BorderRadius.circular(R.poster),
  child: SizedBox(width: w, height: h, child: ArtPlaceholder(seed)),
);

class _FanArt extends StatelessWidget {
  const _FanArt();

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      const Positioned(top: 8, child: LogoMark(size: 72)),
      Positioned(left: 24, top: 114, child: _poster('b', 140, 224)),
      Positioned(right: 24, top: 114, child: _poster('c', 140, 224)),
      Positioned(top: 84, child: _poster('a', 190, 256)),
    ],
  );
}

class _QueueArt extends StatelessWidget {
  const _QueueArt();

  Widget _row(String seed, String title, String eta, double value) => Container(
    margin: const EdgeInsets.symmetric(vertical: 8),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: C.surface,
      borderRadius: BorderRadius.circular(R.card),
    ),
    child: Row(
      children: [
        _poster(seed, 46, 62),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(title, style: T.row, maxLines: 1)),
                  Text(eta, style: T.meta.copyWith(color: C.accent)),
                ],
              ),
              const SizedBox(height: 16),
              Bar2(value),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      _row('d', 'The Long Static', '4 min', .72),
      _row('c', 'Glasswork', '21 min', .38),
      _row('e', 'The Ninth Floor', '1 min', .92),
    ],
  );
}

class _GridArt extends StatelessWidget {
  const _GridArt();

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final row in const [
            ['a', 'b', 'c'],
            ['d', 'e', 'a'],
          ])
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final s in row)
                  Padding(
                    padding: const EdgeInsets.all(5),
                    child: _poster(s, 100, 148),
                  ),
              ],
            ),
        ],
      ),
      Container(
        width: 64,
        height: 64,
        decoration: const BoxDecoration(
          color: C.accent,
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.add, size: 32, color: C.onAccent),
      ),
    ],
  );
}

class _NoticeArt extends StatelessWidget {
  const _NoticeArt();

  Widget _note(String kind, Color color, String text) => Container(
    margin: const EdgeInsets.symmetric(vertical: 7),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: C.surface,
      borderRadius: BorderRadius.circular(R.card),
    ),
    child: Row(
      children: [
        const LogoMark(size: 34),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(kind, style: T.label.copyWith(color: color)),
              const SizedBox(height: 4),
              Text(
                text,
                style: T.meta.copyWith(color: C.text),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      _note('Downloaded', C.success, 'Harbor Lights S1 E6 is ready to watch'),
      _note('Grabbed', C.accent, 'The Long Static S2 E5 sent to your client'),
      _note('Failed', C.error, 'Copper Sun has no video file'),
    ],
  );
}
