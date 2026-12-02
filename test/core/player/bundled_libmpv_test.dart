// The app's own libmpv must win over any system copy or LIBMPV_LIBRARY_PATH
// (docs/PACKAGING.md §3–§4): two libmpv in one process abort when a video
// opens.

import 'package:cinemakom/core/player/media_kit_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Linux: the libmpv next to the app is used', () {
    expect(
      bundledLibmpv(
        executable: '/home/u/.local/lib/cinemakom/usr/lib/cinemakom/cinemakom',
        isWindowsOverride: false,
        exists: (path) => true,
      ),
      '/home/u/.local/lib/cinemakom/usr/lib/cinemakom/lib/libmpv.so.2',
    );
  });

  test(
    'Linux: without one (a development build), the system libmpv is used',
    () {
      expect(
        bundledLibmpv(
          executable: '/src/build/linux/x64/debug/bundle/cinemakom',
          isWindowsOverride: false,
          exists: (path) => false,
        ),
        isNull,
      );
    },
  );

  test('Windows: the libmpv-2.dll next to cinemakom.exe is used', () {
    expect(
      bundledLibmpv(
        executable:
            r'C:\Users\u\AppData\Local\Programs\Cinemakom\cinemakom.exe',
        isWindowsOverride: true,
        exists: (path) => true,
      ),
      r'C:\Users\u\AppData\Local\Programs\Cinemakom\libmpv-2.dll',
    );
  });

  test('Windows: returns null if no libmpv-2.dll is beside the executable', () {
    expect(
      bundledLibmpv(
        executable: r'C:\src\cinemakom.exe',
        isWindowsOverride: true,
        exists: (path) => false,
      ),
      isNull,
    );
  });

  test('two libmpv mapped are found (issue #15); one, or none, is fine', () {
    const app =
        '/home/u/.local/lib/cinemakom/usr/lib/cinemakom/lib/libmpv.so.2';
    String line(String path) =>
        '7f0c2a000000-7f0c2a100000 r-xp 00001000 103:02 4198 $path';
    final one = [
      line(app),
      line(app),
      line('/usr/lib/libc.so.6'),
      '7ffd5b5e0000-7ffd5b601000 rw-p 00000000 00:00 0 [stack]',
      '7f0c29000000-7f0c29100000 rw-p 00000000 00:00 0 ',
    ].join('\n');
    expect(mappedLibmpv(one), {app});
    expect(mappedLibmpv('$one\n${line('/usr/lib/libmpv.so.2.5.0')}'), {
      app,
      '/usr/lib/libmpv.so.2.5.0',
    });
    expect(mappedLibmpv(line('/usr/lib/libmpv-utils.so')), isEmpty);
    expect(mappedLibmpv(''), isEmpty);
  });
}
