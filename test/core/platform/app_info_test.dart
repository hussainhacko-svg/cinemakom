// The device's line in the activity log and bug reports.

import 'dart:io';

import 'package:cinemakom/core/platform/app_info.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("Linux: the system's full name, quoted or not", () {
    expect(
      linuxName('NAME="Ubuntu"\nPRETTY_NAME="Ubuntu 24.04.1 LTS"\nID=ubuntu\n'),
      'Ubuntu 24.04.1 LTS',
    );
    expect(linuxName("PRETTY_NAME='Fedora Linux 45'"), 'Fedora Linux 45');
    expect(linuxName('ID=arch\nPRETTY_NAME=Omarchy\n'), 'Omarchy');
    expect(linuxName('ID=arch\n'), isNull);
  });

  test('Windows: without the quotes Dart puts around the name', () {
    expect(
      windowsName('"Windows 11 Pro" 10.0 (Build 26100)'),
      'Windows 11 Pro 10.0 (Build 26100)',
    );
  });

  test('this computer has more of a name than its platform', () async {
    final info = await readAppInfo();
    expect(info.device, isNotEmpty);
    if (Platform.isLinux || Platform.isWindows) {
      expect(info.device, isNot(Platform.operatingSystem));
    }
  });
}
