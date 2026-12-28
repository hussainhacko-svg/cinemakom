import 'dart:convert';
import 'dart:io';

import 'package:cinemakom/core/diagnostics/crash_reports.dart';
import 'package:cinemakom/core/diagnostics/desktop_reports.dart';
import 'package:cinemakom/core/diagnostics/past_start.dart';
import 'package:cinemakom/core/network/report_sender.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// What the runner's catcher leaves becomes reports that hold only what they
/// may (docs/CRASHES.md §5.3, §6.10).
void main() {
  late Directory state;
  late _Relay relay;
  // Noon, UTC.
  final noon = DateTime.utc(2026, 12, 28, 12);
  late DateTime now;

  setUp(() {
    state = Directory.systemTemp.createTempSync('reports');
    relay = _Relay();
    now = noon;
  });
  tearDown(() => state.deleteSync(recursive: true));

  DesktopReports reports({String address = 'https://key@relay/1'}) =>
      DesktopReports(
        state: state.path,
        address: address,
        sender: relay,
        clock: () => now,
        system: const SystemFacts(
          contexts: {
            'os': {'name': 'Linux'},
          },
          tags: {'desktop': 'GNOME'},
        ),
      );

  File start(int number, List<String> lines) =>
      File(p.join(state.path, 'starts', '$number.txt'))
        ..createSync(recursive: true)
        ..writeAsStringSync(
          [
            for (final (i, l) in lines.indexed)
              l.startsWith('\t')
                  ? l
                  : '${now.millisecondsSinceEpoch + i * 1000} $l',
            '',
          ].join('\n'),
        );

  /// As Sentry's library writes one, with all it adds.
  void caught(
    String name, {
    String type = 'SIGSEGV',
    DateTime? at,
  }) => File(p.join(state.path, 'crashes', '$name.envelope'))
    ..createSync(recursive: true)
    ..writeAsStringSync(
      [
        '{"dsn":"https://nowhere@localhost/1"}',
        '{"type":"event","length":1}',
        jsonEncode({
          'event_id': '9faec0ad-33fc-4aab-6691-b6586767eaa1',
          'timestamp': (at ?? now.add(const Duration(seconds: 9)))
              .toIso8601String(),
          'platform': 'native',
          'user': {'id': 'SECRET-ID'},
          'server_name': 'SECRET-HOST',
          'message': {'formatted': 'SECRET-TEXT'},
          'exception': {
            'values': [
              {
                'type': type,
                'value': 'SECRET-VALUE',
                'mechanism': {
                  'type': 'signalhandler',
                  'handled': false,
                  'meta': {
                    'signal': {'name': 'SIGSEGV', 'number': 11, 'x': 'SECRET'},
                  },
                },
                'stacktrace': {
                  'registers': {'rax': '0xSECRET'},
                  'frames': [
                    for (var i = 0; i < 120; i++)
                      {
                        'instruction_addr':
                            '0x7f0000001${i.toRadixString(16).padLeft(3, '0')}',
                      },
                    {'instruction_addr': '0x7f1000000010', 'function': 'kill'},
                    {
                      'instruction_addr': '0x10',
                      'vars': {'title': 'SECRET'},
                    },
                  ],
                },
              },
            ],
          },
          'debug_meta': {
            'images': [
              {
                'code_file': '/home/SECRET-NAME/app/lib/libapp.so',
                'image_addr': '0x7f0000001000',
                'image_size': 4096,
                'code_id': 'abc123',
                'debug_id': 'aa-bb',
              },
              {
                'code_file': '/usr/lib/libc.so.6',
                'image_addr': '0x7f1000000000',
                'image_size': 4096,
              },
              {
                'code_file': '/usr/lib/SECRET unused.so',
                'image_addr': '0x7f2000000000',
                'image_size': 4096,
              },
            ],
          },
        }),
      ].join('\n'),
    );

  test('a native crash: where, in which run, and nothing else', () async {
    start(1, [
      'version 3.1.1+7',
      'step process',
      'step home',
      'note phase loading',
      'note http 503',
      'note SECRET-NOTE a b c d',
    ]);
    now = now.add(const Duration(minutes: 5));
    start(2, ['version 3.1.1+7', 'step process']);
    caught('1', at: noon.add(const Duration(seconds: 9)));
    await reports().begin();

    final report = relay.got.single;
    expect(jsonEncode(report), isNot(contains('SECRET')));
    expect(report.keys, {
      'event_id',
      'timestamp',
      'platform',
      'level',
      'environment',
      'release',
      'dist',
      'tags',
      'contexts',
      'breadcrumbs',
      'exception',
      'debug_meta',
    });
    expect(report['event_id'], matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(report['event_id'], isNot(contains('9faec0ad')));
    expect(report['release'], 'io.github.sharon_xa.cinemakom@3.1.1+7');
    expect(report['level'], 'fatal');
    expect(report['tags'], {
      'step': 'home',
      'seconds': '9',
      'ui': 'desktop',
      'apk': 'bundle',
      'language': anyOf('en', 'ar'),
      'desktop': 'GNOME',
    });
    expect(
      [
        for (final b in (report['breadcrumbs']! as Map)['values'] as List)
          (b as Map)['message'],
      ],
      ['phase loading', 'http 503'],
    );
    final e = ((report['exception']! as Map)['values'] as List).single as Map;
    expect(e['mechanism'], {
      'type': 'signalhandler',
      'handled': false,
      'meta': {
        'signal': {'name': 'SIGSEGV', 'number': 11},
      },
    });
    final frames = (e['stacktrace'] as Map)['frames'] as List;
    // The end of the trace is where it crashed.
    expect(frames, hasLength(100));
    expect(frames.last, {'platform': 'native', 'instruction_addr': '0x10'});
    expect(frames[98], {
      'platform': 'native',
      'instruction_addr': '0x7f1000000010',
      'package': 'libc.so.6',
      'image_addr': '0x7f1000000000',
      'in_app': false,
    });
    expect((frames.first as Map)['in_app'], isTrue);
    expect(
      [
        for (final i in (report['debug_meta']! as Map)['images'] as List)
          ((i as Map)['code_file'], i['code_id']),
      ],
      [('libapp.so', 'abc123'), ('libc.so.6', null)],
    );
    expect(
      Directory(p.join(state.path, 'crashes', 'waiting')).listSync(),
      isEmpty,
    );
  });

  test('a main that failed is told by the next start, once', () async {
    final file = start(1, [
      'version 3.1.1+7',
      'step dart',
      'failed StateError',
      '\t#0      a.<anonymous closure> (package:cinemakom/x/b.dart:12:5)',
      '\t#1      c (file:///home/SECRET/d.dart:1)',
      '\tSECRET',
    ]);
    await reports().begin();
    final e =
        ((relay.got.single['exception']! as Map)['values'] as List).single
            as Map;
    expect(e['type'], 'StateError');
    expect((e['stacktrace'] as Map)['frames'], [
      {
        'platform': 'dart',
        'function': 'c',
        'filename': 'd.dart',
        'lineno': 1,
        'in_app': false,
      },
      {
        'platform': 'dart',
        'function': 'a.<anonymous closure>',
        'abs_path': 'package:cinemakom/x/b.dart',
        'filename': 'b.dart',
        'lineno': 12,
        'colno': 5,
        'in_app': true,
      },
    ]);
    expect(file.readAsStringSync(), contains(' reported now\n'));
    await reports().begin();
    expect(relay.got, hasLength(1));
  });

  test(
    'a Dart error goes at once, and one that comes meanwhile after it',
    () async {
      start(1, ['version 3.1.1+7', 'step home']);
      final r = reports();
      CrashReports.onDesktop(r)
        ..send(
          StateError('SECRET'),
          StackTrace.fromString('#0 a (package:x/a.dart:1:2)'),
        )
        ..send(ArgumentError('SECRET'), StackTrace.empty, fatal: true);
      expect(relay.got, hasLength(1));
      expect(await r.sendWaiting(), isTrue);
      expect(relay.got, hasLength(2));
      expect(r.nothingWaits, isTrue);
      expect(jsonEncode(relay.got), isNot(contains('SECRET')));
    },
  );

  test('no connection: it waits, 30 days at most', () async {
    start(1, ['version 3.1.1+7', 'step home']);
    caught('1');
    relay.up = false;
    await reports().begin();
    expect(relay.got, isEmpty);
    expect(reports().nothingWaits, isFalse);
    relay.up = true;
    await reports().begin();
    expect(relay.got, hasLength(1));

    now = now.add(const Duration(days: 2));
    caught('2', type: 'SIGABRT');
    relay.up = false;
    await reports().begin();
    relay.up = true;
    now = DateTime.now().add(const Duration(days: 31));
    await reports().begin();
    expect(relay.got, hasLength(1));
    expect(reports().nothingWaits, isTrue);
  });

  test('the same crash once a day, and five in all', () async {
    start(1, ['version 3.1.1+7', 'step home']);
    for (var i = 0; i < 3; i++) {
      caught('$i');
    }
    await reports().begin();
    expect(relay.got, hasLength(1));
    for (final type in ['A', 'B', 'C', 'D', 'E', 'F']) {
      caught(type, type: type);
    }
    await reports().begin();
    expect(relay.got, hasLength(5));
    now = now.add(const Duration(hours: 25));
    caught('later');
    await reports().begin();
    expect(relay.got, hasLength(6));
  });

  test('off: nothing is sent, nor later what happened then', () async {
    start(1, ['version 3.1.1+7', 'step dart', 'failed StateError']);
    caught('1');
    final r = reports();
    CrashReports.onDesktop(r).turn(on: false);
    expect(r.on, isFalse);
    expect(r.available, isTrue);
    caught('2');
    r.dartError('StateError', '', handled: false, fatal: false);
    await reports().begin();
    caught('3');
    CrashReports.onDesktop(reports()).turn(on: true);
    expect(reports().on, isTrue);
    await reports().begin();
    expect(relay.got, isEmpty);
    caught('4');
    await reports().begin();
    expect(relay.got, hasLength(1));
  });

  test('off, and a person asks: only the last crash', () async {
    start(1, ['version 3.1.1+7', 'step home']);
    reports().turn(on: false);
    caught('1', type: 'First');
    caught('2', type: 'Last');
    expect(await reports().sendAsked(), isTrue);
    expect(
      (((relay.got.single['exception']! as Map)['values'] as List).single
          as Map)['type'],
      'Last',
    );
    expect(
      Directory(p.join(state.path, 'crashes')).listSync().whereType<File>(),
      isEmpty,
    );
  });

  test('a build without an address keeps and sends nothing', () async {
    start(1, ['version 3.1.1+7', 'step dart', 'failed StateError']);
    caught('1');
    final r = reports(address: '');
    expect(CrashReports.onDesktop(r).available, isFalse);
    await r.begin();
    expect(await r.sendAsked(), isFalse);
    expect(relay.got, isEmpty);
    expect(
      File(p.join(state.path, 'crashes', '1.envelope')).existsSync(),
      isFalse,
    );
  });

  test('damaged files break nothing', () async {
    start(1, ['version 3.1.1+7']);
    for (final (i, text) in [
      '',
      '{}',
      '{}\n{"type":"event"}\n{',
      '{}\n{"type":"event"}\n[]',
      '{}\n{"type":"event"}\n{"timestamp":5,"exception":7}',
    ].indexed) {
      File(p.join(state.path, 'crashes', '$i.envelope'))
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
    }
    await reports().begin();
    expect(relay.got, isEmpty);
    state.listSync().whereType<Directory>().forEach(
      (d) => d.deleteSync(recursive: true),
    );
    await reports().begin();
  });

  test('the language is the chosen one', () {
    final r = reports()..language = 'ar';
    expect(r.language, 'ar');
    expect(reports().language, 'ar');
  });

  test('how the last start ended, for the activity log', () {
    start(1, ['version 1+1', 'step run', 'step first-frame', 'died native']);
    start(2, ['version 1+1']);
    start(10, ['version 1+2']);
    expect(reports().lastStart, '1+1, last step none');
    expect(reports().version, '1+2');
    expect(
      '${PastStart.parse(['5 version 1+1', '6 step run', '7 step home', '8 step first-frame', '9 died native', '10 st'])}',
      '1+1, last step home, died native',
    );
  });

  test('the computer: its kind, not its name', () {
    final root = Directory(p.join(state.path, 'root'));
    void file(String path, String text) => File(p.join(root.path, path))
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    file('etc/os-release', 'NAME="Fedora"\nPRETTY_NAME="Fedora Linux 45"\n');
    file('etc/hostname', 'SECRET');
    file('proc/sys/kernel/osrelease', '7.3.1\n');
    file('proc/meminfo', 'MemTotal:  2048 kB\nMemAvailable: 1024 kB\n');
    file('sys/class/dmi/id/sys_vendor', 'LENOVO\n');
    file('sys/class/dmi/id/product_serial', 'SECRET');
    final facts = SystemFacts.read(
      root: '${root.path}/',
      env: {'XDG_CURRENT_DESKTOP': 'ubuntu:GNOME'},
    );
    expect(facts.contexts['os'], {
      'name': 'Linux',
      'version': 'Fedora Linux 45, 7.3.1',
    });
    expect(facts.contexts['device'], {
      'manufacturer': 'LENOVO',
      'archs': ['x86_64'],
      'memory_size': 2048 * 1024,
      'free_memory': 1024 * 1024,
    });
    expect(facts.tags, {'desktop': 'ubuntu'});
    expect(SystemFacts.read(root: '/nowhere/', env: {}).tags, isEmpty);
  }, testOn: 'linux');

  test('the relay gets it as Sentry writes it', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    var status = 200;
    final got = <(String, Map<String, String?>, List<String>)>[];
    server.listen((r) async {
      final body = utf8.decode(gzip.decode(await r.expand((b) => b).toList()));
      got.add((
        r.uri.path,
        {
          for (final h in ['x-sentry-auth', 'user-agent', 'referer'])
            h: r.headers.value(h),
        },
        body.split('\n'),
      ));
      r.response.statusCode = status;
      await r.response.close();
    });
    final sender = ReportSender('http://key@127.0.0.1:${server.port}/1');
    expect(await sender.send({'event_id': 'ab', 'x': 'ü'}), isTrue);
    expect(got.single.$1, '/api/1/envelope/');
    expect(got.single.$2, {
      'x-sentry-auth': 'Sentry sentry_version=7, sentry_key=key',
      'user-agent': 'Cinemakom',
      'referer': null,
    });
    expect(got.single.$3, [
      '{"event_id":"ab"}',
      '{"type":"event","length":26}',
      '{"event_id":"ab","x":"ü"}',
      '',
    ]);
    // Refused for good, busy, not there.
    for (final (code, done) in [(400, true), (429, false), (503, false)]) {
      status = code;
      expect(await sender.send({'event_id': 'ab'}), done);
    }
    await server.close(force: true);
    expect(await sender.send({'event_id': 'ab'}), isFalse);
    expect(await const ReportSender('nonsense').send({}), isFalse);
  });
}

class _Relay implements ReportSender {
  bool up = true;
  final got = <Map<String, Object?>>[];

  @override
  String get address => '';

  @override
  Future<bool> send(Map<String, Object?> report) async {
    if (up) got.add(report);
    return up;
  }
}
