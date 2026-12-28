import 'dart:ui' show Size;

import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/features/player/widgets/subtitle_layer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  double medium(double width, double height) =>
      SubtitleLayer.fontSizeFor(Size(width, height), 1);

  test('subtitles are the same part of the picture on every screen', () {
    expect(medium(844, 390), 19.5); // a phone on its side
    expect(medium(960, 540), 27); // a TV
    expect(medium(1920, 1080), 54);
    expect(medium(2560, 1440), 72); // no cap on a big monitor
    expect(medium(3840, 2160), 108);
  });

  test('a tall window sizes them by its picture, a small one keeps 16', () {
    expect(medium(1280, 1440), 36);
    expect(medium(480, 270), 16);
  });

  test('five sizes, each about 1.2 times the last; the old three kept', () {
    const sizes = SubtitleSize.values;
    expect(
      {for (final s in sizes.skip(1).take(3)) s.name: s.scale},
      {'small': 0.85, 'medium': 1.0, 'large': 1.2},
    );
    for (final (i, s) in sizes.skip(1).indexed) {
      expect(s.scale / sizes[i].scale, closeTo(1.2, 0.03));
      expect(sizes[i].step(1), s);
      expect(s.step(-1), sizes[i]);
    }
    expect(sizes.first.step(-1), isNull);
    expect(sizes.last.step(1), isNull);
  });
}
