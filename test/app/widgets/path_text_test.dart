import 'package:cinemakom/app/l10n/app_localizations.dart';
import 'package:cinemakom/app/widgets/media_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/path_order.dart';

// "حُفظ في /home/user/…" drew the path's first "/" at its other end.
void main() {
  final ar = lookupAppLocalizations(const Locale('ar'));
  const path = '/home/user/Pictures';

  for (final (name, message) in [
    ('a saved poster', ar.posterSaved(pathText(path))),
    ('a saved log', ar.activityLogSaved(pathText(path))),
  ]) {
    testWidgets('$name: the path reads left to right in Arabic', (
      tester,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: Center(child: Text(message)),
        ),
      );
      expectPathInOrder(tester, path);
    });
  }
}
