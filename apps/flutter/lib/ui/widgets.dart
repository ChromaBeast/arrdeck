import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

class ArrDeckBrand extends StatelessWidget {
  const ArrDeckBrand({super.key});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Image.asset(
        'assets/brand/arrdeck-icon.png',
        width: 28,
        height: 28,
        excludeFromSemantics: true,
      ),
      const SizedBox(width: 8),
      Text('ArrDeck', style: T.label),
    ],
  );
}

/// Bordered surface panel, 8 px radius, no shadow.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.color = C.surface});
  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: C.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

/// One bordered panel with hairline dividers between rows.
class RowList extends StatelessWidget {
  const RowList({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final out = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) out.add(const Divider(height: 1, thickness: 1, color: C.line));
      out.add(children[i]);
    }
    return Panel(
      child: Column(mainAxisSize: MainAxisSize.min, children: out),
    );
  }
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

const _posterColors = [
  Color(0xFF3A4756),
  Color(0xFF4A3F46),
  Color(0xFF5E4533),
  Color(0xFF5D6B63),
  Color(0xFF2F4747),
  Color(0xFF454766),
];

Color posterColor(String seed) =>
    _posterColors[seed.codeUnits.fold<int>(7, (a, b) => (a * 31 + b) & 0xffff) %
        _posterColors.length];

class Poster extends StatelessWidget {
  const Poster({
    super.key,
    required this.url,
    required this.seed,
    this.width = 40,
    this.height,
  });
  final String? url;
  final String seed;
  final double width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final h = height ?? width * 1.5;
    final fallback = Container(
      width: width,
      height: h,
      color: posterColor(seed),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: url == null || url!.isEmpty
          ? fallback
          : CachedNetworkImage(
              imageUrl: url!,
              width: width,
              height: h,
              fit: BoxFit.cover,
              placeholder: (_, _) => fallback,
              errorWidget: (_, _, _) => fallback,
              fadeInDuration: const Duration(milliseconds: 120),
            ),
    );
  }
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
    borderRadius: BorderRadius.circular(1),
    child: SizedBox(
      height: 2,
      child: Stack(
        children: [
          Container(color: C.line),
          FractionallySizedBox(
            widthFactor: value.clamp(0.0, 1.0),
            child: Container(color: color),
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
    final (bg, fg, border) = switch (kind) {
      BtnKind.primary => (C.accent, C.onAccent, null),
      BtnKind.secondary => (C.raised, C.text, C.line),
      BtnKind.text => (null, C.accent, null),
      BtnKind.danger => (null, C.error, C.error),
    };
    final enabled = onTap != null && !loading;
    return Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: Material(
        color: bg ?? Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: border == null ? BorderSide.none : BorderSide(color: border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: enabled ? onTap : null,
          child: Container(
            constraints: BoxConstraints(minHeight: compact ? 32 : 48),
            width: expand ? double.infinity : null,
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 12 : 20,
              vertical: compact ? 6 : 10,
            ),
            alignment: expand ? Alignment.center : null,
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (loading)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: C.secondary,
                      ),
                    ),
                  ),
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: T.label.copyWith(
                      color: fg,
                      fontSize: compact ? 14 : 16,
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
        Text(f.label, style: T.secText),
        const SizedBox(height: 8),
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: C.surface,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: focus.hasFocus ? C.accent : C.line,
              width: focus.hasFocus ? 2 : 1,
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
      Text(label, style: T.secText),
      const SizedBox(height: 8),
      Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: C.line),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<V>(
            value: value,
            isExpanded: true,
            dropdownColor: C.raised,
            borderRadius: BorderRadius.circular(6),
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
      duration: const Duration(milliseconds: 120),
      width: 44,
      height: 26,
      padding: const EdgeInsets.all(3),
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: value ? C.accent : C.raised,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: value ? C.accent : C.line),
      ),
      child: Container(
        width: 20,
        height: 20,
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

/// Segmented control: a bordered panel with the selected segment raised.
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
  Widget build(BuildContext context) => Panel(
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: Row(
        children: [
          for (final (v, label, count) in options)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(v),
                child: Container(
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: v == value ? C.raised : null,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text.rich(
                    TextSpan(
                      text: label,
                      style: T.secText.copyWith(
                        color: v == value ? C.text : C.secondary,
                      ),
                      children: [
                        if (count != null)
                          TextSpan(
                            text: '  $count',
                            style: T.sec.copyWith(color: C.meta),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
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
          Text(title, style: T.row, textAlign: TextAlign.center),
          if (body != null) ...[
            const SizedBox(height: 8),
            Text(body!, style: T.sec, textAlign: TextAlign.center),
          ],
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}

class BackLink extends StatelessWidget {
  const BackLink(this.label, {super.key, this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tappable(
    onTap: onTap ?? () => Navigator.of(context).maybePop(),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.chevron_left, size: 22, color: C.accent),
          Text(label, style: T.body.copyWith(color: C.accent)),
        ],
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
      backgroundColor: C.surface,
      elevation: 0,
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: C.line),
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

/// Pull-to-refresh wrapper in the app's colours.
class Refreshable extends StatelessWidget {
  const Refreshable({super.key, required this.onRefresh, required this.child});
  final Future<void> Function()? onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) => onRefresh == null
      ? child
      : RefreshIndicator(
          color: C.accent,
          backgroundColor: C.raised,
          onRefresh: onRefresh!,
          child: child,
        );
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
        final on = v == widget.value;
        return GestureDetector(
          key: keys.putIfAbsent(v, GlobalKey.new),
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onChanged(v),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? C.raised : C.surface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: on ? C.meta : C.line),
            ),
            child: Text.rich(
              TextSpan(
                text: label,
                style: T.secText.copyWith(color: on ? C.text : C.secondary),
                children: [
                  if (meta != null) TextSpan(text: '  $meta', style: T.meta),
                ],
              ),
            ),
          ),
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
  Widget build(BuildContext context) => Container(
    height: 48,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: C.surface,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: C.accent, width: 2),
    ),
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
        if (loading)
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: C.secondary,
            ),
          ),
      ],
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
