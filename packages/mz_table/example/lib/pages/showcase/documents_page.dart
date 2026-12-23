import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/data/workflow_data.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The Documents / Document Management file list (Figma: Document
/// Management 1:3501, Documents 1976:7587 with its breadcrumb, selection
/// bar, empty 1946:29329 and loading 3841:11520 states).
class DocumentsPage extends StatefulWidget {
  const DocumentsPage({super.key});

  @override
  State<DocumentsPage> createState() => _ShowcaseDocumentsPageState();
}

/// What the table shows: the folder, or one of the design's states.
enum _View { content, empty, spinner, skeleton }

class _ShowcaseDocumentsPageState extends State<DocumentsPage> {
  final _sizers = ShowcaseSizers();

  /// The page's data layer: sorts the open folder's contents (by name
  /// first) and filters them by the search, in plain Dart.
  IndexTableData<DocNode>? _data;

  DocNode? _itemAt(int row) => _rows.itemAt(row);
  IndexTableData<DocNode> get _rows => _data ??= IndexTableData<DocNode>(
    items: _path.last.children,
    keyOf: (d) => '${d.id}',
    columns: _columnList,
    sortKeys: const [MzSortKey('name')],
    compare: {
      'name': (a, b) => _folderFirst(
        a,
        b,
        // The sort while the data is made is its starting one.
        descending: (_data?.sortKeys ?? const []).any(
          (k) => k.columnId == 'name' && k.order == MzSortOrder.descending,
        ),
      ),
    },
  )..addListener(_changed);
  late List<MzColumnNode> _columnList = _columns();
  MzSelectedRows _selection = MzSelectedRows.none;

  /// The open folder and its ancestors, Home first.
  final List<DocNode> _path = [DocNode.sample()];
  _View _view = _View.content;

  @override
  void dispose() {
    _rows.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  void _open(int depth, [DocNode? folder]) {
    setState(() {
      _path.removeRange(depth + 1, _path.length);
      if (folder != null) _path.add(folder);
      _selection = MzSelectedRows.none;
    });
    _rows.items = _path.last.children;
  }

  // ---- Columns ------------------------------------------------------------

  // File-type icons (Figma: Microsoft / Adobe file icons, a yellow
  // folder, a blue generic file); Material icons in the brands' colours
  // stand in for the brand artwork.
  static IconData _icon(DocKind kind) => switch (kind) {
    DocKind.folder => Icons.folder,
    DocKind.pdf => Icons.picture_as_pdf,
    DocKind.docx => Icons.description,
    DocKind.xlsx || DocKind.csv => Icons.table_chart,
    DocKind.png => Icons.image,
    DocKind.other => Icons.insert_drive_file,
  };

  static Color _iconColor(DocKind kind) => switch (kind) {
    DocKind.folder => const Color(0xFFF8C844),
    DocKind.pdf => const Color(0xFFE5252A),
    DocKind.docx => const Color(0xFF185ABD),
    DocKind.xlsx || DocKind.csv => const Color(0xFF107C41),
    DocKind.png => const Color(0xFF2F8CF0),
    DocKind.other => const Color(0xFF1A73E8),
  };

  /// Folders before files, whatever the direction of the name sort.
  int _folderFirst(DocNode a, DocNode b, {required bool descending}) {
    if (a.isFolder != b.isFolder) {
      // The table reverses the comparator for descending sorts.
      return (a.isFolder ? -1 : 1) * (descending ? -1 : 1);
    }
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  MzColumn _date(String id, String title, DateTime? Function(DocNode d) date) =>
      withItemReads<DocNode>(
        _itemAt,
        MzColumn(id: id, title: title, width: _sizers.width(id, 152)),
        value: (d) => date(d),
        text: (d) => switch (date(d)) {
          final v? => showcaseDate(v),
          null => '-',
        },
      );

  // Widths are the design's (Figma 1976:7587, 1792px wide): content plus
  // 16px each side; Size has 32px after its end-aligned values (and
  // 16px more for labels such as "252.4 KB").
  List<MzColumnNode> _columns() => [
    withItemReads<DocNode>(
      _itemAt,
      MzColumn(
        id: 'name',
        title: 'Name',
        width: _sizers.width('name', 548, min: 180),
        cellBuilder: itemCell(
          _itemAt,
          (context, d) => Row(
            children: [
              Icon(_icon(d.kind), color: _iconColor(d.kind)),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  d.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
      value: (d) => d.name,
    ),
    withItemReads<DocNode>(
      _itemAt,
      MzColumn(
        id: 'size',
        title: 'Size',
        width: _sizers.width('size', 132),
        numeric: true,
        sortIconPosition: showcaseEndSortIcon,
        cellStyle: showcaseCellStyle(end: 32),
        headerBuilder: showcaseHeader(
          'Size',
          end: true,
          padding: EdgeInsets.zero,
        ),
      ),
      value: (d) => d.sizeValue,
      text: (d) => d.sizeLabel,
    ),
    _date('created', 'Creation Date', (d) => d.created),
    _date('modified', 'Modified Date', (d) => d.modified),
    withItemReads<DocNode>(
      _itemAt,
      MzColumn(
        id: 'createdBy',
        title: 'Uploaded By',
        width: _sizers.width('createdBy', 567, min: 140),
        cellBuilder: itemCell(
          _itemAt,
          (context, d) => ShowcasePerson(d.createdBy),
        ),
      ),
      value: (d) => d.createdBy,
    ),
    // Trailing action icons, greyed per row without permission.
    MzColumn(
      id: 'actions',
      title: 'Actions',
      width: const MzColumnWidth.fixed(168),
      pin: MzColumnPin.trailing,
      headerBuilder: (_) => const SizedBox.shrink(),
      // 24px primary icons 32px apart, lighter when disabled.
      cellBuilder: itemCell(
        _itemAt,
        (context, d) => Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 32,
          children: [
            _ActionIcon(
              tooltip: 'Download',
              icon: Icons.download,
              onPressed: d.isFolder ? null : () {},
            ),
            _ActionIcon(
              tooltip: 'Edit',
              icon: Icons.edit,
              onPressed: d.canEdit ? () {} : null,
            ),
            _ActionIcon(
              tooltip: 'Remove',
              icon: Icons.do_not_disturb_on_outlined,
              onPressed: d.canRemove ? () {} : null,
            ),
          ],
        ),
      ),
      actions: const {
        MzColumnAction.pin,
        MzColumnAction.hide,
        MzColumnAction.select,
        MzColumnAction.menu,
      },
    ),
  ];

  // ---- Pieces -------------------------------------------------------------

  List<DocNode> get _selected => [
    for (final d in _rows.shown)
      if (_selection.contains('${d.id}')) d,
  ];

  Widget _bar() => Builder(
    builder: (context) {
      final selected = _selected;
      if (selected.isEmpty) {
        // The folder path is the title: Home / Safety Training / ...
        return ShowcasePageBar(
          title: _path.last.name,
          titleWidget: ShowcaseBreadcrumbs(
            names: [for (final d in _path) d.name],
            onOpen: _open,
          ),
          actions: const [
            ShowcaseButton(label: 'Edit Folder', icon: Icons.edit),
            ShowcaseButton(label: 'Delete Folder', icon: Icons.delete_outline),
            ShowcaseButton(
              label: 'Create Folder',
              icon: Icons.create_new_folder_outlined,
            ),
            ShowcaseButton(
              label: 'Upload File',
              icon: Icons.upload,
              filled: true,
            ),
          ],
        );
      }
      return ShowcaseSelectionBar(
        count: selected.length,
        onClear: () => setState(() => _selection = MzSelectedRows.none),
        icons: const {
          'Download': Icons.download,
          'Move': Icons.drive_file_move_outline,
          'Edit': Icons.edit,
          'Delete': Icons.delete_outline,
        },
        actions: {
          'Download': selected.any((d) => d.isFolder) ? null : () {},
          'Move': () {},
          'Edit': selected.length == 1 && selected.single.canEdit
              ? () {}
              : null,
          'Delete': selected.every((d) => d.canRemove) ? () {} : null,
        },
      );
    },
  );

  Widget _empty(BuildContext context) => Center(
    child: switch (_view) {
      _View.spinner => const CircularProgressIndicator(),
      _ => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.folder_open_outlined,
            size: 64,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 12),
          const Text('This folder is currently empty'),
        ],
      ),
    },
  );

  MzTableDelegate get _delegate => switch (_view) {
    _View.content => _rows.rows,
    _View.empty || _View.spinner => ListRows<DocNode>(const []),
    // Rows that have not loaded paint skeleton bars in their columns
    // (placeholder rows, MzTable.placeholder).
    _View.skeleton => MzTableBuilderDelegate(
      rowCount: 8,
      rowKindAt: (_) => MzTableRowKind.placeholder,
      dataVersion: _View.skeleton,
    ),
  };

  // ---- Build --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return GalleryPage(
      framed: false,
      title: 'Documents',
      description:
          'The Documents file list from the Document Management files: '
          'click a folder row to open it (MzTable.onRowTap) and the '
          'breadcrumbs in the page bar to go back. Names carry file-type '
          'icons (widget '
          'cells); Size shows "8 Files" for folders and sorts folders '
          'first (TableData.compare); the sorted header is blue with its '
          'arrow right after the label (MzTableHeaderCellThemeData '
          'sortIconPosition: afterLabel + labelStyle.sorted); empty dates '
          'show "-"; '
          'Created By is an '
          'avatar and name. The trailing action icons are a trailing-pinned '
          'widget column whose buttons are disabled per row. Tick rows '
          '(MzCheckboxColumn: the header checkbox is tri-state) and the '
          'page bar turns into the "N Selected" bar with bulk actions; '
          'selected rows are tinted (rowDecoration, selected). The State '
          'control shows the empty state (MzTable.emptyBuilder, header '
          "kept), the design's spinner, or skeleton rows (placeholder rows "
          'with MzTablePlaceholder).',
      above: ShowcaseTheme(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _bar(),
            ShowcaseSearchRow(
              hint: 'Search Documents',
              leading: const [ShowcaseViewToggle()],
              filters: const [
                ShowcaseFilter(
                  'Mine',
                  kind: ShowcaseChipKind.toggle,
                  selected: true,
                ),
                ShowcaseFilter.date('Effective'),
                ShowcaseFilter.date('Expiry'),
                ShowcaseFilter('File Type'),
                ShowcaseFilter('Uploaded By'),
                ShowcaseFilter.columns(),
              ],
              onSearch: (q) => _rows.onFilterChanged(
                MzFilterChange(
                  MzColumnFilterInput(columnId: 'name', text: q.trim()),
                ),
              ),
            ),
          ],
        ),
      ),
      table: ShowcaseTheme(
        child: MzTableTheme.merge(
          data: showcaseTableTheme(context),
          child: MzTable(
            delegate: _delegate,
            columns: _columnList,
            sorting: _rows.sorting,
            columnResizing: _sizers.resizing(
              () => setState(() => _columnList = _columns()),
            ),
            selection: MzTableSelection.rows(
              selected: _selection,
              onChanged: (change) => setState(
                () => _selection = change.applyTo(
                  _selection,
                  keys: [for (final d in _rows.shown) '${d.id}'],
                ),
              ),
              checkboxColumn: const MzCheckboxColumn(
                width: MzColumnWidth.fixed(72),
              ),
            ),
            navigation: const MzTableNavigation.rows(),
            placeholder: const MzTablePlaceholder(),
            emptyBuilder: _empty,
            gestures: MzTableGestures(
              onRowTap: (tap) {
                final d = _itemAt(tap.index);
                if (d != null && d.isFolder) _open(_path.length - 1, d);
                return .forwarded;
              },
            ),
          ),
        ),
      ),
      controls: [
        ControlSection(
          title: 'State',
          children: [
            ChoiceControl<_View>(
              label: 'Table shows',
              value: _view,
              options: const {
                _View.content: 'Folder contents',
                _View.empty: 'Empty folder',
                _View.spinner: 'Loading (spinner)',
                _View.skeleton: 'Loading (skeleton rows)',
              },
              onChanged: (v) => setState(() => _view = v),
            ),
            const HintControl(
              'Empty and spinner: MzTable.emptyBuilder over no rows. '
              'Skeleton: placeholder rows (MzTableRowKind.placeholder) with '
              'MzTablePlaceholder() paint skeleton bars.',
            ),
          ],
        ),
        ControlSection(
          title: 'Navigation',
          children: [
            ActionsControl(
              actions: {
                'Home': () => _open(0),
                'Open "Safety Training"': () => _open(
                  0,
                  _path.first.children.firstWhere(
                    (d) => d.name == 'Safety Training',
                  ),
                ),
              },
            ),
            ReadoutControl(
              listenable: _rows,
              text: () => [
                'folder: ${_path.map((d) => d.name).join(' / ')}',
                'rows: ${_rows.shown.length}',
                'selected: ${_selected.length}',
              ].join('\n'),
            ),
          ],
        ),
      ],
    );
  }
}

/// A row action (Figma: 24px primary icons; disabled ones lighter).
class _ActionIcon extends StatelessWidget {
  const _ActionIcon({
    required this.tooltip,
    required this.icon,
    this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = ShowcaseColors.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      // No 48px touch-target padding around the small icon.
      style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
      constraints: const BoxConstraints.tightFor(width: 24, height: 24),
      iconSize: 24,
      color: c.primary,
      disabledColor: c.primary.withValues(alpha: 0.38),
      icon: Icon(icon),
    );
  }
}
