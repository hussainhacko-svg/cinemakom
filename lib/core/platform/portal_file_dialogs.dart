import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// The desktop's own file picker on Linux (GNOME's, KDE's, Omarchy's…), asked
/// for through its portal: org.freedesktop.portal.FileChooser. GTK's own
/// dialog, which the app draws itself, is only for a desktop without one
/// ([PortalUnavailable]).
///
/// Not GTK's switch for it (GTK_USE_PORTAL): GTK would then also ask the
/// portal for its settings at every start, and wait for one that's stuck.
class PortalFileDialogs {
  PortalFileDialogs({
    DBusClient Function()? connect,
    this.parent = const _RunnerWindow(),
    this.patience = const Duration(seconds: 10),
  }) : _connect = connect ?? DBusClient.session;

  final DBusClient Function() _connect;

  /// The window the picker belongs to.
  final PortalParent parent;

  /// How long the portal may take to say it's opening the picker. The first
  /// time, the bus has to start it.
  final Duration patience;

  static const _portal = 'org.freedesktop.portal.Desktop';
  static const _chooser = 'org.freedesktop.portal.FileChooser';

  /// The path chosen for a file named [name], or `null` if cancelled.
  Future<String?> save(
    String name, {
    required String? folder,
    required String extension,
    required String typeLabel,
    required String confirm,
  }) => _ask('SaveFile', confirm, {
    'accept_label': DBusString(confirm),
    'current_name': DBusString(name),
    if (folder != null) 'current_folder': _path(folder),
    'filters': DBusArray(DBusSignature('(sa(us))'), [
      DBusStruct([
        DBusString(typeLabel),
        DBusArray(DBusSignature('(us)'), [
          DBusStruct([const DBusUint32(0), DBusString('*.$extension')]),
        ]),
      ]),
    ]),
  });

  /// The folder chosen, starting in [from], or `null` if cancelled.
  Future<String?> directory({required String from, required String confirm}) =>
      // Portals choose folders since version 3.
      _ask('OpenFile', confirm, minVersion: 3, {
        'accept_label': DBusString(confirm),
        'directory': const DBusBoolean(true),
        'current_folder': _path(from),
      });

  /// A path as the portal wants it: its bytes, ending in a zero.
  static DBusValue _path(String path) =>
      DBusArray.byte([...utf8.encode(path), 0]);

  Future<String?> _ask(
    String method,
    String title,
    Map<String, DBusValue> options, {
    int minVersion = 1,
  }) async {
    final DBusClient client;
    try {
      client = _connect();
    } on Object catch (e) {
      throw PortalUnavailable('no session bus (${e.runtimeType})');
    }
    StreamSubscription<DBusSignal>? answers;
    var window = '';
    try {
      final object = DBusRemoteObject(
        client,
        name: _portal,
        path: DBusObjectPath('/org/freedesktop/portal/desktop'),
      );
      // The answer comes as a signal about the request, which some portals
      // could send before the call returns the request's name.
      final answered = <DBusObjectPath, List<DBusValue>>{};
      DBusObjectPath? request;
      final answer = Completer<List<DBusValue>>();
      try {
        final version = await object
            .getProperty(_chooser, 'version', signature: DBusSignature('u'))
            .timeout(patience);
        if (version.asUint32() < minVersion) {
          throw PortalUnavailable('version ${version.asUint32()}');
        }
        // Only now: without a bus, listening fails where nothing catches it.
        answers =
            DBusSignalStream(
              client,
              interface: 'org.freedesktop.portal.Request',
              name: 'Response',
            ).listen(
              (s) {
                answered[s.path] = s.values;
                if (s.path == request && !answer.isCompleted) {
                  answer.complete(s.values);
                }
              },
              onError: (Object _) {},
              onDone: () {
                // The bus went away with the picker open: as if cancelled.
                if (!answer.isCompleted) answer.complete(const []);
              },
            );
        window = await parent.open();
        final token = 'cinemakom${Random.secure().nextInt(1 << 32)}';
        final call = object.callMethod(_chooser, method, [
          DBusString(window),
          DBusString(title),
          DBusDict.stringVariant({
            'handle_token': DBusString(token),
            'modal': const DBusBoolean(true),
            ...options,
          }),
        ], replySignature: DBusSignature('o'));
        final reply = await call.timeout(patience);
        request = reply.values.single.asObjectPath();
      } on PortalUnavailable {
        rethrow;
      } on Object catch (e) {
        // No portal, one without file dialogs, or one that's stuck. A picker
        // it still opens goes away with the connection.
        throw PortalUnavailable(
          e is DBusMethodResponseException
              ? e.response.errorName
              : '${e.runtimeType}',
        );
      }
      final values = answered[request] ?? await answer.future;
      // 0 chosen, 1 cancelled, 2 ended another way (the window closed).
      if (values.length != 2 || values[0].asUint32() != 0) return null;
      final uris = values[1].asStringVariantDict()['uris'];
      final uri = Uri.parse(uris!.asStringArray().first);
      if (!uri.isScheme('file')) {
        // Not a place on this computer (a server's folder that isn't mounted).
        logEvent('app', 'file picker: a ${uri.scheme} place, not a folder');
        return null;
      }
      // KDE ends a folder with a slash.
      return p.posix.normalize(uri.toFilePath(windows: false));
    } finally {
      if (window.isNotEmpty) unawaited(parent.close());
      // Not awaited: neither may answer when the bus is gone.
      unawaited(answers?.cancel().catchError((Object _) {}));
      unawaited(client.close().catchError((Object _) {}));
    }
  }
}

/// This desktop has no file picker of its own to ask for.
class PortalUnavailable implements Exception {
  const PortalUnavailable(this.why);
  final String why;
  @override
  String toString() => 'no file picker from the desktop: $why';
}

/// Names the app's window to another program, so that its picker opens over
/// it and belongs to it.
abstract interface class PortalParent {
  /// `wayland:…`, or empty when the compositor can't: the picker is then a
  /// window by itself.
  Future<String> open();
  Future<void> close();
}

/// Ours, from `linux/runner/window_handle.cc`.
class _RunnerWindow implements PortalParent {
  const _RunnerWindow();

  @visibleForTesting
  static const channel = MethodChannel(
    'io.github.sharon_xa.cinemakom/window_handle',
  );

  @override
  Future<String> open() async {
    try {
      final handle = await channel
          .invokeMethod<String>('open')
          .timeout(const Duration(seconds: 1));
      return handle == null || handle.isEmpty ? '' : 'wayland:$handle';
    } on Object {
      return '';
    }
  }

  @override
  Future<void> close() async {
    try {
      await channel.invokeMethod<void>('close');
    } on Object {
      // Nothing to give back.
    }
  }
}
