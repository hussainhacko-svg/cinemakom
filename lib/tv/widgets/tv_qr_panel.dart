import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/widgets/media_text.dart';
import '../focus/tv_panel.dart';
import '../focus/tv_zone.dart';
import '../theme/tv_text.dart';
import 'tv_button.dart';
import 'tv_qr_code.dart';

/// One code in a [showTvQrPanel]: what scanning it does ([label], "By
/// email"), the [data] it holds, and a short form to type instead
/// ([short], "support@cinemakom.com").
typedef TvQrEntry = ({String label, String data, String short});

/// A side panel of QR codes to scan with a phone: TVs rarely have a mail app
/// or a browser, so links open on the phone instead. The [title], "Scan with
/// your phone's camera", the codes side by side, then OK (focused) and "Back
/// closes".
Future<void> showTvQrPanel(
  BuildContext context, {
  required String title,
  required List<TvQrEntry> codes,
  String? note,
}) => showTvSidePanel<void>(
  context,
  width: 480,
  builder: (context, scroll) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeTvText.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(text.arabic ? title : title.toUpperCase(), style: text.panelTitle),
        const SizedBox(height: 8),
        Text(l10n.tvScanWithPhone, style: text.caption),
        const SizedBox(height: 22),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, code) in codes.indexed) ...[
              if (i > 0) const SizedBox(width: 32),
              SizedBox(
                width: 150,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TvQrCode(data: code.data, label: code.label, size: 150),
                    const SizedBox(height: 12),
                    Text(code.label, style: text.label),
                    const SizedBox(height: 4),
                    Text(
                      context.isolate(code.short),
                      style: text.caption,
                      maxLines: 2,
                    ),
                  ],
                ),
              ),
            ],
            // Beside the codes: under them it would push OK off a 540 dp
            // screen.
            if (note != null) ...[
              const SizedBox(width: 24),
              Expanded(child: Text(note, style: text.caption)),
            ],
          ],
        ),
        const Spacer(),
        TvZone.column(
          order: 0,
          initial: true,
          keyline: 0,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TvButton(
              index: 0,
              label: l10n.tvOk,
              onSelect: () => Navigator.of(context).pop(),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(l10n.tvBackCloses, style: text.caption),
      ],
    );
  },
);
