import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cinemakom/core/network/background_fetcher.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Uint8List> _body(FileServiceResponse r) async =>
    (await r.content.fold(BytesBuilder(), (b, c) => b..add(c))).takeBytes();

void main() {
  late HttpServer server;
  late String at;
  final big = Uint8List.fromList([
    for (var i = 0; i < 3000000; i++) (i * 7) & 255,
  ]);

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    at = 'http://127.0.0.1:${server.port}';
    server.listen((r) async {
      final out = r.response;
      switch (r.uri.path) {
        case '/big':
          out.headers.contentType = ContentType('image', 'jpeg');
          out.headers.set('etag', '"one"');
          out.headers.set('cache-control', 'max-age=60');
          out.add(big);
        case '/headers':
          out.write(r.headers.value('referer'));
        case '/same':
          out.statusCode = r.headers.value('if-none-match') == '"one"'
              ? 304
              : 200;
        case '/cut':
          final socket = await out.detachSocket(writeHeaders: false);
          socket.write('HTTP/1.1 200 OK\r\ncontent-length: 1000\r\n\r\nabc');
          await socket.flush();
          await socket.close();
          return;
        case final path when path.startsWith('/n'):
          out.write(path);
        default:
          out.statusCode = 404;
      }
      await out.close();
    });
  });
  tearDown(() => server.close(force: true));

  test('a file arrives whole, with what the cache reads from it', () async {
    final r = await BackgroundFetcher().get('$at/big');
    expect(r.statusCode, 200);
    expect(r.contentLength, big.length);
    expect(r.eTag, '"one"');
    expect(r.fileExtension, '.jpg');
    final left = r.validTill.difference(DateTime.now());
    expect(left.inSeconds, inInclusiveRange(50, 60));
    expect(await r.content.length, 1);
    expect(
      await _body(await BackgroundFetcher().get('$at/big')),
      orderedEquals(big),
    );
  });

  test('headers go along; 304 and 404 are answers, not errors', () async {
    final f = BackgroundFetcher();
    final r = await f.get('$at/headers', headers: {'referer': 'here'});
    expect(utf8.decode(await _body(r)), 'here');
    final same = await f.get('$at/same', headers: {'if-none-match': '"one"'});
    expect(same.statusCode, 304);
    expect((await f.get('$at/gone')).statusCode, 404);
  });

  test('many at once: each gets its own', () async {
    final f = BackgroundFetcher();
    final all = await Future.wait([
      for (var i = 0; i < 40; i++) f.get('$at/n$i').then(_body),
    ]);
    expect(all.map(utf8.decode), [for (var i = 0; i < 40; i++) '/n$i']);
  });

  test(
    'no answer, or one cut short, is an error; the next still works',
    () async {
      final f = BackgroundFetcher();
      final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = closed.port;
      await closed.close();
      await expectLater(
        f.get('http://127.0.0.1:$port/x'),
        throwsA(isA<SocketException>()),
      );
      await expectLater(f.get('$at/cut'), throwsA(isA<IOException>()));
      expect(utf8.decode(await _body(await f.get('$at/n1'))), '/n1');
    },
  );
}
