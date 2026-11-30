import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/diagnostics/event_log.dart';
import '../../core/platform/platform_info.dart';

/// The mouse's back button goes back (docs/DESKTOP.md §5.4) on Linux and
/// Windows: [onBack] does what the back pill and Android's Back do. It
/// works anywhere in the window, over a page, a dialog or the player. The
/// forward button does nothing. Android turns the button into its own Back.
class MouseBackButton extends StatelessWidget {
  const MouseBackButton({super.key, required this.onBack, required this.child});

  /// Goes back one step. It must never quit the app: at a tab's first
  /// screen there is nothing to go back to, and nothing happens.
  final Future<bool> Function() onBack;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!isDesktop) return child;
    return Listener(
      // Anywhere, even where nothing under the pointer takes clicks.
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (event.kind != PointerDeviceKind.mouse ||
            event.buttons & kBackMouseButton == 0) {
          return;
        }
        // The route log already records where it went.
        onBack().catchError((Object e) {
          logEvent('nav', 'mouse back failed: $e');
          return false;
        });
      },
      child: child,
    );
  }
}
