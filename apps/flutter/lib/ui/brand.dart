import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// The mark: a play button cut into a deck of three layers, drawn on a
/// 100 x 100 grid. Ordered bottom to top, the order they animate in.
final List<Path> logoLayers = [
  Path()
    ..moveTo(28, 64.5)
    ..lineTo(58, 64.5)
    ..cubicTo(65, 64.5, 66, 66.2, 59, 70.4)
    ..lineTo(31, 87)
    ..cubicTo(27, 89.5, 24, 88.5, 24, 83)
    ..lineTo(24, 68.5)
    ..cubicTo(24, 66, 25.5, 64.5, 28, 64.5)
    ..close(),
  Path()
    ..moveTo(28, 40)
    ..lineTo(67, 40)
    ..cubicTo(70, 40, 72, 40.8, 74.5, 42.3)
    ..lineTo(83, 47.4)
    ..cubicTo(87, 49.8, 87, 50.2, 83, 52.6)
    ..lineTo(74.5, 57.7)
    ..cubicTo(72, 59.2, 70, 60, 67, 60)
    ..lineTo(28, 60)
    ..cubicTo(25.5, 60, 24, 58.5, 24, 56)
    ..lineTo(24, 44)
    ..cubicTo(24, 41.5, 25.5, 40, 28, 40)
    ..close(),
  Path()
    ..moveTo(24, 17)
    ..cubicTo(24, 11.5, 27, 10.5, 31, 13)
    ..lineTo(59, 29.6)
    ..cubicTo(66, 33.8, 65, 35.5, 58, 35.5)
    ..lineTo(28, 35.5)
    ..cubicTo(25.5, 35.5, 24, 34, 24, 31.5)
    ..close(),
];

const logoTints = [Color(0xFF4666D6), Color(0xFF6E9BFF), Color(0xFFB4CCFF)];

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.opacity, this.shift, this.mono);
  final List<double> opacity, shift;
  final Color? mono;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    for (var i = 0; i < logoLayers.length; i++) {
      final color = mono ?? logoTints[i];
      canvas.drawPath(
        logoLayers[i].shift(Offset(shift[i], 0)),
        Paint()..color = color.withValues(alpha: opacity[i].clamp(0.0, 1.0)),
      );
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.mono != mono ||
      !_same(old.opacity, opacity) ||
      !_same(old.shift, shift);

  static bool _same(List<double> a, List<double> b) =>
      a[0] == b[0] && a[1] == b[1] && a[2] == b[2];
}

/// The logo. [opacity] and [shift] (in grid units) are per layer, bottom first.
class LogoMark extends StatelessWidget {
  const LogoMark({
    super.key,
    this.size = 32,
    this.mono,
    this.opacity = const [1, 1, 1],
    this.shift = const [0, 0, 0],
  });
  final double size;
  final Color? mono;
  final List<double> opacity, shift;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _MarkPainter(opacity, shift, mono),
  );
}

/// The app's loading indicator: the logo's layers light up bottom to top.
/// Holds still when the system asks for reduced motion.
class BrandLoader extends StatefulWidget {
  const BrandLoader({
    super.key,
    this.size = 56,
    this.mono,
    this.label = 'Loading',
  });
  final double size;
  final Color? mono;
  final String label;

  @override
  State<BrandLoader> createState() => _BrandLoaderState();
}

class _BrandLoaderState extends State<BrandLoader>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// 1 while layer [i] is lit, fading to .25 either side of its third.
  double _lit(int i) {
    var d = (_c.value - (i + .5) / 3).abs();
    if (d > .5) d = 1 - d;
    return 1 - .75 * (d * 3).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    child: AnimatedBuilder(
      animation: _c,
      builder: (context, _) => LogoMark(
        size: widget.size,
        mono: widget.mono,
        opacity: _c.isAnimating ? [_lit(0), _lit(1), _lit(2)] : const [1, 1, 1],
      ),
    ),
  );
}

/// Launch animation: the layers slide in bottom to top, then the name.
class AnimatedSplash extends StatefulWidget {
  const AnimatedSplash({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<AnimatedSplash> createState() => _AnimatedSplashState();
}

class _AnimatedSplashState extends State<AnimatedSplash>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) _c.value = 1;
    _c.forward().then((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _at(double from, double to, [Curve curve = Curves.easeOutCubic]) =>
      curve.transform(((_c.value - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: C.canvas,
    child: AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final layers = [
          for (var i = 0; i < 3; i++) _at(i * .15, i * .15 + .35),
        ];
        final name = _at(.65, 1);
        return Stack(
          alignment: Alignment.center,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: .7,
                  colors: [
                    C.accent.withValues(alpha: .16 * name),
                    C.accent.withValues(alpha: 0),
                  ],
                ),
              ),
              child: const SizedBox.expand(),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LogoMark(
                  size: 168,
                  opacity: layers,
                  shift: [for (final t in layers) -56 * (1 - t)],
                ),
                Opacity(
                  opacity: name,
                  child: Transform.translate(
                    offset: Offset(0, 16 * (1 - name)),
                    child: Column(
                      children: [
                        const SizedBox(height: 16),
                        Text('ArrDeck', style: T.title),
                        const SizedBox(height: 8),
                        Text('Your media servers, in one remote', style: T.sec),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
