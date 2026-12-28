import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';

// The system's file dialogs on Linux and Windows. Only those two packages are
// in the app: the `file_selector` package would add its Android part, which
// nothing opens (docs/OPTIMIZATION.md Z3). The only file that imports it.

/// Asks where to save a file named [name], offering files ending in
/// [extension] as [typeLabel]. The chosen path, or `null` if cancelled.
Future<String?> askWhereToSave(
  String name, {
  required String extension,
  required String typeLabel,
  required String confirm,
}) async {
  final to = await FileSelectorPlatform.instance.getSaveLocation(
    acceptedTypeGroups: [
      XTypeGroup(label: typeLabel, extensions: [extension]),
    ],
    options: SaveDialogOptions(suggestedName: name, confirmButtonText: confirm),
  );
  return to?.path;
}

/// Asks for a folder, starting in [from], or `null` if cancelled.
Future<String?> askForDirectory({
  required String from,
  required String confirm,
}) => FileSelectorPlatform.instance.getDirectoryPathWithOptions(
  FileDialogOptions(initialDirectory: from, confirmButtonText: confirm),
);
