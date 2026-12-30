import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/marquee_colors.dart';
import '../../app/theme/marquee_text.dart';
import '../../app/theme/marquee_theme.dart';
import '../../core/diagnostics/desktop_reports.dart';
import '../../core/platform/app_dirs.dart' show appId;

/// What opens on Linux instead of the app after two bad starts
/// (docs/CRASHES.md §5.2, §6.10). The runner decides, draws it without the
/// graphics card and registers no plugin: any of those may be what crashes.
/// So nothing here may need one, or the settings, the library or mpv. It
/// deletes and resets nothing. Android's is `RecoveryScreen.kt`.
class RecoveryApp extends StatelessWidget {
  const RecoveryApp({super.key, required this.reports, required this.version});

  final DesktopReports reports;
  final String version;

  @override
  Widget build(BuildContext context) {
    final language = reports.language;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: buildMarqueeTheme(arabic: language == 'ar'),
      home: RecoveryScreen(reports: reports, version: version),
    );
  }
}

class RecoveryScreen extends StatefulWidget {
  const RecoveryScreen({
    super.key,
    required this.reports,
    required this.version,
  });

  final DesktopReports reports;
  final String version;

  @override
  State<RecoveryScreen> createState() => _RecoveryScreenState();
}

enum _Sending { no, now, sent, failed }

class _RecoveryScreenState extends State<RecoveryScreen> {
  static const _runner = MethodChannel('$appId/recovery');
  var _sending = _Sending.no;

  @override
  void initState() {
    super.initState();
    // With reports on it leaves without a press.
    if (widget.reports.on) unawaited(widget.reports.begin());
  }

  Future<void> _send() async {
    setState(() => _sending = _Sending.now);
    final sent = await widget.reports.sendAsked();
    if (!mounted) return;
    setState(() => _sending = sent ? _Sending.sent : _Sending.failed);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    final canSend = widget.reports.available;
    final said = switch (_sending) {
      _Sending.no => null,
      _Sending.now => l10n.recoverySending,
      _Sending.sent => l10n.recoverySent,
      _Sending.failed =>
        widget.reports.on ? l10n.recoveryLater : l10n.recoveryNotSent,
    };
    const wide = Size.fromHeight(52);
    void tryAgain() => unawaited(_runner.invokeMethod<void>('tryAgain'));
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(MarqueeSpace.xxl),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    l10n.recoveryTitle,
                    style: text.sectionTitle.copyWith(
                      color: context.palette.cream,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: MarqueeSpace.m),
                Text(
                  l10n.recoverySafe,
                  style: text.body,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: MarqueeSpace.xxl),
                if (canSend) ...[
                  FilledButton(
                    autofocus: true,
                    style: FilledButton.styleFrom(minimumSize: wide),
                    onPressed: switch (_sending) {
                      _Sending.no || _Sending.failed => _send,
                      _ => null,
                    },
                    child: Text(l10n.recoverySend),
                  ),
                  const SizedBox(height: MarqueeSpace.m),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: wide),
                    onPressed: tryAgain,
                    child: Text(l10n.recoveryTryAgain),
                  ),
                ] else
                  FilledButton(
                    autofocus: true,
                    style: FilledButton.styleFrom(minimumSize: wide),
                    onPressed: tryAgain,
                    child: Text(l10n.recoveryTryAgain),
                  ),
                if (said != null) ...[
                  const SizedBox(height: MarqueeSpace.l),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      said,
                      style: text.body,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
                const SizedBox(height: MarqueeSpace.xxl),
                Text(
                  l10n.recoveryNewest,
                  style: text.caption,
                  textAlign: TextAlign.center,
                ),
                Text(
                  widget.version,
                  style: text.caption,
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.ltr,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
