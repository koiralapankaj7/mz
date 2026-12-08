/// Material looks for `package:mz_table/mz_table.dart`.
///
/// The table's core never imports Material or Cupertino, only Flutter's
/// widgets layer: its column menu, tooltips, swipe strip, filter boxes and
/// date editor have plain defaults that work in any app.
/// `MzMaterialTableTheme` gives them Material's looks (the `MzTableSlots`
/// of `MzMaterialTableSlots`) and reads a table theme kept in
/// `ThemeData.extensions` as an `MzTableThemeExtension`. Material widgets
/// of its own: the platform context menu of a row
/// (`MzTableMaterialContextMenu`) and a pager (`MzTablePager`).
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
