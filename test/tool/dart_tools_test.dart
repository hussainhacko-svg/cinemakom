// The tools in tool/ run with plain `dart run`, which has no Flutter: one
// import of it anywhere in what they use, and they don't compile.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Packages that need Flutter, by their own pubspec.
Set<String> _flutterPackages() {
  final lock = File('.dart_tool/package_config.json').readAsStringSync();
  return {
    'flutter',
    for (final m in RegExp(
      r'"name": "([^"]+)",\s*"rootUri": "([^"]+)"',
    ).allMatches(lock))
      if (m[1] != 'cinemakom' &&
          File.fromUri(
                Uri.file(p.absolute('.dart_tool/'))
                    .resolve('${m[2]}/pubspec.yaml'),
              )
              .readAsStringSync()
              .contains(RegExp(r'^\s+sdk: flutter', multiLine: true)))
        m[1]!,
  };
}

void main() {
  final import = RegExp(r"^\s*(?:import|export)\s+'([^']+)'", multiLine: true);
  final flutter = _flutterPackages();

  final tools = Directory('tool')
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));
  for (final tool in tools) {
    test('${p.basename(tool.path)} needs no Flutter', () {
      final cameFrom = <String, String?>{p.normalize(tool.path): null};
      final queue = [...cameFrom.keys];
      String chain(String? file) =>
          [for (var f = file; f != null; f = cameFrom[f]) f].join(' <- ');
      while (queue.isNotEmpty) {
        final file = queue.removeLast();
        for (final m in import.allMatches(File(file).readAsStringSync())) {
          final uri = Uri.parse(m[1]!);
          expect(uri.toString(), isNot('dart:ui'), reason: chain(file));
          if (uri.isScheme('dart')) continue;
          final String next;
          if (uri.isScheme('package')) {
            final package = uri.pathSegments.first;
            if (package != 'cinemakom') {
              expect(flutter, isNot(contains(package)), reason: chain(file));
              continue;
            }
            next = p.joinAll(['lib', ...uri.pathSegments.skip(1)]);
          } else {
            next = p.normalize(p.join(p.dirname(file), m[1]));
          }
          if (cameFrom.containsKey(next)) continue;
          cameFrom[next] = file;
          queue.add(next);
        }
      }
      // It looked further than the tool itself.
      if (p.basename(tool.path) == 'api_contract_check.dart') {
        expect(cameFrom.length, greaterThan(10));
      }
    });
  }
}
