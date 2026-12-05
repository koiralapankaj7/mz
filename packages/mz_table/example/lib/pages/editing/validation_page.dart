import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/pages/editing/editing_widgets.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Parse, per-cell and whole-row validation, and the results the rows
/// keep (`MzTableEditing.errors`).
class ValidationPage extends StatefulWidget {
  const ValidationPage({super.key});

  @override
  State<ValidationPage> createState() => _ValidationPageState();
}

class _ValidationPageState extends State<ValidationPage>
    with EmployeeTableData {
  static const _minPrincipalSalary = 120000;

  final _log = EventLog();
  MzEditMode _mode = MzEditMode.cell;
  bool _rowRule = true;
  bool _severities = true;
  MzValidationSeverity _lowRating = MzValidationSeverity.warning;
  TokenColor _warningColor = TokenColor.warning;
  TokenColor _errorColor = TokenColor.error;
  bool _italicErrors = false;

  @override
  bool get editable => true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(pin: MzColumnPin.leading),
    columns.email(),
    columns.level(),
    columns.salary(),
    columns.bonus(),
    _rating(columns),
    columns.startDate(),
  ];

  /// A strict parse: anything but a whole number is a FormatException.
  MzColumn _rating(EmployeeColumns columns) => columns.column(
    MzColumn(
      id: 'rating',
      title: 'Rating 1-5',
      width: columns.width('rating', 110),
      numeric: true,
      parse: (text) =>
          int.tryParse(text.trim()) ??
          (throw const FormatException('Rating must be a whole number')),
      editor: columns.textEditor,
    ),
    value: (e) => e.rating,
    text: (e) => '${e.rating}',
    validate: _validateRating,
    write: (e, value) => e..rating = value is int ? value : e.rating,
  );

  /// An error (a String) outside 1 to 5; with severities on, a rating of
  /// 1 at the chosen severity (a warning by default) and an info at 5: a
  /// warning or an info lets the edit commit and marks the cell.
  Object? _validateRating(Employee e, Object? value) {
    if (value is! int || value < 1 || value > 5) return 'Rating is 1 to 5';
    if (!_severities) return null;
    if (value == 1) return MzValidation('Low rating: HR is told', _lowRating);
    if (value == 5) {
      return const MzValidation.info('Top rating: add a review note');
    }
    return null;
  }

  /// The row rule: [values] holds only the edited cells, the rest comes
  /// from the item. With severities on, a salary over 200,000 is a
  /// warning on the row's edited cells.
  Object? _validateRow(Employee e, Map<Object, Object?> values) {
    final level = switch (values['level']) {
      final Level level => level,
      _ => e.level,
    };
    final salary = switch (values['salary']) {
      final num salary => salary,
      _ => e.salary,
    };
    if (level == Level.principal && salary < _minPrincipalSalary) {
      return 'Principal level needs salary ≥ 120,000';
    }
    if (_severities && salary > 200000) {
      return const MzValidation.warning('Salary over 200,000: check it');
    }
    return null;
  }

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  void _flagFromCode() {
    if (data.shown.isEmpty) return;
    final first = data.shown.first;
    data.setValidation(
      first.id,
      'email',
      const MzValidation.error('Bounced (set from code)'),
    );
    _log.add('data.setValidation(${first.id}, email, …)');
  }

  /// Ends the open edit first, as the user's Enter does
  /// (`MzTableController.endEdit`): a value its editor refuses keeps it
  /// open and nothing is saved; then writes every staged row the row rule
  /// takes.
  void _commitAll() {
    if (!controller.endEdit()) {
      _log.add('the open editor holds an invalid value');
      return;
    }
    final saved = data.commitAll(validateRow: _rowRule ? _validateRow : null);
    _log.add('data.commitAll() → $saved');
  }

  void _discardAll() {
    controller.endEdit(cancel: true);
    data.discardAll();
    _log.add('data.discardAll()');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final errorColor = _errorColor.of(colors);
    return GalleryPage(
      title: 'Validation',
      description:
          'Edits pass MzColumn.parse (text to value; a FormatException is '
          'the error), then MzColumn.validate, then MzTableEditing.validateRow '
          '(the whole row). Try: type "1.2.3" into Salary or "x" into '
          'Rating (parse error), clear a Name, an Email without @, a Bonus '
          'of 80, or set Level to Principal on a row with salary under '
          '120,000 (row rule). Invalid text stays in its editor with the '
          'error as hint; the cell gets an error frame. In row and batch '
          'modes the row rule runs when the row ends (MzRowEditEnd) or the '
          'batch is committed, and rejected rows stay pending. The results '
          "are the rows' (MzCellEditEnd.validation, handed back as "
          'MzTableEditing.errors). A validator can also '
          'return MzValidation.warning or MzValidation.info: the edit '
          'commits and the cell gets a frame in the warning or info colour, '
          'with the message in its tooltip and for screen readers. Try a '
          'Rating of 1 (warning) or 5 (info), or a Salary over 200,000 '
          '(a row warning).',
      table: MzTableTheme.merge(
        data: MzTableThemeData(
          cellTheme: MzTableCellThemeData(
            errorColor: errorColor,
            warningColor: _warningColor.of(colors),
            errorTextStyle: TextStyle(
              color: errorColor,
              fontStyle: _italicErrors ? FontStyle.italic : FontStyle.normal,
            ),
          ),
        ),
        child: MzTable(
          delegate: data.rows,
          columns: data.columns,
          columnHiding: columnHiding,
          pinning: tablePinning,
          controller: controller,
          sorting: data.sorting,
          columnResizing: columnResizing,
          navigation: const MzTableNavigation.cells(),
          editing: data.editing(
            mode: _mode,
            validateRow: _rowRule ? _validateRow : null,
          ),
        ),
      ),
      below: EventLogView(log: _log, height: 90),
      controls: [
        ControlSection(
          title: 'Rules',
          children: [
            ChoiceControl<MzEditMode>(
              label: 'Edit mode',
              help: 'MzTableEditing.mode',
              value: _mode,
              options: EditReadouts.modes,
              onChanged: (v) => setState(() => _mode = v),
            ),
            SwitchControl(
              label: 'Row rule (Principal ≥ 120k)',
              help: 'MzTableEditing.validateRow',
              value: _rowRule,
              onChanged: (v) => setState(() => _rowRule = v),
            ),
            SwitchControl(
              label: 'Warnings and notes',
              help: 'MzValidation.warning / MzValidation.info',
              value: _severities,
              onChanged: (v) => setState(() => _severities = v),
            ),
            ChoiceControl<MzValidationSeverity>(
              label: 'A rating of 1 is',
              help: 'MzValidation(message, MzValidationSeverity.…)',
              value: _lowRating,
              options: {for (final s in MzValidationSeverity.values) s: s.name},
              onChanged: (v) => setState(() => _lowRating = v),
            ),
            const HintControl(
              'Cell rules: Name required, Email needs @, Salary ≥ 0, '
              'Bonus 0-50, Rating 1-5 (MzColumn.validate); Salary and '
              'Rating parse their text (MzColumn.parse).',
            ),
          ],
        ),
        ControlSection(
          title: 'Errors',
          children: [
            ActionsControl(
              actions: {
                'Clear errors': data.clearErrors,
                'Flag a cell from code': _flagFromCode,
                'Commit all': _commitAll,
                'Discard all': _discardAll,
              },
            ),
            ReadoutControl(
              listenable: data,
              text: () => EditReadouts.errors(data),
            ),
            ReadoutControl(
              listenable: data,
              text: () => EditReadouts.pending(data),
            ),
          ],
        ),
        ControlSection(
          title: 'Look (theme)',
          children: [
            ChoiceControl<TokenColor>(
              label: 'Error frame colour',
              help: 'MzTableCellThemeData.errorColor',
              value: _errorColor,
              options: TokenColor.options,
              onChanged: (v) => setState(() => _errorColor = v),
            ),
            ChoiceControl<TokenColor>(
              label: 'Warning frame colour',
              help: 'MzTableCellThemeData.warningColor',
              value: _warningColor,
              options: TokenColor.options,
              onChanged: (v) => setState(() => _warningColor = v),
            ),
            SwitchControl(
              label: 'Italic error hint',
              help: 'MzTableCellThemeData.errorTextStyle',
              value: _italicErrors,
              onChanged: (v) => setState(() => _italicErrors = v),
            ),
          ],
        ),
      ],
    );
  }
}
