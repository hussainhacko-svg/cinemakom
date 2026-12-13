import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'platform_info.dart';

/// Whether Android lets the app work while it's behind, and the page where
/// the user allows it (docs/DOWNLOADS.md §13.44). Some phones (ColorOS among
/// them) freeze an app that isn't allowed, its downloads too, once the
/// network goes. Elsewhere there is nothing to allow.
class BackgroundActivity {
  const BackgroundActivity();

  static const _channel = MethodChannel(
    'io.github.sharon_xa.cinemakom/platform',
  );

  /// True when there's nothing to ask for, also when it can't be read.
  Future<bool> allowed() async {
    if (!isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>('backgroundAllowed') ?? true;
    } on Object {
      return true;
    }
  }

  /// Opens the app's page in Android's settings.
  Future<void> openAppInfo() async {
    try {
      await _channel.invokeMethod<bool>('openAppInfo');
    } on Object {
      // No such page: the hint says where to look.
    }
  }
}

/// Tests override it: a platform channel nobody mocks never answers.
final backgroundActivityProvider = Provider<BackgroundActivity>(
  (ref) => const BackgroundActivity(),
);
