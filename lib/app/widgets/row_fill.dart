import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// How many cards of a row may be built. A row that comes in while the page
/// scrolls gets [perFrame] more in each frame, not all of them in one: a
/// whole row took 13–14 ms on a phone whose frame is 8.3 ms
/// (docs/OPTIMIZATION.md §2.1). Rows come in below the screen, so the cards
/// are mostly there before they're seen; until then they're the placeholder
/// a loading row shows.
class RowFill extends ChangeNotifier {
  static const perFrame = 2;

  /// More cards than a new row builds at once on any screen.
  static const _whole = 16;

  /// `null`: all of them.
  int? _ready;
  bool _disposed = false;

  bool has(int index) => index < (_ready ?? index + 1);

  /// Starts over, for new cards in the row.
  void start() {
    final running = _ready != null;
    _ready = perFrame;
    if (!running) _next();
  }

  void _next() {
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        final ready = _ready;
        if (_disposed || ready == null) return;
        _ready = ready + perFrame < _whole ? ready + perFrame : null;
        notifyListeners();
        if (_ready != null) _next();
      })
      ..ensureVisualUpdate();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// The card at [index] of a row: [placeholder] until [fill] has it. Only the
/// card is built then, not its row.
class RowFillCard extends StatefulWidget {
  const RowFillCard({
    super.key,
    required this.fill,
    required this.index,
    required this.placeholder,
    required this.builder,
  });

  final RowFill fill;
  final int index;
  final Widget placeholder;
  final WidgetBuilder builder;

  @override
  State<RowFillCard> createState() => _RowFillCardState();
}

class _RowFillCardState extends State<RowFillCard> {
  late bool _ready = widget.fill.has(widget.index);

  @override
  void initState() {
    super.initState();
    if (!_ready) widget.fill.addListener(_check);
  }

  void _check() {
    if (!widget.fill.has(widget.index)) return;
    widget.fill.removeListener(_check);
    setState(() => _ready = true);
  }

  @override
  void dispose() {
    widget.fill.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _ready ? widget.builder(context) : widget.placeholder;
}
