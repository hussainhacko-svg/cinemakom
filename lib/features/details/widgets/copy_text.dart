import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/widgets/pressable.dart';
import '../../../app/widgets/say.dart';
import '../../../app/widgets/word_fit_title.dart';

/// The page's title; a tap copies [title] as it's written, not the
/// uppercase [shown].
class CopyTitle extends StatelessWidget {
  const CopyTitle(
    this.title, {
    super.key,
    required this.shown,
    required this.style,
  });

  final String title;
  final String shown;
  final TextStyle style;

  static const _radius = BorderRadius.all(MarqueeRadius.card);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Semantics(
      container: true,
      onTapHint: l10n.copyTitleHint,
      child: Pressable(
        onTap: () => _copy(context, title, l10n.titleCopied),
        label: title,
        borderRadius: _radius,
        builder: (context, s) => DecoratedBox(
          position: DecorationPosition.foreground,
          // Outside, clear of the letters.
          decoration: BoxDecoration(
            borderRadius: _radius,
            border: s.focused
                ? Border.all(
                    color: context.palette.bulb,
                    width: 2,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  )
                : null,
          ),
          // A long word steps the size down instead of breaking in half.
          child: WordFitTitle(
            shown,
            style: s.pressed
                ? style.copyWith(color: context.palette.dust)
                : s.hovered
                ? style.copyWith(color: context.palette.bulb)
                : style,
          ),
        ),
      ),
    );
  }
}

/// The synopsis, four lines until expanded. Holding it copies all of it.
class Synopsis extends StatefulWidget {
  const Synopsis(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  State<Synopsis> createState() => _SynopsisState();
}

class _SynopsisState extends State<Synopsis> {
  bool _expanded = false;

  static const _lines = 4;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final style = widget.style;
    return LayoutBuilder(
      builder: (context, box) {
        final overflows = (TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: _lines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: box.maxWidth)).didExceedMaxLines;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              container: true,
              onLongPressHint: l10n.copyDescriptionHint,
              child: Pressable(
                onTap: null,
                onLongPress: () =>
                    _copy(context, widget.text, l10n.descriptionCopied),
                borderRadius: const BorderRadius.all(MarqueeRadius.card),
                // A tap does nothing, so Tab has no reason to stop here.
                focusable: false,
                ownNode: false,
                builder: (context, _) => Text(
                  widget.text,
                  style: style,
                  maxLines: _expanded ? null : _lines,
                  overflow: _expanded ? null : TextOverflow.ellipsis,
                ),
              ),
            ),
            if (overflows)
              TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 36),
                ),
                child: Text(_expanded ? l10n.showLess : l10n.showMore),
              ),
          ],
        );
      },
    );
  }
}

/// Copies [text] and says so with [message].
Future<void> _copy(BuildContext context, String text, String message) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) say(context, message);
}
