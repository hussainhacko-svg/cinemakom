import 'dart:convert';

import 'package:background_downloader/background_downloader.dart';
// ignore: implementation_imports
import 'package:background_downloader/src/native_downloader.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Patch AF of our engine (docs/DOWNLOADS.md §13.48): what a range said while
// the app was closed goes to its download, as when it's open. It went to the
// general retries, which ran the range beside its resumed download: two
// copies of it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("a range's stored failure goes to its download, and isn't retried "
      'on its own', () async {
    final parent = ParallelDownloadTask(
      taskId: 'film',
      url: 'https://example.com/a.mp4',
      chunks: 4,
      retries: 10,
    );
    final range = Chunk(
      parentTask: parent,
      url: 'https://example.com/a.mp4',
      filename: 'range',
      fromByte: 0,
      toByte: 999,
    ).task;
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(NativeDownloader.methodChannel, (
      call,
    ) async {
      calls.add(call);
      return switch (call.method) {
        'popStatusUpdates' => jsonEncode({
          range.taskId: jsonEncode(
            TaskStatusUpdate(
              range,
              TaskStatus.failed,
              TaskConnectionException('gone'),
            ).toJson(),
          ),
        }),
        'popProgressUpdates' => jsonEncode({
          range.taskId: jsonEncode(TaskProgressUpdate(range, 0.5).toJson()),
        }),
        'popResumeData' => '{}',
        _ => null,
      };
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        NativeDownloader.methodChannel,
        null,
      ),
    );

    final downloader = AndroidDownloader();
    await downloader.retrieveLocallyStoredData();
    await Future<void>.delayed(const Duration(milliseconds: 300));

    expect(downloader.tasksWaitingToRetry, isEmpty);
    final status = calls.singleWhere((c) => c.method == 'chunkStatusUpdate');
    final args = status.arguments as List;
    expect(args.take(3), ['film', range.taskId, TaskStatus.failed.index]);
    expect(args[3], contains('gone'));
    final progress = calls.singleWhere(
      (c) => c.method == 'chunkProgressUpdate',
    );
    expect(progress.arguments, ['film', range.taskId, 0.5]);
  });
}
