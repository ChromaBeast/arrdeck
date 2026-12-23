import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Sweeps a highlight across [child]'s opaque pixels every 1.2 s.
/// Holds still when the system asks for reduced motion.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});
  final Widget child;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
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

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) => !_c.isAnimating
          ? child!
          : ShaderMask(
              blendMode: BlendMode.srcATop,
              shaderCallback: (r) {
                final x = -1.5 + 3 * _c.value;
                return LinearGradient(
                  begin: Alignment(x - .6, -.2),
                  end: Alignment(x + .6, .2),
                  colors: const [
                    Color(0x00FFFFFF),
                    Color(0x14FFFFFF),
                    Color(0x00FFFFFF),
                  ],
                ).createShader(r);
              },
              child: child,
            ),
    ),
  );
}

/// One placeholder block. Fills the width when [width] is null.
class Bone extends StatelessWidget {
  const Bone({super.key, this.width, this.height = 14, this.radius = 8});
  final double? width;
  final double height, radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: C.raised,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

class _BoneCard extends StatelessWidget {
  const _BoneCard({this.art = const Size(48, 64)});
  final Size art;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: C.surface,
      borderRadius: BorderRadius.circular(R.card),
    ),
    child: Row(
      children: [
        Bone(width: art.width, height: art.height, radius: R.tile),
        const SizedBox(width: 14),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FractionallySizedBox(widthFactor: .65, child: Bone()),
              SizedBox(height: 10),
              FractionallySizedBox(widthFactor: .42, child: Bone(height: 12)),
              SizedBox(height: 12),
              Bone(height: 6, radius: 3),
            ],
          ),
        ),
      ],
    ),
  );
}

class _BoneChips extends StatelessWidget {
  const _BoneChips();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(bottom: 16),
    child: Wrap(
      spacing: 8,
      children: [
        Bone(width: 64, height: 38, radius: R.pill),
        Bone(width: 84, height: 38, radius: R.pill),
        Bone(width: 96, height: 38, radius: R.pill),
      ],
    ),
  );
}

// The skeletons below never scroll and size to the space they are given, so
// they can sit in a page body, a sliver adapter or a list without overflowing.

Widget _body(List<Widget> children) => Shimmer(
  child: SingleChildScrollView(
    physics: const NeverScrollableScrollPhysics(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    ),
  ),
);

/// Queue, wanted, requests, indexers, releases, search results, services.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 6, this.chips = false});
  final int count;
  final bool chips;

  @override
  Widget build(BuildContext context) => _body([
    if (chips) const _BoneChips(),
    for (var i = 0; i < count; i++) const _BoneCard(),
  ]);
}

/// Library and Discover poster grids.
class SkeletonGrid extends StatelessWidget {
  const SkeletonGrid({super.key, this.count = 9, this.chips = false});
  final int count;
  final bool chips;

  @override
  Widget build(BuildContext context) => _body([
    if (chips) const _BoneChips(),
    LayoutBuilder(
      builder: (context, box) {
        final columns = (box.maxWidth / 140).floor().clamp(3, 8);
        final w = (box.maxWidth - (columns - 1) * 8) / columns;
        return Wrap(
          spacing: 8,
          runSpacing: 16,
          children: [
            for (var i = 0; i < count; i++)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Bone(width: w, height: w * 1.5, radius: R.poster),
                  const SizedBox(height: 10),
                  Bone(width: w * .7, height: 12),
                ],
              ),
          ],
        );
      },
    ),
  ]);
}

class SkeletonHome extends StatelessWidget {
  const SkeletonHome({super.key});

  @override
  Widget build(BuildContext context) => _body(const [
    Bone(height: 288, radius: R.hero),
    SizedBox(height: 24),
    Bone(width: 150, height: 22),
    SizedBox(height: 16),
    _BoneCard(art: Size(56, 72)),
    _BoneCard(art: Size(56, 72)),
    _BoneCard(art: Size(56, 72)),
  ]);
}

/// The episode or detail block under a title page's header.
class SkeletonDetail extends StatelessWidget {
  const SkeletonDetail({super.key});

  @override
  Widget build(BuildContext context) => _body(const [
    Bone(height: 52, radius: R.pill),
    SizedBox(height: 20),
    Bone(height: 12),
    SizedBox(height: 10),
    FractionallySizedBox(widthFactor: .75, child: Bone(height: 12)),
    SizedBox(height: 20),
    _BoneCard(art: Size(40, 40)),
    _BoneCard(art: Size(40, 40)),
    _BoneCard(art: Size(40, 40)),
  ]);
}

class SkeletonCalendar extends StatelessWidget {
  const SkeletonCalendar({super.key});

  @override
  Widget build(BuildContext context) => _body(const [
    Bone(width: 90, height: 22),
    SizedBox(height: 16),
    _BoneCard(art: Size(56, 72)),
    _BoneCard(art: Size(56, 72)),
    _BoneCard(art: Size(56, 72)),
    _BoneCard(art: Size(56, 72)),
  ]);
}
