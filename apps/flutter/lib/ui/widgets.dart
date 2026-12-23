import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'brand.dart';

export 'brand.dart';
export 'skeleton.dart';

class ArrDeckBrand extends StatelessWidget {
  const ArrDeckBrand({super.key});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const LogoMark(size: 32),
      const SizedBox(width: 8),
      Text('ArrDeck', style: T.section),
    ],
  );
}

/// Rounded surface card. Depth comes from the fill, not a border.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.color = C.surface});
  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    borderRadius: BorderRadius.circular(R.card),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

/// A stack of rows, each in its own card.
class RowList extends StatelessWidget {
  const RowList({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < children.length; i++)
        Padding(
          key: children[i].key == null ? null : ValueKey(children[i].key),
          padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
          child: Panel(child: children[i]),
        ),
    ],
  );
}

class Tappable extends StatelessWidget {
  const Tappable({super.key, required this.child, this.onTap, this.padding});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      onTap: onTap,
      child: padding == null ? child : Padding(padding: padding!, child: child),
    ),
  );
}

/// Stand-in artwork palettes: top, bottom, sun.
const _art = [
  (Color(0xFF1F6B62), Color(0xFF0B211F), Color(0xFFFFD27A)),
  (Color(0xFF5B4692), Color(0xFF181230), Color(0xFFF2D4FF)),
  (Color(0xFF8A4B2A), Color(0xFF24130F), Color(0xFFF2B36B)),
  (Color(0xFF24506B), Color(0xFF0E1C2E), Color(0xFF7FD1E0)),
  (Color(0xFF7A3B4E), Color(0xFF220F17), Color(0xFFFFB3C1)),
  (Color(0xFF3D4A8C), Color(0xFF14172E), Color(0xFFC9B6FF)),
];

int _artIndex(String seed) {
  final h = seed.codeUnits.fold<int>(
    5381,
    (a, b) => ((a * 33) ^ b) & 0x3fffffff,
  );
  return ((h >> 7) ^ h) % _art.length;
}

Color posterColor(String seed) => _art[_artIndex(seed)].$1;

class _ArtPainter extends CustomPainter {
  _ArtPainter(this.index);
  final int index;

  @override
  void paint(Canvas canvas, Size size) {
    final (top, bottom, sun) = _art[index];
    final w = size.width, h = size.height;
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ).createShader(Offset.zero & size),
    );
    canvas.drawOval(
      Rect.fromLTWH(w * .5, h * .08, w * .62, w * .62),
      Paint()..color = sun.withValues(alpha: .85),
    );
    canvas.drawOval(
      Rect.fromLTWH(-w * .7, h * .62, w * 1.8, h * .9),
      Paint()..color = bottom.withValues(alpha: .9),
    );
  }

  @override
  bool shouldRepaint(_ArtPainter old) => old.index != index;
}

/// Artwork for a title with none: the same picture every time for [seed].
class ArtPlaceholder extends StatelessWidget {
  const ArtPlaceholder(this.seed, {super.key});
  final String seed;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _ArtPainter(_artIndex(seed)), size: Size.infinite);
}

class Poster extends StatelessWidget {
  const Poster({
    super.key,
    required this.url,
    required this.seed,
    this.width = 40,
    this.height,
    this.radius,
  });
  final String? url;
  final String seed;
  final double width;
  final double? height;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final h = height ?? width * 1.5;
    final fallback = SizedBox(
      width: width,
      height: h,
      child: ArtPlaceholder(seed),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(
        radius ??
            (width >= 90
                ? R.poster
                : width >= 56
                ? R.tile
                : 12),
      ),
      child: url == null || url!.isEmpty
          ? fallback
          : CachedNetworkImage(
              imageUrl: url!,
              width: width,
              height: h,
              fit: BoxFit.cover,
              placeholder: (_, _) => fallback,
              errorWidget: (_, _, _) => fallback,
              fadeInDuration: const Duration(milliseconds: 200),
            ),
    );
  }
}

/// A status in its own colour on a tinted pill.
class StatusPill extends StatelessWidget {
  const StatusPill(this.text, this.color, {super.key});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: C.soft(color),
      borderRadius: BorderRadius.circular(R.pill),
    ),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: T.meta.copyWith(color: color, fontWeight: FontWeight.w600),
    ),
  );
}

/// A circular icon button, at least 44 px across.
class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onTap,
    this.size = 44,
    this.color = C.raised,
    this.iconColor = C.text,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final Color color, iconColor;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: color,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox.square(
          dimension: size,
          child: Icon(icon, size: size * .5, color: iconColor),
        ),
      ),
    ),
  );
}

/// Plain coloured status text, no pill.
class StatusText extends StatelessWidget {
  const StatusText(this.text, this.color, {super.key, this.size = 12});
  final String text;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: T.meta.copyWith(color: color, fontSize: size),
  );
}

class Bar2 extends StatelessWidget {
  const Bar2(this.value, {super.key, this.color = C.accent});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: SizedBox(
      height: 6,
      child: Stack(
        children: [
          Container(color: C.raised),
          TweenAnimationBuilder<double>(
            tween: Tween(end: value.clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOut,
            builder: (_, v, _) => FractionallySizedBox(
              widthFactor: v,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.trailing, this.subtitle});
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: T.title),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle!, style: T.sec),
            ],
          ],
        ),
      ),
      ?trailing,
    ],
  );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing, this.onTrailing});
  final String title;
  final String? trailing;
  final VoidCallback? onTrailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(title, style: T.section),
        if (trailing != null)
          GestureDetector(
            onTap: onTrailing,
            child: Text(
              trailing!,
              style: onTrailing == null
                  ? T.sec
                  : T.sec.copyWith(color: C.accent),
            ),
          ),
      ],
    ),
  );
}

enum BtnKind { primary, secondary, text, danger }

class Btn extends StatelessWidget {
  const Btn(
    this.label, {
    super.key,
    this.onTap,
    this.kind = BtnKind.secondary,
    this.expand = false,
    this.compact = false,
    this.loading = false,
  });
  final String label;
  final VoidCallback? onTap;
  final BtnKind kind;
  final bool expand;
  final bool compact;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (kind) {
      BtnKind.primary => (C.accent, C.onAccent),
      BtnKind.secondary => (C.raised, C.text),
      BtnKind.text => (null, C.accent),
      BtnKind.danger => (C.errorSoft, C.error),
    };
    final enabled = onTap != null && !loading;
    return Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: Material(
        color: bg ?? Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: Container(
            constraints: BoxConstraints(minHeight: compact ? 36 : 52),
            width: expand ? double.infinity : null,
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 16 : 24,
              vertical: compact ? 6 : 10,
            ),
            alignment: expand ? Alignment.center : null,
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (loading)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: BrandLoader(
                      size: 22,
                      mono: kind == BtnKind.primary ? C.onAccent : null,
                    ),
                  ),
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: T.label.copyWith(
                      color: fg,
                      fontSize: compact ? 14 : 15,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class Field extends StatelessWidget {
  const Field({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.obscure = false,
    this.onChanged,
    this.helper,
    this.keyboard,
    this.autofocus = false,
  });
  final String label;
  final TextEditingController controller;
  final String? hint;
  final String? helper;
  final bool obscure;
  final bool autofocus;
  final TextInputType? keyboard;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => _Field(this);
}

class _Field extends StatefulWidget {
  const _Field(this.f);
  final Field f;
  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  late bool hidden = widget.f.obscure;
  final focus = FocusNode();

  @override
  void initState() {
    super.initState();
    focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.f;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(f.label, style: T.label.copyWith(color: C.secondary)),
        const SizedBox(height: 8),
        Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: C.surface,
            borderRadius: BorderRadius.circular(R.input),
            border: Border.all(
              color: focus.hasFocus ? C.accent : C.surface,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: f.controller,
                  focusNode: focus,
                  obscureText: hidden,
                  autofocus: f.autofocus,
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: f.keyboard,
                  onChanged: f.onChanged,
                  style: T.body,
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    isCollapsed: true,
                    hintText: f.hint,
                    hintStyle: T.body.copyWith(color: C.meta),
                  ),
                ),
              ),
              if (f.obscure)
                GestureDetector(
                  onTap: () => setState(() => hidden = !hidden),
                  child: Text(
                    hidden ? 'Show' : 'Hide',
                    style: T.sec.copyWith(color: C.accent),
                  ),
                ),
            ],
          ),
        ),
        if (f.helper != null) ...[
          const SizedBox(height: 8),
          Text(f.helper!, style: T.meta),
        ],
      ],
    );
  }
}

/// Dropdown styled as an input.
class Select<V> extends StatelessWidget {
  const Select({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });
  final String label;
  final V? value;
  final Map<V, String> items;
  final ValueChanged<V> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: T.label.copyWith(color: C.secondary)),
      const SizedBox(height: 8),
      Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(R.input),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<V>(
            value: value,
            isExpanded: true,
            dropdownColor: C.raised,
            borderRadius: BorderRadius.circular(R.input),
            icon: const Icon(
              Icons.keyboard_arrow_down,
              size: 20,
              color: C.secondary,
            ),
            style: T.body,
            items: [
              for (final e in items.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Text(e.value, style: T.body),
                ),
            ],
            onChanged: (v) {
              if (v != null) onChanged(v);
            },
          ),
        ),
      ),
    ],
  );
}

class Switch2 extends StatelessWidget {
  const Switch2({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => onChanged(!value),
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: 50,
      height: 30,
      padding: const EdgeInsets.all(4),
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: value ? C.accent : C.raised,
        borderRadius: BorderRadius.circular(R.pill),
      ),
      child: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: value ? C.onAccent : C.secondary,
          shape: BoxShape.circle,
        ),
      ),
    ),
  );
}

class ToggleRow extends StatelessWidget {
  const ToggleRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });
  final String title, subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: T.row),
              const SizedBox(height: 2),
              Text(subtitle, style: T.sec),
            ],
          ),
        ),
        Switch2(value: value, onChanged: onChanged),
      ],
    ),
  );
}

/// One pill in a row of choices.
class ChoicePill extends StatelessWidget {
  const ChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.meta,
  });
  final String label;
  final String? meta;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? C.onAccent : C.secondary;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? C.accent : C.raised,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              widthFactor: 1,
              child: Text.rich(
                TextSpan(
                  text: label,
                  style: T.label.copyWith(color: fg),
                  children: [
                    if (meta != null)
                      TextSpan(
                        text: '  $meta',
                        style: T.meta.copyWith(color: fg),
                      ),
                  ],
                ),
                maxLines: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A short set of choices as pills; scrolls if they don't fit.
class Segmented<V> extends StatelessWidget {
  const Segmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });
  final List<(V, String, int?)> options;
  final V value;
  final ValueChanged<V> onChanged;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            ChoicePill(
              label: options[i].$2,
              meta: options[i].$3?.toString(),
              selected: options[i].$1 == value,
              onTap: () => onChanged(options[i].$1),
            ),
          ],
        ],
      ),
    ),
  );
}

class CenterMessage extends StatelessWidget {
  const CenterMessage(this.title, {super.key, this.body, this.action});
  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LogoMark(size: 56, mono: C.raised),
          const SizedBox(height: 16),
          Text(title, style: T.section, textAlign: TextAlign.center),
          if (body != null) ...[
            const SizedBox(height: 8),
            Text(body!, style: T.sec, textAlign: TextAlign.center),
          ],
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    ),
  );
}

/// Round back button. [label] names where it goes, for screen readers.
class BackLink extends StatelessWidget {
  const BackLink(this.label, {super.key, this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    widthFactor: 1,
    heightFactor: 1,
    child: Semantics(
      label: label,
      child: RoundButton(
        icon: Icons.arrow_back,
        tooltip: 'Back',
        onTap: onTap ?? () => Navigator.of(context).maybePop(),
      ),
    ),
  );
}

void toast(
  BuildContext context,
  String message, {
  String? action,
  VoidCallback? onAction,
  bool error = false,
}) {
  final m = ScaffoldMessenger.maybeOf(context);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(
    SnackBar(
      backgroundColor: C.raised,
      elevation: 0,
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(R.input),
      ),
      duration: const Duration(seconds: 4),
      content: Row(
        children: [
          Icon(
            error ? Icons.error_outline : Icons.check,
            size: 18,
            color: error ? C.error : C.success,
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(message, style: T.secText)),
          if (action != null)
            GestureDetector(
              onTap: onAction,
              child: Text(action, style: T.sec.copyWith(color: C.accent)),
            ),
        ],
      ),
    ),
  );
}

String fmtSpeed(num bps) {
  final mb = bps / 1048576;
  if (mb >= 1) return '${mb.toStringAsFixed(1)} MB/s';
  return '${(bps / 1024).toStringAsFixed(0)} kB/s';
}

String fmtSize(num bytes) {
  const gb = 1073741824;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  return '${(bytes / 1048576).toStringAsFixed(0)} MB';
}

String fmtEta(int? secs) {
  if (secs == null) return '';
  if (secs >= 86400) return '${secs ~/ 86400} d';
  if (secs >= 3600) return '${secs ~/ 3600} h ${(secs % 3600) ~/ 60} min';
  return '${(secs / 60).ceil()} min';
}

/// A time of day in the device's 12- or 24-hour setting.
String timeOfDay(BuildContext context, DateTime t) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(t),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

String fmtClock(int secs) {
  final h = secs ~/ 3600, m = (secs % 3600) ~/ 60, s = secs % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

/// Pull-to-refresh with the brand loader instead of the platform spinner.
class Refreshable extends StatefulWidget {
  const Refreshable({super.key, required this.onRefresh, required this.child});
  final Future<void> Function()? onRefresh;
  final Widget child;

  @override
  State<Refreshable> createState() => _RefreshableState();
}

class _RefreshableState extends State<Refreshable> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    final onRefresh = widget.onRefresh;
    if (onRefresh == null) return widget.child;
    return Stack(
      children: [
        RefreshIndicator.noSpinner(
          onRefresh: onRefresh,
          onStatusChange: (status) {
            final show =
                status == RefreshIndicatorStatus.armed ||
                status == RefreshIndicatorStatus.snap ||
                status == RefreshIndicatorStatus.refresh;
            if (show != _show && mounted) setState(() => _show = show);
          },
          child: widget.child,
        ),
        if (_show)
          const Positioned(
            top: 8,
            left: 0,
            right: 0,
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: C.raised,
                  shape: BoxShape.circle,
                ),
                child: Padding(
                  padding: EdgeInsets.all(10),
                  child: BrandLoader(size: 28, label: 'Refreshing'),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Small refresh button for desktop headers, where there is no pull gesture.
class RefreshIcon extends StatelessWidget {
  const RefreshIcon({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Refresh',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: const Padding(
        padding: EdgeInsets.all(8),
        child: Icon(Icons.refresh, size: 20, color: C.secondary),
      ),
    ),
  );
}

/// Horizontally scrolling choice chips; stays tidy with any number of options.
class ChipScroller<V> extends StatefulWidget {
  const ChipScroller({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });
  final List<(V, String, String?)> options;
  final V value;
  final ValueChanged<V> onChanged;
  @override
  State<ChipScroller<V>> createState() => _ChipScrollerState<V>();
}

class _ChipScrollerState<V> extends State<ChipScroller<V>> {
  final keys = <V, GlobalKey>{};

  @override
  void didUpdateWidget(ChipScroller<V> old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _reveal();
  }

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final c = keys[widget.value]?.currentContext;
    if (c != null) {
      Scrollable.ensureVisible(
        c,
        duration: const Duration(milliseconds: 150),
        alignment: 0.5,
      );
    }
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: widget.options.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, i) {
        final (v, label, meta) = widget.options[i];
        return ChoicePill(
          key: keys.putIfAbsent(v, GlobalKey.new),
          label: label,
          meta: meta,
          selected: v == widget.value,
          onTap: () => widget.onChanged(v),
        );
      },
    ),
  );
}

/// Scrolling page body with phone or desktop padding.
class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.children,
    this.wide = false,
    this.controller,
    this.onRefresh,
  });
  final List<Widget> children;
  final bool wide;
  final ScrollController? controller;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) => Refreshable(
    onRefresh: onRefresh,
    child: ListView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: wide
          ? const EdgeInsets.fromLTRB(32, 28, 32, 32)
          : const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: children,
    ),
  );
}

/// Focused search box used by the search pages.
class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.onSubmitted,
    this.loading = false,
    this.autofocus = true,
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool loading, autofocus;

  @override
  Widget build(BuildContext context) => _FocusRing(
    child: Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          const Icon(Icons.search, size: 18, color: C.secondary),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              autofocus: autofocus,
              autocorrect: false,
              textInputAction: TextInputAction.search,
              onChanged: onChanged,
              onSubmitted: onSubmitted ?? onChanged,
              style: T.body,
              decoration: InputDecoration(
                border: InputBorder.none,
                isCollapsed: true,
                hintText: hint,
                hintStyle: T.body.copyWith(color: C.meta),
              ),
            ),
          ),
          if (loading) const BrandLoader(size: 24, label: 'Searching'),
        ],
      ),
    ),
  );
}

class _FocusRing extends StatefulWidget {
  const _FocusRing({required this.child});
  final Widget child;

  @override
  State<_FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<_FocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (v) => setState(() => _focused = v),
    child: Container(
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(R.input),
        border: Border.all(color: _focused ? C.accent : C.surface, width: 2),
      ),
      child: widget.child,
    ),
  );
}

/// "3 min ago", "5 hours ago", "2 days ago".
String fmtAgo(DateTime t, [DateTime? now]) {
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 48) return '${d.inHours} hours ago';
  return '${d.inDays} days ago';
}
