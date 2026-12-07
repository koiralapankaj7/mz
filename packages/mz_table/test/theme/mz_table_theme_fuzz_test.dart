// Seeded random themes: each theme class's lerp, ==, hashCode, copyWith,
// merge and debugFillProperties cover every field and keep the fields
// apart (changing one field changes nothing else). The field lists below
// name every field of each class: a new field goes into its list.
// The suite runs 500 seeds (2000 passed); tool/fuzz/run.py runs more
// (fuzz_seeds.dart).
//
// Ported from legacy/theme/mz_table_theme_fuzz_test.dart on the 2.0 theme
// types, its field lists rewritten to the fields that exist:
// - MzTableThemeData.resize is the resize setting's own look
//   (MzColumnResizing.theme); MzTableThemeData.slots is the MzTableSlots
//   inherited widget (D11), checked here as a widget: updateShouldNotify
//   and wrap read every slot, merge keeps the outer ones it leaves unset;
//   MzTableThemeData.dragTheme (MzColumnDragThemeData) has no 2.0 type: a
//   column move has no drop line (the columns move under the drag), the
//   lifted header's shadow is
//   MzTableHeaderCellThemeData.reorderShadowColor (st12 ruling; the
//   tokens' shadow when null) and the resize handle's look is
//   MzColumnResizeThemeData.hoverIndicator and indicator.
// - MzColumnResizeThemeData.enabled: resizing is on when the table has an
//   MzColumnResizing; touchHandleWidth is new.
// - MzCellEditorStyle.showDatePicker, showChoicePicker and
//   checkboxBuilder are slots now (MzTableSlots.showDatePicker,
//   choicePickerBuilder, checkboxBuilder).
// - The slots' own names follow 2.0's: showColumnMenu is
//   columnMenuBuilder, showColumnChooser columnChooserBuilder,
//   filterInputBuilder filterBoxBuilder, scrollbarLook scrollbarBuilder;
//   headerTooltipBuilder, contextMenuBuilder and textFieldBuilder have no
//   slot (the header tip is the cell tip's bubble, tooltipBuilder; the
//   context menu is the table's contextMenuBuilder; text editors are drawn
//   by editorBoxBuilder). MzSwipeActionsStrip is gone (the plain strip is
//   the table's own when swipeActionsBuilder is null).
//
// ignore_for_file: prefer_const_constructors, unnecessary_lambdas

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';

import '../support/fuzz_seeds.dart';
import '../support/theme_fuzz.dart';

const _cursors = <MouseCursor>[
  SystemMouseCursors.click,
  SystemMouseCursors.basic,
  SystemMouseCursors.grab,
];

const _color = fuzzColor;
const _double = fuzzDouble;

double _unit(Random r) => (r.nextInt(9) - 4) / 4;

const _textStyle = fuzzTextStyle;

BorderSide _side(Random r) => BorderSide(color: _color(r), width: _double(r));

BoxBorder _border(Random r) => Border.all(color: _color(r), width: _double(r));

void _pinPainter(
  Canvas canvas,
  Rect rect,
  MzPinShadowSide side,
  double intensity, {
  required bool fadeRight,
}) {}

Widget _scrollbarBuilder(BuildContext context, MzScrollbarDetails details) =>
    details.child;

const _scopes = <MzRowDecorationScope>[
  MzRowDecorationScope.full(),
  MzRowDecorationScope.bodyOnly(),
];

Map<Symbol, Object?> _argsMzTableThemeData(Random r, {bool full = false}) => {
  #color: full || r.nextInt(3) != 0 ? _color(r) : null,
  #shape: full || r.nextInt(3) != 0
      ? RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_double(r)),
          side: _side(r),
        )
      : null,
  #elevation: full || r.nextInt(3) != 0 ? _double(r) : null,
  #shadowColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #dataRowHeight: full || r.nextInt(3) != 0 ? _double(r) : null,
  #headerTheme: full || r.nextInt(3) != 0
      ? _genMzTableRowTheme(r, full: full)
      : null,
  #footerTheme: full || r.nextInt(3) != 0
      ? _genMzTableRowTheme(r, full: full)
      : null,
  #bandTheme: full || r.nextInt(3) != 0
      ? _genMzTableRowTheme(r, full: full)
      : null,
  #groupTheme: full || r.nextInt(3) != 0
      ? _genMzTableRowTheme(r, full: full)
      : null,
  #filterRowTheme: full || r.nextInt(3) != 0
      ? _genMzTableRowTheme(r, full: full)
      : null,
  #groupPanelTheme: full || r.nextInt(3) != 0
      ? _genMzTableRowTheme(r, full: full)
      : null,
  #rowDecoration: full || r.nextInt(3) != 0
      ? WidgetStateProperty<MzRowDecoration?>.fromMap({
          WidgetState.values[r.nextInt(WidgetState.values.length)]:
              _genMzRowDecoration(r, full: full),
        })
      : null,
  #stripeDecoration: full || r.nextInt(3) != 0
      ? _genMzRowDecoration(r, full: full)
      : null,
  #rowTextStyle: full || r.nextInt(3) != 0
      ? WidgetStateProperty<TextStyle?>.fromMap({
          WidgetState.values[r.nextInt(WidgetState.values.length)]: _textStyle(
            r,
          ),
        })
      : null,
  #swipeActionTheme: full || r.nextInt(3) != 0
      ? _genMzSwipeActionTheme(r, full: full)
      : null,
  #cellStyle: full || r.nextInt(3) != 0 ? _genMzCellStyle(r, full: full) : null,
  #selectionCheckbox: full || r.nextInt(3) != 0
      ? _genMzCheckboxStyle(r, full: full)
      : null,
  #border: full || r.nextInt(3) != 0 ? _genMzTableBorder(r, full: full) : null,
  #scrollbars: full || r.nextInt(3) != 0
      ? _genMzTableScrollbars(r, full: full)
      : null,
  #editorTheme: full || r.nextInt(3) != 0
      ? _genMzCellEditorTheme(r, full: full)
      : null,
  #cellTheme: _genMzTableCellTheme(r, full: full),
  #headerCellTheme: _genMzTableHeaderCellTheme(r, full: full),
  #toggleTheme: _genMzTableToggleTheme(r, full: full),
  #pinTheme: _genMzTablePinTheme(r, full: full),
};

MzTableThemeData _genMzTableThemeData(Random r, {bool full = false}) =>
    Function.apply(
      MzTableThemeData.new,
      const [],
      _argsMzTableThemeData(r, full: full),
    ) as MzTableThemeData;

final _fieldsMzTableThemeData = <(Symbol, Object? Function(MzTableThemeData))>[
  (#color, (o) => o.color),
  (#shape, (o) => o.shape),
  (#elevation, (o) => o.elevation),
  (#shadowColor, (o) => o.shadowColor),
  (#dataRowHeight, (o) => o.dataRowHeight),
  (#headerTheme, (o) => o.headerTheme),
  (#footerTheme, (o) => o.footerTheme),
  (#bandTheme, (o) => o.bandTheme),
  (#groupTheme, (o) => o.groupTheme),
  (#filterRowTheme, (o) => o.filterRowTheme),
  (#groupPanelTheme, (o) => o.groupPanelTheme),
  (#rowDecoration, (o) => o.rowDecoration),
  (#stripeDecoration, (o) => o.stripeDecoration),
  (#rowTextStyle, (o) => o.rowTextStyle),
  (#swipeActionTheme, (o) => o.swipeActionTheme),
  (#cellStyle, (o) => o.cellStyle),
  (#selectionCheckbox, (o) => o.selectionCheckbox),
  (#border, (o) => o.border),
  (#scrollbars, (o) => o.scrollbars),
  (#editorTheme, (o) => o.editorTheme),
  (#cellTheme, (o) => o.cellTheme),
  (#headerCellTheme, (o) => o.headerCellTheme),
  (#toggleTheme, (o) => o.toggleTheme),
  (#pinTheme, (o) => o.pinTheme),
];

Map<Symbol, Object?> _argsMzTableRowTheme(Random r, {bool full = false}) => {
  #height: full || r.nextInt(3) != 0 ? _double(r) : null,
  #decoration: full || r.nextInt(3) != 0
      ? _genMzRowDecoration(r, full: full)
      : null,
  #textStyle: full || r.nextInt(3) != 0 ? _textStyle(r) : null,
  #cellStyle: full || r.nextInt(3) != 0 ? _genMzCellStyle(r, full: full) : null,
};

MzTableRowThemeData _genMzTableRowTheme(Random r, {bool full = false}) =>
    Function.apply(
      MzTableRowThemeData.new,
      const [],
      _argsMzTableRowTheme(r, full: full),
    ) as MzTableRowThemeData;

final _fieldsMzTableRowTheme =
    <(Symbol, Object? Function(MzTableRowThemeData))>[
      (#height, (o) => o.height),
      (#decoration, (o) => o.decoration),
      (#textStyle, (o) => o.textStyle),
      (#cellStyle, (o) => o.cellStyle),
    ];

Map<Symbol, Object?> _argsMzTableBorder(Random r, {bool full = false}) => {
  #column: full || r.nextInt(3) != 0 ? _side(r) : null,
  #row: full || r.nextInt(3) != 0 ? _side(r) : null,
  #header: full || r.nextInt(3) != 0 ? _side(r) : null,
  #footer: full || r.nextInt(3) != 0 ? _side(r) : null,
  #pinned: full || r.nextInt(3) != 0 ? _side(r) : null,
  #skipFirst: r.nextBool(),
  #rowTop: full || r.nextInt(3) != 0 ? _side(r) : null,
  #headerTop: full || r.nextInt(3) != 0 ? _side(r) : null,
  #footerBottom: full || r.nextInt(3) != 0 ? _side(r) : null,
  #group: full || r.nextInt(3) != 0 ? _side(r) : null,
  #groupTop: full || r.nextInt(3) != 0 ? _side(r) : null,
  #outerColumns: r.nextBool(),
  #columnAtRegionEnds: r.nextBool(),
  #columnBeforeGap: r.nextBool(),
};

MzTableBorder _genMzTableBorder(Random r, {bool full = false}) =>
    Function.apply(
      MzTableBorder.new,
      const [],
      _argsMzTableBorder(r, full: full),
    ) as MzTableBorder;

final _fieldsMzTableBorder = <(Symbol, Object? Function(MzTableBorder))>[
  (#column, (o) => o.column),
  (#row, (o) => o.row),
  (#header, (o) => o.header),
  (#footer, (o) => o.footer),
  (#pinned, (o) => o.pinned),
  (#skipFirst, (o) => o.skipFirst),
  (#rowTop, (o) => o.rowTop),
  (#headerTop, (o) => o.headerTop),
  (#footerBottom, (o) => o.footerBottom),
  (#group, (o) => o.group),
  (#groupTop, (o) => o.groupTop),
  (#outerColumns, (o) => o.outerColumns),
  (#columnAtRegionEnds, (o) => o.columnAtRegionEnds),
  (#columnBeforeGap, (o) => o.columnBeforeGap),
];

Map<Symbol, Object?> _argsMzCheckboxStyle(Random r, {bool full = false}) => {
  #size: _double(r),
  #radius: _double(r),
  #borderWidth: _double(r),
  #activeColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #checkColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #borderColor: full || r.nextInt(3) != 0 ? _color(r) : null,
};

MzCheckboxStyle _genMzCheckboxStyle(Random r, {bool full = false}) =>
    Function.apply(
      MzCheckboxStyle.new,
      const [],
      _argsMzCheckboxStyle(r, full: full),
    ) as MzCheckboxStyle;

final _fieldsMzCheckboxStyle = <(Symbol, Object? Function(MzCheckboxStyle))>[
  (#size, (o) => o.size),
  (#radius, (o) => o.radius),
  (#borderWidth, (o) => o.borderWidth),
  (#activeColor, (o) => o.activeColor),
  (#checkColor, (o) => o.checkColor),
  (#borderColor, (o) => o.borderColor),
];

Map<Symbol, Object?> _argsMzPinShadow(Random r, {bool full = false}) => {
  #color: _color(r),
  #width: _double(r),
  #appearDistance: _double(r),
  #visibility: MzPinShadowVisibility
      .values[r.nextInt(MzPinShadowVisibility.values.length)],
  #leading: r.nextBool(),
  #trailing: r.nextBool(),
  #scrollArea: r.nextBool(),
  #painter: full || r.nextInt(3) != 0 ? _pinPainter : null,
};

MzPinShadow _genMzPinShadow(Random r, {bool full = false}) =>
    Function.apply(MzPinShadow.new, const [], _argsMzPinShadow(r, full: full))
        as MzPinShadow;

final _fieldsMzPinShadow = <(Symbol, Object? Function(MzPinShadow))>[
  (#color, (o) => o.color),
  (#width, (o) => o.width),
  (#appearDistance, (o) => o.appearDistance),
  (#visibility, (o) => o.visibility),
  (#leading, (o) => o.leading),
  (#trailing, (o) => o.trailing),
  (#scrollArea, (o) => o.scrollArea),
  (#painter, (o) => o.painter),
];

Map<Symbol, Object?> _argsMzRowDecoration(Random r, {bool full = false}) => {
  #color: full || r.nextInt(3) != 0 ? _color(r) : null,
  #gradient: full || r.nextInt(3) != 0
      ? LinearGradient(colors: [_color(r), _color(r)])
      : null,
  #border: full || r.nextInt(3) != 0 ? _border(r) : null,
  #borderRadius: full || r.nextInt(3) != 0
      ? BorderRadius.circular(_double(r))
      : null,
  #scope: _scopes[r.nextInt(_scopes.length)],
  #blendMode: full || r.nextInt(3) != 0
      ? BlendMode.values[r.nextInt(BlendMode.values.length)]
      : null,
};

MzRowDecoration _genMzRowDecoration(Random r, {bool full = false}) =>
    Function.apply(
      MzRowDecoration.new,
      const [],
      _argsMzRowDecoration(r, full: full),
    ) as MzRowDecoration;

final _fieldsMzRowDecoration = <(Symbol, Object? Function(MzRowDecoration))>[
  (#color, (o) => o.color),
  (#gradient, (o) => o.gradient),
  (#border, (o) => o.border),
  (#borderRadius, (o) => o.borderRadius),
  (#scope, (o) => o.scope),
  (#blendMode, (o) => o.blendMode),
];

Map<Symbol, Object?> _argsMzCellStyle(Random r, {bool full = false}) => {
  #background: full || r.nextInt(3) != 0
      ? WidgetStatePropertyAll<Color?>(_color(r))
      : null,
  #gradient: full || r.nextInt(3) != 0
      ? LinearGradient(colors: [_color(r), _color(r)])
      : null,
  #border: full || r.nextInt(3) != 0
      ? WidgetStatePropertyAll<BoxBorder?>(_border(r))
      : null,
  #borderRadius: full || r.nextInt(3) != 0
      ? BorderRadius.circular(_double(r))
      : null,
  #textStyle: full || r.nextInt(3) != 0
      ? WidgetStatePropertyAll<TextStyle?>(_textStyle(r))
      : null,
  #cursor: full || r.nextInt(3) != 0
      ? WidgetStatePropertyAll<MouseCursor?>(
          _cursors[r.nextInt(_cursors.length)],
        )
      : null,
  #padding: full || r.nextInt(3) != 0
      ? EdgeInsets.fromLTRB(_double(r), _double(r), _double(r), _double(r))
      : null,
  #alignment: full || r.nextInt(3) != 0 ? Alignment(_unit(r), _unit(r)) : null,
};

MzCellStyle _genMzCellStyle(Random r, {bool full = false}) =>
    Function.apply(MzCellStyle.new, const [], _argsMzCellStyle(r, full: full))
        as MzCellStyle;

final _fieldsMzCellStyle = <(Symbol, Object? Function(MzCellStyle))>[
  (#background, (o) => o.background),
  (#gradient, (o) => o.gradient),
  (#border, (o) => o.border),
  (#borderRadius, (o) => o.borderRadius),
  (#textStyle, (o) => o.textStyle),
  (#cursor, (o) => o.cursor),
  (#padding, (o) => o.padding),
  (#alignment, (o) => o.alignment),
];

Map<Symbol, Object?> _argsMzSwipeActionTheme(Random r, {bool full = false}) => {
  #color: full || r.nextInt(3) != 0 ? _color(r) : null,
  #foregroundColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #destructiveColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #actionWidth: full || r.nextInt(3) != 0 ? _double(r) : null,
  #textStyle: full || r.nextInt(3) != 0 ? _textStyle(r) : null,
};

MzSwipeActionThemeData _genMzSwipeActionTheme(Random r, {bool full = false}) =>
    Function.apply(
      MzSwipeActionThemeData.new,
      const [],
      _argsMzSwipeActionTheme(r, full: full),
    ) as MzSwipeActionThemeData;

final _fieldsMzSwipeActionTheme =
    <(Symbol, Object? Function(MzSwipeActionThemeData))>[
      (#color, (o) => o.color),
      (#foregroundColor, (o) => o.foregroundColor),
      (#destructiveColor, (o) => o.destructiveColor),
      (#actionWidth, (o) => o.actionWidth),
      (#textStyle, (o) => o.textStyle),
    ];

Map<Symbol, Object?> _argsMzHeaderLabelStyle(Random r, {bool full = false}) => {
  #sorted: full || r.nextInt(3) != 0 ? _textStyle(r) : null,
  #filtered: full || r.nextInt(3) != 0 ? _textStyle(r) : null,
  #hovered: full || r.nextInt(3) != 0 ? _textStyle(r) : null,
  #focused: full || r.nextInt(3) != 0 ? _textStyle(r) : null,
};

MzHeaderLabelStyle _genMzHeaderLabelStyle(Random r, {bool full = false}) =>
    Function.apply(
      MzHeaderLabelStyle.new,
      const [],
      _argsMzHeaderLabelStyle(r, full: full),
    ) as MzHeaderLabelStyle;

final _fieldsMzHeaderLabelStyle =
    <(Symbol, Object? Function(MzHeaderLabelStyle))>[
      (#sorted, (o) => o.sorted),
      (#filtered, (o) => o.filtered),
      (#hovered, (o) => o.hovered),
      (#focused, (o) => o.focused),
    ];

Map<Symbol, Object?> _argsMzTableToggleTheme(Random r, {bool full = false}) => {
  #indent: full || r.nextInt(3) != 0 ? _double(r) : null,
  #labelPadding: full || r.nextInt(3) != 0
      ? EdgeInsets.fromLTRB(_double(r), _double(r), _double(r), _double(r))
      : null,
  #iconColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #iconSize: full || r.nextInt(3) != 0 ? _double(r) : null,
  #guides: full || r.nextInt(3) != 0
      ? MzTreeGuides(
          style: MzTreeGuideStyle
              .values[r.nextInt(MzTreeGuideStyle.values.length)],
          color: _color(r),
          strokeWidth: _double(r),
          cornerRadius: _double(r),
        )
      : null,
  #guideColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #guideHoverColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #guideActiveColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #guideStrokeWidth: full || r.nextInt(3) != 0 ? _double(r) : null,
  #guideHighlight: full || r.nextInt(3) != 0
      ? MzTreeGuideHighlight(
          direction: MzTreeGlowDirection
              .values[r.nextInt(MzTreeGlowDirection.values.length)],
          effect: MzTreeGlowEffect
              .values[r.nextInt(MzTreeGlowEffect.values.length)],
          glowColor: _color(r),
          strokeWidth: _double(r),
        )
      : null,
};

MzTableToggleThemeData _genMzTableToggleTheme(Random r, {bool full = false}) =>
    Function.apply(
      MzTableToggleThemeData.new,
      const [],
      _argsMzTableToggleTheme(r, full: full),
    ) as MzTableToggleThemeData;

final _fieldsMzTableToggleTheme =
    <(Symbol, Object? Function(MzTableToggleThemeData))>[
      (#indent, (o) => o.indent),
      (#labelPadding, (o) => o.labelPadding),
      (#iconColor, (o) => o.iconColor),
      (#iconSize, (o) => o.iconSize),
      (#guides, (o) => o.guides),
      (#guideColor, (o) => o.guideColor),
      (#guideHoverColor, (o) => o.guideHoverColor),
      (#guideActiveColor, (o) => o.guideActiveColor),
      (#guideStrokeWidth, (o) => o.guideStrokeWidth),
      (#guideHighlight, (o) => o.guideHighlight),
    ];

Map<Symbol, Object?> _argsMzTablePinTheme(Random r, {bool full = false}) => {
  #shadow: full || r.nextInt(3) != 0 ? _genMzPinShadow(r, full: full) : null,
  #fill: full || r.nextInt(3) != 0 ? _color(r) : null,
  #minimizedFill: full || r.nextInt(3) != 0 ? _color(r) : null,
};

MzTablePinThemeData _genMzTablePinTheme(Random r, {bool full = false}) =>
    Function.apply(
      MzTablePinThemeData.new,
      const [],
      _argsMzTablePinTheme(r, full: full),
    ) as MzTablePinThemeData;

final _fieldsMzTablePinTheme =
    <(Symbol, Object? Function(MzTablePinThemeData))>[
      (#shadow, (o) => o.shadow),
      (#fill, (o) => o.fill),
      (#minimizedFill, (o) => o.minimizedFill),
    ];

Map<Symbol, Object?> _argsMzTableCellTheme(Random r, {bool full = false}) => {
  #color: full || r.nextInt(3) != 0
      ? WidgetStateProperty<Color?>.fromMap({
          MzTableState.values[r.nextInt(MzTableState.values.length)]: _color(r),
        })
      : null,
  #focusedBorder: full || r.nextInt(3) != 0 ? _side(r) : null,
  #rangeBorder: full || r.nextInt(3) != 0 ? _side(r) : null,
  #noteMarkerColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #errorColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #errorTextStyle: full || r.nextInt(3) != 0 ? _textStyle(r) : null,
  #warningColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #infoColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #fillHandleColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #placeholderColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #flashColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #flashDuration: full || r.nextInt(3) != 0
      ? Duration(milliseconds: r.nextInt(1000))
      : null,
  #rowSpanColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #highlightedColumnDecoration: full || r.nextInt(3) != 0
      ? _genMzRowDecoration(r, full: full)
      : null,
};

MzTableCellThemeData _genMzTableCellTheme(Random r, {bool full = false}) =>
    Function.apply(
      MzTableCellThemeData.new,
      const [],
      _argsMzTableCellTheme(r, full: full),
    ) as MzTableCellThemeData;

final _fieldsMzTableCellTheme =
    <(Symbol, Object? Function(MzTableCellThemeData))>[
      (#color, (o) => o.color),
      (#focusedBorder, (o) => o.focusedBorder),
      (#rangeBorder, (o) => o.rangeBorder),
      (#noteMarkerColor, (o) => o.noteMarkerColor),
      (#errorColor, (o) => o.errorColor),
      (#errorTextStyle, (o) => o.errorTextStyle),
      (#warningColor, (o) => o.warningColor),
      (#infoColor, (o) => o.infoColor),
      (#fillHandleColor, (o) => o.fillHandleColor),
      (#placeholderColor, (o) => o.placeholderColor),
      (#flashColor, (o) => o.flashColor),
      (#flashDuration, (o) => o.flashDuration),
      (#rowSpanColor, (o) => o.rowSpanColor),
      (#highlightedColumnDecoration, (o) => o.highlightedColumnDecoration),
    ];

Map<Symbol, Object?> _argsMzTableHeaderCellTheme(
  Random r, {
  bool full = false,
}) => {
  #style: full || r.nextInt(3) != 0 ? _genMzCellStyle(r, full: full) : null,
  #labelStyle: full || r.nextInt(3) != 0
      ? _genMzHeaderLabelStyle(r, full: full)
      : null,
  #labelPadding: full || r.nextInt(3) != 0
      ? EdgeInsets.fromLTRB(_double(r), _double(r), _double(r), _double(r))
      : null,
  #focusColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #alignsWithCells: full || r.nextInt(3) != 0 ? r.nextBool() : null,
  #bandLayout: full || r.nextInt(3) != 0
      ? MzBandLayout.values[r.nextInt(MzBandLayout.values.length)]
      : null,
  #sortIconColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #sortIconSize: full || r.nextInt(3) != 0 ? _double(r) : null,
  #sortIconPosition: full || r.nextInt(3) != 0
      ? MzSortIconPosition.values[r.nextInt(MzSortIconPosition.values.length)]
      : null,
  #filterIconSize: full || r.nextInt(3) != 0 ? _double(r) : null,
  #menuIconSize: full || r.nextInt(3) != 0 ? _double(r) : null,
  #reorderShadowColor: full || r.nextInt(3) != 0 ? _color(r) : null,
};

MzTableHeaderCellThemeData _genMzTableHeaderCellTheme(
  Random r, {
  bool full = false,
}) => Function.apply(
  MzTableHeaderCellThemeData.new,
  const [],
  _argsMzTableHeaderCellTheme(r, full: full),
) as MzTableHeaderCellThemeData;

final _fieldsMzTableHeaderCellTheme =
    <(Symbol, Object? Function(MzTableHeaderCellThemeData))>[
      (#style, (o) => o.style),
      (#labelStyle, (o) => o.labelStyle),
      (#labelPadding, (o) => o.labelPadding),
      (#focusColor, (o) => o.focusColor),
      (#alignsWithCells, (o) => o.alignsWithCells),
      (#bandLayout, (o) => o.bandLayout),
      (#sortIconColor, (o) => o.sortIconColor),
      (#sortIconSize, (o) => o.sortIconSize),
      (#sortIconPosition, (o) => o.sortIconPosition),
      (#filterIconSize, (o) => o.filterIconSize),
      (#menuIconSize, (o) => o.menuIconSize),
      (#reorderShadowColor, (o) => o.reorderShadowColor),
    ];

Map<Symbol, Object?> _argsMzTableResize(Random r, {bool full = false}) => {
  #behavior: MzResizeBehavior.values[r.nextInt(MzResizeBehavior.values.length)],
  #vicinity: MzResizeVicinity.values[r.nextInt(MzResizeVicinity.values.length)],
  #handleWidth: _double(r),
  #touchHandleWidth: _double(r),
  #indicator: full || r.nextInt(3) != 0 ? _side(r) : null,
  #hoverIndicator: full || r.nextInt(3) != 0 ? _side(r) : null,
};

MzColumnResizeThemeData _genMzTableResize(Random r, {bool full = false}) =>
    Function.apply(
      MzColumnResizeThemeData.new,
      const [],
      _argsMzTableResize(r, full: full),
    ) as MzColumnResizeThemeData;

final _fieldsMzTableResize =
    <(Symbol, Object? Function(MzColumnResizeThemeData))>[
      (#behavior, (o) => o.behavior),
      (#vicinity, (o) => o.vicinity),
      (#handleWidth, (o) => o.handleWidth),
      (#touchHandleWidth, (o) => o.touchHandleWidth),
      (#indicator, (o) => o.indicator),
      (#hoverIndicator, (o) => o.hoverIndicator),
    ];

Map<Symbol, Object?> _argsMzTableScrollbars(Random r, {bool full = false}) => {
  #thickness: full || r.nextInt(3) != 0 ? _double(r) : null,
  #thumbVisibility: full || r.nextInt(3) != 0 ? r.nextBool() : null,
  #trackVisibility: full || r.nextInt(3) != 0 ? r.nextBool() : null,
  #vertical: r.nextBool(),
  #horizontal: r.nextBool(),
  #horizontalPlacement: MzScrollbarPlacement
      .values[r.nextInt(MzScrollbarPlacement.values.length)],
  #verticalPlacement: MzScrollbarPlacement
      .values[r.nextInt(MzScrollbarPlacement.values.length)],
  #horizontalSpan:
      MzScrollbarSpan.values[r.nextInt(MzScrollbarSpan.values.length)],
  #verticalSpan:
      MzScrollbarSpan.values[r.nextInt(MzScrollbarSpan.values.length)],
  #horizontalBeforeFooter: r.nextBool(),
  #verticalClearsPinnedRows: r.nextBool(),
  #gutterExtent: full || r.nextInt(3) != 0 ? _double(r) : null,
  #gutterSpacing: _double(r),
  #gutterColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #gutterDecoration: full || r.nextInt(3) != 0
      ? BoxDecoration(
          color: _color(r),
          borderRadius: BorderRadius.circular(_double(r)),
        )
      : null,
  #gutterLines: r.nextBool(),
  #style: full || r.nextInt(3) != 0
      ? _genMzScrollbarStyle(r, full: full)
      : null,
  #builder: full || r.nextInt(3) != 0 ? _scrollbarBuilder : null,
};

Map<Symbol, Object?> _argsMzScrollbarStyle(Random r, {bool full = false}) => {
  #thumbVisibility: full || r.nextInt(3) != 0
      ? WidgetStatePropertyAll(r.nextBool())
      : null,
  #thickness: full || r.nextInt(3) != 0
      ? WidgetStatePropertyAll(_double(r))
      : null,
  #trackVisibility: full || r.nextInt(3) != 0
      ? WidgetStatePropertyAll(r.nextBool())
      : null,
  #radius: full || r.nextInt(3) != 0 ? Radius.circular(_double(r)) : null,
  #thumbColor: full || r.nextInt(3) != 0
      ? WidgetStatePropertyAll(_color(r))
      : null,
  #trackColor: full || r.nextInt(3) != 0
      ? WidgetStatePropertyAll(_color(r))
      : null,
  #trackBorderColor: full || r.nextInt(3) != 0
      ? WidgetStatePropertyAll(_color(r))
      : null,
  #crossAxisMargin: full || r.nextInt(3) != 0 ? _double(r) : null,
  #mainAxisMargin: full || r.nextInt(3) != 0 ? _double(r) : null,
  #minThumbLength: full || r.nextInt(3) != 0 ? _double(r) : null,
  #interactive: full || r.nextInt(3) != 0 ? r.nextBool() : null,
};

MzScrollbarStyle _genMzScrollbarStyle(Random r, {bool full = false}) =>
    Function.apply(
      MzScrollbarStyle.new,
      const [],
      _argsMzScrollbarStyle(r, full: full),
    ) as MzScrollbarStyle;

final _fieldsMzScrollbarStyle = <(Symbol, Object? Function(MzScrollbarStyle))>[
  (#thumbVisibility, (o) => o.thumbVisibility),
  (#thickness, (o) => o.thickness),
  (#trackVisibility, (o) => o.trackVisibility),
  (#radius, (o) => o.radius),
  (#thumbColor, (o) => o.thumbColor),
  (#trackColor, (o) => o.trackColor),
  (#trackBorderColor, (o) => o.trackBorderColor),
  (#crossAxisMargin, (o) => o.crossAxisMargin),
  (#mainAxisMargin, (o) => o.mainAxisMargin),
  (#minThumbLength, (o) => o.minThumbLength),
  (#interactive, (o) => o.interactive),
];

MzTableScrollbars _genMzTableScrollbars(Random r, {bool full = false}) =>
    Function.apply(
      MzTableScrollbars.new,
      const [],
      _argsMzTableScrollbars(r, full: full),
    ) as MzTableScrollbars;

final _fieldsMzTableScrollbars =
    <(Symbol, Object? Function(MzTableScrollbars))>[
      (#thickness, (o) => o.thickness),
      (#thumbVisibility, (o) => o.thumbVisibility),
      (#trackVisibility, (o) => o.trackVisibility),
      (#vertical, (o) => o.vertical),
      (#horizontal, (o) => o.horizontal),
      (#horizontalPlacement, (o) => o.horizontalPlacement),
      (#verticalPlacement, (o) => o.verticalPlacement),
      (#horizontalSpan, (o) => o.horizontalSpan),
      (#verticalSpan, (o) => o.verticalSpan),
      (#horizontalBeforeFooter, (o) => o.horizontalBeforeFooter),
      (#verticalClearsPinnedRows, (o) => o.verticalClearsPinnedRows),
      (#gutterExtent, (o) => o.gutterExtent),
      (#gutterSpacing, (o) => o.gutterSpacing),
      (#gutterColor, (o) => o.gutterColor),
      (#gutterDecoration, (o) => o.gutterDecoration),
      (#gutterLines, (o) => o.gutterLines),
      (#style, (o) => o.style),
      (#builder, (o) => o.builder),
    ];

Map<Symbol, Object?> _argsMzCellEditorTheme(Random r, {bool full = false}) => {
  #all: full || r.nextInt(3) != 0 ? _genMzCellEditorStyle(r, full: full) : null,
  #text: full || r.nextInt(3) != 0
      ? _genMzCellEditorStyle(r, full: full)
      : null,
  #number: full || r.nextInt(3) != 0
      ? _genMzCellEditorStyle(r, full: full)
      : null,
  #date: full || r.nextInt(3) != 0
      ? _genMzCellEditorStyle(r, full: full)
      : null,
  #choice: full || r.nextInt(3) != 0
      ? _genMzCellEditorStyle(r, full: full)
      : null,
  #checkbox: full || r.nextInt(3) != 0
      ? _genMzCellEditorStyle(r, full: full)
      : null,
};

MzCellEditorThemeData _genMzCellEditorTheme(Random r, {bool full = false}) =>
    Function.apply(
      MzCellEditorThemeData.new,
      const [],
      _argsMzCellEditorTheme(r, full: full),
    ) as MzCellEditorThemeData;

final _fieldsMzCellEditorTheme =
    <(Symbol, Object? Function(MzCellEditorThemeData))>[
      (#all, (o) => o.all),
      (#text, (o) => o.text),
      (#number, (o) => o.number),
      (#date, (o) => o.date),
      (#choice, (o) => o.choice),
      (#checkbox, (o) => o.checkbox),
    ];

Map<Symbol, Object?> _argsMzCellEditorStyle(Random r, {bool full = false}) => {
  #textStyle: full || r.nextInt(3) != 0 ? _textStyle(r) : null,
  #padding: full || r.nextInt(3) != 0
      ? EdgeInsets.fromLTRB(_double(r), _double(r), _double(r), _double(r))
      : null,
  #alignment: full || r.nextInt(3) != 0 ? Alignment(_unit(r), _unit(r)) : null,
  #contentPadding: full || r.nextInt(3) != 0
      ? EdgeInsets.fromLTRB(_double(r), _double(r), _double(r), _double(r))
      : null,
  #border: full || r.nextInt(3) != 0
      ? OutlineInputBorder(borderRadius: BorderRadius.circular(_double(r)))
      : null,
  #enabledBorder: full || r.nextInt(3) != 0
      ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(_double(r)))
      : null,
  #focusedBorder: full || r.nextInt(3) != 0
      ? OutlineInputBorder(borderRadius: BorderRadius.circular(_double(r)))
      : null,
  #errorBorder: full || r.nextInt(3) != 0
      ? OutlineInputBorder(borderRadius: BorderRadius.circular(_double(r)))
      : null,
  #fillColor: full || r.nextInt(3) != 0 ? _color(r) : null,
};

MzCellEditorStyle _genMzCellEditorStyle(Random r, {bool full = false}) =>
    Function.apply(
      MzCellEditorStyle.new,
      const [],
      _argsMzCellEditorStyle(r, full: full),
    ) as MzCellEditorStyle;

final _fieldsMzCellEditorStyle =
    <(Symbol, Object? Function(MzCellEditorStyle))>[
      (#textStyle, (o) => o.textStyle),
      (#padding, (o) => o.padding),
      (#alignment, (o) => o.alignment),
      (#contentPadding, (o) => o.contentPadding),
      (#border, (o) => o.border),
      (#enabledBorder, (o) => o.enabledBorder),
      (#focusedBorder, (o) => o.focusedBorder),
      (#errorBorder, (o) => o.errorBorder),
      (#fillColor, (o) => o.fillColor),
    ];

/// Each slot with the one value it may take (a slot is a builder: two
/// values of a field are it and null).
final _slotValues = <(Symbol, Object, Object? Function(MzTableSlots))>[
  (
    #columnMenuBuilder,
    MzMaterialTableSlots.columnMenu,
    (o) => o.columnMenuBuilder,
  ),
  (#tooltipBuilder, MzMaterialTableSlots.tooltip, (o) => o.tooltipBuilder),
  (#swipeActionsBuilder, _swipeStrip, (o) => o.swipeActionsBuilder),
  (
    #showDatePicker,
    MzMaterialTableSlots.showDatePicker,
    (o) => o.showDatePicker,
  ),
  (
    #editorBoxBuilder,
    MzMaterialTableSlots.editorBox,
    (o) => o.editorBoxBuilder,
  ),
  (#checkboxBuilder, MzMaterialTableSlots.checkbox, (o) => o.checkboxBuilder),
  (
    #scrollbarBuilder,
    MzMaterialTableSlots.scrollbar,
    (o) => o.scrollbarBuilder,
  ),
  (
    #showFilterDialog,
    MzMaterialTableSlots.showFilterDialog,
    (o) => o.showFilterDialog,
  ),
  (#showFilterBox, MzMaterialTableSlots.showFilterBox, (o) => o.showFilterBox),
  (
    #filterBoxBuilder,
    MzMaterialTableSlots.filterBox,
    (o) => o.filterBoxBuilder,
  ),
  (
    #columnChooserBuilder,
    MzMaterialTableSlots.columnChooser,
    (o) => o.columnChooserBuilder,
  ),
  (
    #columnPanelBuilder,
    MzMaterialTableSlots.columnPanel,
    (o) => o.columnPanelBuilder,
  ),
  (#showSideSheet, MzMaterialTableSlots.showSideSheet, (o) => o.showSideSheet),
  (
    #choicePickerBuilder,
    MzMaterialTableSlots.choicePicker,
    (o) => o.choicePickerBuilder,
  ),
  (
    #groupChipBuilder,
    MzMaterialTableSlots.groupChip,
    (o) => o.groupChipBuilder,
  ),
];

/// Random slots, every slot set when [full].
Map<Symbol, Object?> _argsMzTableSlots(Random r, {bool full = false}) => {
  for (final (field, value, _) in _slotValues)
    field: full || r.nextInt(3) != 0 ? value : null,
};

MzTableSlots _slots(Map<Symbol, Object?> args, {Widget? child}) =>
    Function.apply(MzTableSlots.new, const [], {
      ...args,
      #child: child ?? const SizedBox(),
    }) as MzTableSlots;

Map<Symbol, Object?> _argsOf(MzTableSlots slots) => {
  for (final (field, _, read) in _slotValues) field: read(slots),
};

void main() {
  final seeds = fuzzSeeds(500);

  test('MzTableThemeData', () {
    checkThemeFuzz<MzTableThemeData>(
      'MzTableThemeData',
      gen: _genMzTableThemeData,
      fields: _fieldsMzTableThemeData,
      make: MzTableThemeData.new,
      seeds: seeds,
      lerp: (a, b, t) => a!.lerp(b, t),
      nullableLerp: false,

      nullable: const {
        #color,
        #shape,
        #elevation,
        #shadowColor,
        #dataRowHeight,
        #headerTheme,
        #footerTheme,
        #bandTheme,
        #groupTheme,
        #filterRowTheme,
        #groupPanelTheme,
        #rowDecoration,
        #stripeDecoration,
        #rowTextStyle,
        #swipeActionTheme,
        #cellStyle,
        #selectionCheckbox,
        #border,
        #scrollbars,
        #editorTheme,
      },
      merge: (a, b) => (a! as dynamic).merge(b),
    );
  });
  test('MzTableRowThemeData', () {
    checkThemeFuzz<MzTableRowThemeData>(
      'MzTableRowThemeData',
      gen: _genMzTableRowTheme,
      fields: _fieldsMzTableRowTheme,
      make: MzTableRowThemeData.new,
      seeds: seeds,
      lerp: MzTableRowThemeData.lerp,

      nullable: const {#height, #decoration, #textStyle, #cellStyle},
      merge: (a, b) => (a! as dynamic).merge(b),
    );
  });
  test('MzTableBorder', () {
    checkThemeFuzz<MzTableBorder>(
      'MzTableBorder',
      gen: _genMzTableBorder,
      fields: _fieldsMzTableBorder,
      make: MzTableBorder.new,
      seeds: seeds,
      lerp: MzTableBorder.lerp,

      nullable: const {
        #column,
        #row,
        #header,
        #footer,
        #pinned,
        #rowTop,
        #headerTop,
        #footerBottom,
        #group,
        #groupTop,
      },
    );
  });
  test('MzCheckboxStyle', () {
    checkThemeFuzz<MzCheckboxStyle>(
      'MzCheckboxStyle',
      gen: _genMzCheckboxStyle,
      fields: _fieldsMzCheckboxStyle,
      make: MzCheckboxStyle.new,
      seeds: seeds,
      lerp: MzCheckboxStyle.lerp,

      nullable: const {#activeColor, #checkColor, #borderColor},
    );
  });
  test('MzPinShadow', () {
    checkThemeFuzz<MzPinShadow>(
      'MzPinShadow',
      gen: _genMzPinShadow,
      fields: _fieldsMzPinShadow,
      make: MzPinShadow.new,
      seeds: seeds,
      lerp: MzPinShadow.lerp,

      nullable: const {#painter},
    );
  });
  test('MzRowDecoration', () {
    checkThemeFuzz<MzRowDecoration>(
      'MzRowDecoration',
      gen: _genMzRowDecoration,
      fields: _fieldsMzRowDecoration,
      make: MzRowDecoration.new,
      seeds: seeds,
      lerp: MzRowDecoration.lerp,

      nullable: const {#color, #gradient, #border, #borderRadius, #blendMode},
    );
  });
  test('MzCellStyle', () {
    checkThemeFuzz<MzCellStyle>(
      'MzCellStyle',
      gen: _genMzCellStyle,
      fields: _fieldsMzCellStyle,
      make: MzCellStyle.new,
      seeds: seeds,
      lerp: MzCellStyle.lerp,

      nullable: const {
        #background,
        #gradient,
        #border,
        #borderRadius,
        #textStyle,
        #cursor,
        #padding,
        #alignment,
      },
      merge: (a, b) => (a! as dynamic).merge(b),
    );
  });
  test('MzSwipeActionThemeData', () {
    checkThemeFuzz<MzSwipeActionThemeData>(
      'MzSwipeActionThemeData',
      gen: _genMzSwipeActionTheme,
      fields: _fieldsMzSwipeActionTheme,
      make: MzSwipeActionThemeData.new,
      seeds: seeds,
      lerp: MzSwipeActionThemeData.lerp,

      nullable: const {
        #color,
        #foregroundColor,
        #destructiveColor,
        #actionWidth,
        #textStyle,
      },
      merge: (a, b) => (a! as dynamic).merge(b),
    );
  });
  test('MzHeaderLabelStyle', () {
    checkThemeFuzz<MzHeaderLabelStyle>(
      'MzHeaderLabelStyle',
      gen: _genMzHeaderLabelStyle,
      fields: _fieldsMzHeaderLabelStyle,
      make: MzHeaderLabelStyle.new,
      seeds: seeds,
      lerp: MzHeaderLabelStyle.lerp,

      nullable: const {#sorted, #filtered, #hovered, #focused},
      merge: (a, b) => (a! as dynamic).merge(b),
    );
  });
  test('MzTableToggleThemeData', () {
    checkThemeFuzz<MzTableToggleThemeData>(
      'MzTableToggleThemeData',
      gen: _genMzTableToggleTheme,
      fields: _fieldsMzTableToggleTheme,
      make: MzTableToggleThemeData.new,
      seeds: seeds,
      lerp: (a, b, t) => MzTableToggleThemeData.lerp(a!, b!, t),
      nullableLerp: false,
      nullable: const {
        #indent,
        #labelPadding,
        #iconColor,
        #iconSize,
        #guides,
        #guideColor,
        #guideHoverColor,
        #guideActiveColor,
        #guideStrokeWidth,
      },
      merge: (a, b) => (a! as dynamic).merge(b),
    );
  });
  test('MzTablePinThemeData', () {
    checkThemeFuzz<MzTablePinThemeData>(
      'MzTablePinThemeData',
      gen: _genMzTablePinTheme,
      fields: _fieldsMzTablePinTheme,
      make: MzTablePinThemeData.new,
      seeds: seeds,
      lerp: (a, b, t) => MzTablePinThemeData.lerp(a!, b!, t),
      nullableLerp: false,
      nullable: const {#shadow, #fill, #minimizedFill},
      merge: (a, b) => (a! as dynamic).merge(b),
    );
  });
  test('MzTableCellThemeData', () {
    checkThemeFuzz<MzTableCellThemeData>(
      'MzTableCellThemeData',
      gen: _genMzTableCellTheme,
      fields: _fieldsMzTableCellTheme,
      make: MzTableCellThemeData.new,
      seeds: seeds,
      lerp: (a, b, t) => MzTableCellThemeData.lerp(a!, b!, t),
      nullableLerp: false,
      nullable: const {
        #color,
        #focusedBorder,
        #rangeBorder,
        #noteMarkerColor,
        #errorColor,
        #errorTextStyle,
        #warningColor,
        #infoColor,
        #fillHandleColor,
        #placeholderColor,
        #flashColor,
        #flashDuration,
        #rowSpanColor,
        #highlightedColumnDecoration,
      },
      merge: (a, b) => (a! as dynamic).merge(b),
    );
  });
  test('MzTableHeaderCellThemeData', () {
    checkThemeFuzz<MzTableHeaderCellThemeData>(
      'MzTableHeaderCellThemeData',
      gen: _genMzTableHeaderCellTheme,
      fields: _fieldsMzTableHeaderCellTheme,
      make: MzTableHeaderCellThemeData.new,
      seeds: seeds,
      lerp: (a, b, t) => MzTableHeaderCellThemeData.lerp(a!, b!, t),
      nullableLerp: false,
      nullable: const {
        #style,
        #labelStyle,
        #labelPadding,
        #focusColor,
        #alignsWithCells,
        #bandLayout,
        #sortIconColor,
        #sortIconSize,
        #sortIconPosition,
        #filterIconSize,
        #menuIconSize,
        #reorderShadowColor,
      },
      merge: (a, b) => (a! as dynamic).merge(b),
    );
  });
  test('MzColumnResizeThemeData', () {
    checkThemeFuzz<MzColumnResizeThemeData>(
      'MzColumnResizeThemeData',
      gen: _genMzTableResize,
      fields: _fieldsMzTableResize,
      make: MzColumnResizeThemeData.new,
      seeds: seeds,

      nullable: const {#indicator, #hoverIndicator},
    );
  });
  test('MzTableScrollbars', () {
    checkThemeFuzz<MzTableScrollbars>(
      'MzTableScrollbars',
      gen: _genMzTableScrollbars,
      fields: _fieldsMzTableScrollbars,
      make: MzTableScrollbars.new,
      seeds: seeds,

      nullable: const {
        #thickness,
        #thumbVisibility,
        #trackVisibility,
        #gutterExtent,
        #gutterColor,
        #gutterDecoration,
        #style,
        #builder,
      },
    );
  });
  test('MzScrollbarStyle', () {
    checkThemeFuzz<MzScrollbarStyle>(
      'MzScrollbarStyle',
      gen: _genMzScrollbarStyle,
      fields: _fieldsMzScrollbarStyle,
      make: MzScrollbarStyle.new,
      seeds: seeds,
      copyWith: false,
      nullable: _fieldsMzScrollbarStyle.map((f) => f.$1).toSet(),
      merge: (a, b) => (a! as dynamic).merge(b),
    );
  });
  test('MzCellEditorThemeData', () {
    checkThemeFuzz<MzCellEditorThemeData>(
      'MzCellEditorThemeData',
      gen: _genMzCellEditorTheme,
      fields: _fieldsMzCellEditorTheme,
      make: MzCellEditorThemeData.new,
      seeds: seeds,
      copyWith: false,
      diagnostics: false,

      nullable: const {#all, #text, #number, #date, #choice, #checkbox},
      merge: (a, b) => (a! as dynamic).merge(b),
    );
  });
  test('MzCellEditorStyle', () {
    checkThemeFuzz<MzCellEditorStyle>(
      'MzCellEditorStyle',
      gen: _genMzCellEditorStyle,
      fields: _fieldsMzCellEditorStyle,
      make: MzCellEditorStyle.new,
      seeds: seeds,
      copyWith: false,
      diagnostics: false,

      nullable: const {
        #textStyle,
        #padding,
        #alignment,
        #contentPadding,
        #border,
        #enabledBorder,
        #focusedBorder,
        #errorBorder,
        #fillColor,
      },
      merge: (a, b) => (a! as dynamic).merge(b),
    );
  });
  // The slots are an inherited widget (D11), not theme data: no lerp, ==
  // or copyWith. Each slot is read by updateShouldNotify (a change of
  // one tells the dependents) and copied by wrap (InheritedTheme.wrap,
  // into a route the table opens), and merge keeps the outer slots it
  // leaves unset.
  testWidgets('MzTableSlots', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    for (final seed in seeds) {
      final r = Random(seed);
      final reason = 'MzTableSlots seed $seed';
      final args = _argsMzTableSlots(r);
      final a = _slots(args);
      expect(a.updateShouldNotify(_slots(args)), isFalse, reason: reason);
      final wrapped = a.wrap(context, const SizedBox()) as MzTableSlots;
      expect(_argsOf(wrapped), args, reason: '$reason: wrap');
      for (final (field, value, read) in _slotValues) {
        final other = read(a) == null ? value : null;
        final changed = _slots({...args, field: other});
        expect(read(changed), other, reason: '$reason: $field');
        expect(
          changed.updateShouldNotify(a),
          isTrue,
          reason: '$reason: updateShouldNotify reads $field',
        );
      }
      final full = _slots(_argsMzTableSlots(r, full: true));
      final names = {
        for (final p in full.toDiagnosticsNode().getProperties()) p.name,
      };
      expect(
        names,
        containsAll([
          for (final (field, _, _) in _slotValues) symbolName(field),
        ]),
        reason: '$reason: debugFillProperties',
      );
      final only = _argsMzTableSlots(r);
      MzTableSlots? merged;
      await tester.pumpWidget(
        _slots(
          args,
          child: Function.apply(MzTableSlots.merge, const [], {
            ...only,
            #child: Builder(
              builder: (c) {
                merged = MzTableSlots.maybeOf(c);
                return const SizedBox();
              },
            ),
          }) as Widget,
        ),
      );
      expect(_argsOf(merged!), {
        for (final MapEntry(:key, :value) in args.entries)
          key: only[key] ?? value,
      }, reason: '$reason: merge');
    }
  });
}

Widget _swipeStrip(BuildContext context, MzSwipeActionsDetails details) =>
    const SizedBox();
