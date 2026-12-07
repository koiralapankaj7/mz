import 'package:flutter/widgets.dart';
import 'package:mz_sliver_example/data/keyed_rows.dart';
import 'package:mz_sliver_example/data/people.dart';
import 'package:mz_sliver_example/data/sample_words.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// One row of a [SectionPlan]: a group header, a group footer or a person
/// row.
@immutable
class ItemEntry {
  /// Creates an entry.
  const ItemEntry({
    required this.id,
    required this.kind,
    required this.depth,
    this.personId,
    this.label = '',
    this.count = 0,
  });

  /// Stable row id: the value of the row widget's key.
  final String id;

  /// Item, header or footer, with its group level.
  final MzSliverItemKind kind;

  /// Nesting level: 0 for top-level groups and their direct rows.
  final int depth;

  /// The row's [Person] id; null for headers and footers.
  final int? personId;

  /// Header or footer text.
  final String label;

  /// Number of person rows inside a header's or footer's group.
  final int count;

  /// Singular or plural display count (`"1 person"` or `"12 people"`).
  String get countLabel => count == 1 ? '1 person' : '$count people';

  /// Whether this is a person row.
  bool get isItem => kind.isItem;

  /// The row's record; only valid when [isItem].
  Person get person => People.at(personId!);

  /// A copy with a different [count].
  ItemEntry withCount(int count) => ItemEntry(
    id: id,
    kind: kind,
    depth: depth,
    personId: personId,
    label: label,
    count: count,
  );
}

/// A flat projection of person rows grouped into nested sections
/// (region, then country, then city), ready for `MzSliver.builder`.
///
/// Headers open a group at their level, so a row joins the nearest header
/// above it ([MzSliverItemKind.item]) and a footer closes its group.
class SectionPlan {
  /// Wraps prepared [entries].
  SectionPlan(this.entries);

  /// Groups [itemCount] rows into sections [levels] deep (0 for none),
  /// [groupSize] rows per innermost group and [fanout] subgroups per outer
  /// group. [footers] closes every group with a footer item.
  factory SectionPlan.grouped({
    required int itemCount,
    int levels = 1,
    int groupSize = 12,
    int fanout = 3,
    bool footers = false,
  }) {
    final entries = <ItemEntry>[];
    if (levels <= 0) {
      for (var i = 0; i < itemCount; i++) {
        entries.add(_row(i, 0));
      }
      return SectionPlan(entries);
    }
    var next = 0;
    int group(int level, String path) {
      final id = 'h$path';
      final headerAt = entries.length;
      entries.add(
        ItemEntry(
          id: id,
          kind: MzSliverItemKind.header(level: level),
          depth: 0,
        ),
      );
      final start = next;
      if (level == levels - 1) {
        for (var k = 0; k < groupSize && next < itemCount; k++) {
          entries.add(_row(next++, level));
        }
      } else {
        for (var c = 0; c < fanout && next < itemCount; c++) {
          group(level + 1, '$path.$c');
        }
      }
      final count = next - start;
      final label = _groupLabel(level, path);
      entries[headerAt] = ItemEntry(
        id: id,
        kind: MzSliverItemKind.header(level: level),
        depth: level,
        label: label,
        count: count,
      );
      if (footers) {
        entries.add(
          ItemEntry(
            id: 'f$path',
            kind: MzSliverItemKind.footer(level: level),
            depth: level,
            label: label,
            count: count,
          ),
        );
      }
      return count;
    }

    for (var top = 0; next < itemCount; top++) {
      group(0, '$top');
    }
    return SectionPlan(entries);
  }

  static ItemEntry _row(int personId, int depth) => ItemEntry(
    id: 'p$personId',
    kind: MzSliverItemKind.item,
    depth: depth,
    personId: personId,
  );

  static String _groupLabel(int level, String path) {
    final parts = path.split('.').map(int.parse).toList();
    final regions = SampleWords.regions.keys.toList();
    final region = regions[parts[0] % regions.length];
    final round = parts[0] ~/ regions.length;
    final suffix = round == 0 ? '' : ' ${round + 1}';
    if (level == 0) return '$region$suffix';
    final countries = SampleWords.regions[region]!.keys.toList();
    final country = countries[parts[1] % countries.length];
    if (level == 1) return country;
    final cities = SampleWords.regions[region]![country]!;
    return cities[parts[2] % cities.length];
  }

  /// Moves the [count] items at [from] (a section: its header, rows and
  /// footer) so they start at [to], counted without them, as an
  /// `MzReorderDrop` reports a dragged section (`indices.first`, `count`,
  /// `toIndex`).
  static void moveSection(
    List<ItemEntry> entries,
    int from,
    int count,
    int to,
  ) {
    final moved = entries.sublist(from, from + count);
    entries
      ..removeRange(from, from + count)
      ..insertAll(to, moved);
    recountPositional(entries);
  }

  /// Rewrites every header's [ItemEntry.count] to the person rows below it
  /// up to the next header (each header a top-level group), so the
  /// counts stay true after rows or headers move.
  static void recountPositional(List<ItemEntry> entries) {
    var header = -1;
    var count = 0;
    void close() {
      if (header >= 0 && entries[header].count != count) {
        entries[header] = entries[header].withCount(count);
      }
    }

    for (var i = 0; i < entries.length; i++) {
      if (entries[i].kind.isHeader) {
        close();
        header = i;
        count = 0;
      } else if (entries[i].isItem) {
        count++;
      }
    }
    close();
  }

  /// The items in order.
  final List<ItemEntry> entries;

  /// Number of items.
  int get length => entries.length;

  /// The entry at item [index].
  ItemEntry operator [](int index) => entries[index];

  /// Number of person rows.
  int get itemCount => entries.where((e) => e.isItem).length;

  /// A row delegate over these entries ([rowsOf]). [headersPin] false
  /// keeps headers as plain scrolling items.
  MzSliverChildBuilderDelegate toData({
    required IndexedWidgetBuilder itemBuilder,
    double? Function(int index)? extentAt,
    Object? Function(int index)? revisionAt,
    Object? dataVersion,
    bool headersPin = true,
  }) => rowsOf(
    entries,
    itemBuilder: itemBuilder,
    extentAt: extentAt,
    revisionAt: revisionAt,
    dataVersion: dataVersion ?? this,
    headersPin: headersPin,
  );

  /// A row delegate over [rows]; [itemBuilder] receives the row index.
  ///
  /// Each row widget is keyed by its entry's id and found again by it
  /// (`findChildIndexCallback`), so a row that moves keeps its state and
  /// its measured height. [headersPin] false keeps headers as plain
  /// scrolling items.
  static MzSliverChildBuilderDelegate rowsOf(
    List<ItemEntry> rows, {
    required IndexedWidgetBuilder itemBuilder,
    double? Function(int index)? extentAt,
    Object? Function(int index)? revisionAt,
    Object? dataVersion,
    bool headersPin = true,
  }) => keyedRows(
    itemCount: rows.length,
    keyAt: (i) => rows[i].id,
    itemBuilder: itemBuilder,
    itemKindBuilder: headersPin ? (i) => rows[i].kind : null,
    itemExtentBuilder: extentAt,
    revisionBuilder: revisionAt,
    dataVersion: dataVersion,
  );
}
