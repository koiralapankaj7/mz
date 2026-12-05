import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

/// Grid lines offered by the table theme page ([MzTableThemeData.border]).
enum BorderChoice {
  none('None (default)'),
  all('MzTableBorder.all'),
  horizontal('MzTableBorder.horizontal'),
  horizontalSkipFirst('.horizontal(skipFirst: true)'),
  vertical('MzTableBorder.vertical');

  const BorderChoice(this.label);

  final String label;
}

/// A token colour role, so a spec keeps roles (not colours) and re-derives
/// them when the tokens change (brand, light / dark).
enum TokenColor {
  none('Theme default'),
  primary('primary'),
  surface('surface'),
  surfaceVariant('surfaceVariant'),
  selection('selection'),
  focus('focus'),
  error('error'),
  success('success'),
  warning('warning');

  const TokenColor(this.label);

  final String label;

  /// The colour of this role in [colors]; null for [none].
  Color? of(MzTableColors colors) => switch (this) {
    TokenColor.none => null,
    TokenColor.primary => colors.primary,
    TokenColor.surface => colors.surface,
    TokenColor.surfaceVariant => colors.surfaceVariant,
    TokenColor.selection => colors.selection,
    TokenColor.focus => colors.focus,
    TokenColor.error => colors.error,
    TokenColor.success => colors.success,
    TokenColor.warning => colors.warning,
  };

  /// The Dart expression of this role's colour.
  String get dart => 'tokens.colors.$name';
}

/// Selected / focused row looks ([MzTableThemeData.rowDecoration] in
/// [WidgetState.selected] and [WidgetState.focused]).
enum RowLook {
  none('Theme default'),
  fill('Fill (tokens.selection)'),
  outline('Outline (tokens.primary)'),
  accent('Start accent bar (tokens.primary)');

  const RowLook(this.label);

  final String label;

  MzRowDecoration? decoration(MzTableColors colors) => switch (this) {
    RowLook.none => null,
    RowLook.fill => MzRowDecoration(color: colors.selection),
    RowLook.outline => MzRowDecoration(
      border: Border.all(color: colors.primary, width: 2),
    ),
    RowLook.accent => MzRowDecoration(
      color: colors.hover,
      border: BorderDirectional(
        start: BorderSide(color: colors.primary, width: 4),
      ),
    ),
  };

  String? get dart => switch (this) {
    RowLook.none => null,
    RowLook.fill => 'MzRowDecoration(color: tokens.colors.selection)',
    RowLook.outline =>
      'MzRowDecoration(border: Border.all(color: tokens.colors.primary, '
          'width: 2))',
    RowLook.accent =>
      'MzRowDecoration(color: tokens.colors.hover, border: '
          'BorderDirectional(start: BorderSide(color: tokens.colors.primary, '
          'width: 4)))',
  };
}

/// Surface shape of the table ([MzTableThemeData.shape]).
enum ShapeChoice {
  none('None'),
  rounded('RoundedRectangleBorder(8) + outline'),
  stadium('RoundedRectangleBorder(20)');

  const ShapeChoice(this.label);

  final String label;
}

/// Cell content alignment ([MzCellStyle.alignment]).
enum AlignChoice {
  none('Theme default'),
  start('centerStart'),
  center('center'),
  end('centerEnd');

  const AlignChoice(this.label);

  final String label;

  AlignmentGeometry? get alignment => switch (this) {
    AlignChoice.none => null,
    AlignChoice.start => AlignmentDirectional.centerStart,
    AlignChoice.center => Alignment.center,
    AlignChoice.end => AlignmentDirectional.centerEnd,
  };

  String? get dart => switch (this) {
    AlignChoice.none => null,
    AlignChoice.start => 'AlignmentDirectional.centerStart',
    AlignChoice.center => 'Alignment.center',
    AlignChoice.end => 'AlignmentDirectional.centerEnd',
  };
}

/// Everything the table theme page edits, as plain choices: [build] turns
/// it into an [MzTableThemeData] for given tokens, [dart] into the code
/// that builds it.
@immutable
class TableThemeSpec {
  const TableThemeSpec({
    this.border = BorderChoice.none,
    this.rowHeight,
    this.headerHeight,
    this.footerHeight,
    this.bandHeight,
    this.rowFill = TokenColor.none,
    this.headerFill = TokenColor.none,
    this.footerFill = TokenColor.none,
    this.bandFill = TokenColor.none,
    this.selected = RowLook.none,
    this.focused = RowLook.none,
    this.cellPadding,
    this.cellAlign = AlignChoice.none,
    this.headerPadding,
    this.headerAlign = AlignChoice.none,
    this.pinShadow = true,
    this.scrollbarThickness = 8,
    this.scrollbarThumbs = true,
    this.resizeEnabled = true,
    this.resizeBehavior = MzResizeBehavior.normal,
    this.resizeVicinity = MzResizeVicinity.header,
    this.resizeHandleWidth = 12,
    this.resizeIndicator = false,
    this.surface = TokenColor.none,
    this.shape = ShapeChoice.none,
    this.elevation = 0,
    this.sortIconColor = TokenColor.none,
    this.sortIconSize,
    this.toggleIconColor = TokenColor.none,
    this.toggleIconSize,
  });

  final BorderChoice border;
  final double? rowHeight;
  final double? headerHeight;
  final double? footerHeight;
  final double? bandHeight;
  final TokenColor rowFill;
  final TokenColor headerFill;
  final TokenColor footerFill;
  final TokenColor bandFill;
  final RowLook selected;
  final RowLook focused;
  final double? cellPadding;
  final AlignChoice cellAlign;
  final double? headerPadding;
  final AlignChoice headerAlign;
  final bool pinShadow;
  final double scrollbarThickness;
  final bool scrollbarThumbs;
  final bool resizeEnabled;
  final MzResizeBehavior resizeBehavior;
  final MzResizeVicinity resizeVicinity;
  final double resizeHandleWidth;
  final bool resizeIndicator;
  final TokenColor surface;
  final ShapeChoice shape;
  final double elevation;
  final TokenColor sortIconColor;
  final double? sortIconSize;
  final TokenColor toggleIconColor;
  final double? toggleIconSize;

  /// Whether this is the untouched default (an empty app-root theme).
  bool get isDefault => this == const TableThemeSpec();

  /// The [MzTableThemeData] this spec describes, coloured from [colors].
  MzTableThemeData build(MzTableColors colors) {
    final line = BorderSide(color: colors.outline);
    MzTableRowThemeData? row(double? height, TokenColor fill) {
      final color = fill.of(colors);
      if (height == null && color == null) return null;
      return MzTableRowThemeData(
        height: height,
        decoration: color == null ? null : MzRowDecoration(color: color),
      );
    }

    MzCellStyle? cell(double? padding, AlignChoice align) =>
        padding == null && align == AlignChoice.none
        ? null
        : MzCellStyle.from(
            padding: padding == null
                ? null
                : EdgeInsets.symmetric(horizontal: padding),
            alignment: align.alignment,
          );

    return MzTableThemeData(
      border: switch (border) {
        BorderChoice.none => null,
        BorderChoice.all => MzTableBorder.all(line),
        BorderChoice.horizontal => MzTableBorder.horizontal(line),
        BorderChoice.horizontalSkipFirst => MzTableBorder.horizontal(
          line,
          skipFirst: true,
        ),
        BorderChoice.vertical => MzTableBorder.vertical(line),
      },
      dataRowHeight: rowHeight,
      headerTheme: row(headerHeight, headerFill),
      footerTheme: row(footerHeight, footerFill),
      bandTheme: row(bandHeight, bandFill),
      // The rows' fill is their decoration with no state.
      rowDecoration: WidgetStateProperty.fromMap({
        WidgetState.selected: selected.decoration(colors),
        WidgetState.focused: focused.decoration(colors),
        if (rowFill.of(colors) case final color?)
          WidgetState.any: MzRowDecoration(color: color),
      }),
      cellStyle: cell(cellPadding, cellAlign),
      scrollbars: scrollbarThickness == 8 && scrollbarThumbs
          ? null
          : MzTableScrollbars(
              thickness: scrollbarThickness,
              thumbVisibility: scrollbarThumbs,
            ),
      color: surface.of(colors),
      shape: switch (shape) {
        ShapeChoice.none => null,
        ShapeChoice.rounded => RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: line,
        ),
        ShapeChoice.stadium => RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      },
      elevation: elevation == 0 ? null : elevation,
      headerCellTheme: MzTableHeaderCellThemeData(
        style: cell(headerPadding, headerAlign),
        sortIconColor: sortIconColor.of(colors),
        sortIconSize: sortIconSize,
      ),
      pinTheme: MzTablePinThemeData(
        shadow: pinShadow ? null : MzPinShadow.none,
      ),
      toggleTheme: MzTableToggleThemeData(
        iconColor: toggleIconColor.of(colors),
        iconSize: toggleIconSize,
      ),
    );
  }

  bool get _resizeDefault =>
      resizeEnabled &&
      resizeBehavior == MzResizeBehavior.normal &&
      resizeVicinity == MzResizeVicinity.header &&
      resizeHandleWidth == 12 &&
      !resizeIndicator;

  /// Dart code building [build]'s theme (tokens = `MzTableTokens.of(context)`).
  String dart() {
    final lines = <String>[];
    void add(String name, String? value) {
      if (value != null) lines.add('  $name: $value,');
    }

    final header = <String>[];
    void addHeader(String name, String? value) {
      if (value != null) header.add('$name: $value');
    }

    String? number(double? v) => v?.toStringAsFixed(0);
    String? row(double? height, TokenColor fill) {
      if (height == null && fill == TokenColor.none) return null;
      final parts = [
        if (height != null) 'height: ${number(height)}',
        if (fill != TokenColor.none)
          'decoration: MzRowDecoration(color: ${fill.dart})',
      ];
      return 'MzTableRowThemeData(${parts.join(', ')})';
    }

    String? cell(double? padding, AlignChoice align) {
      if (padding == null && align == AlignChoice.none) return null;
      final parts = [
        if (padding != null)
          'padding: EdgeInsets.symmetric(horizontal: ${number(padding)})',
        if (align.dart case final a?) 'alignment: $a',
      ];
      return 'MzCellStyle.from(${parts.join(', ')})';
    }

    const line = 'BorderSide(color: tokens.colors.outline)';
    add('border', switch (border) {
      BorderChoice.none => null,
      BorderChoice.all => 'MzTableBorder.all($line)',
      BorderChoice.horizontal => 'MzTableBorder.horizontal($line)',
      BorderChoice.horizontalSkipFirst =>
        'MzTableBorder.horizontal($line, skipFirst: true)',
      BorderChoice.vertical => 'MzTableBorder.vertical($line)',
    });
    add('dataRowHeight', number(rowHeight));
    add('headerTheme', row(headerHeight, headerFill));
    add('footerTheme', row(footerHeight, footerFill));
    add('bandTheme', row(bandHeight, bandFill));
    final states = [
      if (selected.dart case final d?) 'WidgetState.selected: $d',
      if (focused.dart case final d?) 'WidgetState.focused: $d',
      if (rowFill != TokenColor.none)
        'WidgetState.any: MzRowDecoration(color: ${rowFill.dart})',
    ];
    add(
      'rowDecoration',
      states.isEmpty
          ? null
          : 'WidgetStateProperty.fromMap({${states.join(', ')}})',
    );
    add('cellStyle', cell(cellPadding, cellAlign));
    addHeader('style', cell(headerPadding, headerAlign));
    if (!pinShadow) {
      add('pinTheme', 'MzTablePinThemeData(shadow: MzPinShadow.none)');
    }
    if (scrollbarThickness != 8 || !scrollbarThumbs) {
      add(
        'scrollbars',
        'MzTableScrollbars(thickness: ${number(scrollbarThickness)}, '
            'thumbVisibility: $scrollbarThumbs)',
      );
    }
    if (surface != TokenColor.none) add('color', surface.dart);
    add('shape', switch (shape) {
      ShapeChoice.none => null,
      ShapeChoice.rounded =>
        'RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), '
            'side: $line)',
      ShapeChoice.stadium =>
        'RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))',
    });
    if (elevation != 0) add('elevation', number(elevation));
    if (sortIconColor != TokenColor.none) {
      addHeader('sortIconColor', sortIconColor.dart);
    }
    addHeader('sortIconSize', number(sortIconSize));
    if (header.isNotEmpty) {
      add(
        'headerCellTheme',
        'MzTableHeaderCellThemeData(${header.join(', ')})',
      );
    }
    final toggle = [
      if (toggleIconColor != TokenColor.none)
        'iconColor: ${toggleIconColor.dart}',
      if (number(toggleIconSize) case final size?) 'iconSize: $size',
    ];
    if (toggle.isNotEmpty) {
      add('toggleTheme', 'MzTableToggleThemeData(${toggle.join(', ')})');
    }
    final theme = lines.isEmpty
        ? 'const MzTableThemeData()'
        : 'MzTableThemeData(\n${lines.join('\n')}\n)';
    if (_resizeDefault) return theme;
    // Resizing is each table's (MzTable.columnResizing), not the theme's.
    final indicator = resizeIndicator
        ? ', indicator: BorderSide(color: tokens.colors.primary, width: 2)'
        : '';
    final handle =
        '  theme: MzColumnResizeThemeData(handleWidth: '
        '${number(resizeHandleWidth)}$indicator),';
    final resize = [
      '  onResize: onResize,',
      if (resizeBehavior != MzResizeBehavior.normal)
        '  behavior: MzResizeBehavior.${resizeBehavior.name},',
      if (resizeVicinity != MzResizeVicinity.header)
        '  vicinity: MzResizeVicinity.${resizeVicinity.name},',
      if (!resizeEnabled) '  canResize: (_) => false,',
      if (resizeHandleWidth != 12 || resizeIndicator) handle,
    ];
    return '$theme\n\n// MzTable.columnResizing:\n'
        'MzColumnResizing(\n${resize.join('\n')}\n)';
  }

  /// The column resizing of every table of the gallery
  /// (`GallerySettings.columnResizing`), reporting to [onResize]; resizing
  /// is each table's setting, not the theme's. Null for the defaults.
  MzColumnResizing? resizing(
    ValueChanged<MzColumnResizeEvent> onResize,
    MzTableColors colors,
  ) => _resizeDefault
      ? null
      : MzColumnResizing(
          onResize: onResize,
          behavior: resizeBehavior,
          vicinity: resizeVicinity,
          canResize: resizeEnabled ? null : (_) => false,
          theme: MzColumnResizeThemeData(
            handleWidth: resizeHandleWidth,
            indicator: resizeIndicator
                ? BorderSide(color: colors.primary, width: 2)
                : null,
          ),
        );

  TableThemeSpec copyWith({
    BorderChoice? border,
    double? Function()? rowHeight,
    double? Function()? headerHeight,
    double? Function()? footerHeight,
    double? Function()? bandHeight,
    TokenColor? rowFill,
    TokenColor? headerFill,
    TokenColor? footerFill,
    TokenColor? bandFill,
    RowLook? selected,
    RowLook? focused,
    double? Function()? cellPadding,
    AlignChoice? cellAlign,
    double? Function()? headerPadding,
    AlignChoice? headerAlign,
    bool? pinShadow,
    double? scrollbarThickness,
    bool? scrollbarThumbs,
    bool? resizeEnabled,
    MzResizeBehavior? resizeBehavior,
    MzResizeVicinity? resizeVicinity,
    double? resizeHandleWidth,
    bool? resizeIndicator,
    TokenColor? surface,
    ShapeChoice? shape,
    double? elevation,
    TokenColor? sortIconColor,
    double? Function()? sortIconSize,
    TokenColor? toggleIconColor,
    double? Function()? toggleIconSize,
  }) => TableThemeSpec(
    border: border ?? this.border,
    rowHeight: rowHeight == null ? this.rowHeight : rowHeight(),
    headerHeight: headerHeight == null ? this.headerHeight : headerHeight(),
    footerHeight: footerHeight == null ? this.footerHeight : footerHeight(),
    bandHeight: bandHeight == null ? this.bandHeight : bandHeight(),
    rowFill: rowFill ?? this.rowFill,
    headerFill: headerFill ?? this.headerFill,
    footerFill: footerFill ?? this.footerFill,
    bandFill: bandFill ?? this.bandFill,
    selected: selected ?? this.selected,
    focused: focused ?? this.focused,
    cellPadding: cellPadding == null ? this.cellPadding : cellPadding(),
    cellAlign: cellAlign ?? this.cellAlign,
    headerPadding: headerPadding == null ? this.headerPadding : headerPadding(),
    headerAlign: headerAlign ?? this.headerAlign,
    pinShadow: pinShadow ?? this.pinShadow,
    scrollbarThickness: scrollbarThickness ?? this.scrollbarThickness,
    scrollbarThumbs: scrollbarThumbs ?? this.scrollbarThumbs,
    resizeEnabled: resizeEnabled ?? this.resizeEnabled,
    resizeBehavior: resizeBehavior ?? this.resizeBehavior,
    resizeVicinity: resizeVicinity ?? this.resizeVicinity,
    resizeHandleWidth: resizeHandleWidth ?? this.resizeHandleWidth,
    resizeIndicator: resizeIndicator ?? this.resizeIndicator,
    surface: surface ?? this.surface,
    shape: shape ?? this.shape,
    elevation: elevation ?? this.elevation,
    sortIconColor: sortIconColor ?? this.sortIconColor,
    sortIconSize: sortIconSize == null ? this.sortIconSize : sortIconSize(),
    toggleIconColor: toggleIconColor ?? this.toggleIconColor,
    toggleIconSize: toggleIconSize == null
        ? this.toggleIconSize
        : toggleIconSize(),
  );

  @override
  bool operator ==(Object other) =>
      other is TableThemeSpec && listEquals(other._props, _props);

  @override
  int get hashCode => Object.hashAll(_props);

  List<Object?> get _props => [
    border,
    rowHeight,
    headerHeight,
    footerHeight,
    bandHeight,
    rowFill,
    headerFill,
    footerFill,
    bandFill,
    selected,
    focused,
    cellPadding,
    cellAlign,
    headerPadding,
    headerAlign,
    pinShadow,
    scrollbarThickness,
    scrollbarThumbs,
    resizeEnabled,
    resizeBehavior,
    resizeVicinity,
    resizeHandleWidth,
    resizeIndicator,
    surface,
    shape,
    elevation,
    sortIconColor,
    sortIconSize,
    toggleIconColor,
    toggleIconSize,
  ];
}
