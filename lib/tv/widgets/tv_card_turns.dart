import 'dart:collection';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Which cards of a grid get their picture and texts in this frame. A row
/// that comes in while the page moves would build and lay out six cards in
/// one frame, and a new page of titles twelve (13–30 ms on the TCL, whose
/// frame is 16.7); they take turns instead, [perFrame] at a time. They come
/// in below the screen, so they're mostly whole before they're seen.
class TvCardTurns {
  static const perFrame = 2;

  final _waiting = Queue<_TvInTurnState>();
  bool _asked = false;

  void _wait(_TvInTurnState card) {
    _waiting.add(card);
    _ask();
  }

  void _ask() {
    if (_asked) return;
    _asked = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _asked = false;
        for (var i = 0; i < perFrame && _waiting.isNotEmpty; i++) {
          _waiting.removeFirst()._go();
        }
        if (_waiting.isNotEmpty) _ask();
      })
      ..ensureVisualUpdate();
  }
}

/// What [builder] makes, at once when the page stands still, else when
/// [turns] gets to it; [placeholder], of the same size, until then.
class TvInTurn extends StatefulWidget {
  const TvInTurn({
    super.key,
    required this.turns,
    required this.placeholder,
    required this.builder,
  });

  final TvCardTurns turns;
  final Widget placeholder;
  final WidgetBuilder builder;

  @override
  State<TvInTurn> createState() => _TvInTurnState();
}

class _TvInTurnState extends State<TvInTurn> {
  bool? _ready;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready != null) return;
    final page = Scrollable.maybeOf(context)?.position;
    _ready = !(page?.isScrollingNotifier.value ?? false);
    if (!_ready!) widget.turns._wait(this);
  }

  void _go() {
    if (mounted) setState(() => _ready = true);
  }

  @override
  void dispose() {
    if (_ready == false) widget.turns._waiting.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _ready! ? widget.builder(context) : widget.placeholder;
}
