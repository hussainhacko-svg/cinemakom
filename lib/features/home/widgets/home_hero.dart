import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/navigation.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/widgets/error_view.dart';
import '../../../app/widgets/media_image.dart';
import '../../../app/widgets/media_text.dart';
import '../../../app/widgets/pressable.dart';
import '../../../app/widgets/row_scroller.dart';
import '../../../core/diagnostics/start_watch.dart';
import '../../../data/models/media_item.dart';
import '../../../data/models/playback_request.dart';
import '../../../data/repositories/library_repository.dart';
import '../../details/title_menu.dart';
import '../../downloads/play_or_say.dart';
import '../../library/widgets/favorite_button.dart';
import '../home_providers.dart';
import 'hero_title.dart';

/// Wide covers are about 2.7:1 (docs/API.md §Images).
const _coverRatio = 2.7;

/// From this content width the hero puts its text beside the banner.
const _sideBySide = 900.0;

/// Beside the banner, the banner takes this share of the content width.
const _bannerShare = 0.6;

/// Beside the banner, the small text (the eyebrow, the meta line) grows a
/// little with it: from this content width (a 1280 window with the extended
/// rail), by half the content's growth, up to [_maxTextGrowth]. The title
/// has its own size ([heroTitleSizeBeside]).
const _textGrowsFrom = 952.0;
const _maxTextGrowth = 1.3;

/// How much the eyebrow and meta grow for [contentWidth] (side by side).
double heroTextScale(double contentWidth) =>
    (1 + (contentWidth / _textGrowsFrom - 1) / 2).clamp(1.0, _maxTextGrowth);

/// The title size beside the banner for [contentWidth]: every title, short
/// or long, is set at it (docs/DESKTOP.md §8.9).
double heroTitleSizeFor(double contentWidth) =>
    heroTitleSizeBeside(contentWidth * _bannerShare / _coverRatio);

/// On narrow screens each banner takes this share of the carousel, so the
/// next one peeks in at the end edge.
const _peekFraction = 0.9;

/// The gap between banners in the carousel.
const _gap = MarqueeSpace.s;

/// The text swap: the old title out in the first half, the new one in
/// the second.
const _fadeOut = Interval(0, 0.5, curve: Curves.easeOut);
const _fadeIn = Interval(0.5, 1, curve: Curves.easeOut);

/// The carousel loops: its pages are endless, and page [_loopBase] is the
/// first banner, so there's room to swipe back past it too. Kept small:
/// at 10,000 the scroll offset (~8 million px) lost precision at some
/// widths (1024 dp), and the page view's layout failed its check.
const _loopBase = 100;

/// The banner on endless page [page].
int _bannerAt(int page, int count) => (page - _loopBase) % count;

/// How long a banner stays before the carousel moves on.
const _advanceAfter = Duration(seconds: 10);

/// The Home hero (DESIGN.md §8): a row of marquee bulbs, one per banner
/// with the current one lit, over a carousel of wide covers where the next
/// one peeks in. Under it "Now showing", the title, metadata and Play,
/// which change with the banner.
///
/// The carousel moves on every [_advanceAfter] on a plain timer (no frames
/// in between). It holds while a finger is on it, while Home is hidden
/// (another tab, a pushed page, the player) and when the system asks for
/// fewer animations.
class HomeHero extends ConsumerStatefulWidget {
  const HomeHero({super.key, required this.gutter});

  final double gutter;

  @override
  ConsumerState<HomeHero> createState() => _HomeHeroState();
}

class _HomeHeroState extends ConsumerState<HomeHero> {
  var _pages = PageController(
    viewportFraction: _peekFraction,
    initialPage: _loopBase,
  );
  int _index = 0;
  Timer? _timer;

  /// A finger (or the mouse button) on the carousel, and the mouse over it.
  bool _pressHeld = false;
  bool _hoverHeld = false;
  bool _focusHeld = false;
  bool get _held => _pressHeld || _hoverHeld || _focusHeld;
  bool _shown = true;
  bool _still = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      bannersProvider,
      (_, _) => _restartTimer(),
      fireImmediately: true,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Offstage tabs and routes under a full-screen one have tickers off.
    _shown = TickerMode.valuesOf(context).enabled;
    _still = MediaQuery.disableAnimationsOf(context);
    _restartTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  int get _count => ref.read(bannersProvider).value?.length ?? 0;

  void _restartTimer() {
    _timer?.cancel();
    _timer = null;
    if (!_shown || _still || _held || _count < 2) return;
    _timer = Timer(_advanceAfter, () {
      if (!mounted || !_pages.hasClients) return;
      // Always forward: after the last banner the first comes in next.
      _toPage(_currentPage + 1);
    });
  }

  int get _currentPage => _pages.hasClients
      ? (_pages.page ?? _pages.initialPage.toDouble()).round()
      : _pages.initialPage;

  void _toPage(int page) => _pages.animateToPage(
    page,
    duration: const Duration(milliseconds: 250),
    curve: Curves.easeOut,
  );

  /// A bulb tap: to that banner, the short way round the loop.
  void _goTo(int index) {
    final count = _count;
    if (count < 2) return;
    var delta = index - _index;
    if (delta > count / 2) delta -= count;
    if (delta < -count / 2) delta += count;
    _toPage(_currentPage + delta);
  }

  void _hold(bool held) {
    _pressHeld = held;
    _restartTimer();
  }

  /// The mouse over the carousel holds it too, so a banner doesn't slide
  /// away while you aim at it (docs/DESKTOP.md §4).
  void _hover(bool over) {
    _hoverHeld = over;
    _restartTimer();
  }

  /// And so does the keyboard's focus on a banner: one that slid away
  /// would take the ring with it, and Enter would open a banner out of
  /// sight (found on Windows, docs/DESKTOP.md §8.8).
  void _focus(bool focused) {
    _focusHeld = focused;
    _restartTimer();
  }

  /// The controller for this layout: a peek on narrow screens, whole
  /// pages beside the text on wide ones.
  PageController _controllerFor(double fraction) {
    if (_pages.viewportFraction != fraction) {
      final old = _pages;
      _pages = PageController(
        viewportFraction: fraction,
        initialPage: _loopBase + _index,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    return _pages;
  }

  @override
  Widget build(BuildContext context) {
    final banners = ref.watch(bannersProvider);
    final gutter = widget.gutter;
    // Every banner's saved state stays loaded, so Favorite shows the right
    // bookmark the moment its banner comes in.
    for (final item in banners.value ?? const <MediaItem>[]) {
      ref.listen(isFavoriteProvider(item.seriesId), (_, _) {});
    }
    return LayoutBuilder(
      builder: (context, box) {
        final items = banners.value ?? const <MediaItem>[];
        if (items.isEmpty && banners.hasError && !banners.isLoading) {
          return Padding(
            padding: EdgeInsetsDirectional.symmetric(horizontal: gutter),
            child: ErrorView(
              error: banners.error!,
              onRetry: () => ref.invalidate(bannersProvider),
              compact: true,
            ),
          );
        }
        if (items.isEmpty && !banners.isLoading) {
          return const SizedBox.shrink();
        }
        if (items.isNotEmpty) homeShowsContent();
        final index = items.isEmpty ? 0 : _index.clamp(0, items.length - 1);
        final wide = box.maxWidth - 2 * gutter >= _sideBySide;
        final content = box.maxWidth - 2 * gutter;
        final scale = wide ? heroTextScale(content) : 1.0;
        final titleSize = wide ? heroTitleSizeFor(content) : null;
        final pager = items.length > 1
            ? _BulbPager(count: items.length, index: index, onTap: _goTo)
            : const SizedBox.shrink();
        // Every banner's text is laid out at once and only the current one
        // shows, so the hero is always as tall as its tallest text and the
        // page below never shifts when the banner changes.
        // Bottom-aligned: the meta line stays in one place, and a longer
        // title only lifts the eyebrow. The swap is sequential, the old
        // text fading out before the new one fades in, so two titles are
        // never drawn over each other.
        final text = Stack(
          alignment: AlignmentDirectional.bottomStart,
          children: [
            for (var i = 0; i < items.length; i++)
              AnimatedOpacity(
                opacity: i == index ? 1 : 0,
                duration: _still
                    ? Duration.zero
                    : const Duration(milliseconds: 300),
                curve: i == index ? _fadeIn : _fadeOut,
                child: _HeroText(
                  item: items[i],
                  scale: scale,
                  titleSize: titleSize,
                ),
              ),
          ],
        );
        // Play and Favorite stay put and don't fade: they just act on the
        // current banner.
        final info = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            text,
            if (items.isNotEmpty) ...[
              const SizedBox(height: MarqueeSpace.l),
              _HeroActions(item: items[index]),
            ],
          ],
        );

        if (wide) {
          final width = content * _bannerShare;
          return Padding(
            padding: EdgeInsetsDirectional.symmetric(horizontal: gutter),
            child: Row(
              children: [
                SizedBox(
                  width: width,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      pager,
                      const SizedBox(height: MarqueeSpace.s),
                      _Carousel(
                        items: items,
                        controller: _controllerFor(1),
                        height: width / _coverRatio,
                        gap: 0,
                        clip: Clip.hardEdge,
                        onPageChanged: _onPageChanged,
                        onHold: _hold,
                        onHover: _hover,
                        onFocus: _focus,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: MarqueeSpace.xxxl),
                Expanded(child: info),
              ],
            ),
          );
        }

        // The carousel starts at the gutter and runs to the end edge, so
        // the next banner peeks in and the last one scrolls out past the
        // start gutter.
        final viewport = box.maxWidth - gutter;
        final cover = viewport * _peekFraction - _gap;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsetsDirectional.symmetric(horizontal: gutter),
              child: pager,
            ),
            const SizedBox(height: MarqueeSpace.s),
            Padding(
              padding: EdgeInsetsDirectional.only(start: gutter),
              child: _Carousel(
                items: items,
                controller: _controllerFor(_peekFraction),
                height: cover / _coverRatio,
                gap: _gap,
                clip: Clip.none,
                onPageChanged: _onPageChanged,
                onHold: _hold,
                onHover: _hover,
                onFocus: _focus,
              ),
            ),
            const SizedBox(height: MarqueeSpace.l),
            Padding(
              padding: EdgeInsetsDirectional.symmetric(horizontal: gutter),
              child: info,
            ),
          ],
        );
      },
    );
  }

  void _onPageChanged(int page) {
    final count = _count;
    if (count == 0) return;
    setState(() => _index = _bannerAt(page, count));
    _restartTimer();
  }
}

class _Carousel extends ConsumerWidget {
  const _Carousel({
    required this.items,
    required this.controller,
    required this.height,
    required this.gap,
    required this.clip,
    required this.onPageChanged,
    required this.onHold,
    required this.onHover,
    required this.onFocus,
  });

  final List<MediaItem> items;
  final PageController controller;
  final double height;
  final double gap;
  final Clip clip;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<bool> onHold;
  final ValueChanged<bool> onHover;
  final ValueChanged<bool> onFocus;

  static const _radius = BorderRadius.all(MarqueeRadius.card);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The menu's actions run after it closes, maybe with the banner gone.
    final carousel = context;
    if (items.isEmpty) {
      return Padding(
        padding: EdgeInsetsDirectional.only(end: gap),
        child: SizedBox(
          height: height,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              color: MarqueeColors.boothRaised,
              borderRadius: _radius,
            ),
          ),
        ),
      );
    }
    return SizedBox(
      height: height,
      // A finger on the carousel holds it still, and so do the mouse and
      // the keyboard's focus.
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: onFocus,
        child: MouseRegion(
          onEnter: (_) => onHover(true),
          onExit: (_) => onHover(false),
          child: Listener(
            onPointerDown: (_) => onHold(true),
            onPointerUp: (_) => onHold(false),
            onPointerCancel: (_) => onHold(false),
            // Mouse drag too, so the carousel works on desktop.
            child: MouseDragScroll(
              controller: controller,
              child: PageView.builder(
                controller: controller,
                padEnds: false,
                clipBehavior: clip,
                // Endless when there's more than one banner (see _loopBase).
                itemCount: items.length > 1 ? null : 1,
                onPageChanged: onPageChanged,
                // A banner fades as it slides out past the start edge, instead
                // of being cut off there.
                itemBuilder: (context, i) {
                  final item =
                      items[items.length > 1 ? _bannerAt(i, items.length) : 0];
                  return AnimatedBuilder(
                    animation: controller,
                    builder: (context, child) {
                      final page =
                          controller.hasClients &&
                              controller.position.hasContentDimensions
                          ? controller.page ?? 0
                          : controller.initialPage.toDouble();
                      final gone = (page - i).clamp(0.0, 1.0);
                      return Opacity(opacity: 1 - gone, child: child);
                    },
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(end: gap),
                      child: Pressable(
                        onTap: () => openTitle(context, item),
                        // A poster's menu; Play as the banner's own button
                        // (decision 14).
                        menu: () => titleMenu(
                          carousel,
                          ref,
                          item,
                          play: heroPlayRequest(item),
                        ),
                        label: context.titleOf(item),
                        borderRadius: _radius,
                        ripple: false,
                        // Like a poster (docs/DESKTOP.md §4).
                        builder: (context, s) => AnimatedContainer(
                          duration: stateDuration(context),
                          curve: Curves.easeOut,
                          foregroundDecoration: BoxDecoration(
                            borderRadius: _radius,
                            border: Border.all(
                              color: s.focused
                                  ? MarqueeColors.bulb
                                  : s.pressed
                                  ? MarqueeColors.dust
                                  : s.hovered
                                  ? MarqueeColors.velvetStrong
                                  : MarqueeColors.velvetStrong.withAlpha(0),
                              width: 2,
                            ),
                          ),
                          child: MediaImage(
                            url: item.backdropUrl,
                            borderRadius: _radius,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The marquee bulbs, one per banner: the current one lit `bulb`, the rest
/// `velvetStrong`, centred over the hero. A tap on a bulb goes to its
/// banner, the short way round the loop. The bulbs shrink so
/// every banner gets one and the lit bulb walks along the row. When even
/// the smallest bulbs don't fit, the row shows one page of them at a time
/// and turns to the next page when the lit bulb runs off its end.
class _BulbPager extends StatelessWidget {
  const _BulbPager({
    required this.count,
    required this.index,
    required this.onTap,
  });

  final int count;
  final int index;
  final ValueChanged<int> onTap;

  /// Bulb centre to centre, roomiest and tightest.
  static const _widePitch = 19.0;
  static const _tightPitch = 12.0;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final pitch = (box.maxWidth / count).clamp(_tightPitch, _widePitch);
          final size = (pitch * 0.37).clamp(5.0, 7.0);
          final perPage = (box.maxWidth / pitch).floor().clamp(1, count);
          final first = index ~/ perPage * perPage;
          final last = (first + perPage).clamp(0, count);
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = first; i < last; i++)
                Pressable(
                  onTap: () => onTap(i),
                  focusable: false,
                  ripple: false,
                  builder: (context, s) => SizedBox(
                    width: pitch,
                    height: size + 2 * MarqueeSpace.s,
                    child: Align(
                      child: AnimatedContainer(
                        duration: still
                            ? Duration.zero
                            : const Duration(milliseconds: 150),
                        curve: Curves.easeOut,
                        width: size,
                        height: size,
                        decoration: BoxDecoration(
                          color: i == index
                              ? MarqueeColors.bulb
                              : s.pressed
                              ? MarqueeColors.bulbBright
                              : s.hovered
                              ? MarqueeColors.creamSoft
                              : MarqueeColors.velvetStrong,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _HeroText extends StatelessWidget {
  const _HeroText({required this.item, this.scale = 1, this.titleSize});

  final MediaItem item;

  /// Beside the banner (a wide window), the size every title is set at
  /// ([heroTitleSizeFor]); null under the banner (phones and tablets).
  final double? titleSize;

  /// How much the eyebrow, meta and gaps grow beside a big banner
  /// ([heroTextScale]).
  final double scale;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    final title = context.titleOf(item);
    final arabicTitle = MarqueeText.hasArabic(title);
    final meta = [
      context.cardMeta(item),
      if (item.duration case final d? when !item.isSeries)
        formatDuration(l10n, d),
    ].where((s) => s.isNotEmpty).join(' · ');
    final small = scale;
    final heroTitle = text.heroTitleFor(title);
    TextStyle grown(TextStyle s, double by) => by == 1
        ? s
        : s.copyWith(
            fontSize: s.fontSize! * by,
            letterSpacing: s.letterSpacing == null
                ? null
                : s.letterSpacing! * by,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text.arabic ? l10n.nowShowing : l10n.nowShowing.toUpperCase(),
          style: grown(text.eyebrow, small),
        ),
        SizedBox(height: 6 * small),
        HeroTitle(
          title: arabicTitle ? title : title.toUpperCase(),
          style: titleSize == null
              ? heroTitle
              : heroTitle.copyWith(fontSize: titleSize),
          beside: titleSize != null,
        ),
        if (meta.isNotEmpty) ...[
          SizedBox(height: 6 * small),
          Text(meta, style: grown(text.caption, small)),
        ],
      ],
    );
  }
}

/// What the hero's Play plays: a series banner, the episode it links to
/// (usually the newest).
PlaybackRequest heroPlayRequest(MediaItem item) =>
    PlaybackRequest(item: item, episodeId: item.linkedEpisodeId);

/// The hero's Play and Favorite for the current banner.
class _HeroActions extends ConsumerWidget {
  const _HeroActions({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilledButton.icon(
          onPressed: () => playOrSay(context, ref, heroPlayRequest(item)),
          icon: const Icon(Icons.play_arrow_rounded, size: 20),
          label: Text(l10n.play),
          style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
        ),
        const SizedBox(width: MarqueeSpace.m),
        FavoriteIconButton(item: item),
      ],
    );
  }
}
