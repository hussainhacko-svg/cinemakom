import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/widgets/context_menu.dart';
import '../../../app/widgets/media_image.dart';
import '../../../app/widgets/page_end.dart';
import '../../../app/widgets/pressable.dart';

/// A `booth` row (radius 12) with a 48 × 72 poster.
class DownloadTile extends StatelessWidget {
  const DownloadTile({
    super.key,
    required this.posterUrl,
    required this.children,
    this.onTap,
    this.onMenu,
    this.menu,
    this.trailing = const [],
    this.posterWidth = 48,
  });

  final double posterWidth;
  final String? posterUrl;
  final List<Widget> children;
  final VoidCallback? onTap;

  /// A long press (and a phone's right-click): the picker.
  final VoidCallback? onMenu;

  /// Desktop: the same choices at the pointer (decision 12).
  final FutureOr<List<ContextMenuItem>> Function()? menu;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(bottom: MarqueeSpace.s),
    child: Material(
      color: context.palette.booth,
      borderRadius: const BorderRadius.all(MarqueeRadius.card),
      child: Pressable(
        borderRadius: const BorderRadius.all(MarqueeRadius.card),
        onTap: onTap,
        onLongPress: onMenu,
        onSecondaryTap: onMenu,
        menu: menu,
        builder: (context, s) => StateLayer(
          states: s,
          child: Padding(
            padding: const EdgeInsets.all(MarqueeSpace.s),
            child: Row(
              children: [
                SizedBox(
                  width: posterWidth,
                  height: posterWidth * 1.5,
                  child: MediaImage(
                    url: posterUrl,
                    borderRadius: const BorderRadius.all(MarqueeRadius.thumb),
                  ),
                ),
                const SizedBox(width: MarqueeSpace.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: children,
                  ),
                ),
                ...trailing,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class DownloadsEmpty extends StatelessWidget {
  const DownloadsEmpty(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => AboveBottomBar(
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(MarqueeSpace.xxl),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: MarqueeText.of(context).body,
        ),
      ),
    ),
  );
}
