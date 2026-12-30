import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../network/report_sender.dart';
import '../platform/app_dirs.dart';
import 'crash_test.dart';
import 'past_start.dart';

/// The crash reports on Linux (docs/CRASHES.md §6.10). The runner's catcher
/// (`linux/runner/crash_catcher.cc`) leaves native crashes and freezes as
/// files; here they, and Dart's errors, become reports, and wait on the disk
/// until they're sent.
///
/// A report is **made** here of the fields it may hold (§5.3) and never
/// copied from what was caught, which has a random user ID and whole paths.
/// The relay has the same list. Android's `CrashReports.kt` is the same thing
/// around Sentry's SDK.
class DesktopReports {
  DesktopReports({
    required this.state,
    required this.address,
    ReportSender? sender,
    DateTime Function()? clock,
    this.system = const SystemFacts(),
    this.environment = const {},
  }) : _send = (sender ?? ReportSender(address)).send,
       _clock = clock ?? DateTime.now;

  /// For the start whose record is at [path], or `null` where there is none:
  /// the record is in `<state>/starts`.
  static DesktopReports? of(String? path) => path == null || !Platform.isLinux
      ? null
      : DesktopReports(
          state: p.dirname(p.dirname(path)),
          address:
              crashTestRelay ?? const String.fromEnvironment('CRASH_REPORTS'),
          system: SystemFacts.read(),
          environment: Platform.environment,
        );

  static const _commit = String.fromEnvironment('COMMIT');
  static const mostADay = 5;
  static const _mostWaiting = 10;
  static const _mostFrames = 100;
  static const _day = Duration(days: 1);

  /// The app's state folder.
  final String state;

  /// Where reports go; empty in a build that sends none.
  final String address;
  final SystemFacts system;
  final Map<String, String> environment;
  final Future<bool> Function(Map<String, Object?> report) _send;
  final DateTime Function() _clock;

  File get _off => File(p.join(state, 'crash-reports-off'));
  File get _sentLog => File(p.join(state, 'crash-reports-sent'));
  File get _language => File(p.join(state, 'app-language'));
  Directory get _caught => Directory(p.join(state, 'crashes'));
  Directory get _waiting => Directory(p.join(state, 'crashes', 'waiting'));

  bool get available => address.isNotEmpty;
  bool get on => available && !_off.existsSync();

  List<PastStart> get _starts =>
      PastStart.all(Directory(p.join(state, 'starts')));

  /// This build's, as the runner wrote it: `3.1.1+5031`.
  String get version => _starts.lastOrNull?.version ?? '';

  /// How the start before this one ended, for the activity log.
  String? get lastStart {
    final starts = _starts;
    return starts.length < 2 ? null : '${starts[starts.length - 2]}';
  }

  /// At the start: what the last one left becomes a report, and everything
  /// that waits is sent. With reports off, or nowhere to send them, it's
  /// deleted. Never throws.
  Future<void> begin() async {
    try {
      if (on) {
        collect();
      } else {
        _forget();
        return;
      }
    } on Object {
      // The app goes on without them.
    }
    await sendWaiting();
  }

  /// Makes reports of what was caught and of a `main` that failed. [asked]:
  /// a person pressed Send report, so past the limits.
  void collect({bool asked = false}) {
    final starts = _starts;
    for (final file in _files(_caught, '.envelope')) {
      try {
        final event = _ofCaught(file.readAsStringSync(), starts);
        // Deleted first: one that breaks this mustn't do it at every start.
        file.deleteSync();
        if (event != null) _keep(event, asked: asked);
      } on Object {
        _delete(file);
      }
    }
    for (final start in starts) {
      final failed = start.failed;
      if (failed == null || start.reported) continue;
      _reported(start);
      _keep(
        _ofDart(failed, start.trace, start, at: start.endedAt!, how: 'main'),
        asked: asked,
      );
    }
  }

  /// A Dart error in this run of the app, now. [fatal]: `main` failed.
  void dartError(
    String type,
    String stack, {
    required bool handled,
    required bool fatal,
  }) {
    if (!on) return;
    try {
      final start = _starts.lastOrNull;
      _keep(
        _ofDart(
          type,
          stack.split('\n'),
          start,
          at: _clock().millisecondsSinceEpoch,
          how: fatal ? 'main' : 'dart',
          handled: handled,
        ),
      );
      // Or the next start would make it a report again.
      if (fatal && start != null) _reported(start);
    } on Object {
      return;
    }
    if (!fatal) unawaited(sendWaiting());
  }

  /// Settings → Help. Off deletes what waits; what happens while they're off
  /// is never sent, also not after they're on again.
  void turn({required bool on}) {
    try {
      if (on) {
        _forget();
        _delete(_off);
      } else {
        _off
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('');
        _forget();
      }
    } on Object {
      // As it was.
    }
  }

  /// The app's language, for the recovery screen and the reports: the
  /// settings may be what can't be read.
  set language(String code) {
    try {
      if (language != code || !_language.existsSync()) {
        _language.writeAsStringSync(code);
      }
    } on Object {
      // English next time.
    }
  }

  String get language {
    try {
      final code = _language.readAsStringSync().trim();
      if (code == 'ar' || code == 'en') return code;
    } on Object {
      // Not chosen yet: the computer's.
    }
    return Platform.localeName.startsWith('ar') ? 'ar' : 'en';
  }

  /// The recovery screen's Send report: what waits. With reports off, the
  /// crash that led there and nothing else, and nothing stays behind unless
  /// it couldn't leave. Whether everything left.
  Future<bool> sendAsked() async {
    if (!available) return false;
    if (on) return sendWaiting();
    try {
      final caught = _files(_caught, '.envelope');
      caught.take(max(0, caught.length - 1)).forEach(_delete);
      final failed = _starts.where((s) => s.failed != null && !s.reported);
      failed.take(max(0, failed.length - 1)).toList().forEach(_reported);
      collect(asked: true);
    } on Object {
      return false;
    }
    return sendWaiting();
  }

  /// Sends what waits, oldest first; whether nothing is left. One at a time.
  Future<bool> sendWaiting() => _sending ??= _sendAll().whenComplete(() {
    _sending = null;
  });
  Future<bool>? _sending;

  Future<bool> _sendAll() async {
    try {
      final old = _clock().subtract(_day * 30);
      // Looked at again each time: one may have been added meanwhile.
      for (;;) {
        final file = _files(_waiting, '.json').firstOrNull;
        if (file == null) return true;
        if (file.lastModifiedSync().isBefore(old)) {
          _delete(file);
          continue;
        }
        final Map<String, Object?> report;
        try {
          report = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
        } on Object {
          _delete(file);
          continue;
        }
        if (!await _send(report)) return false;
        file.deleteSync();
      }
    } on Object {
      return false;
    }
  }

  bool get nothingWaits => _files(_waiting, '.json').isEmpty;

  void _keep(Map<String, Object?> report, {bool asked = false}) {
    if (!asked && !crashTestUnlimited && !_allow(report)) return;
    _waiting.createSync(recursive: true);
    final name = '${_clock().millisecondsSinceEpoch}-${report['event_id']}';
    File(p.join(_waiting.path, '$name.new'))
      ..writeAsStringSync(jsonEncode(report))
      ..renameSync(p.join(_waiting.path, '$name.json'));
    final files = _files(_waiting, '.json');
    for (final f in files.take(max(0, files.length - _mostWaiting))) {
      _delete(f);
    }
  }

  void _forget() {
    for (final f in _files(_caught, '.envelope')) {
      _delete(f);
    }
    for (final f in _files(_waiting, '.json')) {
      _delete(f);
    }
    for (final s in _starts) {
      if (s.failed != null && !s.reported) _reported(s);
    }
  }

  void _reported(PastStart start) => start.file?.writeAsStringSync(
    '${_clock().millisecondsSinceEpoch} reported now\n',
    mode: FileMode.append,
  );

  /// The same crash once a day, and at most [mostADay] in all. A list that
  /// can't be read or written holds nothing back.
  bool _allow(Map<String, Object?> report) {
    final now = _clock().millisecondsSinceEpoch;
    final key = _keyOf(report);
    var today = <List<String>>[];
    try {
      today = [
        for (final line in _sentLog.readAsLinesSync())
          if (line.split(' ') case [final time, final hash])
            if (int.tryParse(time) case final t?
                when t > now - _day.inMilliseconds && t < now + 3600000)
              [time, hash],
      ];
    } on Object {
      // None yet.
    }
    if (today.length >= mostADay || today.any((l) => l[1] == key)) return false;
    try {
      _sentLog.writeAsStringSync(
        [
          ...today,
          ['$now', key],
        ].map((l) => '${l.join(' ')}\n').join(),
      );
    } on Object {
      // As above.
    }
    return true;
  }

  /// The error and the three calls it happened in, or the step it got to. An
  /// address differs at every start, so a native call is where it is in its
  /// library.
  static String _keyOf(Map<String, Object?> report) {
    final e = _lastException(report);
    final images = {
      for (final i in _list(_map(report['debug_meta'])['images']))
        _map(i)['code_file']: _hex(_map(i)['image_addr']),
    };
    final top = _list(_map(e['stacktrace'])['frames']).reversed.take(3).map((
      f,
    ) {
      final frame = _map(f);
      final at = _hex(frame['instruction_addr']);
      return '${frame['package'] ?? frame['filename']}'
          '.${frame['function'] ?? (at == null ? '' : at - (images[frame['package']] ?? 0))}';
    });
    final key = [
      e['type'],
      if (top.isEmpty) _map(report['tags'])['step'] else ...top,
    ].join('|');
    // FNV-1a: `hashCode` is another at every start.
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(key)) {
      hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16);
  }

  // --- What a report holds ---

  /// The parts every report has. [at] is when it happened, in [start].
  Map<String, Object?> _report(
    PastStart? start, {
    required int at,
    required String level,
    required String platform,
  }) {
    final version = start?.version;
    final current = this.version;
    return {
      'event_id': [
        for (var i = 0; i < 16; i++)
          _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ].join(),
      'timestamp': at / 1000,
      'platform': platform,
      'level': level,
      'environment': 'production',
      if (version != null) ...{
        'release': '$appId${crashTestBuild ? '.crashtest' : ''}@$version',
        if (version.contains('+')) 'dist': version.split('+').last,
      },
      'tags': {
        'step': ?start?.lastStep,
        if (start?.startedAt case final from?)
          'seconds': '${(at - from) ~/ 1000}',
        'ui': 'desktop',
        'apk': environment.containsKey('APPIMAGE') ? 'appimage' : 'bundle',
        'language': language,
        if (_commit.isNotEmpty && version == current) 'commit': _commit,
        ...system.tags,
      },
      'contexts': {
        ...system.contexts,
        if (version != null)
          'app': {
            'app_version': version.split('+').first,
            if (version.contains('+')) 'app_build': version.split('+').last,
          },
      },
      'breadcrumbs': {
        'values': [
          for (final (time, note) in start?.notes ?? const <(int, String)>[])
            if (_note.hasMatch(note))
              {
                'timestamp': time / 1000,
                'category': note.split(' ').first,
                'message': note,
                'level': 'info',
              },
        ],
      },
    };
  }

  static final _random = Random.secure();
  static final _note = RegExp(r'^[a-zA-Z]+( [a-zA-Z]+| \d{1,6}){0,2}$');

  // #3      _HomeState.build (package:cinemakom/features/home.dart:12:5)
  static final _dartFrame = RegExp(
    r'^#\d+\s+(.+?) \((.+?)(?::(\d+))?(?::(\d+))?\)$',
  );

  Map<String, Object?> _ofDart(
    String type,
    List<String> trace,
    PastStart? start, {
    required int at,
    required String how,
    bool handled = false,
  }) => {
    ..._report(
      start,
      at: at,
      level: how == 'main' ? 'fatal' : 'error',
      platform: 'other',
    ),
    'exception': {
      'values': [
        {
          'type': _name.hasMatch(type) ? type : 'Error',
          'mechanism': {'type': how, 'handled': handled},
          'stacktrace': {
            // Sentry wants the crashing call last.
            'frames': [
              for (final line in trace.take(_mostFrames).toList().reversed)
                if (_dartFrame.firstMatch(line.trim()) case final m?)
                  {
                    'platform': 'dart',
                    'function': m[1],
                    // A path only when it's code's own, never a folder's.
                    if (m[2]!.startsWith(RegExp('package:|dart:')))
                      'abs_path': m[2],
                    'filename': m[2]!.split('/').last,
                    'lineno': ?int.tryParse(m[3] ?? ''),
                    'colno': ?int.tryParse(m[4] ?? ''),
                    'in_app': m[2]!.startsWith('package:cinemakom/'),
                  },
            ],
          },
        },
      ],
    },
  };

  /// A crash or a freeze, as Sentry's library wrote it: a line about the
  /// file, one about the item, and the item. `null` when it isn't one.
  Map<String, Object?>? _ofCaught(String envelope, List<PastStart> starts) {
    final lines = envelope.split('\n');
    for (var i = 1; i + 1 < lines.length; i++) {
      if (!lines[i].startsWith('{"type":"event"')) continue;
      final event = _map(jsonDecode(lines[i + 1]));
      final e = _lastException(event);
      final at = DateTime.tryParse('${event['timestamp']}');
      final type = '${e['type']}';
      if (at == null || !_name.hasMatch(type)) return null;
      final time = at.millisecondsSinceEpoch;
      final frames = _list(_map(e['stacktrace'])['frames'])
          .map((f) => _hex(_map(f)['instruction_addr']))
          .nonNulls
          .toList();
      final last = frames.skip(max(0, frames.length - _mostFrames)).toList();
      final libraries = _libraries(event, last);
      final mechanism = _map(e['mechanism']);
      final signal = _map(_map(mechanism['meta'])['signal']);
      return {
        ..._report(
          // The run that was going then.
          starts.lastWhere(
            (s) => (s.startedAt ?? time + 1) <= time,
            orElse: () => PastStart.parse(const []),
          ),
          at: time,
          level: mechanism['handled'] == true ? 'error' : 'fatal',
          platform: 'native',
        ),
        'exception': {
          'values': [
            {
              'type': type,
              'mechanism': {
                'type': type == 'AppHang' ? 'AppHang' : 'signalhandler',
                'handled': mechanism['handled'] == true,
                if (signal['name'] case final String name
                    when _name.hasMatch(name))
                  'meta': {
                    'signal': {'name': name, 'number': ?_int(signal['number'])},
                  },
              },
              'stacktrace': {
                'frames': [
                  for (final a in last)
                    {
                      'platform': 'native',
                      'instruction_addr': '0x${a.toRadixString(16)}',
                      if (_at(libraries, a) case final lib?) ...{
                        'package': lib.name,
                        'image_addr': '0x${lib.from.toRadixString(16)}',
                        'in_app': const {
                          'libapp.so',
                          'cinemakom',
                        }.contains(lib.name),
                      },
                    },
                ],
              },
            },
          ],
        },
        'debug_meta': {
          'images': [
            for (final l in libraries)
              {
                'type': 'elf',
                'code_file': l.name,
                'code_id': ?l.codeId,
                'debug_id': ?l.debugId,
                'image_addr': '0x${l.from.toRadixString(16)}',
                'image_size': l.size,
              },
          ],
        },
      };
    }
    return null;
  }

  /// The loaded libraries that [addresses] are in, without their folders:
  /// those hold the user's name.
  static List<_Library> _libraries(
    Map<String, Object?> event,
    List<int> addresses,
  ) {
    String? id(Object? v) =>
        v is String && RegExp(r'^[0-9a-fA-F-]{1,80}$').hasMatch(v) ? v : null;
    return [
      for (final i in _list(_map(event['debug_meta'])['images']).map(_map))
        if ((_hex(i['image_addr']), _int(i['image_size']))
            case (final from?, final size?)
            when addresses.any((a) => a >= from && a < from + size))
          _Library(
            _fileName(i['code_file']),
            from,
            size,
            id(i['code_id']),
            id(i['debug_id']),
          ),
    ];
  }

  static _Library? _at(List<_Library> libraries, int address) {
    for (final l in libraries) {
      if (address >= l.from && address < l.from + l.size) return l;
    }
    return null;
  }

  static String _fileName(Object? path) {
    final name = '$path'.split('/').last;
    return RegExp(r'^[\w.+@:$\[\]-]{1,120}$').hasMatch(name) ? name : 'library';
  }

  /// A class or a signal. A message doesn't fit.
  static final _name = RegExp(r'^[\w$.<>?]{1,80}(, [\w$.<>?]{1,80}){0,3}$');

  static Map<String, Object?> _lastException(Map<String, Object?> event) =>
      _map(_list(_map(event['exception'])['values']).lastOrNull);
  static Map<String, Object?> _map(Object? v) =>
      v is Map<String, Object?> ? v : const {};
  static List<Object?> _list(Object? v) => v is List<Object?> ? v : const [];
  static int? _int(Object? v) => v is num ? v.toInt() : null;
  static int? _hex(Object? v) => v is String ? int.tryParse(v) : null;

  static List<File> _files(Directory dir, String ending) {
    try {
      return [
        for (final f in dir.listSync().whereType<File>())
          if (f.path.endsWith(ending)) f,
      ]..sort((a, b) => a.path.compareTo(b.path));
    } on Object {
      return const [];
    }
  }

  static void _delete(File file) {
    try {
      if (file.existsSync()) file.deleteSync();
    } on Object {
      // Next time.
    }
  }
}

class _Library {
  const _Library(this.name, this.from, this.size, this.codeId, this.debugId);

  final String name;
  final int from;
  final int size;
  final String? codeId;
  final String? debugId;
}

/// What a report says about the computer (§5.3): nothing that tells one from
/// another of its kind. No computer name, user or serial number.
class SystemFacts {
  const SystemFacts({this.contexts = const {}, this.tags = const {}});

  /// Never throws: what can't be read isn't said.
  factory SystemFacts.read({String root = '/', Map<String, String>? env}) {
    String? text(String path) {
      try {
        final v = File('$root$path').readAsStringSync().trim();
        return v.isEmpty ? null : v;
      } on Object {
        return null;
      }
    }

    String? short(String? v) =>
        v == null || v.length <= 80 ? v : v.substring(0, 80);
    int? memory(String name) {
      final m = RegExp(
        '^$name:\\s+(\\d+) kB',
        multiLine: true,
      ).firstMatch(text('proc/meminfo') ?? '');
      return m == null ? null : int.parse(m[1]!) * 1024;
    }

    final distribution = RegExp(
      r'^PRETTY_NAME="?(.*?)"?$',
      multiLine: true,
    ).firstMatch(text('etc/os-release') ?? '')?[1];
    final kernel = text('proc/sys/kernel/osrelease');
    final desktop = (env ?? Platform.environment)['XDG_CURRENT_DESKTOP']
        ?.split(':')
        .first;
    return SystemFacts(
      contexts: {
        'os': {
          'name': 'Linux',
          'version': ?short([?distribution, ?kernel].join(', ')),
        },
        'device': {
          'manufacturer': ?short(text('sys/class/dmi/id/sys_vendor')),
          'model': ?short(text('sys/class/dmi/id/product_name')),
          'archs': [Abi.current() == Abi.linuxArm64 ? 'arm64' : 'x86_64'],
          'memory_size': ?memory('MemTotal'),
          'free_memory': ?memory('MemAvailable'),
        },
      },
      tags: {
        if (desktop != null && RegExp(r'^[\w.+-]{1,40}$').hasMatch(desktop))
          'desktop': desktop,
        'gpu': ?_graphics(root),
      },
    );
  }

  /// The graphics drivers in use: `i915+nvidia`.
  static String? _graphics(String root) {
    try {
      final names = {
        for (final card in Directory('${root}sys/class/drm').listSync())
          if (RegExp(r'^card\d+$').hasMatch(p.basename(card.path)))
            p.basename(
              Link('${card.path}/device/driver').resolveSymbolicLinksSync(),
            ),
      }.toList()..sort();
      return names.isEmpty ? null : names.join('+');
    } on Object {
      return null;
    }
  }

  final Map<String, Object?> contexts;
  final Map<String, String> tags;
}
