import 'package:flutter/widgets.dart';

import 'start_record.dart';

/// Home has something to show: called while it builds, every time. The
/// first time, notes when that frame is done, and then when the first
/// picture is in one ([StartRecord.shows]). It asks for no frames of its
/// own: a picture that arrives brings one.
void homeShowsContent() {
  final record = StartRecord.instance;
  if (_watched == record) return;
  _watched = record;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    record.shows(StartMoment.content);
    _watchForPicture(record);
  });
}

StartRecord? _watched;

void _watchForPicture(StartRecord record) {
  if (_watched != record) return;
  if (PaintingBinding.instance.imageCache.currentSize > 0) {
    record.shows(StartMoment.picture);
  } else {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _watchForPicture(record),
    );
  }
}
