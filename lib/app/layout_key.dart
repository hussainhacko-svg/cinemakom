import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A key shortcut that works on any keyboard layout: it matches [logical],
/// and falls back to [physical] when a non-Latin layout (such as Arabic on
/// Windows) gives the key a non-ASCII character instead. With [control],
/// Ctrl must be held (Ctrl+F); otherwise no modifier may be.
class LayoutKey extends ShortcutActivator {
  const LayoutKey(this.logical, this.physical, {this.control = false});

  final LogicalKeyboardKey logical;
  final PhysicalKeyboardKey physical;
  final bool control;

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    if (state.isControlPressed != control ||
        state.isAltPressed ||
        state.isMetaPressed ||
        state.isShiftPressed) {
      return false;
    }
    if (event.logicalKey == logical) return true;
    final id = event.logicalKey.keyId;
    final isNonLatinChar = id > 0x7F && id <= 0x10FFFF;
    return isNonLatinChar && event.physicalKey == physical;
  }

  @override
  String debugDescribeKeys() => '${control ? 'Ctrl+' : ''}${logical.keyLabel}';
}
