import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/data/saved_view.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Saved views: the user's column layout as a [ColumnsView] of the
/// page's own columns (widths, pins, visibility, order), with its sort,
/// filters, search and grouping ([IndexTableData]) in a [SavedView], as JSON,
/// and persisted automatically; optionally also the selection, scroll
/// position, collapsed groups and a row highlight of the page's own.
class SavedViewsPage extends StatefulWidget {
  const SavedViewsPage({super.key});

  @override
  State<SavedViewsPage> createState() => _SavedViewsPageState();
}

/// String storage that outlives the page (like shared preferences), so
/// the auto-saved view comes back when the page opens again.
abstract final class _SessionStorage {
  static final Map<String, String> values = {};
}

/// Even employee ids: a code filter a saved view keeps by its name.
bool _evenId(Employee e) => e.id.isEven;

class _SavedViewsPageState extends State<SavedViewsPage>
    with EmployeeTableData {
  static const _viewKey = 'gallery.saved-views';
  static const _pretty = JsonEncoder.withIndent('  ');
  static const _saveDelay = Duration(milliseconds: 600);

  /// Bumped when the auto-save storage changes.
  final _storageRevision = ValueNotifier<int>(0);
  final _named = <String, SavedView>{};
  final _name = TextEditingController(text: 'My view');
  final _json = TextEditingController();
  String? _jsonError;
  final _department = ValueNotifier<String?>(null);
  MzRowStyleBuilder? _rowStyle;
  final _search = TextEditingController();

  /// The name of the code filter in [IndexTableData.where], when it has one: a
  /// view keeps a code filter only by its name.
  String? _whereName;

  // What a view keeps besides the columns and the query.
  bool _keepSelection = false;
  bool _keepScroll = false;
  bool _keepCollapsed = false;
  bool _keepHighlight = false;

  late final ScrollController _vertical;
  late final Listenable _viewChanges;
  Timer? _pendingSave;

  late final SavedViewStore _store = SavedViewStore(
    read: (key) async => _SessionStorage.values[key],
    write: (key, json) async {
      _SessionStorage.values[key] = json;
      if (mounted) _storageRevision.value++;
    },
    delete: (key) async {
      _SessionStorage.values.remove(key);
      if (mounted) _storageRevision.value++;
    },
  );

  @override
  void didCreateData() {
    // The view saved when the page was last open (the storage here is
    // synchronous; an app reading a file would restore when it arrives).
    SavedView? restored;
    if (_SessionStorage.values[_viewKey] case final stored?) {
      try {
        final decoded = jsonDecode(stored);
        if (decoded is Map<String, Object?>) {
          final view = SavedView.fromJson(decoded);
          _keepSelection = view.selection != null;
          _keepScroll = view.scroll != null;
          _keepCollapsed = view.query.containsKey('collapsed');
          _keepHighlight = view.parts.containsKey('highlight');
          restored = view;
        }
      } on Object {
        // Ignore corrupt stored state and start fresh.
      }
    }
    _vertical = ScrollController(initialScrollOffset: restored?.scroll ?? 0);
    _viewChanges = Listenable.merge([data, _department, _vertical]);
    if (restored != null) _apply(restored, jumpScroll: false);
    _department.addListener(_highlightChanged);
    _updateRowStyle();
    data.addListener(_scheduleSave);
    _department.addListener(_scheduleSave);
    _vertical.addListener(_onScrollChanged);
  }

  void _updateRowStyle() {
    final department = _department.value;
    _rowStyle = department == null
        ? null
        : (row) => data.itemAt(row)?.department == department
              ? const MzRowStyle(
                  decoration: WidgetStatePropertyAll(
                    MzRowDecoration(color: Color(0x33FFC107)),
                  ),
                )
              : null;
  }

  /// A new resolver only when the department changes, so the rows
  /// rebuild then and not on every page build.
  void _highlightChanged() => setState(_updateRowStyle);

  void _onScrollChanged() {
    if (_keepScroll) _scheduleSave();
  }

  void _scheduleSave() {
    _pendingSave?.cancel();
    _pendingSave = Timer(_saveDelay, _saveNow);
  }

  void _saveNow() {
    _pendingSave?.cancel();
    _pendingSave = null;
    unawaited(_store.write(_viewKey, jsonEncode(_view().toJson())));
  }

  /// The view now.
  SavedView _view() => SavedView(
    layout: ColumnsView.of(data.columns),
    query: data.saveQuery(collapsed: _keepCollapsed),
    selection: _keepSelection ? data.selected : null,
    scroll: _keepScroll && _vertical.hasClients ? _vertical.offset : null,
    parts: {
      'where': ?_whereName,
      if (_keepHighlight) 'highlight': _department.value,
    },
  );

  /// Shows [view]; what it leaves out returns to the declared state.
  void _apply(SavedView view, {bool jumpScroll = true}) {
    data.columns = view.layout.applyTo(buildColumns(columns));
    data.restoreQuery(view.query, collapsed: _keepCollapsed);
    _whereName = view.parts['where'] as String?;
    data.where = _whereName == 'even id' ? _evenId : null;
    _search.text = data.search;
    if (_keepSelection) data.selected = view.selection ?? MzSelectedRows.none;
    if (_keepHighlight) {
      _department.value = view.parts['highlight'] as String?;
    }
    if (_keepScroll && jumpScroll && _vertical.hasClients) {
      final target = (view.scroll ?? 0).clamp(
        _vertical.position.minScrollExtent,
        _vertical.position.maxScrollExtent,
      );
      _vertical.jumpTo(target);
    }
  }

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(pin: MzColumnPin.leading),
    columns.department(),
    columns.level(),
    columns.city(),
    columns.country(),
    columns.startDate(),
    MzColumnGroup(
      id: 'pay',
      label: 'Pay (collapsible)',
      collapsible: true,
      children: [columns.salary(), columns.bonus()],
    ),
    columns.rating(),
    columns.active(),
  ];

  @override
  void dispose() {
    // A change that waits on the delay saves as the page goes.
    if (_pendingSave != null) _saveNow();
    data.removeListener(_scheduleSave);
    _department
      ..removeListener(_scheduleSave)
      ..removeListener(_highlightChanged)
      ..dispose();
    _vertical
      ..removeListener(_onScrollChanged)
      ..dispose();
    _name.dispose();
    _json.dispose();
    _search.dispose();
    _storageRevision.dispose();
    super.dispose();
  }

  String _currentJson() => _pretty.convert(_view().toJson());

  void _saveNamed() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    setState(() => _named[name] = _view());
  }

  void _restoreJson() {
    try {
      final json = jsonDecode(_json.text);
      if (json is! Map<String, Object?>) {
        throw const FormatException('Not a JSON object');
      }
      _restore(SavedView.fromJson(json));
      setState(() => _jsonError = null);
    } on FormatException catch (error) {
      setState(() => _jsonError = error.message);
    } on Object catch (error) {
      setState(() => _jsonError = 'Invalid saved view: $error');
    }
  }

  void _addSamples() {
    _search.text = 'a';
    data
      ..setColumnsVisible(const ['country'], visible: false)
      ..setColumnPins(const {'rating': MzColumnPin.trailing})
      ..onFoldChanged(const MzColumnFoldChange('pay', expanded: false))
      ..sortKeys = const [MzSortKey('salary')]
      ..groupBy = const ['department']
      ..filters = const {
        'level': MzColumnFilterInput(
          columnId: 'level',
          values: {'Senior', 'Lead'},
        ),
        'rating': MzColumnFilterInput(columnId: 'rating', text: '>=2'),
      }
      ..search = 'a';
  }

  void _restore(SavedView view) => setState(() => _apply(view));

  void _setWhere(String? name) {
    _whereName = name;
    data.where = _evenId;
  }

  Widget _namedList() {
    final views = _named;
    if (views.isEmpty) {
      return const HintControl('No named views yet.');
    }
    return Column(
      children: [
        for (final name in views.keys)
          ListTile(
            key: ValueKey('view-$name'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(name, overflow: TextOverflow.ellipsis),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Apply',
                  icon: const Icon(Icons.restore),
                  onPressed: () => _restore(views[name]!),
                ),
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() => _named.remove(name)),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Saved views',
    description:
        'ColumnsView.of(data.columns) captures what the user did to the '
        'columns: '
        'order, hidden columns, widths, pins and the collapsible group '
        'state (Pay band). The 2.0 table holds no sort, filter or grouping: '
        'the page does (IndexTableData), and keeps them in the view as an app '
        'part (sort, column filters, the search, a named code filter, '
        'grouping): a SavedView (lib/data/saved_view.dart) holds both. '
        'ColumnsView.applyTo(columns) gives the layout back. Change the '
        'table (drag / resize / hide / pin columns from the header menu, '
        'sort, filter, group, close the Pay band), save it under a name, '
        'change more, then apply the saved view. The state round-trips '
        'through JSON (toJson / fromJson). The table also auto-saves '
        '(the page saves 600 ms after the last change): leave '
        'this page and come back and the view is restored. A code filter '
        'is kept only by a name the page knows ("even id"). Turn on '
        'the switches below to keep the selection, the '
        'scroll position, collapsed groups and the row highlight (another '
        'app part) too: scroll and select, leave the page and come back.',
    above: Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: _search,
        textAlignVertical: TextAlignVertical.center,
        decoration: const InputDecoration(
          isDense: true,
          hintText: 'Search',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: (text) => data.search = text,
      ),
    ),
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      header: MzTableHeader(onFoldChanged: data.onFoldChanged),
      controller: controller,
      sorting: data.sorting,
      filtering: data.filtering(),
      grouping: data.grouping(),
      columnMenu: const MzColumnMenu(filterDialog: true, columnChooser: true),
      columnResizing: columnResizing,
      columnReordering: columnReordering(),
      verticalDetails: ScrollableDetails.vertical(controller: _vertical),
      selection: data.rowSelection(),
      style: MzTableStyle(row: _rowStyle),
    ),
    controls: [
      ControlSection(
        title: 'Change the view',
        children: [
          ActionsControl(
            actions: {
              'Apply sample changes': _addSamples,
              'Add a code filter': () => _setWhere(null),
              'Add a named code filter': () => _setWhere('even id'),
              'Reset to declared': () => _restore(const SavedView()),
            },
          ),
        ],
      ),
      ControlSection(
        title: 'Named views',
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              isDense: true,
              labelText: 'Name',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _saveNamed(),
          ),
          ActionsControl(actions: {'Save current as…': _saveNamed}),
          _namedList(),
        ],
      ),
      ControlSection(
        title: 'JSON',
        children: [
          ReadoutControl(
            listenable: _viewChanges,
            text: () => 'view.toJson():\n${_currentJson()}',
          ),
          TextField(
            key: const ValueKey('view-json'),
            controller: _json,
            minLines: 3,
            maxLines: 8,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(fontFamily: 'monospace'),
            decoration: InputDecoration(
              isDense: true,
              labelText: 'SavedView.fromJson',
              errorText: _jsonError,
              border: const OutlineInputBorder(),
            ),
          ),
          ActionsControl(
            actions: {
              'Copy current JSON': () => _json.text = _currentJson(),
              'Restore from JSON': _restoreJson,
            },
          ),
        ],
      ),
      ControlSection(
        title: 'Auto-persistence',
        children: [
          const HintControl(
            'SavedViewStore(read:, write:, delete:) under '
            "'$_viewKey', written 600 ms after the last change, over an "
            'in-memory map that outlives the page.',
          ),
          ReadoutControl(
            listenable: _storageRevision,
            text: () {
              final stored = _SessionStorage.values[_viewKey];
              return 'storage[$_viewKey]:\n${stored ?? '(nothing saved)'}';
            },
          ),
          ActionsControl(
            actions: {
              'Save now': _saveNow,
              'Forget stored view': () => _store.delete?.call(_viewKey),
            },
          ),
        ],
      ),
      ControlSection(
        title: 'What a view keeps',
        children: [
          SwitchControl(
            label: 'Selection',
            value: _keepSelection,
            onChanged: (v) {
              setState(() => _keepSelection = v);
              _scheduleSave();
            },
          ),
          SwitchControl(
            label: 'Scroll position',
            value: _keepScroll,
            onChanged: (v) {
              setState(() => _keepScroll = v);
              _scheduleSave();
            },
          ),
          SwitchControl(
            label: 'Collapsed groups',
            help: 'IndexTableData.collapsed in the query',
            value: _keepCollapsed,
            onChanged: (v) {
              setState(() => _keepCollapsed = v);
              _scheduleSave();
            },
          ),
          SwitchControl(
            label: 'Row highlight (page part)',
            value: _keepHighlight,
            onChanged: (v) {
              setState(() => _keepHighlight = v);
              _scheduleSave();
            },
          ),
          ValueListenableBuilder<String?>(
            valueListenable: _department,
            builder: (context, department, _) => ChoiceControl<String?>(
              label: 'Highlight department',
              help: 'Saved by the app part',
              value: department,
              options: {
                null: 'None',
                for (final d in EmployeeData.departments) d: d,
              },
              onChanged: (v) => _department.value = v,
            ),
          ),
        ],
      ),
    ],
  );
}
