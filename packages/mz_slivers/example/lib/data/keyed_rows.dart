import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// A builder delegate whose rows can move: each row's widget is keyed
/// `ValueKey(keyAt(i))` and `findChildIndexCallback` finds a key again, so
/// a moved row keeps its element, its state and its measured height (as
/// with `ListView.builder`).
///
/// The lookup map is built once per delegate, on the first lookup, which
/// the list only asks for when the data changed.
MzSliverChildBuilderDelegate keyedRows<K extends Object>({
  required int itemCount,
  required K Function(int index) keyAt,
  required IndexedWidgetBuilder itemBuilder,
  MzItemKindBuilder? itemKindBuilder,
  double? itemExtent,
  double? Function(int index)? itemExtentBuilder,
  Object? Function(int index)? revisionBuilder,
  int? Function(int index)? itemSectionBuilder,
  Object? dataVersion,
}) {
  Map<K, int>? positions;
  return MzSliverChildBuilderDelegate(
    childCount: itemCount,
    builder: (context, i) => KeyedSubtree(
      key: ValueKey<K>(keyAt(i)),
      child: itemBuilder(context, i),
    ),
    itemKindBuilder: itemKindBuilder,
    itemExtent: itemExtent,
    itemExtentBuilder: itemExtentBuilder,
    itemSectionBuilder: itemSectionBuilder,
    findChildIndexCallback: (key) => key is ValueKey<K>
        ? (positions ??= {
            for (var i = 0; i < itemCount; i++) keyAt(i): i,
          })[key.value]
        : null,
    revisionBuilder: revisionBuilder,
    dataVersion: dataVersion,
  );
}
