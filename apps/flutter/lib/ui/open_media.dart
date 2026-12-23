import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../screens/detail.dart';
import '../src/rust/api/models.dart';
import 'nav.dart';
import 'widgets.dart';

/// Opens the library page of the *arr item [mediaId] on [serviceId].
Future<void> openLibraryItem(
  BuildContext context,
  WidgetRef ref, {
  required MediaKind kind,
  required String serviceId,
  required int mediaId,
  required String title,
}) async {
  try {
    final lib = await ref.read(libraryProvider(kind).future);
    final item = lib.items
        .where((m) => m.serviceId == serviceId && m.nativeId == mediaId)
        .firstOrNull;
    if (!context.mounted) return;
    if (item == null) {
      // A server that failed to answer leaves its titles out of the list.
      final failure = lib.errors
          .where((e) => e.serviceId == serviceId)
          .firstOrNull;
      toast(
        context,
        failure?.message ?? '$title isn’t in your library any more',
        error: true,
      );
      return;
    }
    openPage(context, DetailPage(item: item));
  } catch (e) {
    if (context.mounted) toast(context, errorText(e), error: true);
  }
}
