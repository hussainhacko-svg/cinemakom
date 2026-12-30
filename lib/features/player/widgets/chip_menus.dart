import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/shell/app_shell.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/theme/marquee_theme.dart';
import '../../../app/widgets/menu_title.dart';
import '../../../app/widgets/pressable.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/storage/preferences.dart';
import '../../../data/models/playback_request.dart';
import '../../settings/settings_labels.dart'
    show subtitleBackgroundLabel, subtitlePositionLabel, subtitleSizeLabel;
import '../player_controller.dart';
import '../player_labels.dart';
import '../subtitle_direction.dart';
import '../sync_hold.dart';
import 'controls_overlay.dart' show PlayerButtonLook, playerButtonStyle;

/// The player's menus (PLAYER.md §8): a bottom sheet below 600 dp, and from
/// 600 dp a popover under the chip that opened it, so the video stays in
/// view. Playback goes on while a menu is open. [width] is the popover's
/// widest size.
Future<T?> showPlayerMenu<T>(
  BuildContext context, {
  required Rect anchor,
  required WidgetBuilder builder,
  double width = 340,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  if (MediaQuery.sizeOf(context).width < Breakpoints.wide) {
    return showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: builder,
    );
  }
  return navigator.push(
    _PopoverRoute<T>(
      anchor: anchor,
      width: width,
      builder: builder,
      textDirection: Directionality.of(context),
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    ),
  );
}

/// Where [context]'s widget sits on screen: the anchor for a popover.
Rect anchorOf(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

class _PopoverRoute<T> extends PopupRoute<T> {
  _PopoverRoute({
    required this.anchor,
    required this.width,
    required this.builder,
    required this.textDirection,
    required this.barrierLabel,
  });

  final Rect anchor;
  final double width;
  final WidgetBuilder builder;
  final TextDirection textDirection;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 150);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => CustomSingleChildLayout(
    delegate: _PopoverLayout(
      anchor: anchor,
      width: width,
      textDirection: textDirection,
      padding: MediaQuery.paddingOf(context),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.palette.booth,
          border: Border.all(color: context.palette.velvet),
          borderRadius: const BorderRadius.all(MarqueeRadius.card),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: MarqueeSpace.m),
          child: Builder(builder: builder),
        ),
      ),
    ),
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(
    opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
    child: child,
  );
}

/// Below the anchor, lined up with its end edge, kept on screen.
class _PopoverLayout extends SingleChildLayoutDelegate {
  const _PopoverLayout({
    required this.anchor,
    required this.width,
    required this.textDirection,
    required this.padding,
  });

  static const _gap = MarqueeSpace.s;
  static const _margin = MarqueeSpace.l;

  final Rect anchor;
  final double width;
  final TextDirection textDirection;
  final EdgeInsets padding;

  double _top(Size size) {
    final below = anchor.bottom + _gap;
    // Too little room under the anchor (a chip low on the screen): use the
    // whole height instead.
    return size.height - below - _margin - padding.bottom < 200
        ? _margin + padding.top
        : below;
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    final maxWidth = size.width - 2 * _margin - padding.horizontal;
    return BoxConstraints(
      maxWidth: maxWidth < width ? maxWidth : width,
      maxHeight: size.height - _top(size) - _margin - padding.bottom,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final x = textDirection == TextDirection.ltr
        ? anchor.right - childSize.width
        : anchor.left;
    final minX = _margin + padding.left;
    final maxX = size.width - _margin - padding.right - childSize.width;
    return Offset(x.clamp(minX, maxX < minX ? minX : maxX), _top(size));
  }

  @override
  bool shouldRelayout(_PopoverLayout old) =>
      anchor != old.anchor ||
      width != old.width ||
      textDirection != old.textDirection ||
      padding != old.padding;
}

// -----------------------------------------------------------------------------
// Menu content

/// A menu's frame: its title, then [children], scrolling when they don't
/// fit.
class PlayerMenu extends StatelessWidget {
  const PlayerMenu({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsetsDirectional.only(bottom: MarqueeSpace.s),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MenuTitle(title, gutter: MarqueeSpace.xl),
        ...children,
      ],
    ),
  );
}

/// One choice: the current one in `bulb` with a check. [trailing] replaces
/// the check (the "⋯" menu shows each chip's value there).
class MenuRow extends StatelessWidget {
  const MenuRow({
    super.key,
    required this.label,
    required this.onTap,
    this.caption,
    this.selected = false,
    this.trailing,
  });

  final String label;
  final String? caption;
  final bool selected;
  final String? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = MarqueeText.of(context);
    final caption = this.caption;
    final trailing = this.trailing;
    return Semantics(
      inMutuallyExclusiveGroup: trailing == null,
      checked: trailing == null ? selected : null,
      button: true,
      // excludeSemantics drops the ink well's tap: give it back here.
      onTap: onTap,
      excludeSemantics: true,
      label: [label, ?caption, ?trailing].join(', '),
      child: Pressable(
        onTap: onTap,
        builder: (context, s) => StateLayer(
          states: s,
          borderRadius: BorderRadius.zero,
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: MarqueeSpace.xl,
              vertical: MarqueeSpace.xs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: text.body
                            .withWeight(FontWeight.w500)
                            .copyWith(
                              color: selected
                                  ? context.palette.bulb
                                  : context.palette.cream,
                            ),
                      ),
                      if (caption != null) Text(caption, style: text.caption),
                    ],
                  ),
                ),
                if (trailing != null)
                  Text(trailing, style: text.label)
                else if (selected)
                  Icon(Icons.check, color: context.palette.bulb, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One choice of a [ChoiceMenu].
class MenuChoice<T> {
  const MenuChoice(this.value, this.label, {this.caption, this.trailing});

  final T value;
  final String label;
  final String? caption;
  final String? trailing;
}

/// A plain list of choices (quality, speed, fit, "⋯"). Picking one closes
/// the menu with its value.
class ChoiceMenu<T> extends StatelessWidget {
  const ChoiceMenu({
    super.key,
    required this.title,
    required this.choices,
    this.selected,
  });

  final String title;
  final List<MenuChoice<T>> choices;
  final T? selected;

  @override
  Widget build(BuildContext context) => PlayerMenu(
    title: title,
    children: [
      for (final c in choices)
        MenuRow(
          label: c.label,
          caption: c.caption,
          trailing: c.trailing,
          selected: c.value == selected,
          onTap: () => Navigator.of(context).pop(c.value),
        ),
    ],
  );
}

/// The subtitle menu: the tracks, then (with a track on) the size setting,
/// the Sync stepper and the Direction, and for plain tracks, which the app
/// draws itself, the background and position settings. It follows the session live, so
/// these change in place; picking a track closes it.
class SubtitleMenu extends ConsumerWidget {
  const SubtitleMenu({super.key, required this.request});

  final PlaybackRequest request;

  /// From this width the size, Sync and Direction sit beside the tracks, and
  /// the background and position under them.
  static const twoColumnWidth = 520.0;

  /// The popover's width: room for two columns.
  static const popoverWidth = 600.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    final provider = playerControllerProvider(request);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final (size, background, position) = ref.watch(
      settingsProvider.select(
        (s) => (s.subtitleSize, s.subtitleBackground, s.subtitlePosition),
      ),
    );
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final delay = state.subtitleDelay;
    // The stepper is laid out LTR; its value reads in the UI's direction.
    final direction = Directionality.of(context);

    Widget heading(String label) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        MarqueeSpace.xl,
        MarqueeSpace.l,
        MarqueeSpace.xl,
        MarqueeSpace.s,
      ),
      child: Text(
        label,
        style: text.label.copyWith(color: context.palette.dust),
      ),
    );

    Widget pills(List<Widget> children) => Padding(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: MarqueeSpace.xl,
      ),
      child: Wrap(
        spacing: MarqueeSpace.s,
        runSpacing: MarqueeSpace.s,
        children: children,
      ),
    );

    /// One size down or up; `null` (a disabled button) at the end.
    VoidCallback? resize(int by) => switch (size.step(by)) {
      null => null,
      final to => () => settingsNotifier.setSubtitleSize(to),
    };

    final tracks = [
      for (final o in state.subtitles)
        MenuRow(
          label: subtitleLabel(l10n, o),
          selected: o == state.subtitle,
          onTap: () {
            controller.selectSubtitle(o);
            // A pick, so the player keeps its controls up (null = dismissed).
            Navigator.of(context).pop(true);
          },
        ),
    ];
    final settings = state.subtitle.isOff
        ? const <Widget>[]
        : [
            heading(l10n.playerSubtitleSize),
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: MarqueeSpace.m,
              ),
              // Smaller on the left in both languages, like Sync below it.
              child: Row(
                textDirection: TextDirection.ltr,
                mainAxisAlignment: direction == TextDirection.ltr
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.end,
                children: [
                  _StepButton(
                    icon: Icons.remove,
                    tooltip: l10n.playerSizeSmaller,
                    onPressed: resize(-1),
                  ),
                  SizedBox(
                    width: 112,
                    child: Text(
                      subtitleSizeLabel(l10n, size),
                      textAlign: TextAlign.center,
                      style: text.label.copyWith(color: context.palette.cream),
                    ),
                  ),
                  _StepButton(
                    icon: Icons.add,
                    tooltip: l10n.playerSizeBigger,
                    onPressed: resize(1),
                  ),
                ],
              ),
            ),
            heading(l10n.playerSubtitleSync),
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: MarqueeSpace.m,
              ),
              child: Row(
                children: [
                  // A number line: earlier on the left in both languages,
                  // like the seek bar (PLAYER.md §2).
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _SyncButton(
                          icon: Icons.remove,
                          tooltip: l10n.playerSyncEarlier,
                          later: false,
                          onStep: controller.nudgeSubtitleDelay,
                        ),
                        SizedBox(
                          width: 76,
                          child: Text(
                            l10n.playerSyncSeconds(delayLabel(delay)),
                            textAlign: TextAlign.center,
                            textDirection: direction,
                            style: text.label.copyWith(
                              color: delay == Duration.zero
                                  ? context.palette.cream
                                  : context.palette.bulb,
                            ),
                          ),
                        ),
                        _SyncButton(
                          icon: Icons.add,
                          tooltip: l10n.playerSyncLater,
                          later: true,
                          onStep: controller.nudgeSubtitleDelay,
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: delay == Duration.zero
                        ? null
                        : () => controller.setSubtitleDelay(Duration.zero),
                    style: _desktopLook(
                      context,
                      TextButton.styleFrom(
                        foregroundColor: context.palette.bulb,
                        disabledForegroundColor: context.palette.dustDim,
                        minimumSize: const Size(44, 44),
                      ),
                      PlayerButtonLook.link,
                    ),
                    child: Text(l10n.playerSyncReset),
                  ),
                ],
              ),
            ),
            heading(l10n.playerSubtitleDirection),
            pills([
              for (final d in SubtitleDirection.values)
                _Pill(
                  label: subtitleDirectionLabel(l10n, d),
                  selected: d == state.subtitleDirection,
                  onTap: () => controller.setSubtitleDirection(d),
                ),
            ]),
          ];
    // Styled tracks bring their own.
    final look = state.subtitle.isOff || state.subtitle.isStyled
        ? const <Widget>[]
        : [
            heading(l10n.playerSubtitleBackground),
            pills([
              for (final b in SubtitleBackground.values)
                _Pill(
                  label: subtitleBackgroundLabel(l10n, b),
                  selected: b == background,
                  onTap: () => settingsNotifier.setSubtitleBackground(b),
                ),
            ]),
            heading(l10n.playerSubtitlePosition),
            pills([
              for (final p in SubtitlePosition.values)
                _Pill(
                  label: subtitlePositionLabel(l10n, p),
                  selected: p == position,
                  onTap: () => settingsNotifier.setSubtitlePosition(p),
                ),
            ]),
          ];

    return LayoutBuilder(
      builder: (context, constraints) {
        // Landscape phones are short: side by side, Sync needs no scroll.
        final twoColumns =
            settings.isNotEmpty && constraints.maxWidth >= twoColumnWidth;
        return PlayerMenu(
          title: l10n.playerSubtitles,
          children: twoColumns
              ? [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [...tracks, ...look],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: settings,
                        ),
                      ),
                    ],
                  ),
                ]
              : [...tracks, ...settings, ...look],
        );
      },
    );
  }
}

/// A filter-chip style pill (DESIGN.md §5).
class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    inMutuallyExclusiveGroup: true,
    checked: selected,
    child: TextButton(
      onPressed: onTap,
      // A chip's looks (DESIGN.md §5), the selected one a step deeper.
      style: withMarqueeStates(
        TextButton.styleFrom(
          backgroundColor: selected ? context.palette.boothRaised : null,
          foregroundColor: selected
              ? context.palette.cream
              : context.palette.dust,
          side: BorderSide(
            color: selected
                ? context.palette.velvetStrong
                : context.palette.velvet,
          ),
          shape: const StadiumBorder(),
          minimumSize: const Size(44, 36),
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: MarqueeSpace.l,
          ),
          textStyle: MarqueeText.of(context).label,
        ),
        normal: selected ? context.palette.boothRaised : null,
        hovered: selected ? context.palette.boothRaised : context.palette.booth,
        pressed: selected
            ? context.palette.velvet
            : context.palette.boothRaised,
        side: BorderSide(
          color: selected
              ? context.palette.velvetStrong
              : context.palette.velvet,
        ),
        hoveredSide: BorderSide(color: context.palette.cream),
        ring: context.palette.bulb,
      ),
      child: Text(label),
    ),
  );
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;

  /// `null` when it can't go further.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: Icon(icon, size: 20),
    style: _desktopLook(
      context,
      IconButton.styleFrom(
        backgroundColor: context.palette.boothRaised,
        foregroundColor: context.palette.cream,
        disabledForegroundColor: context.palette.dustDim,
        side: BorderSide(color: context.palette.velvet),
        fixedSize: const Size.square(44),
      ),
      PlayerButtonLook.raised,
    ),
  );
}

/// − or + of Sync: a [_StepButton] that repeats while it's held
/// ([SyncHold]).
class _SyncButton extends StatefulWidget {
  const _SyncButton({
    required this.icon,
    required this.tooltip,
    required this.later,
    required this.onStep,
  });

  final IconData icon;
  final String tooltip;
  final bool later;
  final void Function(Duration step) onStep;

  @override
  State<_SyncButton> createState() => _SyncButtonState();
}

class _SyncButtonState extends State<_SyncButton> {
  late final _hold = SyncHold((step) => widget.onStep(step));
  Offset? _downAt;

  /// Letting go of a held button isn't a press too.
  bool _held = false;

  void _release() {
    _downAt = null;
    _held = _hold.stop();
    // The press, if there is one, comes in this same event.
    scheduleMicrotask(() => _held = false);
  }

  @override
  void dispose() {
    _hold.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      if (event.buttons != kPrimaryButton) return;
      _downAt = event.position;
      _hold.start(later: widget.later);
    },
    onPointerMove: (event) {
      // The menu is being scrolled.
      if (_downAt case final from?
          when (event.position - from).distance > kTouchSlop) {
        _downAt = null;
        _hold.stop();
      }
    },
    onPointerUp: (_) => _release(),
    onPointerCancel: (_) => _release(),
    // A long press repeats here; the tooltip is for the mouse.
    child: TooltipTheme(
      data: TooltipTheme.of(context)
          .copyWith(triggerMode: TooltipTriggerMode.manual),
      child: _StepButton(
        icon: widget.icon,
        tooltip: widget.tooltip,
        onPressed: () {
          if (_held) return;
          widget.onStep(widget.later ? SyncHold.step : -SyncHold.step);
        },
      ),
    ),
  );
}

/// [playerButtonStyle] on desktop; phones keep [style] as it was.
ButtonStyle _desktopLook(
  BuildContext context,
  ButtonStyle style,
  PlayerButtonLook look,
) => isDesktop
    ? playerButtonStyle(style, look, palette: context.palette)
    : style;
