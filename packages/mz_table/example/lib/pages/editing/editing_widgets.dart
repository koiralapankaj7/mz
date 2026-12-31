import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/index_table_data.dart';

/// A custom cell editor: five stars, picked with a tap or the 1 to 5 keys.
///
/// It edits the table's [draft] (`MzTableController.draft`), which starts
/// from the cell's value, or its pending value in row and batch modes, and
/// commits a pick through the table's edit flow
/// (`MzCommitEditIntent`: parse, validate, then report it to
/// `MzTableEditing.onEdit`), which ends the edit.
class RatingStarsEditor extends StatefulWidget {
  const RatingStarsEditor({required this.cell, required this.draft, super.key});

  /// The editor of the cell at [cell], as an `MzColumn.editor` builds it.
  static Widget build(
    BuildContext context,
    MzTableVicinity cell,
    MzEditDraft draft,
  ) => RatingStarsEditor(cell: cell, draft: draft);

  /// The cell this editor edits.
  final MzTableVicinity cell;

  /// The table's draft.
  final MzEditDraft draft;

  @override
  State<RatingStarsEditor> createState() => _RatingStarsEditorState();
}

class _RatingStarsEditorState extends State<RatingStarsEditor> {
  static const List<LogicalKeyboardKey> _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
  ];

  void _pick(int rating) {
    final draft = widget.draft;
    if (draft.holds(widget.cell)) draft.value = rating;
    Actions.maybeInvoke(
      context,
      MzCommitEditIntent(widget.cell, rating, MzCellEditEndReason.enter),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    return ListenableBuilder(
      listenable: widget.draft,
      builder: (context, _) {
        final shown = switch (widget.draft.value) {
          final int value when widget.draft.holds(widget.cell) => value,
          _ => 0,
        };
        return CallbackShortcuts(
          bindings: {
            for (var i = 0; i < _digits.length; i++)
              SingleActivator(_digits[i]): () => _pick(i + 1),
          },
          child: Focus(
            autofocus: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  for (var i = 1; i <= 5; i++)
                    InkResponse(
                      key: ValueKey('rating-star-$i'),
                      radius: 12,
                      onTap: () => _pick(i),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          i <= shown ? Icons.star : Icons.star_border,
                          semanticLabel: 'Rate $i of 5',
                          size: 18,
                          color: i <= shown ? colors.warning : colors.outline,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Text helpers for the editing pages' read-outs.
abstract final class EmployeeText {
  /// Every editable field of [e], one per line.
  static String describe(Employee e) => [
    'id: ${e.id}',
    'name: ${e.name}',
    'email: ${e.email}',
    'department: ${e.department}',
    'level: ${e.level.label}',
    'start: ${MzColumnType.isoDate(e.startDate)}',
    'salary: ${e.salary.toStringAsFixed(0)}',
    'bonus: ${e.bonus.toStringAsFixed(1)}',
    'rating: ${e.rating}',
    'projects: ${e.projects}',
    'active: ${e.active}',
    'remote: ${e.remote}',
  ].join('\n');

  /// A value as a read-out shows it.
  static String value(Object? value) => switch (value) {
    null => 'null',
    final Level level => level.label,
    final DateTime date => MzColumnType.isoDate(date),
    final String text => '"$text"',
    _ => '$value',
  };
}

/// A design token colour to pick in a page's theme controls; resolved from
/// the app-root [MzTableColors], never a literal.
enum TokenColor {
  primary('primary'),
  success('success'),
  warning('warning'),
  error('error'),
  focus('focus');

  const TokenColor(this.label);

  /// The token's name, as the control shows it.
  final String label;

  /// This token in [colors].
  Color of(MzTableColors colors) => switch (this) {
    TokenColor.primary => colors.primary,
    TokenColor.success => colors.success,
    TokenColor.warning => colors.warning,
    TokenColor.error => colors.error,
    TokenColor.focus => colors.focus,
  };

  /// Every token by its label, for a `ChoiceControl`.
  static Map<TokenColor, String> get options => {
    for (final token in values) token: 'colors.${token.label}',
  };
}

/// Read-outs of the edit state the page's rows keep ([IndexTableData]).
abstract final class EditReadouts {
  /// The labels of [MzEditMode] for a `ChoiceControl`.
  static const Map<MzEditMode, String> modes = {
    MzEditMode.cell: 'MzEditMode.cell',
    MzEditMode.row: 'MzEditMode.row',
    MzEditMode.batch: 'MzEditMode.batch',
  };

  /// [IndexTableData.pending] (`MzTableEditing.pending`): count, then each
  /// row's values and row error.
  static String pending(IndexTableData<Employee> rows) {
    final keys = rows.pendingRows;
    final count = keys.fold(0, (n, key) => n + rows.stagedOf(key).length);
    final lines = ['pending: $count (rows: ${keys.length})'];
    for (final row in keys) {
      final values = [
        for (final MapEntry(:key, :value) in rows.stagedOf(row).entries)
          '$key=${EmployeeText.value(value)}',
      ];
      lines.add('row $row: ${values.join(', ')}');
      if (rows.rowErrorOf(row) case final error?) {
        lines.add('  rowErrorOf: ${error.message}');
      }
    }
    return lines.join('\n');
  }

  /// [IndexTableData.errors] (`MzTableEditing.errors`): whether one is an
  /// error, then each row's error and each cell's error (`of`) or note
  /// (`validationOf`), by row key and column id.
  static String errors(IndexTableData<Employee> rows) {
    final results = [for (final row in rows.errors.values) ...row.values];
    final lines = ['errors.hasErrors: ${results.any((r) => r.isError)}'];
    for (final item in rows.items) {
      final key = rows.keyOf(item);
      if (rows.rowErrorOf(key) case final error?) {
        lines.add('ofRow($key): ${error.message}');
      }
      for (final column in rows.leaves) {
        switch (rows.validationOf(key, column.id)) {
          case final error? when error.isError:
            lines.add('of($key, ${column.id}): ${error.message}');
          case final note?:
            lines.add('validationOf($key, ${column.id}): $note');
          case null:
        }
      }
    }
    return lines.join('\n');
  }
}
