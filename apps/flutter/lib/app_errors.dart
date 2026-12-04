import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'theme.dart';

final _feedbackUri = Uri.parse(
  'https://github.com/ChromaBeast/arrdeck/issues/new',
);

/// Opens a new issue on the project's tracker, the contact the privacy policy names.
Future<bool> sendFeedback() async {
  try {
    return await launchUrl(_feedbackUri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// Replaces the red error screen in release builds with a calm message, so one
/// broken widget doesn't fill the screen with a stack trace.
void installErrorFallback() {
  if (kDebugMode) return;
  ErrorWidget.builder = (details) => const _BrokenPart();
}

class _BrokenPart extends StatelessWidget {
  const _BrokenPart();

  @override
  Widget build(BuildContext context) => Container(
    color: C.canvas,
    alignment: Alignment.center,
    padding: const EdgeInsets.all(16),
    child: Text(
      'This part of the screen couldn’t load. Go back and try again.',
      style: T.sec,
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    ),
  );
}

/// Shown when the native core can't start (a broken install or an unsupported
/// device), in place of a blank screen.
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ArrDeck',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('ArrDeck couldn’t start', style: T.title),
                const SizedBox(height: 12),
                Text(
                  'Restart the app. If this keeps happening, reinstall ArrDeck '
                  'or report the problem so we can fix it.',
                  style: T.sec,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                TextButton(
                  onPressed: sendFeedback,
                  child: const Text('Report a problem'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
