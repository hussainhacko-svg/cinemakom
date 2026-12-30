import 'package:material_ui/material_ui.dart';

/// Shows [message] in the snack bar at the bottom, in place of the one there.
/// Nothing when [context] is gone by now.
void say(BuildContext context, String message) {
  if (context.mounted) ScaffoldMessenger.of(context).say(message);
}

/// For after the context that asked may be gone: take the messenger first.
extension Say on ScaffoldMessengerState {
  void say(String message) => this
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
