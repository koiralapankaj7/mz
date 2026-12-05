import 'package:flutter/widgets.dart';
import 'package:mz_table/extension.dart';
import 'package:mz_table/mz_table.dart';

class Metric {
  Metric(this.id, this.name, this.score);

  final int id;
  final String name;
  int score;
}

final metrics = [Metric(1, 'Latency', 4), Metric(2, 'Throughput', 5)];

/// Custom cell painter: draws a progress bar behind the cell's text and
/// returns `false` so the table still paints `MzColumn.text` over it.
bool paintScoreBar(Canvas canvas, Rect rect, MzCellPaintDetails details) {
  if (details.column.id != 'score') return false;
  final fraction = (metrics[details.row].score / 5).clamp(0.0, 1.0);
  final bar = Rect.fromLTWH(
    rect.left + 4,
    rect.top + 6,
    (rect.width - 8) * fraction,
    rect.height - 12,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(bar, const Radius.circular(4)),
    Paint()..color = const Color(0x331565C0),
  );
  return false;
}

/// Custom inline cell editor: increments the score and commits via
/// `MzCommitEditIntent`, or cancels via `MzCancelEditIntent`.
class ScoreStepperEditor extends StatelessWidget {
  const ScoreStepperEditor({
    required this.cell,
    required this.draft,
    super.key,
  });

  final MzTableVicinity cell;
  final MzEditDraft draft;

  @override
  Widget build(BuildContext context) {
    final current = draft.value is int ? draft.value! as int : 0;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Flexible(
          child: GestureDetector(
            onTap: () => Actions.maybeInvoke(
              context,
              MzCommitEditIntent(
                cell,
                (current % 5) + 1,
                MzCellEditEndReason.enter,
                picked: true,
              ),
            ),
            child: Text('$current / 5', overflow: TextOverflow.ellipsis),
          ),
        ),
        GestureDetector(
          onTap: () => Actions.maybeInvoke(context, MzCancelEditIntent(cell)),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Text('×'),
          ),
        ),
      ],
    );
  }
}

/// Table combining a custom painter, a custom editor, custom header parts,
/// and a custom `MzTableSlots.merge` tooltip bubble.
Widget customMetricsTable({
  required ValueChanged<MzCellEditEvent> onEdit,
  MzTableController? controller,
}) => MzTableSlots.merge(
  tooltipBuilder: (context, message) => DecoratedBox(
    decoration: const BoxDecoration(color: Color(0xFF1E293B)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Text(message, style: const TextStyle(color: Color(0xFFFFFFFF))),
    ),
  ),
  child: MzTable.builder(
    controller: controller,
    rowCount: metrics.length,
    rowKey: (row) => metrics[row].id,
    columns: [
      MzColumn(id: 'name', title: 'Metric', text: (row) => metrics[row].name),
      MzColumn(
        id: 'score',
        title: 'Score',
        numeric: true,
        width: const MzColumnWidth.fixed(120),
        value: (row) => metrics[row].score,
        text: (row) => '${metrics[row].score} / 5',
        editor: (context, cell, draft) =>
            ScoreStepperEditor(cell: cell, draft: draft),
      ),
    ],
    header: MzTableHeader(partsBuilder: (context, parts) => parts.arrange()),
    style: const MzTableStyle(painter: paintScoreBar),
    navigation: const MzTableNavigation.cells(),
    editing: MzTableEditing(onEdit: onEdit),
  ),
);

void main() {
  final widget = customMetricsTable(onEdit: (_) {});
  assert(widget.key == null, 'builds a customized table subtree');

  // Standalone MzTextCache from package:mz_table/extension.dart can be
  // sized, queried, and disposed cleanly.
  final cache = MzTextCache(capacity: 16);
  assert(cache.capacity == 16, 'cache capacity configured');
  cache.dispose();
}
