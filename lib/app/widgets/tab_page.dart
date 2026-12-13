import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme/marquee_colors.dart';
import '../theme/marquee_text.dart';
import 'reading_width.dart';

/// The frame of a tab's first screen: the screen name in `displayLarge` at
/// the start edge (DESIGN.md §8), the responsive gutter, and [child] below.
/// With no [child], it shows a "Coming soon" note (screens built in later
/// phases).
class TabPage extends StatelessWidget {
  const TabPage({
    super.key,
    this.title,
    this.header,
    this.child,
    this.centeredWidth,
  });

  /// The screen name. Ignored when [header] is given.
  final String? title;

  /// Replaces the title (Home shows the logo instead).
  final Widget? header;

  final Widget? child;

  /// When the content is a column this wide, centred on a wide window
  /// ([ReadingWidth] with `centered`), the title lines up with it.
  final double? centeredWidth;

  @override
  Widget build(BuildContext context) {
    final text = MarqueeText.of(context);
    final gutter = MarqueeSpace.pageGutter(MediaQuery.sizeOf(context).width);
    final heading =
        header ??
        Semantics(
          header: true,
          child: Text(
            text.arabic ? title! : title!.toUpperCase(),
            style: text.displayLarge,
          ),
        );
    EdgeInsetsDirectional headingInsets(double width) {
      final sides = centeredWidth == null
          ? EdgeInsetsDirectional.only(start: gutter, end: gutter)
          : readingInsets(width, gutter, max: centeredWidth!, centered: true);
      return sides.copyWith(top: MarqueeSpace.xl, bottom: MarqueeSpace.l);
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, box) =>
                  Padding(padding: headingInsets(box.maxWidth), child: heading),
            ),
            Expanded(
              child:
                  child ??
                  Center(
                    child: Text(
                      AppLocalizations.of(context).comingSoon,
                      style: text.caption,
                    ),
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
