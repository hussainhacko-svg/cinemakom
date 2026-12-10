import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/platform_info.dart';

/// Reports whether the device currently has a usable network connection
/// (docs/DOWNLOADS.md §5.5). Wrapped behind an overridable provider so widget
/// and unit tests never hang on an unmocked platform channel.
abstract interface class ConnectivityMonitor {
  /// Emits `true` when online and `false` when offline.
  Stream<bool> get onChanged;
}

class PlatformConnectivityMonitor implements ConnectivityMonitor {
  PlatformConnectivityMonitor({
    this.pollEvery = const Duration(seconds: 2),
    bool Function()? hasRoute,
  }) : _hasRoute = hasRoute ?? _systemHasRoute;

  static const _channel = EventChannel(
    'io.github.sharon_xa.cinemakom/connectivity',
  );

  /// How often desktop looks at its routes.
  final Duration pollEvery;
  final bool Function() _hasRoute;

  @override
  Stream<bool> get onChanged {
    if (isAndroid) {
      return _channel
          .receiveBroadcastStream()
          .where((event) => event is bool)
          .cast<bool>()
          .distinct()
          .handleError((Object _) {});
    }
    if (!isLinux && !isWindows) return const Stream.empty();
    return _poll().distinct();
  }

  /// Desktop has no network callback, so it asks the system every
  /// [pollEvery] whether there is a way out: a default route (Linux) or a
  /// route to a public address (Windows). Wi-Fi off or the cable out takes
  /// it away. Without this, nothing on desktop noticed a lost network: the
  /// row kept its last speed and the ranges' own retries (2 s to 512 s
  /// apart) left a download idle for minutes after the network came back
  /// (docs/DOWNLOADS.md §13.23, fault 3). It reads a table and sends nothing.
  Stream<bool> _poll() {
    Timer? timer;
    late final StreamController<bool> out;
    void look() {
      bool online;
      try {
        online = _hasRoute();
      } on Object {
        online = true; // When in doubt, never stop a download.
      }
      if (!out.isClosed) out.add(online);
    }

    out = StreamController<bool>(
      onListen: () {
        look();
        timer = Timer.periodic(pollEvery, (_) => look());
      },
      onCancel: () {
        timer?.cancel();
        return out.close();
      },
    );
    return out.stream;
  }
}

bool _systemHasRoute() {
  if (isLinux) {
    return hasDefaultRoute(
      _read('/proc/net/route'),
      _read('/proc/net/ipv6_route'),
    );
  }
  if (isWindows) return _windowsHasRoute();
  return true;
}

String _read(String path) {
  try {
    return File(path).readAsStringSync();
  } on FileSystemException {
    return '';
  }
}

/// Whether Linux's routing tables ([ipv4], `/proc/net/route`; [ipv6],
/// `/proc/net/ipv6_route`) hold a default route that is up and leads
/// somewhere: not the loopback, and not IPv6's built-in "unreachable"
/// default on `lo`.
bool hasDefaultRoute(String ipv4, String ipv6) {
  const rtfUp = 0x1, rtfReject = 0x200;
  for (final line in ipv4.split('\n').skip(1)) {
    final f = line.trim().split(RegExp(r'\s+'));
    if (f.length < 8 || f[0] == 'lo') continue;
    final flags = int.tryParse(f[3], radix: 16) ?? 0;
    if (f[1] == '00000000' &&
        f[7] == '00000000' &&
        flags & rtfUp != 0 &&
        flags & rtfReject == 0) {
      return true;
    }
  }
  for (final line in ipv6.split('\n')) {
    final f = line.trim().split(RegExp(r'\s+'));
    if (f.length < 10 || f[9] == 'lo') continue;
    final flags = int.tryParse(f[8], radix: 16) ?? 0;
    if (f[1] == '00' &&
        RegExp(r'^0+$').hasMatch(f[0]) &&
        flags & rtfUp != 0 &&
        flags & rtfReject == 0) {
      return true;
    }
  }
  return false;
}

typedef _GetBestInterfaceC = Uint32 Function(
  Uint32 dest,
  Pointer<Uint32> index,
);
typedef _GetBestInterfaceDart = int Function(int dest, Pointer<Uint32> index);

/// Windows: whether the routing table has a way to a public address
/// (8.8.8.8, looked up locally; nothing is sent), `GetBestInterface`.
bool _windowsHasRoute() {
  final getBest = DynamicLibrary.open('iphlpapi.dll')
      .lookupFunction<_GetBestInterfaceC, _GetBestInterfaceDart>(
        'GetBestInterface',
      );
  final index = calloc<Uint32>();
  try {
    return getBest(0x08080808, index) == 0;
  } finally {
    calloc.free(index);
  }
}

/// Always-online stub used in tests unless overridden.
class AlwaysOnlineConnectivity implements ConnectivityMonitor {
  const AlwaysOnlineConnectivity();

  @override
  Stream<bool> get onChanged => const Stream.empty();
}

final connectivityMonitorProvider = Provider<ConnectivityMonitor>(
  (ref) => PlatformConnectivityMonitor(),
);
