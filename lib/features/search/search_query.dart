import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'search_history.dart';

/// How long typing must pause before searching (PLAN.md §4.1).
const searchDebounce = Duration(milliseconds: 400);

/// What Search searches for: the text in its field and the query it last
/// searched, shared by the two places the field can be. On a phone it's on
/// the Search page; on desktop and tablets it's in the top bar, on every
/// tab (DESIGN.md §5), and the Search page shows the results.
class SearchQuery extends ChangeNotifier {
  SearchQuery({required void Function(String query) remember})
    : _onRemember = remember {
    controller.addListener(_onText);
  }

  final void Function(String query) _onRemember;

  /// The field's text. Both fields use this one controller (never on
  /// screen together).
  final controller = TextEditingController();

  Timer? _debounce;
  String _text = '';
  String _query = '';

  /// What the results are for: the text, trimmed, once typing paused for
  /// [searchDebounce] (or at once with [submit]). Empty: nothing searched.
  String get query => _query;

  /// Whether the field has text (the clear button shows).
  bool get hasText => controller.text.isNotEmpty;

  void _onText() {
    // Moving the caret or selecting changes the value but not the text.
    if (controller.text == _text) return;
    _text = controller.text;
    _debounce?.cancel();
    _debounce = Timer(searchDebounce, () => submit(_text));
    notifyListeners();
  }

  /// Searches [value] now.
  void submit(String value) {
    _debounce?.cancel();
    final q = value.trim();
    if (q == _query) return;
    _query = q;
    notifyListeners();
  }

  /// A search the user meant (the keyboard's search key, a recent search,
  /// or a title opened from the results), so it is remembered. Searches
  /// made while typing are not, or half-typed words would fill the list.
  void remember([String? value]) {
    final v = value ?? controller.text;
    submit(v);
    _onRemember(v);
  }

  /// A recent search, tapped: it fills the field and searches.
  void searchAgain(String query) {
    controller.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    remember(query);
  }

  void clear() {
    controller.clear();
    submit('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    controller
      ..removeListener(_onText)
      ..dispose();
    super.dispose();
  }
}

final searchQueryProvider = Provider<SearchQuery>((ref) {
  final query = SearchQuery(
    remember: (q) => ref.read(searchHistoryProvider.notifier).add(q),
  );
  ref.onDispose(query.dispose);
  return query;
});
