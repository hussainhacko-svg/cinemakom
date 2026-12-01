import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Asks Search to focus its field and select what's in it (Ctrl+F and `/`
/// on desktop, docs/DESKTOP.md §5.4). The request waits if Search hasn't
/// been built yet.
class SearchFieldRequests extends ChangeNotifier {
  bool _pending = false;

  void request() {
    _pending = true;
    notifyListeners();
  }

  /// Whether a request was waiting; it's handled from then on.
  bool take() {
    final pending = _pending;
    _pending = false;
    return pending;
  }
}

final searchFieldRequestsProvider = Provider<SearchFieldRequests>((ref) {
  final requests = SearchFieldRequests();
  ref.onDispose(requests.dispose);
  return requests;
});
