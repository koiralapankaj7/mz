import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/shell/controls.dart';

/// A [table] above a read-out of its column layout at the table's own
/// width: one LayoutBuilder gives both the same width in the same layout,
/// so the read-out follows a resize in the frame it happens.
class TableWithReadout extends StatelessWidget {
  const TableWithReadout({
    required this.table,
    required this.listenable,
    required this.readout,
    super.key,
  });

  final Widget table;

  /// Rebuilds the read-out (the page's data).
  final Listenable listenable;

  /// The read-out at the table's width.
  final String Function(double width) readout;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final maxReadoutHeight = constraints.maxHeight.isFinite
          ? math.min<double>(220, constraints.maxHeight * 0.4)
          : double.infinity;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: table),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxReadoutHeight),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ReadoutControl(
                listenable: listenable,
                text: () => readout(constraints.maxWidth),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// Text read-outs of a solved [MzColumnPlan]: which columns are pinned,
/// scrolled-past or scroll at a viewport width.
class PinReport {
  /// The report over the plan of [columns] under [pinning], as the table
  /// plans them.
  PinReport(List<MzColumnNode> columns, {MzTablePinning? pinning})
    : layout = MzColumnPlan(columns, pinning: pinning);

  final MzColumnPlan layout;

  /// The solution of `plan.solve(width)`, grouped by pin.
  String describe(double width) {
    if (width <= 0) return 'measuring...';
    final result = layout.solve(width);
    final titles = {for (final c in layout.leaves) c.id: c.label};
    String names(MzColumnPin pin) {
      final ids = [
        for (final c in layout.leaves)
          if (result.pinById[c.id] == pin) titles[c.id],
      ];
      return ids.isEmpty ? '-' : ids.join(', ');
    }

    final body = result.bodyIds.length;
    final leading = result.leadingPinnedWidth.round();
    final trailing = result.trailingPinnedWidth.round();
    final trailingPast = names(MzColumnPin.trailingWhenScrolledPast);
    return [
      'plan.solve(${width.round()})',
      'leading: ${names(MzColumnPin.leading)} ($leading px)',
      'trailing: ${names(MzColumnPin.trailing)} ($trailing px)',
      'leadingWhenScrolledPast: ${names(MzColumnPin.leadingWhenScrolledPast)}',
      'trailingWhenScrolledPast: $trailingPast',
      'body: $body columns, ${result.bodyContentWidth.round()} px',
    ].join('\n');
  }

  /// Columns whose policy pins them but which the pin budget demoted to
  /// scrolled-past at [width].
  List<String> demoted(double width) {
    if (width <= 0) return const [];
    final result = layout.solve(width);
    return [
      for (final c in layout.leaves)
        if (_isPinned(layout.pinOf(c)) && !_isPinned(result.pinById[c.id]))
          '${c.label} -> ${result.pinById[c.id]?.name}',
    ];
  }

  static bool _isPinned(MzColumnPin? pin) => switch (pin) {
    MzColumnPin.leading ||
    MzColumnPin.trailing ||
    MzColumnPin.leadingScrollArea ||
    MzColumnPin.trailingScrollArea => true,
    _ => false,
  };
}
