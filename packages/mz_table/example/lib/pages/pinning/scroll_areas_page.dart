import 'package:flutter/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Pinned scroll areas: pinned areas with a width cap whose columns
/// scroll sideways on their own (`MzColumnPin.leadingScrollArea` /
/// `trailingScrollArea`, `MzTablePinning.leadingExtent` /
/// `trailingExtent`, `MzTableColumns.leadingScrollArea`).
class ScrollAreasPage extends StatefulWidget {
  const ScrollAreasPage({super.key});

  @override
  State<ScrollAreasPage> createState() => _ScrollAreasPageState();
}

class _ScrollAreasPageState extends State<ScrollAreasPage>
    with EmployeeTableData {
  static const MzColumnPin _leading = MzColumnPin.leading;
  static const MzColumnPin _leadingScrollArea = MzColumnPin.leadingScrollArea;
  static const MzColumnPin _trailingScrollArea = MzColumnPin.trailingScrollArea;

  bool _leadingCapped = true;
  double _leadingCap = 180;
  bool _trailingArea = true;
  bool _trailingCapped = true;
  double _trailingCap = 160;
  bool _fraction = false;

  /// The pinned scroll areas' scrolls (MzTable.leadingAreaDetails and
  /// trailingAreaDetails, as a TwoDimensionalScrollView's details).
  late final ScrollController _leadingScroll = ScrollController(
    onAttach: (_) => _refreshAfterFrame(),
    onDetach: (_) => _refreshAfterFrame(),
  );
  late final ScrollController _trailingScroll = ScrollController(
    onAttach: (_) => _refreshAfterFrame(),
    onDetach: (_) => _refreshAfterFrame(),
  );

  bool _refreshScheduled = false;

  void _refreshAfterFrame() {
    if (_refreshScheduled) return;
    _refreshScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshScheduled = false;
      if (mounted) setState(() {});
    });
  }

  @override
  void initState() {
    super.initState();
    _refreshAfterFrame();
  }

  void _jumpToStart(ScrollController area) {
    if (!area.hasClients || !area.position.hasContentDimensions) return;
    area.jumpTo(0);
  }

  void _nudgeForward(ScrollController area) {
    if (!area.hasClients || !area.position.hasContentDimensions) return;
    area.animateTo(
      area.offset + 100,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  void _jumpToEnd(ScrollController area) {
    if (!area.hasClients || !area.position.hasContentDimensions) return;
    area.jumpTo(area.position.maxScrollExtent);
  }

  @override
  void dispose() {
    _leadingScroll.dispose();
    _trailingScroll.dispose();
    super.dispose();
  }

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(pin: _leading),
    columns.name(pin: _leading),
    columns.column(
      MzColumn(
        id: 'email',
        title: 'Email',
        width: columns.width('email', 240),
        pin: _leadingScrollArea,
      ),
      text: (e) => e.email,
    ),
    columns.column(
      MzColumn(
        id: 'department',
        title: 'Department',
        width: columns.width('department', 140),
        pin: _leadingScrollArea,
      ),
      text: (e) => e.department,
    ),
    columns.column(
      MzColumn(
        id: 'role',
        title: 'Role',
        width: columns.width('role', 160),
        pin: _leadingScrollArea,
      ),
      text: (e) => e.role,
    ),
    columns.level(),
    columns.city(),
    columns.country(),
    columns.startDate(),
    columns.bonus(),
    columns.rating(),
    columns.utilization(),
    columns.projects(),
    columns.bio(),
    columns.column(
      MzColumn(
        id: 'salary',
        title: 'Salary',
        width: columns.width('salary', 130),
        pin: _trailingArea ? _trailingScrollArea : MzColumnPin.none,
        numeric: true,
      ),
      value: (e) => e.salary,
      text: (e) => e.salary.toStringAsFixed(0),
    ),
    columns.column(
      MzColumn(
        id: 'active',
        title: 'Active',
        width: columns.width('active', 90),
        pin: _trailingArea ? _trailingScrollArea : MzColumnPin.none,
      ),
      text: (e) => e.active ? '✓' : '',
    ),
    columns.column(
      MzColumn(
        id: 'remote',
        title: 'Remote',
        width: columns.width('remote', 90),
        pin: _trailingArea ? _trailingScrollArea : MzColumnPin.none,
      ),
      text: (e) => e.remote ? '✓' : '',
    ),
  ];

  MzPinExtent _extent(double pixels) => _fraction
      ? MzPinExtent.fraction(pixels / 1000)
      : MzPinExtent.pixels(pixels);

  /// The table's scroll area settings: the caps of the two areas, and (on a
  /// phone, where the capped areas alone fill the table) a budget that
  /// keeps room for the body's columns, the areas shrinking instead.
  MzTablePinning get _pinning => MzTablePinning(
    budget: const MzPinBudget(
      keepOutermost: false,
      minBody: MzPinExtent.pixels(120),
    ),
    leadingExtent: _leadingCapped ? _extent(_leadingCap) : null,
    trailingExtent: _trailingCapped ? _extent(_trailingCap) : null,
  );

  void _rebuildColumns() => data.columns = buildColumns(columns);

  /// The scroll of the leading (or trailing) scroll area (its offset, as
  /// any synced scroll) over the widths the table's layout gives it.
  String _describe({required bool leading}) {
    final area = leading ? _leadingScroll : _trailingScroll;
    if (!area.hasClients || !area.position.hasContentDimensions) {
      return 'not laid out yet';
    }
    final position = area.position;
    final shown = position.viewportDimension;
    final max = position.maxScrollExtent;
    final content = max + shown;
    return '${leading ? 'leading' : 'trailing'}ScrollArea: '
        '${area.offset.toStringAsFixed(0)} / ${max.toStringAsFixed(0)} px '
        'scrolled, shows ${shown.toStringAsFixed(0)} of '
        '${content.toStringAsFixed(0)} px'
        '${max > 0 ? '' : ' (fits, no scrolling)'}';
  }

  String _capLabel(double v) =>
      _fraction ? '${(v / 10).toStringAsFixed(0)} %' : '${v.round()} px';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final leadingActive = _leadingCapped && _leadingScroll.hasClients;
    final trailingActive =
        _trailingArea && _trailingCapped && _trailingScroll.hasClients;
    return GalleryPage(
      title: 'Pinned scroll areas',
      description:
          'ID and Name are plain leading pins. Email, Department and Role are '
          'a leading scroll area (MzColumnPin.leadingScrollArea): pinned '
          'after them, but capped at MzTablePinning.leadingExtent; '
          'what does not fit scrolls sideways on its own. Salary, Active '
          'and Remote form a trailing scroll area. Try Shift+wheel (or a '
          'horizontal trackpad swipe) or a drag over an area, fling it, drag '
          'its own thumb in '
          'the horizontal scrollbar, or Tab / arrow the cell cursor into a '
          'hidden area column: it scrolls into view. The body scrolls '
          'independently; header, rows and footer stay aligned.',
      table: MzTableTheme.merge(
        data: MzTableThemeData(
          border:
              (MzTableTheme.maybeOf(context)?.border ?? const MzTableBorder())
                  .copyWith(
                    pinned: BorderSide(
                      color: MzTableTokens.of(context).colors.outline,
                    ),
                  ),
        ),
        child: MzTable(
          delegate: data.rows,
          columns: data.columns,
          columnHiding: columnHiding,
          controller: controller,
          leadingAreaDetails: ScrollableDetails.horizontal(
            controller: _leadingScroll,
          ),
          trailingAreaDetails: ScrollableDetails.horizontal(
            controller: _trailingScroll,
          ),
          sorting: data.sorting,
          columnResizing: columnResizing,
          navigation: const MzTableNavigation.cells(),
          pinning: _pinning,
        ),
      ),
      controls: [
        ControlSection(
          title: 'Leading scroll area',
          children: [
            SwitchControl(
              label: 'Cap the width',
              help: 'MzTablePinning.leadingExtent (null: no cap)',
              value: _leadingCapped,
              onChanged: (v) => setState(() => _leadingCapped = v),
            ),
            SliderControl(
              label: 'Leading cap',
              value: _leadingCap,
              min: 100,
              max: 600,
              divisions: 50,
              format: _capLabel,
              onChanged: (v) => setState(() => _leadingCap = v),
            ),
            ActionsControl(
              actions: {
                'Start': leadingActive
                    ? () => _jumpToStart(_leadingScroll)
                    : null,
                '+100 px': leadingActive
                    ? () => _nudgeForward(_leadingScroll)
                    : null,
                'End': leadingActive ? () => _jumpToEnd(_leadingScroll) : null,
              },
            ),
            ReadoutControl(
              // The area tells of its scroll, the layout of new extents.
              listenable: Listenable.merge([data, _leadingScroll]),
              text: () => _describe(leading: true),
            ),
          ],
        ),
        ControlSection(
          title: 'Trailing scroll area',
          children: [
            SwitchControl(
              label: 'Salary, Active, Remote in a trailing scroll area',
              help: 'MzColumnPin.trailingScrollArea',
              value: _trailingArea,
              onChanged: (v) {
                setState(() => _trailingArea = v);
                _rebuildColumns();
              },
            ),
            SwitchControl(
              label: 'Cap the width',
              help: 'MzTablePinning.trailingExtent',
              value: _trailingCapped,
              onChanged: (v) => setState(() => _trailingCapped = v),
            ),
            SliderControl(
              label: 'Trailing cap',
              value: _trailingCap,
              min: 100,
              max: 400,
              divisions: 30,
              format: _capLabel,
              onChanged: (v) => setState(() => _trailingCap = v),
            ),
            ActionsControl(
              actions: {
                'Start': trailingActive
                    ? () => _jumpToStart(_trailingScroll)
                    : null,
                'End': trailingActive
                    ? () => _jumpToEnd(_trailingScroll)
                    : null,
              },
            ),
            ReadoutControl(
              // The area tells of its scroll, the layout of new extents.
              listenable: Listenable.merge([data, _trailingScroll]),
              text: () => _describe(leading: false),
            ),
          ],
        ),
        ControlSection(
          title: 'Cap unit',
          children: [
            SwitchControl(
              label: 'Fraction of the table width',
              help: 'MzPinExtent.fraction instead of MzPinExtent.pixels',
              value: _fraction,
              onChanged: (v) => setState(() => _fraction = v),
            ),
            const HintControl(
              'Keys: Tab / arrows move the cell cursor and reveal cells '
              'inside a scrolled area. Shift+wheel over an area scrolls '
              'only that area.',
            ),
          ],
        ),
      ],
    );
  }
}
