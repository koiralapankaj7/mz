import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Row selection: the selection mode, tap to select, the checkbox column,
/// keyboard selection and the selection API.
class RowSelectionPage extends StatefulWidget {
  const RowSelectionPage({super.key});

  @override
  State<RowSelectionPage> createState() => _RowSelectionPageState();
}

/// Look of selected rows offered by the page.
enum _SelectedLook { tint, primary, outline }

/// Checkbox sizes, as multiples of the tokens' spacing.
enum _BoxSize { small, medium, large }

/// Checkbox corner radii from the tokens' radii.
enum _BoxRadius { small, medium, large, round }

class _RowSelectionPageState extends State<RowSelectionPage>
    with EmployeeTableData {
  final _log = EventLog();
  MzSelectionMode _mode = MzSelectionMode.multi;
  bool _selectOnTap = true;
  bool _checkboxes = true;
  bool _selectAllHeader = true;
  bool _rowNavigation = true;
  _SelectedLook _look = _SelectedLook.tint;
  _BoxSize _boxSize = _BoxSize.medium;
  _BoxRadius _boxRadius = _BoxRadius.small;

  /// The selected rows: the page's state, which the table shows and
  /// reports changes to.

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.compact();

  /// Checkbox size and radius from the app-root tokens; colours stay
  /// null so the theme's token colours apply.
  MzCheckboxStyle get _checkboxStyle {
    final tokens = MzTableTokens.of(context);
    final size = switch (_boxSize) {
      _BoxSize.small => tokens.spacing * 3,
      _BoxSize.medium => tokens.spacing * 4,
      _BoxSize.large => tokens.spacing * 5,
    };
    return MzCheckboxStyle(
      size: size,
      radius: switch (_boxRadius) {
        _BoxRadius.small => tokens.radii.small,
        _BoxRadius.medium => tokens.radii.medium,
        _BoxRadius.large => tokens.radii.large,
        _BoxRadius.round => size / 2,
      },
    );
  }

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  void _setColumnOption(VoidCallback change) {
    setState(() {
      change();
      data.columns = buildColumns(columns);
    });
  }

  Iterable<Object> get _shownKeys => [
    for (final e in data.shown) data.keyOf(e),
  ];

  String _state() {
    final keys = _shownKeys.toList();
    final picked = data.selected;
    final count = keys.where(picked.contains).length;
    final state = count == 0
        ? 'none'
        : count == keys.length
        ? 'all'
        : 'some';
    final selected = [for (final k in picked.keys) int.parse('$k')]..sort();
    final shown = selected.take(12).join(', ');
    return 'mode: ${_mode.name}\n'
        'selected${picked.all ? ' (all except)' : ''} '
        '(${selected.length}): '
        '${selected.length > 12 ? '$shown, ...' : shown}\n'
        'shown rows selected: $state ($count of ${keys.length})\n'
        'cursor row: ${controller.cursor.value?.rowKey}';
  }

  MzTableThemeData _style(MzTableColors colors) => MzTableThemeData(
    rowDecoration: WidgetStateProperty.fromMap({
      WidgetState.selected: switch (_look) {
        _SelectedLook.tint => MzRowDecoration(color: colors.selection),
        _SelectedLook.primary => MzRowDecoration(
          color: colors.primary.withValues(alpha: 0.32),
        ),
        _SelectedLook.outline => MzRowDecoration(
          color: colors.hover,
          border: Border.symmetric(
            horizontal: BorderSide(color: colors.primary),
          ),
        ),
      },
      WidgetState.focused: MzRowDecoration(
        border: Border(left: BorderSide(color: colors.primary, width: 3)),
      ),
    }),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    return GalleryPage(
      title: 'Row selection',
      description:
          'Rows are selected by key: the page holds an MzSelectedRows and '
          'gives it to MzTableSelection.rows(selected:, onChanged:), which '
          'reports every change the user asks for. Click a row (selectOnTap) '
          'or its checkbox (checkboxColumn, an MzCheckboxColumn with its '
          'style); the header checkbox selects or clears every shown row and '
          'shows a dash when only some are. Click a row, then use Arrow Up / '
          'Down to move the focused row and Space to toggle it; Ctrl/Cmd+A '
          'selects all, Enter activates the row. Switch the mode to single or '
          'none (MzTableSelection.rows(mode: MzSelectionMode.single), or no '
          'selection). Selection follows keys, not positions.',
      table: MzTableTheme.merge(
        data: _style(colors),
        child: MzTable(
          delegate: data.rows,
          columns: data.columns,
          columnHiding: columnHiding,
          pinning: tablePinning,
          controller: controller,
          sorting: data.sorting,
          selection: _mode == MzSelectionMode.none
              ? null
              : data.rowSelection(
                  log: (MzRowSelectionChange change) =>
                      _log.add('onChanged: $change'),
                  mode: _mode,
                  checkboxColumn: _checkboxes
                      ? MzCheckboxColumn(
                          style: _checkboxStyle,
                          selectAll: _selectAllHeader,
                        )
                      : null,
                  selectOnTap: _selectOnTap ? MzRowClickSelect.desktop : null,
                ),
          navigation: _rowNavigation
              ? MzTableNavigation.rows(
                  onCellActivate: (event) => _log.add(
                    'MzCellActivate (Enter) ${event.rowKey} '
                    '${data.itemAt(event.row)?.name}',
                  ),
                )
              : null,
          gestures: MzTableGestures(
            onRowTap: (tap) {
              _log.add(
                'onRowTap #${tap.index} ${data.itemAt(tap.index)?.name}',
              );
              return .forwarded;
            },
          ),
        ),
      ),
      below: EventLogView(log: _log, height: 96),
      controls: [
        ControlSection(
          title: 'Mode',
          children: [
            ChoiceControl<MzSelectionMode>(
              label: 'Row selection mode',
              help: 'MzTableSelection.rows(mode:)',
              value: _mode,
              options: const {
                MzSelectionMode.none: 'none',
                MzSelectionMode.single: 'single',
                MzSelectionMode.multi: 'multiple',
              },
              onChanged: (v) => setState(() => _mode = v),
            ),
            SwitchControl(
              label: 'Select on row tap',
              help: 'MzTableSelection.rows(selectOnTap:)',
              value: _selectOnTap,
              onChanged: (v) => setState(() => _selectOnTap = v),
            ),
            SwitchControl(
              label: 'Keyboard rows',
              help: 'MzTableNavigation.rows() (arrows, Space, Ctrl/Cmd+A)',
              value: _rowNavigation,
              onChanged: (v) => setState(() => _rowNavigation = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Checkbox column',
          children: [
            SwitchControl(
              label: 'Selection column',
              help: 'checkboxColumn: MzCheckboxColumn(style:, selectAll:)',
              value: _checkboxes,
              onChanged: (v) => _setColumnOption(() => _checkboxes = v),
            ),
            SwitchControl(
              label: 'Select-all header',
              help: 'MzCheckboxColumn.selectAll',
              value: _selectAllHeader,
              onChanged: _checkboxes
                  ? (v) => _setColumnOption(() => _selectAllHeader = v)
                  : null,
            ),
            ChoiceControl<_BoxSize>(
              label: 'Checkbox size',
              help: 'MzCheckboxStyle.size (tokens.spacing x 3 / 4 / 5)',
              value: _boxSize,
              options: const {
                _BoxSize.small: 'small',
                _BoxSize.medium: 'medium',
                _BoxSize.large: 'large',
              },
              onChanged: (v) => _setColumnOption(() => _boxSize = v),
            ),
            ChoiceControl<_BoxRadius>(
              label: 'Checkbox radius',
              help: 'MzCheckboxStyle.radius (tokens.radii)',
              value: _boxRadius,
              options: const {
                _BoxRadius.small: 'radii.small',
                _BoxRadius.medium: 'radii.medium',
                _BoxRadius.large: 'radii.large',
                _BoxRadius.round: 'round',
              },
              onChanged: (v) => _setColumnOption(() => _boxRadius = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Look',
          children: [
            ChoiceControl<_SelectedLook>(
              label: 'Selected rows',
              help: 'MzTableThemeData.rowDecoration (selected)',
              value: _look,
              options: const {
                _SelectedLook.tint: 'tokens.selection fill',
                _SelectedLook.primary: 'primary 32 % fill',
                _SelectedLook.outline: 'hover fill + primary lines',
              },
              onChanged: (v) => setState(() => _look = v),
            ),
            const HintControl(
              'The keyboard-focused row gets a primary leading bar '
              '(MzTableThemeData.rowDecoration, focused).',
            ),
          ],
        ),
        ControlSection(
          title: 'Selection API',
          children: [
            ActionsControl(
              actions: {
                'select all shown': () =>
                    data.selected = MzSelectedRows(_shownKeys.toSet()),
                'clear': () => data.selected = MzSelectedRows.none,
                'select first': () {
                  if (data.shown.isNotEmpty) {
                    data.selected = MzSelectedRows({
                      data.keyOf(data.shown.first),
                    });
                  }
                },
                'deselect top 5': () {
                  final top = _shownKeys.take(5).toSet();
                  final picked = data.selected;
                  data.selected = picked.all
                      ? MzSelectedRows.allExcept({...picked.keys, ...top})
                      : MzSelectedRows(picked.keys.difference(top));
                },
                'focusCell(3rd)': () {
                  if (data.shown.length > 2) {
                    final key = data.keyOf(data.shown[2]);
                    if (data.rows.indexOfRowKey(key) case final row?) {
                      controller.cursor.focusCell(row, null, rowKey: key);
                    }
                  }
                },
              },
            ),
            ReadoutControl(
              listenable: Listenable.merge([_log, controller.cursor, data]),
              text: _state,
            ),
          ],
        ),
      ],
    );
  }
}
