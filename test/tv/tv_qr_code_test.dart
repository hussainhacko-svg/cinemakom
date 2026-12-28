// The TV's QR codes (lib/tv/widgets/tv_qr_code.dart), square by square: a
// phone has to read them.

import 'dart:ui' as ui;

import 'package:cinemakom/app/theme/marquee_colors.dart';
import 'package:cinemakom/tv/widgets/tv_qr_code.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

void main() {
  for (final (what, data) in [
    ('an address', 'http://192.168.1.5:41234/abcdef'),
    (
      'a long mail',
      'mailto:support@cinemakom.com?subject=Cinemakom&body='
          '${Uri.encodeComponent('الإصدار 3.1.1 (12) · Android 14 ' * 8)}',
    ),
  ]) {
    testWidgets('$what: every square where the code has it', (tester) async {
      // What Android TV draws at: 960 dp on 1920 pixels.
      const scale = 2.0;
      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: TvQrCode(data: data, label: 'By email', size: 150),
            ),
          ),
        ),
      );
      final box = key.currentContext!.findRenderObject()!;
      final (width, pixels) = (await tester.runAsync(() async {
        final image = await (box as RenderRepaintBoundary).toImage(
          pixelRatio: scale,
        );
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        return (image.width, bytes!);
      }))!;
      expect(width, 150 * scale);
      bool dark(double x, double y) {
        final at = ((y * scale).floor() * width + (x * scale).floor()) * 4;
        final color = Color.fromARGB(
          255,
          pixels.getUint8(at),
          pixels.getUint8(at + 1),
          pixels.getUint8(at + 2),
        );
        expect(color, anyOf(MarqueeColors.night, MarqueeColors.cream));
        return color == MarqueeColors.night;
      }

      final code = QrImage(
        QrCode(
          payload: QrPayload.fromString(data),
          errorCorrectLevel: QrErrorCorrectLevel.low,
        ),
      );
      final side = 130 / code.moduleCount;
      for (var row = 0; row < code.moduleCount; row++) {
        for (var col = 0; col < code.moduleCount; col++) {
          expect(
            dark(10 + (col + 0.5) * side, 10 + (row + 0.5) * side),
            code.isDark(row, col),
            reason: 'row $row, column $col',
          );
        }
      }
      // The quiet edge.
      for (var i = 1.0; i < 150; i += 7) {
        expect(
          [dark(i, 5), dark(5, i), dark(i, 145), dark(145, i)],
          [for (var j = 0; j < 4; j++) false],
        );
      }
      expect(
        tester.getSemantics(find.byType(TvQrCode)),
        matchesSemantics(label: 'By email', isImage: true),
      );
    });
  }
}
