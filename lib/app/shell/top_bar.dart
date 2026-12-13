import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/platform_info.dart';
import '../../features/downloads/download_flow.dart';
import '../../features/search/search_query.dart';
import '../brand/cinemakom_mark.dart';
import '../l10n/app_localizations.dart';
import '../theme/marquee_colors.dart';
import '../theme/marquee_text.dart';
import '../widgets/pressable.dart';
import 'nav_layout.dart';

/// The top bar's destinations, by the router's branch index.
abstract final class TopBarTabs {
  static const home = 0;
  static const search = 1;
  static const library = 2;
  static const downloads = 3;
  static const settings = 4;
  static const count = 5;
}

/// How the top bar uses its width: what shows, from the most room to the
/// least (each step drops one thing): the logo with its names and the
/// search field; the mark alone and the field; the mark and a search
/// button; the tabs alone, shrunk to fit (a huge text size on a 600 dp
/// window).
@immutable
class TopBarPlan {
  const TopBarPlan({
    required this.logo,
    required this.names,
    required this.searchField,
    required this.fieldWidth,
    required this.shrinkTabs,
  });

  /// The mark at the start.
  final bool logo;

  /// The names beside the mark (CINEMAKOM and سينماكم).
  final bool names;

  /// Search as a field (else a round button, and the Search page shows its
  /// own field).
  final bool searchField;
  final double fieldWidth;

  /// The tabs scale down to the room left.
  final bool shrinkTabs;
}

/// The plan for this window: [TopBarPlan] from the room each part needs,
/// measured with the user's text size.
TopBarPlan topBarPlan(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  final gutter = MarqueeSpace.pageGutter(width);
  final l10n = AppLocalizations.of(context);
  final style = MarqueeText.of(context).navTab;
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  double textWidth(String s) {
    final painter = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final w = painter.width;
    painter.dispose();
    return w;
  }

  final button = TopBar.buttonSize;
  // Room for the ring is kept even with nothing downloading, so a download
  // starting never changes the plan.
  final tabs =
      [l10n.navHome, l10n.navLibrary, l10n.navDownloads].fold(
        0.0,
        (a, l) => a + textWidth(l).ceilToDouble() + 2 * TopBar.tabPadding,
      ) +
      TopBar.ringGap +
      TopBar.ringSize +
      2 * TopBar.tabGap;
  final fixed = 2 * gutter + tabs + TopBar.endGap + button;
  final logoWidth = CinemakomLogo.widthFor(
    context,
    markSize: TopBar.markSize,
  ).ceilToDouble();
  TopBarPlan? withField(bool names) {
    final logo = names ? logoWidth : TopBar.markSize;
    final room = width - fixed - logo - TopBar.logoGap - TopBar.minSpace;
    if (room < TopBar.minFieldWidth) return null;
    return TopBarPlan(
      logo: true,
      names: names,
      searchField: true,
      fieldWidth: room.clamp(TopBar.minFieldWidth, TopBar.maxFieldWidth),
      shrinkTabs: false,
    );
  }

  final full = withField(true) ?? withField(false);
  if (full != null) return full;
  final markOnly =
      fixed +
      TopBar.markSize +
      TopBar.logoGap +
      TopBar.minSpace +
      button +
      TopBar.endGap;
  return TopBarPlan(
    logo: width >= markOnly,
    names: false,
    searchField: false,
    fieldWidth: 0,
    shrinkTabs: width < markOnly,
  );
}

/// Whether the top bar holds the search field here, so the Search page
/// leaves its own out.
bool searchInTopBar(BuildContext context) =>
    navLayoutOf(context) == NavLayout.top && topBarPlan(context).searchField;

/// The navigation on desktop and tablets (DESIGN.md §5, the owner's choice
/// A, 2026-12-08): a bar across the top of the window, on `night` with a
/// `booth` line under it. The logo at the start, Home · Library · Downloads
/// as text tabs, then Search as a field and Settings as a gear at the end.
/// Downloads carries a progress ring while something downloads.
class TopBar extends ConsumerWidget {
  const TopBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.searchFocus,
    required this.onSearch,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// The search field's focus (Ctrl+F and `/` focus it).
  final FocusNode searchFocus;

  /// Typing, Enter or a click in the field: Search's results show. With
  /// `true` the field keeps the focus (typing, a click); Enter leaves it.
  final ValueChanged<bool> onSearch;

  /// The bar's height, below the system's status bar on a tablet.
  static const height = 76.0;

  /// Tabs, the field and the round buttons: 40 tall for a mouse, 44 on a
  /// touch screen (DESIGN.md §3's least touch target).
  static double get buttonSize => isMobile ? 44 : 40;

  static const markSize = 36.0;
  static const logoGap = MarqueeSpace.xxxl;
  static const tabPadding = MarqueeSpace.l;
  static const tabGap = MarqueeSpace.xs;
  static const ringSize = 18.0;
  static const ringGap = MarqueeSpace.s;

  /// The least room between the tabs and the search field.
  static const minSpace = MarqueeSpace.xxl;
  static const minFieldWidth = 220.0;
  static const maxFieldWidth = 340.0;

  /// Between the search field and Settings.
  static const endGap = MarqueeSpace.m;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final plan = topBarPlan(context);
    final gutter = MarqueeSpace.pageGutter(MediaQuery.sizeOf(context).width);
    final downloading = ref.watch(downloadingProvider);
    Widget tab(int index, String label) => _BarTab(
      label: label,
      index: index,
      selected: selectedIndex == index,
      busy: index == TopBarTabs.downloads && downloading,
      onTap: () => onSelected(index),
    );
    Widget tabs = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: tabGap,
      children: [
        tab(TopBarTabs.home, l10n.navHome),
        tab(TopBarTabs.library, l10n.navLibrary),
        tab(TopBarTabs.downloads, l10n.navDownloads),
      ],
    );
    final search = plan.searchField
        ? _SearchField(
            width: plan.fieldWidth,
            current: selectedIndex == TopBarTabs.search,
            focus: searchFocus,
            onSearch: onSearch,
          )
        : _BarButton(
            icon: Icons.search,
            label: l10n.navSearch,
            index: TopBarTabs.search,
            selected: selectedIndex == TopBarTabs.search,
            onTap: () => onSelected(TopBarTabs.search),
          );
    final settings = _BarButton(
      icon: Icons.settings_outlined,
      label: l10n.navSettings,
      index: TopBarTabs.settings,
      selected: selectedIndex == TopBarTabs.settings,
      onTap: () => onSelected(TopBarTabs.settings),
    );
    if (plan.shrinkTabs) {
      tabs = Expanded(
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: FittedBox(fit: BoxFit.scaleDown, child: tabs),
        ),
      );
    }
    return Material(
      color: context.palette.night,
      shape: Border(bottom: BorderSide(color: context.palette.booth)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: height),
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(
            horizontal: gutter,
            vertical: MarqueeSpace.l,
          ),
          child: Row(
            children: [
              if (plan.logo) ...[
                plan.names
                    ? const CinemakomLogo(markSize: markSize)
                    : const CinemakomMark(size: markSize),
                const SizedBox(width: logoGap),
              ],
              tabs,
              if (plan.shrinkTabs)
                const SizedBox(width: minSpace)
              else
                const Spacer(),
              search,
              const SizedBox(width: endGap),
              settings,
            ],
          ),
        ),
      ),
    );
  }
}

/// A screen reader's "Tab 2 of 5" for [index].
String _position(BuildContext context, int index) =>
    MaterialLocalizations.of(context)
        .tabLabel(tabIndex: index + 1, tabCount: TopBarTabs.count);

/// The shape of everything in the bar: Apple's continuous corners, as the
/// phone's bar (DESIGN.md §5).
RoundedSuperellipseBorder _pill(double height, {BorderSide? side}) =>
    RoundedSuperellipseBorder(
      borderRadius: BorderRadius.all(Radius.circular(height / 2)),
      side: side ?? BorderSide.none,
    );

/// The keyboard's ring (2 px `bulb`), clear until focused.
ShapeDecoration _ring(
  BuildContext context,
  double height,
  bool focused,
) => ShapeDecoration(
  shape: _pill(
    height,
    side: BorderSide(
      color: focused ? context.palette.bulb : context.palette.bulb.withAlpha(0),
      width: 2,
    ),
  ),
);

/// Colours that change over [stateDuration] (DESIGN.md §5: 150 ms).
class _Colors extends StatelessWidget {
  const _Colors({required this.fill, required this.fg, required this.builder});

  final Color fill;
  final Color fg;
  final Widget Function(BuildContext context, Color fill, Color fg) builder;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<Color?>(
    tween: ColorTween(end: fill),
    duration: stateDuration(context),
    curve: Curves.easeOut,
    builder: (context, fill, _) => TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: fg),
      duration: stateDuration(context),
      curve: Curves.easeOut,
      builder: (context, fg, _) => builder(context, fill!, fg!),
    ),
  );
}

/// A text tab: current, a `boothRaised` pill with a `bulb` name; hovered,
/// a `booth` pill with a `cream` name; otherwise the name in `dust`.
class _BarTab extends StatelessWidget {
  const _BarTab({
    required this.label,
    required this.index,
    required this.selected,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final int index;
  final bool selected;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = MarqueeText.of(context);
    final l10n = AppLocalizations.of(context);
    final size = TopBar.buttonSize;
    final name = busy ? '$label, ${l10n.navDownloading}' : label;
    return Semantics(
      selected: selected,
      child: Pressable(
        onTap: onTap,
        label: '$name\n${_position(context, index)}',
        borderRadius: pillRadius,
        builder: (context, s) => _Colors(
          fill: selected
              ? (s.pressed ? context.palette.velvet : context.palette.boothRaised)
              : s.pressed
              ? context.palette.boothRaised
              : s.hovered
              ? context.palette.booth
              : context.palette.booth.withAlpha(0),
          fg: selected
              ? context.palette.bulb
              : s.hovered || s.pressed
              ? context.palette.cream
              : context.palette.dust,
          // Ink, so a tablet's ripple shows over the pill.
          builder: (context, fill, fg) => Container(
            constraints: BoxConstraints(minHeight: size),
            foregroundDecoration: _ring(context, size, s.focused),
            child: Ink(
              decoration: ShapeDecoration(color: fill, shape: _pill(size)),
              padding: const EdgeInsets.symmetric(
                horizontal: TopBar.tabPadding,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: text.navTab.copyWith(color: fg),
                  ),
                  if (busy) ...[
                    const SizedBox(width: TopBar.ringGap),
                    const _DownloadRing(),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A round button for Settings (and Search, in a window too narrow for the
/// field): `booth` with a `velvet` border; hovered, `boothRaised` with a
/// `cream` icon; current, `boothRaised` with a `bulb` icon and a
/// `velvetStrong` border.
class _BarButton extends StatelessWidget {
  const _BarButton({
    required this.icon,
    required this.label,
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final size = TopBar.buttonSize;
    return Semantics(
      selected: selected,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Pressable(
          onTap: onTap,
          label: '$label\n${_position(context, index)}',
          borderRadius: pillRadius,
          builder: (context, s) => _Colors(
            fill: s.pressed
                ? context.palette.velvet
                : selected || s.hovered
                ? context.palette.boothRaised
                : context.palette.booth,
            fg: selected
                ? context.palette.bulb
                : s.hovered || s.pressed
                ? context.palette.cream
                : context.palette.dust,
            builder: (context, fill, fg) => Container(
              width: size,
              height: size,
              foregroundDecoration: _ring(context, size, s.focused),
              child: Ink(
                decoration: ShapeDecoration(
                  color: fill,
                  shape: _pill(
                    size,
                    side: BorderSide(
                      color: selected
                          ? context.palette.velvetStrong
                          : context.palette.velvet,
                    ),
                  ),
                ),
                child: Icon(icon, size: 20, color: fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Search in the bar: a `booth` field with a `velvet` border (`velvetStrong`
/// under the mouse, `bulb` while Search is the current tab or it has the
/// focus) and a `/` key hint on desktop. Its text is Search's
/// ([searchQueryProvider]): typing or Enter shows the results.
class _SearchField extends ConsumerStatefulWidget {
  const _SearchField({
    required this.width,
    required this.current,
    required this.focus,
    required this.onSearch,
  });

  final double width;
  final bool current;
  final FocusNode focus;
  final ValueChanged<bool> onSearch;

  @override
  ConsumerState<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends ConsumerState<_SearchField> {
  bool _hovered = false;

  OutlineInputBorder _border(Color color, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(TopBar.buttonSize / 2)),
        borderSide: BorderSide(color: color, width: width),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    final query = ref.watch(searchQueryProvider);
    final size = TopBar.buttonSize;
    final idle = _border(
      widget.current
          ? context.palette.bulb
          : _hovered
          ? context.palette.velvetStrong
          : context.palette.velvet,
    );
    return SizedBox(
      width: widget.width,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: ListenableBuilder(
          listenable: Listenable.merge([query, widget.focus]),
          builder: (context, _) {
            final Widget? end;
            if (query.hasText) {
              // Not a Tab stop: the bar keeps its five (Tab goes from the
              // field to Settings), and a click leaves the focus where it
              // was. The keyboard clears with Ctrl+A and Backspace.
              end = ExcludeFocus(
                child: IconButton(
                  tooltip: l10n.clearSearch,
                  onPressed: query.clear,
                  iconSize: 18,
                  icon: Icon(Icons.close, color: context.palette.dust),
                ),
              );
            } else if (isDesktop && !widget.focus.hasFocus) {
              end = const _KeyHint('/');
            } else {
              end = null;
            }
            return TextField(
              key: const ValueKey('top-bar-search'),
              controller: query.controller,
              focusNode: widget.focus,
              onTap: () => widget.onSearch(true),
              onChanged: (_) => widget.onSearch(true),
              onSubmitted: (value) {
                query.remember(value);
                widget.onSearch(false);
              },
              textInputAction: TextInputAction.search,
              textAlignVertical: TextAlignVertical.center,
              style: text.body.copyWith(color: context.palette.cream),
              decoration: InputDecoration(
                isDense: true,
                hintText: l10n.searchHint,
                hintMaxLines: 1,
                contentPadding: const EdgeInsetsDirectional.symmetric(
                  vertical: MarqueeSpace.s,
                ),
                // The icons' boxes set the field's height: the bar's size.
                prefixIcon: Icon(
                  Icons.search,
                  size: 18,
                  color: context.palette.dust,
                ),
                prefixIconConstraints: BoxConstraints(
                  minWidth: size,
                  minHeight: size,
                ),
                suffixIcon: end,
                suffixIconConstraints: BoxConstraints(
                  minWidth: size,
                  minHeight: size,
                ),
                border: idle,
                enabledBorder: idle,
                focusedBorder: _border(context.palette.bulb, width: 1.5),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A key cap: `/` focuses the field.
class _KeyHint extends StatelessWidget {
  const _KeyHint(this.glyph);

  final String glyph;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    // Its own size, not the field's: a cap sized to its key.
    child: Center(
      widthFactor: 1,
      heightFactor: 1,
      child: Container(
        constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: ShapeDecoration(
          shape: RoundedSuperellipseBorder(
            borderRadius: const BorderRadius.all(MarqueeRadius.thumb),
            side: BorderSide(color: context.palette.velvet),
          ),
        ),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(glyph, style: MarqueeText.of(context).caption),
        ),
      ),
    ),
  );
}

/// How far the downloads have got, together: a `bulb` arc on a `velvet`
/// track, from the top, clockwise.
class _DownloadRing extends ConsumerWidget {
  const _DownloadRing();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final percent = ref.watch(downloadingPercentProvider) ?? 0;
    return SizedBox.square(
      key: const ValueKey('top-bar-ring'),
      dimension: TopBar.ringSize,
      child: CustomPaint(
        painter: _RingPainter(
          percent / 100,
          track: context.palette.velvet,
          arc: context.palette.bulb,
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.fraction, {required this.track, required this.arc});

  final double fraction;
  final Color track;
  final Color arc;

  static const _stroke = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(_stroke / 2 + 0.5);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke;
    canvas.drawArc(
      rect,
      0,
      2 * 3.141592653589793,
      false,
      paint..color = track,
    );
    if (fraction <= 0) return;
    canvas.drawArc(
      rect,
      -3.141592653589793 / 2,
      2 * 3.141592653589793 * fraction,
      false,
      paint
        ..color = arc
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.track != track || old.arc != arc;
}

/// The top bar over the page. It stays on screen, as the phone's tab bar
/// does (owner, 2026-12-08: the bar that slid away on scroll felt funky).
/// On a tablet it sits under the status bar.
class TopBarFrame extends StatelessWidget {
  const TopBarFrame({super.key, required this.bar, required this.page});

  final Widget bar;
  final Widget page;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.palette.night,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: MediaQuery.paddingOf(context).top),
          bar,
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: page,
            ),
          ),
        ],
      ),
    );
  }
}
