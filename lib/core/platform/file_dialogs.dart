import 'dart:io';

import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:cinemakom/core/platform/app_dirs.dart';
import 'package:cinemakom/core/platform/platform_info.dart';
import 'package:cinemakom/core/platform/portal_file_dialogs.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';

// The system's file dialogs on Linux and Windows. On Linux that's the
// desktop's own (portal_file_dialogs.dart), else GTK's. Only the Linux and
// Windows packages are in the app: `file_selector` would add its Android
// part, which nothing opens (docs/OPTIMIZATION.md Z3). The only file that
// imports it.

/// Asks where to save a file named [name], starting in the Downloads folder
/// and offering files ending in [extension] as [typeLabel]. The chosen path,
/// or `null` if cancelled.
Future<String?> askWhereToSave(
  String name, {
  required String extension,
  required String typeLabel,
  required String confirm,
}) {
  final downloads = AppDirs.current?.downloads;
  final folder = downloads != null && Directory(downloads).existsSync()
      ? downloads
      : null;
  return _ask(
    (portal) => portal.save(
      name,
      folder: folder,
      extension: extension,
      typeLabel: typeLabel,
      confirm: confirm,
    ),
    () async {
      final to = await FileSelectorPlatform.instance.getSaveLocation(
        acceptedTypeGroups: [
          XTypeGroup(label: typeLabel, extensions: [extension]),
        ],
        options: SaveDialogOptions(
          initialDirectory: folder,
          suggestedName: name,
          confirmButtonText: confirm,
        ),
      );
      return to?.path;
    },
  );
}

/// Asks for a folder, starting in [from], or `null` if cancelled.
Future<String?> askForDirectory({
  required String from,
  required String confirm,
}) => _ask(
  (portal) => portal.directory(from: from, confirm: confirm),
  () => FileSelectorPlatform.instance.getDirectoryPathWithOptions(
    FileDialogOptions(initialDirectory: from, confirmButtonText: confirm),
  ),
);

Future<String?> _ask(
  Future<String?> Function(PortalFileDialogs portal) desktops,
  Future<String?> Function() plugins,
) async {
  if (isLinux) {
    try {
      return await desktops(PortalFileDialogs());
    } on PortalUnavailable catch (e) {
      logEvent('app', '$e; using GTK\'s');
    }
  }
  return plugins();
}
