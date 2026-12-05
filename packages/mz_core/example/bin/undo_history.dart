import 'package:mz_core/mz_core.dart';

Future<void> main() async {
  final history = UndoHistoryStore<({int before, int after})>(maxEntries: 10);
  var value = 0;
  for (final next in [1, 2, 3]) {
    history.record((before: value, after: next));
    value = next;
  }
  await history.undo((entry) => value = entry.before, count: 2);
  if (value != 1 || history.redoCount != 2) {
    throw StateError('Undo contract failed');
  }
  await history.redo((entry) => value = entry.after, count: 2);
  if (value != 3 || history.undoCount != 3) {
    throw StateError('Redo contract failed');
  }
  history.dispose();
  // This standalone example reports its verified result.
  // ignore: avoid_print
  print('Undo history: value=$value, retained=${history.undoCount}');
}
