import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A capsule of the system's Liquid Glass (`ios/Runner/LiquidGlass.swift`)
/// filling its box, tinted [tint]. Only where `hasLiquidGlass` is true.
/// It's a backdrop: no touches, nothing for screen readers.
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({super.key, required this.tint});

  final Color tint;

  static const viewType = 'io.github.sharon_xa.cinemakom/liquid_glass';

  /// Room around the capsule for the glass's own shadow: a platform view is
  /// clipped to its bounds.
  static const _margin = 12.0;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(
        left: -_margin,
        top: -_margin,
        right: -_margin,
        bottom: -_margin,
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: UiKitView(
              // The tint is set once, so a new theme makes a new view.
              key: ValueKey(tint),
              viewType: viewType,
              creationParams: {'tint': tint.toARGB32(), 'margin': _margin},
              creationParamsCodec: const StandardMessageCodec(),
            ),
          ),
        ),
      ),
    ],
  );
}
