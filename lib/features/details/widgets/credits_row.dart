import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/navigation.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/widgets/pressable.dart';
import '../../../app/widgets/row_scroller.dart';
import '../../../app/widgets/section_header.dart';
import '../../../data/models/media_details.dart';
import '../../staff/widgets/person_photo.dart';

/// "Cast and crew": round photos (or initials) with name and role. A person
/// opens their page (`openPerson`).
class CreditsRow extends StatelessWidget {
  const CreditsRow({super.key, required this.details, required this.gutter});

  final MediaDetails details;
  final double gutter;

  static const _maxPeople = 16;
  static const _gap = 14.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final seen = <String>{};
    final people = [
      for (final p in [
        ...details.directors,
        ...details.actors,
        ...details.writers,
      ])
        if (seen.add(p.id)) p,
    ].take(_maxPeople).toList();
    if (people.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: MarqueeSpace.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.symmetric(horizontal: gutter),
            child: SectionHeader(title: l10n.castAndCrew),
          ),
          const SizedBox(height: MarqueeSpace.m),
          SizedBox(
            height: _Person.heightFor(MediaQuery.textScalerOf(context)),
            child: DesktopRowScroller(
              itemExtent: _Person.width,
              spacing: _gap,
              padding: gutter,
              // On the photos.
              arrowCenter: PersonPhoto.defaultSize / 2,
              builder: (context, controller) => ListView.separated(
                controller: controller,
                scrollDirection: Axis.horizontal,
                padding: EdgeInsetsDirectional.symmetric(horizontal: gutter),
                itemCount: people.length,
                separatorBuilder: (_, _) => const SizedBox(width: _gap),
                itemBuilder: (_, i) => _Person(credit: people[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Person extends StatelessWidget {
  const _Person({required this.credit});

  final StaffCredit credit;

  static const width = 76.0;

  /// The row's height: the photo, a two-line name (caption, 12 at 1.35)
  /// and the role (11 at 1.35), growing with the text size so a big font
  /// fits (1.3× overflowed the fixed 144 by 6 dp).
  static double heightFor(TextScaler scaler) {
    final grow =
        (scaler.scale(12) - 12) * 1.35 * 2 + (scaler.scale(11) - 11) * 1.35;
    return 144 + (grow > 0 ? grow.ceilToDouble() : 0);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    final role = switch (credit.role) {
      StaffRole.actor => l10n.roleActor,
      StaffRole.director => l10n.roleDirector,
      StaffRole.writer => l10n.roleWriter,
      StaffRole.other => '',
    };
    return Pressable(
      onTap: () => openPerson(context, credit),
      label: role.isEmpty ? credit.name : '${credit.name}, $role',
      borderRadius: const BorderRadius.all(MarqueeRadius.card),
      builder: (context, s) => SizedBox(
        width: width,
        child: Column(
          children: [
            // Like a poster (docs/DESKTOP.md §4): the keyboard's ring wins.
            PersonPhoto(
              name: credit.name,
              imageUrl: credit.imageUrl,
              ring: s.focused
                  ? context.palette.bulb
                  : s.pressed
                  ? context.palette.dust
                  : s.hovered
                  ? context.palette.velvetStrong
                  : null,
            ),
            const SizedBox(height: 6),
            AnimatedDefaultTextStyle(
              duration: stateDuration(context),
              curve: Curves.easeOut,
              style: text.caption
                  .copyWith(
                    color: s.hovered
                        ? context.palette.bulb
                        : context.palette.cream,
                  )
                  .withWeight(FontWeight.w600),
              child: Text(
                credit.name,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (role.isNotEmpty)
              // One line, as [heightFor] counts: at 2× text "Director" is
              // wider than the card, so it shrinks to fit.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  role,
                  maxLines: 1,
                  style: text.caption.copyWith(fontSize: 11),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
