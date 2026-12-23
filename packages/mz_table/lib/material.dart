/// @docImport 'package:flutter/material.dart';
/// @docImport 'package:mz_table/material.dart';
/// @docImport 'package:mz_table/mz_table.dart';
///
/// Material Design theming, UI slots, and companion widgets for
/// `package:mz_table/mz_table.dart`, built on `package:flutter/material.dart`.
///
/// The core library (`package:mz_table/mz_table.dart`) depends only on
/// Flutter's widgets layer, providing plain default widgets for column menus,
/// tooltips, swipe strips, filter inputs, and date editors. This library
/// targets `package:flutter/material.dart`: it supplies Material UI
/// implementations via [MzMaterialTableSlots], integrates [MzTableThemeData]
/// into [ThemeData.extensions] via [MzTableThemeExtension] and
/// [MzMaterialTableTheme], and exports Material companion widgets including
/// [MzTableMaterialContextMenu] and [MzTablePager].
///
/// `package:material_ui` has classes of its own under the same names. In an app
/// on it, put that package's `MaterialUiCompatibilityBridge` above
/// [MzMaterialTableTheme] in `MaterialApp.builder`, and a [Material] of
/// `package:flutter/material.dart` around the tables: these widgets then find
/// the app's theme and localizations and a surface to draw on.
///
/// ```dart
/// MzMaterialTableTheme(
///   child: MzTable.builder(
///     rowCount: 10,
///     columns: [
///       MzColumn(id: 'name', title: 'Name', text: (row) => 'Row $row'),
///     ],
///   ),
/// )
/// ```
library;

export 'src/material/mz_material_table_slots.dart'
    show
        MzCellEditorDecorationBuilder,
        MzMaterialTableSlots,
        MzMaterialTableTheme,
        MzTableThemeExtension,
        mzCellStyleFromInputDecoration,
        mzTableColorsFromColorScheme,
        mzTableTokensFromMaterial,
        mzTableTypographyFromTextTheme;
export 'src/material/mz_table_material_context_menu.dart'
    show MzTableMaterialContextMenu;
export 'src/material/mz_table_pager.dart' show MzTablePager;
