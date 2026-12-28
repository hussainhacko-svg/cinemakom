import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Fetches files on an isolate of its own, each handed over whole.
///
/// On the main isolate a download is hundreds of small events (decrypting,
/// parsing, a write for every chunk) on the thread that answers the remote
/// and builds every frame: with Down held on the TCL they took 2.0 s of its
/// main thread where the frames took 0.9 (docs/OPTIMIZATION.md Z6).
///
/// The answer is the package's own [HttpGetResponse], so what counts as
/// fresh and what a file is called stay as they were.
class BackgroundFetcher extends FileService {
  BackgroundFetcher({this.connectionTimeout = const Duration(seconds: 10)});

  final Duration connectionTimeout;

  final _waiting = <int, Completer<_Answer>>{};
  int _next = 0;
  Future<SendPort>? _worker;

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final worker = await (_worker ??= _start());
    final id = _next++;
    final answer = (_waiting[id] = Completer()).future;
    worker.send((id: id, url: url, headers: headers ?? const {}));
    final _Answer(:status, :body, headers: answered, :error) = await answer;
    if (error != null) throw _thrown(error, url);
    final bytes = body!.materialize().asUint8List();
    return HttpGetResponse(
      http.StreamedResponse(
        Stream.value(bytes),
        status,
        contentLength: bytes.length,
        headers: answered,
      ),
      Uri.parse(url),
    );
  }

  Future<SendPort> _start() async {
    final ready = Completer<SendPort>();
    late final RawReceivePort port;
    port = RawReceivePort((Object? message) {
      switch (message) {
        case SendPort():
          ready.complete(message);
        case _Answer(:final id):
          _waiting.remove(id)?.complete(message);
        default:
          // The isolate ended (its `onExit`): the next fetch starts another
          port.close();
          _worker = null;
          final lost = [..._waiting.values];
          _waiting.clear();
          for (final w in lost) {
            w.complete(const _Answer(-1, error: (_Kind.other, 'stopped')));
          }
          if (!ready.isCompleted) {
            ready.completeError(const HttpException('no isolate'));
          }
      }
    }, 'images');
    port.keepIsolateAlive = false;
    try {
      await Isolate.spawn(
        _serve,
        (port.sendPort, connectionTimeout),
        onExit: port.sendPort,
        errorsAreFatal: false,
        debugName: 'images',
      );
    } on Object {
      port.close();
      _worker = null;
      rethrow;
    }
    return ready.future;
  }

  static Object _thrown((_Kind, String) error, String url) =>
      switch (error.$1) {
        _Kind.socket => SocketException(error.$2),
        _Kind.other => HttpException(error.$2, uri: Uri.tryParse(url)),
      };
}

enum _Kind { socket, other }

typedef _Request = ({int id, String url, Map<String, String> headers});

class _Answer {
  const _Answer(
    this.id, {
    this.status = 0,
    this.headers = const {},
    this.body,
    this.error,
  });

  final int id;
  final int status;
  final Map<String, String> headers;
  final TransferableTypedData? body;
  final (_Kind, String)? error;
}

void _serve((SendPort, Duration) start) {
  final (main, timeout) = start;
  final client = IOClient(HttpClient()..connectionTimeout = timeout);
  final requests = ReceivePort('images');
  main.send(requests.sendPort);
  requests.listen((message) => unawaited(_fetch(client, message, main)));
}

Future<void> _fetch(IOClient client, Object? message, SendPort main) async {
  final request = message! as _Request;
  try {
    final answer = await client.send(
      http.Request('GET', Uri.parse(request.url))
        ..headers.addAll(request.headers),
    );
    final body = BytesBuilder(copy: false);
    await answer.stream.forEach(body.add);
    main.send(
      _Answer(
        request.id,
        status: answer.statusCode,
        headers: answer.headers,
        body: TransferableTypedData.fromList([body.takeBytes()]),
      ),
    );
  } on Object catch (e) {
    // `ClientException` stands in for the socket's own when there's no answer
    final socket = e is SocketException || e is http.ClientException;
    main.send(
      _Answer(request.id, error: (socket ? _Kind.socket : _Kind.other, '$e')),
    );
  }
}
