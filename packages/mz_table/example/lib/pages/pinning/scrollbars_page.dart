import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Every scrollbar option of a table (`MzTableThemeData.scrollbars`,
/// `MzTableScrollbars`): where each scrollbar sits, what the horizontal
/// track covers with pinned or scroll area columns, the strip's look, the
/// thumb's look, and the pinned columns' edge shadow beside them.
class ScrollbarsPage extends StatefulWidget {
  const ScrollbarsPage({super.key});

  @override
  State<ScrollbarsPage> createState() => _ScrollbarsPageState();
}

/// The columns' pin setups.
enum _Pins {
  none('No pinned columns'),
  pinned('ID + Name leading, Status trailing'),
  scrollArea('Scroll areas (capped, scroll on their own)');

  const _Pins(this.label);

  final String label;
}

/// Fills and decorations of the scrollbar strips.
enum _Gutter {
  none('None (the table surface)'),
  variant('Surface variant'),
  primary('Primary tint'),
  pill('Rounded pill (gutterDecoration)');

  const _Gutter(this.label);

  final String label;
}

/// Thumb colors.
enum _Thumb {
  app('App default'),
  primary('Primary');

  const _Thumb(this.label);

  final String label;
}

class _ScrollbarsPageState extends State<ScrollbarsPage>
    with EmployeeTableData {
  // Vertical.
  bool _vertical = true;
  MzScrollbarPlacement _verticalPlacement = MzScrollbarPlacement.overlay;
  MzScrollbarSpan _verticalSpan = MzScrollbarSpan.table;
  bool _verticalClearsPinnedRows = true;

  // Horizontal.
  bool _horizontal = true;
  MzScrollbarPlacement _horizontalPlacement = MzScrollbarPlacement.overlay;
  MzScrollbarSpan _span = MzScrollbarSpan.body;
  bool _horizontalBeforeFooter = true;

  // Thumb.
  bool _thumbAlways = true;
  bool _track = false;
  double _thickness = 0;
  double _radius = -1;
  _Thumb _thumb = _Thumb.app;
  bool _interactive = true;

  // Strip.
  _Gutter _gutter = _Gutter.none;
  double _gutterExtent = 0;
  double _gutterSpacing = 0;
  bool _gutterLines = true;

  // Table.
  _Pins _pins = _Pins.pinned;
  bool _fewColumns = false;
  bool _outline = true;
  bool _footer = true;
  MzPinShadowVisibility _shadow = MzPinShadowVisibility.scrolledUnder;
  bool _divider = true;
  bool _scrollAreaShadow = true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) {
    final (lead, scrollAreaLead, trail) = switch (_pins) {
      _Pins.none => (MzColumnPin.none, MzColumnPin.none, MzColumnPin.none),
      _Pins.pinned => (
        MzColumnPin.leading,
        MzColumnPin.none,
        MzColumnPin.trailing,
      ),
      _Pins.scrollArea => (
        MzColumnPin.leading,
        MzColumnPin.leadingScrollArea,
        MzColumnPin.trailingScrollArea,
      ),
    };
    final status = columns.column(
      MzColumn(
        id: 'status',
        title: 'Status',
        width: columns.width('status', 110),
        pin: trail,
      ),
      text: (e) => e.active ? 'Active' : 'Inactive',
    );
    if (_fewColumns) {
      return [
        columns.id(pin: lead),
        columns.name(pin: lead),
        columns.department(),
        status,
      ];
    }
    return [
      columns.id(pin: lead),
      columns.name(pin: lead),
      columns.column(
        MzColumn(
          id: 'email',
          title: 'Email',
          width: columns.width('email', 240),
          pin: scrollAreaLead,
        ),
        text: (e) => e.email,
      ),
      columns.column(
        MzColumn(
          id: 'role',
          title: 'Role',
          width: columns.width('role', 160),
          pin: scrollAreaLead,
        ),
        text: (e) => e.role,
      ),
      columns.department(),
      columns.level(),
      columns.city(),
      columns.country(),
      columns.startDate(),
      columns.bonus(),
      columns.rating(),
      columns.utilization(),
      columns.projects(),
      columns.bio(),
      if (_pins == _Pins.scrollArea)
        columns.column(
          MzColumn(
            id: 'salary',
            title: 'Salary',
            width: columns.width('salary', 130),
            pin: trail,
            numeric: true,
          ),
          value: (e) => e.salary,
          text: (e) => e.salary.toStringAsFixed(0),
        )
      else
        columns.salary(),
      status,
    ];
  }

  /// The scroll areas' caps (only scroll area columns read them), and the
  /// pages' pin budget.
  static const _pinning = MzTablePinning(
    leadingExtent: MzPinExtent.pixels(260),
    trailingExtent: MzPinExtent.pixels(170),
    budget: MzPinBudget(keepOutermost: false),
  );

  void _rebuildColumns() => data.columns = buildColumns(columns);

  MzTableFooter get _totals => MzTableFooter.totals(
    totals: data.totals,
    label: 'Total (${data.shown.length})',
    labelColumn: 'name',
  );

  MzTableThemeData _style(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final base = MzTableTheme.of(context);
    final border = base.border;
    return MzTableThemeData(
      color: _outline ? colors.surface : null,
      shape: _outline
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: colors.outline.withValues(alpha: 0.5)),
            )
          : null,
      border: MzTableBorder(
        column: border?.column,
        row: border?.row,
        header: border?.header,
        footer: border?.footer,
        skipFirst: border?.skipFirst ?? false,
        pinned: _divider ? BorderSide(color: colors.outline) : null,
      ),
      scrollbars: MzTableScrollbars(
        vertical: _vertical,
        horizontal: _horizontal,
        horizontalPlacement: _horizontalPlacement,
        verticalPlacement: _verticalPlacement,
        horizontalSpan: _span,
        verticalSpan: _verticalSpan,
        horizontalBeforeFooter: _horizontalBeforeFooter,
        verticalClearsPinnedRows: _verticalClearsPinnedRows,
        thumbVisibility: _thumbAlways ? true : null,
        trackVisibility: _track ? true : null,
        thickness: _thickness == 0 ? null : _thickness,
        gutterExtent: _gutterExtent == 0 ? null : _gutterExtent,
        gutterSpacing: _gutterSpacing,
        gutterColor: switch (_gutter) {
          _Gutter.none || _Gutter.pill => null,
          _Gutter.variant => colors.surfaceVariant,
          _Gutter.primary => colors.primary.withValues(alpha: 0.12),
        },
        gutterDecoration: _gutter == _Gutter.pill
            ? BoxDecoration(
                color: colors.surfaceVariant,
                border: Border.all(
                  color: colors.outline.withValues(alpha: 0.4),
                ),
                borderRadius: BorderRadius.circular(999),
              )
            : null,
        gutterLines: _gutterLines,
        style: MzScrollbarStyle(
          radius: _radius < 0 ? null : Radius.circular(_radius),
          thumbColor: _thumb == _Thumb.primary
              ? WidgetStateProperty.resolveWith(
                  (states) => colors.primary.withValues(
                    alpha:
                        states.contains(WidgetState.dragged) ||
                            states.contains(WidgetState.hovered)
                        ? 0.9
                        : 0.55,
                  ),
                )
              : null,
          interactive: _interactive,
        ),
      ),
      pinTheme: MzTablePinThemeData(
        shadow: (base.pinTheme.shadow ?? const MzPinShadow()).copyWith(
          visibility: _shadow,
          scrollArea: _scrollAreaShadow,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Scrollbars',
    description:
        'Every scrollbar option in one place (MzTableThemeData.scrollbars). '
        'Both scrollbars float over the rows by default (overlay) so grid '
        'borders render cleanly behind the thumbs, or each axis can reserve '
        'a dedicated gutter inside or outside the table border. With pinned '
        'columns the horizontal track covers the body or full width, and the '
        'vertical bar aligns at the table edge or at the end of the scrolling '
        'body before trailing pinned columns.',
    framed: false,
    table: MzTableTheme.merge(
      data: _style(context),
      child: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        controller: controller,
        sorting: data.sorting,
        columnResizing: columnResizing,
        navigation: const MzTableNavigation.cells(),
        pinning: _pinning,
        footer: _footer ? _totals : null,
        // The gallery's panels are the screen's primary scroll views: the
        // table scrolls on its own controller, which an always-shown thumb
        // needs to itself (as a ListView beside other primary ones).
        primary: false,
      ),
    ),
    controls: [
      ControlSection(
        title: 'Vertical scrollbar',
        children: [
          SwitchControl(
            label: 'Show',
            help: 'MzTableScrollbars.vertical',
            value: _vertical,
            onChanged: (v) => setState(() => _vertical = v),
          ),
          ChoiceControl<MzScrollbarPlacement>(
            label: 'Placement',
            help: 'MzTableScrollbars.verticalPlacement',
            value: _verticalPlacement,
            options: const {
              MzScrollbarPlacement.overlay: 'Overlay (floats over rows)',
              MzScrollbarPlacement.inside: 'Inside (gutter inside border)',
              MzScrollbarPlacement.outside: 'Outside (gutter outside border)',
            },
            onChanged: (v) => setState(() => _verticalPlacement = v),
          ),
          ChoiceControl<MzScrollbarSpan>(
            label: 'Align with',
            help: 'MzTableScrollbars.verticalSpan',
            value: _verticalSpan,
            options: const {
              MzScrollbarSpan.table: 'Table trailing edge',
              MzScrollbarSpan.body: 'Scrolling body (before trailing pins)',
            },
            onChanged: (v) => setState(() => _verticalSpan = v),
          ),
          SwitchControl(
            label: 'Clear pinned header and footer',
            help: 'MzTableScrollbars.verticalClearsPinnedRows',
            value: _verticalClearsPinnedRows,
            onChanged: (v) => setState(() => _verticalClearsPinnedRows = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Horizontal scrollbar',
        children: [
          SwitchControl(
            label: 'Show',
            help: 'MzTableScrollbars.horizontal',
            value: _horizontal,
            onChanged: (v) => setState(() => _horizontal = v),
          ),
          ChoiceControl<MzScrollbarPlacement>(
            label: 'Placement',
            help: 'MzTableScrollbars.horizontalPlacement',
            value: _horizontalPlacement,
            options: const {
              MzScrollbarPlacement.overlay: 'Overlay (floats over rows)',
              MzScrollbarPlacement.inside: 'Inside (strip inside border)',
              MzScrollbarPlacement.outside: 'Outside (strip outside border)',
            },
            onChanged: (v) => setState(() => _horizontalPlacement = v),
          ),
          ChoiceControl<MzScrollbarSpan>(
            label: 'Track covers',
            help: 'MzTableScrollbars.horizontalSpan',
            value: _span,
            options: const {
              MzScrollbarSpan.body: 'The scrolling columns only',
              MzScrollbarSpan.table: 'The whole table width',
            },
            onChanged: (v) => setState(() => _span = v),
          ),
          SwitchControl(
            label: 'Above pinned footer',
            help: 'MzTableScrollbars.horizontalBeforeFooter',
            value: _horizontalBeforeFooter,
            onChanged: (v) => setState(() => _horizontalBeforeFooter = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Thumb',
        children: [
          SwitchControl(
            label: 'Always visible',
            help: 'MzTableScrollbars.thumbVisibility (off: fades out)',
            value: _thumbAlways,
            onChanged: (v) => setState(() => _thumbAlways = v),
          ),
          SwitchControl(
            label: 'Show the track',
            help: 'MzTableScrollbars.trackVisibility',
            value: _track,
            onChanged: (v) => setState(() => _track = v),
          ),
          SliderControl(
            label: 'Thickness',
            value: _thickness,
            min: 0,
            max: 16,
            divisions: 16,
            format: (v) => v == 0 ? 'default' : '${v.round()} px',
            onChanged: (v) => setState(() => _thickness = v),
          ),
          SliderControl(
            label: 'Corner radius',
            value: _radius,
            min: -1,
            max: 8,
            divisions: 9,
            format: (v) => v < 0 ? 'default' : '${v.round()} px',
            onChanged: (v) => setState(() => _radius = v),
          ),
          ChoiceControl<_Thumb>(
            label: 'Color',
            help: 'MzTableScrollbars.style: MzScrollbarStyle.thumbColor',
            value: _thumb,
            options: {for (final t in _Thumb.values) t: t.label},
            onChanged: (v) => setState(() => _thumb = v),
          ),
          SwitchControl(
            label: 'Drag and tap the track',
            help: 'MzScrollbarStyle.interactive',
            value: _interactive,
            onChanged: (v) => setState(() => _interactive = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Strip (inside / outside)',
        children: [
          ChoiceControl<_Gutter>(
            label: 'Fill / decoration',
            help: 'MzTableScrollbars.gutterColor / gutterDecoration',
            value: _gutter,
            options: {for (final g in _Gutter.values) g: g.label},
            onChanged: (v) => setState(() => _gutter = v),
          ),
          SliderControl(
            label: 'Strip thickness',
            value: _gutterExtent,
            min: 0,
            max: 32,
            divisions: 32,
            format: (v) => v == 0 ? 'fits the thumb' : '${v.round()} px',
            onChanged: (v) => setState(() => _gutterExtent = v),
          ),
          SliderControl(
            label: 'Outside gap',
            value: _gutterSpacing,
            min: 0,
            max: 16,
            divisions: 16,
            format: (v) => v == 0 ? '0 px' : '${v.round()} px',
            onChanged: (v) => setState(() => _gutterSpacing = v),
          ),
          SwitchControl(
            label: 'Pinned edge runs through the strip',
            help: 'MzTableScrollbars.gutterLines',
            value: _gutterLines,
            onChanged: (v) => setState(() => _gutterLines = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Columns',
        children: [
          ChoiceControl<_Pins>(
            label: 'Pinned columns',
            value: _pins,
            options: {for (final p in _Pins.values) p: p.label},
            onChanged: (v) {
              setState(() => _pins = v);
              _rebuildColumns();
            },
          ),
          SwitchControl(
            label: 'Few columns (nothing scrolls sideways)',
            value: _fewColumns,
            onChanged: (v) {
              setState(() => _fewColumns = v);
              _rebuildColumns();
            },
          ),
          ChoiceControl<MzPinShadowVisibility>(
            label: 'Pinned edge shadow',
            help: 'MzPinShadow.visibility',
            value: _shadow,
            options: const {
              MzPinShadowVisibility.scrolledUnder: 'When scrolled under',
              MzPinShadowVisibility.scrollable: 'Whenever it can scroll',
              MzPinShadowVisibility.always: 'Always',
            },
            onChanged: (v) => setState(() => _shadow = v),
          ),
          SwitchControl(
            label: 'Shadow where scroll area columns scroll under the pins',
            help: 'MzPinShadow.scrollArea',
            value: _scrollAreaShadow,
            onChanged: (v) => setState(() => _scrollAreaShadow = v),
          ),
          SwitchControl(
            label: 'Pinned edge divider',
            help: 'MzTableBorder.pinned',
            value: _divider,
            onChanged: (v) => setState(() => _divider = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Table',
        children: [
          SwitchControl(
            label: 'Rounded outline',
            help: 'MzTableThemeData.shape',
            value: _outline,
            onChanged: (v) => setState(() => _outline = v),
          ),
          SwitchControl(
            label: 'Footer totals',
            help: 'MzTable.footer',
            value: _footer,
            onChanged: (v) => setState(() => _footer = v),
          ),
        ],
      ),
    ],
  );
}
