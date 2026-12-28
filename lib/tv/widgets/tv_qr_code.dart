import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../../app/theme/marquee_colors.dart';

/// A QR code of [data], [size] wide with its quiet edge. A screen reader
/// hears [label].
///
/// Dark on light: what phone cameras read best.
class TvQrCode extends StatefulWidget {
  const TvQrCode({
    super.key,
    required this.data,
    required this.label,
    required this.size,
  });

  final String data;
  final String label;
  final double size;

  @override
  State<TvQrCode> createState() => _TvQrCodeState();
}

class _TvQrCodeState extends State<TvQrCode> {
  late QrImage _code = _encode();

  // Low: the most data in the fewest squares, and nothing covers this code.
  QrImage _encode() => QrImage(
    QrCode(
      payload: QrPayload.fromString(widget.data),
      errorCorrectLevel: QrErrorCorrectLevel.low,
    ),
  );

  @override
  void didUpdateWidget(TvQrCode old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data) _code = _encode();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    image: true,
    child: ColoredBox(
      color: MarqueeColors.cream,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: CustomPaint(
          size: Size.square(widget.size - 20),
          painter: _QrPainter(_code),
        ),
      ),
    ),
  );
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.code);

  final QrImage code;

  @override
  void paint(Canvas canvas, Size size) {
    final n = code.moduleCount;
    final side = size.width / n;
    final dark = Path();
    for (var row = 0; row < n; row++) {
      for (var col = 0; col < n; col++) {
        // A run of dark squares is one rectangle.
        final from = col;
        while (col < n && code.isDark(row, col)) {
          col++;
        }
        if (col > from) {
          dark.addRect(
            Rect.fromLTRB(
              from * side,
              row * side,
              col * side,
              row * side + side,
            ),
          );
        }
      }
    }
    // Hard edges: soft ones leave light lines between the rows.
    canvas.drawPath(
      dark,
      Paint()
        ..color = MarqueeColors.night
        ..isAntiAlias = false,
    );
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.code != code;
}
