import 'package:material_ui/material_ui.dart';

import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/widgets/media_image.dart';
import '../../../app/widgets/pressable.dart';

/// A person's round photo (`booth` fill, `velvet` border), or their
/// initials when there is none. [ring] draws a 2 px ring over it (a
/// mouse hover or the keyboard's focus, docs/DESKTOP.md §4).
class PersonPhoto extends StatelessWidget {
  const PersonPhoto({
    super.key,
    required this.name,
    required this.imageUrl,
    this.size = defaultSize,
    this.ring,
  });

  final String name;
  final String? imageUrl;
  final double size;
  final Color? ring;

  static const defaultSize = 64.0;

  @override
  Widget build(BuildContext context) {
    final text = MarqueeText.of(context);
    final initials = name
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w.characters.first.toUpperCase())
        .join();
    return AnimatedContainer(
      duration: stateDuration(context),
      curve: Curves.easeOut,
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: context.palette.booth,
        border: Border.fromBorderSide(BorderSide(color: context.palette.velvet)),
      ),
      foregroundDecoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: ring ?? context.palette.velvetStrong.withAlpha(0),
          width: 2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: imageUrl == null
          ? Text(
              initials,
              style: text.label.copyWith(
                color: context.palette.dust,
                fontSize: size * 0.22,
              ),
            )
          : MediaImage(url: imageUrl),
    );
  }
}
