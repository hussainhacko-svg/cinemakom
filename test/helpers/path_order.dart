import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Checks that the one text holding [path] draws each of its characters to
/// the right of the one before, as a path is read in Arabic too.
void expectPathInOrder(WidgetTester tester, String path) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.textContaining(path),
  );
  final start = paragraph.text.toPlainText().indexOf(path);
  final lefts = [
    for (var i = start; i < start + path.length; i++)
      paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: i, extentOffset: i + 1),
          )
          .single
          .left,
  ];
  expect(lefts, [...lefts]..sort(), reason: '"$path" is drawn out of order');
}
