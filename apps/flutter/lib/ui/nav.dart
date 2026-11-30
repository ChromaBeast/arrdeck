import 'package:material_ui/material_ui.dart';

import '../src/rust/api/models.dart';
import '../theme.dart';

final shellNavKey = GlobalKey<NavigatorState>();

bool isWide(BuildContext c) => MediaQuery.sizeOf(c).width >= kBreakpoint;

/// Pushes inside the shell on wide layouts (sidebar stays), full screen on phones.
Future<R?> openPage<R>(BuildContext c, Widget page) {
  final nav = isWide(c)
      ? (shellNavKey.currentState ?? Navigator.of(c))
      : Navigator.of(c);
  return nav.push<R>(MaterialPageRoute(builder: (_) => page));
}

/// Dialog on wide layouts, bottom sheet on phones.
Future<R?> openOverlay<R>(
  BuildContext c,
  Widget Function(BuildContext) builder, {
  double width = 480,
}) {
  if (isWide(c)) {
    return showDialog<R>(
      context: c,
      barrierColor: Colors.black54,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: builder(ctx),
        ),
      ),
    );
  }
  return showModalBottomSheet<R>(
    context: c,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: C.surface,
    builder: builder,
  );
}

final _sub = RegExp(r'^S(\d+)E(\d+)(?:\s*·\s*(.*))?$');

/// "S02E05 · Dead Air" becomes "S2 E5, Dead Air"; movie years and album names get a label.
String prettySub(MediaKind? kind, String? sub) {
  if (sub == null || sub.isEmpty) return '';
  final m = _sub.firstMatch(sub);
  if (m != null) {
    final base = 'S${int.parse(m[1]!)} E${int.parse(m[2]!)}';
    return m[3] == null ? base : '$base, ${m[3]}';
  }
  return switch (kind) {
    MediaKind.movie =>
      'Movie, ${RegExp(r'^\d').hasMatch(sub) ? sub : sub[0].toLowerCase() + sub.substring(1)}',
    MediaKind.artist => '$sub, album',
    _ => sub,
  };
}

String pluralize(int n, String one, [String? many]) =>
    '$n ${n == 1 ? one : (many ?? '${one}s')}';
