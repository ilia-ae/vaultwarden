// Per-request inputs of Verify that must survive fold, unfold and rotation
// (DESIGN.md §8.2): the typed word, its focus and whether it matched.
import 'package:flutter/widgets.dart';

class VerifyInputs extends ChangeNotifier {
  final Map<String, TextEditingController> _text = {};
  final Map<String, FocusNode> _focus = {};
  final Map<String, bool> _matched = {};

  TextEditingController textFor(String id) =>
      _text.putIfAbsent(id, TextEditingController.new);

  FocusNode focusFor(String id) =>
      _focus.putIfAbsent(id, () => FocusNode(debugLabel: 'type_word_$id'));

  bool matched(String id) => _matched[id] ?? false;

  void setMatched(String id, bool v) {
    if (matched(id) == v) return;
    _matched[id] = v;
    notifyListeners();
  }

  /// Drops the inputs of requests that left the list.
  void keepOnly(Iterable<String> ids) {
    final keep = ids.toSet();
    for (final id in _text.keys.where((k) => !keep.contains(k)).toList()) {
      _text.remove(id)!.dispose();
      _focus.remove(id)?.dispose();
      _matched.remove(id);
    }
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }
}
