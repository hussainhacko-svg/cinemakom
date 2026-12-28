// The desktop's own file picker on Linux (portal_file_dialogs.dart), against
// a stand-in portal on a bus of its own.
@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cinemakom/core/platform/portal_file_dialogs.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the portal was asked, and how it answers.
class _Portal extends DBusObject {
  _Portal() : super(DBusObjectPath('/org/freedesktop/portal/desktop'));

  int version = 4;
  int response = 0;
  List<String> uris = const [];
  bool answersFirst = false;
  bool stuck = false;

  String? method;
  String? parent;
  Map<String, DBusValue> options = const {};

  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async =>
      DBusGetPropertyResponse(DBusUint32(version));

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (stuck) await Completer<void>().future;
    method = call.name;
    parent = call.values[0].asString();
    options = call.values[2].asStringVariantDict();
    final request = DBusObjectPath(
      '/org/freedesktop/portal/desktop/request/1_1/'
      '${options['handle_token']!.asString()}',
    );
    Future<void> answer() => client!.emitSignal(
      path: request,
      interface: 'org.freedesktop.portal.Request',
      name: 'Response',
      values: [
        DBusUint32(response),
        DBusDict.stringVariant({
          if (response == 0) 'uris': DBusArray.string(uris),
        }),
      ],
    );
    if (answersFirst) {
      await answer();
    } else {
      Timer(const Duration(milliseconds: 20), answer);
    }
    return DBusMethodSuccessResponse([request]);
  }
}

class _Parent implements PortalParent {
  int opened = 0, closed = 0;
  @override
  Future<String> open() async {
    opened++;
    return 'wayland:abc';
  }

  @override
  Future<void> close() async => closed++;
}

String _pathOf(DBusValue v) {
  final bytes = v.asByteArray().toList();
  expect(bytes.removeLast(), 0, reason: 'the portal wants a zero at the end');
  return utf8.decode(bytes);
}

void main() {
  late Directory dir;
  late DBusServer bus;
  late DBusAddress address;
  late DBusClient desktop;
  late _Portal portal;
  late _Parent parent;
  late PortalFileDialogs dialogs;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('portal');
    bus = DBusServer();
    address = await bus.listenAddress(DBusAddress.unix(dir: dir));
    desktop = DBusClient(address);
    portal = _Portal();
    parent = _Parent();
    await desktop.registerObject(portal);
    await desktop.requestName('org.freedesktop.portal.Desktop');
    dialogs = PortalFileDialogs(
      connect: () => DBusClient(address),
      parent: parent,
      patience: const Duration(seconds: 2),
    );
  });

  tearDown(() async {
    await desktop.close();
    await bus.close();
    dir.deleteSync(recursive: true);
  });

  Future<String?> save() => dialogs.save(
    'poster.jpg',
    folder: '/home/me/تنزيلات',
    extension: 'jpg',
    typeLabel: 'Picture',
    confirm: 'Save',
  );

  test('saves: the name, folder, type and window it asks with', () async {
    portal.uris = ['file:///home/me/A%20film%20%D9%81.jpg'];
    expect(await save(), '/home/me/A film ف.jpg');
    expect(portal.method, 'SaveFile');
    expect(portal.parent, 'wayland:abc');
    expect(portal.options['current_name']!.asString(), 'poster.jpg');
    expect(_pathOf(portal.options['current_folder']!), '/home/me/تنزيلات');
    expect(portal.options['accept_label']!.asString(), 'Save');
    final filter = portal.options['filters']!.asArray().single.asStruct();
    expect(filter[0].asString(), 'Picture');
    expect(filter[1].asArray().single.asStruct().map((v) => v.toNative()), [
      0,
      '*.jpg',
    ]);
    expect((parent.opened, parent.closed), (1, 1));
  });

  test('chooses a folder', () async {
    portal.uris = ['file:///home/me/Videos/']; // as KDE says it
    expect(
      await dialogs.directory(from: '/home/me', confirm: 'Choose'),
      '/home/me/Videos',
    );
    expect(portal.method, 'OpenFile');
    expect(portal.options['directory']!.asBoolean(), isTrue);
    expect(_pathOf(portal.options['current_folder']!), '/home/me');
  });

  test('an answer that comes before the call returns is not lost', () async {
    portal
      ..answersFirst = true
      ..uris = ['file:///a.jpg'];
    expect(await save(), '/a.jpg');
  });

  test(
    'cancelled, or its window closed: nothing, and no second dialog',
    () async {
      for (final response in [1, 2]) {
        portal.response = response;
        expect(await save(), isNull);
      }
      expect(parent.closed, 2);
    },
  );

  test('a place that is not on this computer is nothing', () async {
    portal.uris = ['smb://server/share/a.jpg'];
    expect(await save(), isNull);
  });

  group("says so when the desktop has none, for GTK's dialog:", () {
    final none = throwsA(isA<PortalUnavailable>());

    test('no portal on the bus', () async {
      await desktop.releaseName('org.freedesktop.portal.Desktop');
      await expectLater(save(), none);
    });

    test('no bus at all', () async {
      final dialogs = PortalFileDialogs(
        connect: () => DBusClient(DBusAddress.unix(path: '${dir.path}/none')),
        parent: parent,
        patience: const Duration(seconds: 2),
      );
      await expectLater(dialogs.directory(from: '/', confirm: 'Choose'), none);
    });

    test('a portal too old to choose folders', () async {
      portal.version = 2;
      await expectLater(dialogs.directory(from: '/', confirm: 'x'), none);
    });

    test('a portal that never answers', () async {
      portal.stuck = true;
      await expectLater(save(), none);
      expect(parent.closed, 1);
    });
  });
}
