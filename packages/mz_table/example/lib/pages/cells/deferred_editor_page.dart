import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

/// A grouped list whose note cells use [MzDeferredEditor]: a cheap display
/// until focused or tapped, then a real [TextField] for that one cell.
class DeferredEditorPage extends StatefulWidget {
  const DeferredEditorPage({super.key});

  @override
  State<DeferredEditorPage> createState() => _DeferredEditorPageState();
}

class _DeferredEditorPageState extends State<DeferredEditorPage> {
  static const _rowsPerGroup = 30;
  static const _slotsPerGroup = _rowsPerGroup + 1;

  final _log = EventLog();
  final _firstNoteFocus = FocusNode(debugLabel: 'first note');
  final Map<int, String> _notes = {};
  final Map<int, int> _noteRevisions = {};
  List<Employee> _people = const [];
  int _groups = 1;
  bool _enabled = true;
  bool _textCursor = true;
  bool _backgrounds = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GallerySettingsScope.of(context).rowCount;
    _groups = (count / _rowsPerGroup).ceil().clamp(1, 2000);
    if (_people.length != _groups * _rowsPerGroup) {
      _people = EmployeeData.generate(_groups * _rowsPerGroup);
    }
  }

  @override
  void dispose() {
    _log.dispose();
    _firstNoteFocus.dispose();
    super.dispose();
  }

  /// Editors report while the tree may be building; log after the frame.
  int _row(int slot) =>
      (slot ~/ _slotsPerGroup) * _rowsPerGroup + slot % _slotsPerGroup - 1;

  /// A fresh instance each build rebuilds mounted rows whose revision
  /// changed; the stable [MzSliverChildDelegate.dataVersion] skips
  /// re-indexing. Each group's rows follow its header.
  MzSliverChildDelegate _data() => MzSliverChildBuilderDelegate(
    childCount: _groups * _slotsPerGroup,
    itemKindBuilder: (i) => i % _slotsPerGroup == 0
        ? const MzSliverItemKind.header(level: 0)
        : MzSliverItemKind.item,
    itemExtentBuilder: (i) => i % _slotsPerGroup == 0 ? 36 : 44,
    revisionBuilder: (i) => i % _slotsPerGroup == 0
        ? 0
        : (_noteRevisions[_row(i)] ?? 0, _enabled, _textCursor),
    dataVersion: _groups,
    builder: _buildSlot,
  );

  Widget _buildSlot(BuildContext context, int i) {
    if (i % _slotsPerGroup == 0) {
      return _GroupHeader(group: i ~/ _slotsPerGroup);
    }
    final row = _row(i);
    return NoteRow(
      row: row,
      employee: _people[row],
      note: _notes[row] ?? '',
      enabled: _enabled,
      textCursor: _textCursor,
      focusNode: row == 0 ? _firstNoteFocus : null,
      // Focus changes apply outside build, so the log can take it now.
      onEditing: (editing) => _log.add('row $row editing: $editing'),
      onNote: (value) => setState(() {
        _notes[row] = value;
        _noteRevisions[row] = (_noteRevisions[row] ?? 0) + 1;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return GalleryPage(
      title: 'Deferred editor',
      description:
          'MzDeferredEditor shows a display (a Text here) until the cell is '
          'focused or tapped, then mounts the editor in its place; only the '
          'active cell pays for a TextField. Tab moves between cells. The '
          'edited value lives outside the widget, so both builders read it. '
          'Try: click "Add a note", type, then press Tab; disable editing; '
          'scroll the editing row away and back.',
      controls: [
        ControlSection(
          title: 'Editor',
          children: [
            SwitchControl(
              label: 'enabled',
              help: 'MzDeferredEditor.enabled',
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
            ),
            SwitchControl(
              label: 'Text cursor over display',
              help: 'MzDeferredEditor.mouseCursor',
              value: _textCursor,
              onChanged: (v) => setState(() => _textCursor = v),
            ),
            SwitchControl(
              label: 'Section backgrounds',
              value: _backgrounds,
              onChanged: (v) => setState(() => _backgrounds = v),
            ),
            ActionsControl(
              actions: {
                'Focus row 0 (external FocusNode)':
                    _firstNoteFocus.requestFocus,
                'Clear log': _log.clear,
              },
            ),
            ReadoutControl(
              listenable: _log,
              text: () =>
                  'Notes saved: '
                  '${_notes.values.where((n) => n.isNotEmpty).length}',
            ),
          ],
        ),
      ],
      below: EventLogView(log: _log),
      table: CustomScrollView(
        slivers: [
          MzSliver(
            delegate: _data(),
            sectionDecoration: _backgrounds
                ? MzSectionDecoration.builder(
                    (section) => MzSectionDecoration(
                      decoration: BoxDecoration(
                        color: (section.headerIndex ~/ _slotsPerGroup).isEven
                            ? colors.surfaceContainerLow
                            : colors.surfaceContainer,
                      ),
                    ),
                  )
                : null,
            layout: MzListLayout(
              divider: MzSliverDivider(
                color: colors.outlineVariant,
                indent: 16,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.group});

  final int group;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            'Group $group',
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: colors.onSecondaryContainer,
            ),
          ),
        ),
      ),
    );
  }
}

/// A row with cached text cells and a deferred note editor.
class NoteRow extends StatelessWidget {
  /// Creates row [row] for [employee] with its current [note].
  const NoteRow({
    required this.row,
    required this.employee,
    required this.note,
    required this.onNote,
    this.enabled = true,
    this.textCursor = true,
    this.onEditing,
    this.focusNode,
    super.key,
  });

  /// Optional caller-owned focus node for the note cell.
  final FocusNode? focusNode;

  /// Row number.
  final int row;

  /// The record shown.
  final Employee employee;

  /// Current note; empty shows a hint.
  final String note;

  /// Called with the note as it is edited.
  final ValueChanged<String> onNote;

  /// Whether the note can be edited.
  final bool enabled;

  /// Whether the display shows a text cursor.
  final bool textCursor;

  /// Forwarded to `onEditingChanged`.
  final ValueChanged<bool>? onEditing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: LayoutBuilder(
      builder: (context, constraints) {
        // The amount grows with the text scale; a row too tight to keep
        // the label at least as wide as the amount drops the amount.
        final amountWidth = MediaQuery.textScalerOf(context).scale(96);
        // Narrower on phones so the row label keeps some room.
        final editorWidth = (constraints.maxWidth * 0.4).clamp(0.0, 200.0);
        final showAmount =
            constraints.maxWidth - editorWidth - amountWidth - 16 >=
            amountWidth;
        return Row(
          children: [
            Expanded(
              child: Text(
                'Row $row · ${employee.name}',
                maxLines: 1,
                softWrap: false,
              ),
            ),
            if (showAmount) ...[
              SizedBox(
                width: amountWidth,
                child: Text(
                  '\$${employee.salary.round()}',
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.end,
                ),
              ),
              const SizedBox(width: 16),
            ],
            SizedBox(
              width: editorWidth,
              child: MzDeferredEditor(
                focusNode: focusNode,
                enabled: enabled,
                mouseCursor: textCursor ? SystemMouseCursors.text : null,
                onEditingChanged: onEditing,
                display: (context) => Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    note.isEmpty ? 'Add a note' : note,
                    maxLines: 1,
                    softWrap: false,
                    style: note.isEmpty
                        ? TextStyle(color: Theme.of(context).hintColor)
                        : null,
                  ),
                ),
                editor: (context, focusNode) => NoteEditor(
                  initial: note,
                  focusNode: focusNode,
                  onChanged: onNote,
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// Owns its controller, so a row pays for one only while it is edited.
class NoteEditor extends StatefulWidget {
  const NoteEditor({
    required this.initial,
    required this.focusNode,
    required this.onChanged,
    super.key,
  });

  /// Text when the editor opens.
  final String initial;

  /// The focus node handed over by [MzDeferredEditor].
  final FocusNode focusNode;

  /// Called with each change: the note lives outside the editor, so it
  /// survives the editor leaving (focus moving on, the row scrolling
  /// away).
  final ValueChanged<String> onChanged;

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    focusNode: widget.focusNode,
    onChanged: widget.onChanged,
    decoration: const InputDecoration(isDense: true),
  );
}
