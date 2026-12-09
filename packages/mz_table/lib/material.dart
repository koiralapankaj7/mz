/// @docImport 'package:material_ui/material_ui.dart';
/// @docImport 'package:mz_table/material.dart';
/// @docImport 'package:mz_table/mz_table.dart';
///
/// Material Design theming, UI slots, and companion widgets for
/// `package:mz_table/mz_table.dart`, built on `package:material_ui/material_ui.dart`.
///
/// The core library (`package:mz_table/mz_table.dart`) depends only on
/// Flutter's widgets layer, providing plain default widgets for column menus,
/// tooltips, swipe strips, filter inputs, and date editors. This library
/// targets `package:material_ui/material_ui.dart`: it supplies Material UI
/// implementations via [MzMaterialTableSlots], integrates [MzTableThemeData]
/// into `material_ui`'s [ThemeData.extensions] via [MzTableThemeExtension] and
/// [MzMaterialTableTheme] (distinct from `package:flutter/material.dart`'s
/// `ThemeData`), and exports Material companion widgets including
/// [MzTableMaterialContextMenu] and [MzTablePager].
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
