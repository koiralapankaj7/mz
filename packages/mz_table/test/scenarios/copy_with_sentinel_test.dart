import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

void main() {
  const red = Color(0xFFFF0000);
  const blue = Color(0xFF0000FF);
  const green = Color(0xFF00FF00);
  const grad = LinearGradient(colors: [red, blue]);
  const side = BorderSide(color: red, width: 2);
  const style1 = TextStyle(fontSize: 13);
  const style2 = TextStyle(fontSize: 15);
  const pad1 = EdgeInsets.all(6);
  const pad2 = EdgeInsets.all(10);
  const rowDec1 = MzRowDecoration(color: red);
  const rowDec2 = MzRowDecoration(color: blue);
  const cellStyle1 = MzCellStyle(padding: pad1);
  const cellStyle2 = MzCellStyle(padding: pad2);

  group('MzTableThemeData.copyWith sentinel clearing', () {
    const base = MzTableThemeData(
      tokens: MzTableTokens.fallback,
      color: red,
      shape: RoundedRectangleBorder(),
      elevation: 4,
      shadowColor: blue,
      dataRowHeight: 44,
      headerTheme: MzTableRowThemeData(height: 48),
      footerTheme: MzTableRowThemeData(height: 36),
      bandTheme: MzTableRowThemeData(height: 32),
      groupTheme: MzTableRowThemeData(height: 40),
      filterRowTheme: MzTableRowThemeData(height: 42),
      groupPanelTheme: MzTableRowThemeData(height: 38),
      rowDecoration: WidgetStatePropertyAll<MzRowDecoration?>(rowDec1),
      stripeDecoration: rowDec2,
      rowTextStyle: WidgetStatePropertyAll<TextStyle?>(style1),
      selectionCheckbox: MzCheckboxStyle(activeColor: red),
      swipeActionTheme: MzSwipeActionThemeData(color: red),
      editorTheme: MzCellEditorThemeData(
        all: MzCellEditorStyle(fillColor: red),
      ),
      cellStyle: cellStyle1,
      border: MzTableBorder(row: side),
      scrollbars: MzTableScrollbars(thickness: 8),
    );

    test('preserves all nullable fields when omitted', () {
      expect(base.copyWith(), base);
    });

    test('clears all nullable fields when explicitly null', () {
      final cleared = base.copyWith(
        tokens: null,
        color: null,
        shape: null,
        elevation: null,
        shadowColor: null,
        dataRowHeight: null,
        headerTheme: null,
        footerTheme: null,
        bandTheme: null,
        groupTheme: null,
        filterRowTheme: null,
        groupPanelTheme: null,
        rowDecoration: null,
        stripeDecoration: null,
        rowTextStyle: null,
        selectionCheckbox: null,
        swipeActionTheme: null,
        editorTheme: null,
        cellStyle: null,
        border: null,
        scrollbars: null,
      );
      expect(cleared.tokens, isNull);
      expect(cleared.color, isNull);
      expect(cleared.shape, isNull);
      expect(cleared.elevation, isNull);
      expect(cleared.shadowColor, isNull);
      expect(cleared.dataRowHeight, isNull);
      expect(cleared.headerTheme, isNull);
      expect(cleared.footerTheme, isNull);
      expect(cleared.bandTheme, isNull);
      expect(cleared.groupTheme, isNull);
      expect(cleared.filterRowTheme, isNull);
      expect(cleared.groupPanelTheme, isNull);
      expect(cleared.rowDecoration, isNull);
      expect(cleared.stripeDecoration, isNull);
      expect(cleared.rowTextStyle, isNull);
      expect(cleared.selectionCheckbox, isNull);
      expect(cleared.swipeActionTheme, isNull);
      expect(cleared.editorTheme, isNull);
      expect(cleared.cellStyle, isNull);
      expect(cleared.border, isNull);
      expect(cleared.scrollbars, isNull);
    });

    test('replaces values, coerces int->double, and throws on wrong type', () {
      final replaced = base.copyWith(
        color: green,
        elevation: 6,
        dataRowHeight: 52,
        cellStyle: cellStyle2,
      );
      expect(replaced.color, green);
      expect(replaced.elevation, 6.0);
      expect(replaced.dataRowHeight, 52.0);
      expect(replaced.cellStyle, cellStyle2);

      expect(() => base.copyWith(tokens: 'bad'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(color: 1), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(elevation: '4'), throwsA(isA<TypeError>()));
      expect(
        () => base.copyWith(dataRowHeight: '44'),
        throwsA(isA<TypeError>()),
      );
      expect(() => base.copyWith(scrollbars: 1), throwsA(isA<TypeError>()));
    });
  });

  group('MzTableRowThemeData.copyWith sentinel clearing', () {
    const base = MzTableRowThemeData(
      height: 44,
      decoration: rowDec1,
      textStyle: style1,
      cellStyle: cellStyle1,
    );

    test('preserves, clears, replaces, and validates', () {
      expect(base.copyWith(), base);
      final cleared = base.copyWith(
        height: null,
        decoration: null,
        textStyle: null,
        cellStyle: null,
      );
      expect(cleared.height, isNull);
      expect(cleared.decoration, isNull);
      expect(cleared.textStyle, isNull);
      expect(cleared.cellStyle, isNull);

      final replaced = base.copyWith(
        height: 50,
        decoration: rowDec2,
        textStyle: style2,
        cellStyle: cellStyle2,
      );
      expect(replaced.height, 50.0);
      expect(replaced.decoration, rowDec2);
      expect(replaced.textStyle, style2);
      expect(replaced.cellStyle, cellStyle2);

      expect(() => base.copyWith(height: 'x'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(decoration: 1), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(textStyle: 1), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(cellStyle: 1), throwsA(isA<TypeError>()));
    });
  });

  group('MzTableToggleThemeData.copyWith sentinel clearing', () {
    const base = MzTableToggleThemeData(
      indent: 20,
      labelPadding: pad1,
      iconColor: red,
      iconSize: 18,
      guides: MzTreeGuides(),
      guideColor: blue,
      guideHoverColor: green,
      guideActiveColor: red,
      guideStrokeWidth: 2,
      guideHighlight: MzTreeGuideHighlight(),
    );

    test('preserves, clears, replaces, and validates', () {
      expect(base.copyWith(), base);
      final cleared = base.copyWith(
        indent: null,
        labelPadding: null,
        iconColor: null,
        iconSize: null,
        guides: null,
        guideColor: null,
        guideHoverColor: null,
        guideActiveColor: null,
        guideStrokeWidth: null,
        guideHighlight: null,
      );
      expect(cleared.indent, isNull);
      expect(cleared.labelPadding, isNull);
      expect(cleared.iconColor, isNull);
      expect(cleared.iconSize, isNull);
      expect(cleared.guides, isNull);
      expect(cleared.guideColor, isNull);
      expect(cleared.guideHoverColor, isNull);
      expect(cleared.guideActiveColor, isNull);
      expect(cleared.guideStrokeWidth, isNull);
      expect(cleared.guideHighlight, isNull);

      final replaced = base.copyWith(
        indent: 24,
        iconSize: 20,
        guideStrokeWidth: 3,
      );
      expect(replaced.indent, 24.0);
      expect(replaced.iconSize, 20.0);
      expect(replaced.guideStrokeWidth, 3.0);

      expect(() => base.copyWith(indent: 'x'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(guides: 'x'), throwsA(isA<TypeError>()));
    });
  });

  group('MzTableHeaderCellThemeData.copyWith sentinel clearing', () {
    const base = MzTableHeaderCellThemeData(
      style: cellStyle1,
      labelStyle: MzHeaderLabelStyle(sorted: style1),
      labelPadding: pad1,
      focusColor: red,
      alignsWithCells: true,
      bandLayout: MzBandLayout.levels,
      sortIconColor: blue,
      sortIconSize: 16,
      sortIconPosition: MzSortIconPosition.start,
      filterIconSize: 14,
      menuIconSize: 18,
      reorderShadowColor: green,
    );

    test('preserves, clears, replaces, and validates', () {
      expect(base.copyWith(), base);
      final cleared = base.copyWith(
        style: null,
        labelStyle: null,
        labelPadding: null,
        focusColor: null,
        alignsWithCells: null,
        bandLayout: null,
        sortIconColor: null,
        sortIconSize: null,
        sortIconPosition: null,
        filterIconSize: null,
        menuIconSize: null,
        reorderShadowColor: null,
      );
      expect(cleared.style, isNull);
      expect(cleared.labelStyle, isNull);
      expect(cleared.labelPadding, isNull);
      expect(cleared.focusColor, isNull);
      expect(cleared.alignsWithCells, isNull);
      expect(cleared.bandLayout, isNull);
      expect(cleared.sortIconColor, isNull);
      expect(cleared.sortIconSize, isNull);
      expect(cleared.sortIconPosition, isNull);
      expect(cleared.filterIconSize, isNull);
      expect(cleared.menuIconSize, isNull);
      expect(cleared.reorderShadowColor, isNull);

      final replaced = base.copyWith(
        sortIconSize: 20,
        filterIconSize: 18,
        menuIconSize: 22,
        alignsWithCells: false,
      );
      expect(replaced.sortIconSize, 20.0);
      expect(replaced.filterIconSize, 18.0);
      expect(replaced.menuIconSize, 22.0);
      expect(replaced.alignsWithCells, isFalse);

      expect(() => base.copyWith(bandLayout: 'x'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(sortIconSize: 'x'), throwsA(isA<TypeError>()));
    });
  });

  group('MzTableCellThemeData.copyWith sentinel clearing', () {
    void savingPainter(
      Canvas c,
      Rect r,
      double progress,
      Color color,
      TextDirection dir,
    ) {}

    final base = MzTableCellThemeData(
      color: const WidgetStatePropertyAll<Color?>(red),
      focusedBorder: side,
      rangeBorder: side,
      noteMarkerColor: blue,
      errorColor: red,
      errorTextStyle: style1,
      warningColor: green,
      infoColor: blue,
      fillHandleColor: red,
      placeholderColor: green,
      flashColor: blue,
      flashDuration: const Duration(milliseconds: 250),
      savingColor: red,
      savingStyle: MzCellSavingStyle.shimmer,
      savingAlignment: Alignment.center,
      savingThickness: 2,
      savingSize: 14,
      savingPeriod: const Duration(seconds: 1),
      savingPainter: savingPainter,
      rowSpanColor: blue,
      rowSpanAlignment: MzRowSpanAlignment.center,
      highlightedColumnDecoration: rowDec1,
      editableCellStyle: cellStyle1,
      editableCellInset: pad1,
    );

    test('preserves, clears, replaces, and validates all 24 fields', () {
      expect(base.copyWith(), base);
      final cleared = base.copyWith(
        color: null,
        focusedBorder: null,
        rangeBorder: null,
        noteMarkerColor: null,
        errorColor: null,
        errorTextStyle: null,
        warningColor: null,
        infoColor: null,
        fillHandleColor: null,
        placeholderColor: null,
        flashColor: null,
        flashDuration: null,
        savingColor: null,
        savingStyle: null,
        savingAlignment: null,
        savingThickness: null,
        savingSize: null,
        savingPeriod: null,
        savingPainter: null,
        rowSpanColor: null,
        rowSpanAlignment: null,
        highlightedColumnDecoration: null,
        editableCellStyle: null,
        editableCellInset: null,
      );
      expect(cleared.color, isNull);
      expect(cleared.focusedBorder, isNull);
      expect(cleared.rangeBorder, isNull);
      expect(cleared.noteMarkerColor, isNull);
      expect(cleared.errorColor, isNull);
      expect(cleared.errorTextStyle, isNull);
      expect(cleared.warningColor, isNull);
      expect(cleared.infoColor, isNull);
      expect(cleared.fillHandleColor, isNull);
      expect(cleared.placeholderColor, isNull);
      expect(cleared.flashColor, isNull);
      expect(cleared.flashDuration, isNull);
      expect(cleared.savingColor, isNull);
      expect(cleared.savingStyle, isNull);
      expect(cleared.savingAlignment, isNull);
      expect(cleared.savingThickness, isNull);
      expect(cleared.savingSize, isNull);
      expect(cleared.savingPeriod, isNull);
      expect(cleared.savingPainter, isNull);
      expect(cleared.rowSpanColor, isNull);
      expect(cleared.rowSpanAlignment, isNull);
      expect(cleared.highlightedColumnDecoration, isNull);
      expect(cleared.editableCellStyle, isNull);
      expect(cleared.editableCellInset, isNull);

      final replaced = base.copyWith(
        savingThickness: 4,
        savingSize: 18,
        editableCellStyle: cellStyle2,
      );
      expect(replaced.savingThickness, 4.0);
      expect(replaced.savingSize, 18.0);
      expect(replaced.editableCellStyle, cellStyle2);

      expect(
        () => base.copyWith(editableCellStyle: 'bad'),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => base.copyWith(savingThickness: 'bad'),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => base.copyWith(savingPainter: 123),
        throwsA(isA<TypeError>()),
      );
    });
  });

  group('MzCellStyle.copyWith sentinel clearing', () {
    const base = MzCellStyle(
      background: WidgetStatePropertyAll<Color?>(red),
      gradient: grad,
      border: WidgetStatePropertyAll<BoxBorder?>(Border(bottom: side)),
      borderRadius: BorderRadius.all(Radius.circular(4)),
      textStyle: WidgetStatePropertyAll<TextStyle?>(style1),
      cursor: WidgetStatePropertyAll<MouseCursor?>(SystemMouseCursors.click),
      padding: pad1,
      alignment: Alignment.center,
    );

    test('preserves, clears, replaces, and validates', () {
      expect(base.copyWith(), base);
      final cleared = base.copyWith(
        background: null,
        gradient: null,
        border: null,
        borderRadius: null,
        textStyle: null,
        cursor: null,
        padding: null,
        alignment: null,
      );
      expect(cleared.background, isNull);
      expect(cleared.gradient, isNull);
      expect(cleared.border, isNull);
      expect(cleared.borderRadius, isNull);
      expect(cleared.textStyle, isNull);
      expect(cleared.cursor, isNull);
      expect(cleared.padding, isNull);
      expect(cleared.alignment, isNull);

      expect(base.copyWith(padding: pad2).padding, pad2);
      expect(() => base.copyWith(background: 'red'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(alignment: 1), throwsA(isA<TypeError>()));
    });
  });

  group('MzTableScrollbars & MzScrollbarStyle copyWith sentinel clearing', () {
    Widget barBuilder(BuildContext c, MzScrollbarDetails d) => d.child;

    final bars = MzTableScrollbars(
      thickness: 8,
      thumbVisibility: true,
      trackVisibility: true,
      gutterExtent: 12,
      gutterColor: red,
      gutterDecoration: const BoxDecoration(color: blue),
      style: const MzScrollbarStyle(interactive: true),
      builder: barBuilder,
    );

    const barStyle = MzScrollbarStyle(
      thumbVisibility: WidgetStatePropertyAll<bool?>(true),
      thickness: WidgetStatePropertyAll<double?>(8),
      trackVisibility: WidgetStatePropertyAll<bool?>(true),
      radius: Radius.circular(4),
      thumbColor: WidgetStatePropertyAll<Color?>(red),
      trackColor: WidgetStatePropertyAll<Color?>(blue),
      trackBorderColor: WidgetStatePropertyAll<Color?>(green),
      crossAxisMargin: 2,
      mainAxisMargin: 4,
      minThumbLength: 24,
      interactive: true,
    );

    test('MzTableScrollbars preserves, clears, replaces, and validates', () {
      expect(bars.copyWith(), bars);
      final cleared = bars.copyWith(
        thickness: null,
        thumbVisibility: null,
        trackVisibility: null,
        gutterExtent: null,
        gutterColor: null,
        gutterDecoration: null,
        style: null,
        builder: null,
      );
      expect(cleared.thickness, isNull);
      expect(cleared.thumbVisibility, isNull);
      expect(cleared.trackVisibility, isNull);
      expect(cleared.gutterExtent, isNull);
      expect(cleared.gutterColor, isNull);
      expect(cleared.gutterDecoration, isNull);
      expect(cleared.style, isNull);
      expect(cleared.builder, isNull);

      final replaced = bars.copyWith(thickness: 10, gutterExtent: 16);
      expect(replaced.thickness, 10.0);
      expect(replaced.gutterExtent, 16.0);
      expect(() => bars.copyWith(thickness: 'x'), throwsA(isA<TypeError>()));
      expect(() => bars.copyWith(builder: 1), throwsA(isA<TypeError>()));
    });

    test('MzScrollbarStyle preserves, clears, replaces, and validates', () {
      expect(barStyle.copyWith(), barStyle);
      final cleared = barStyle.copyWith(
        thumbVisibility: null,
        thickness: null,
        trackVisibility: null,
        radius: null,
        thumbColor: null,
        trackColor: null,
        trackBorderColor: null,
        crossAxisMargin: null,
        mainAxisMargin: null,
        minThumbLength: null,
        interactive: null,
      );
      expect(cleared.thumbVisibility, isNull);
      expect(cleared.thickness, isNull);
      expect(cleared.trackVisibility, isNull);
      expect(cleared.radius, isNull);
      expect(cleared.thumbColor, isNull);
      expect(cleared.trackColor, isNull);
      expect(cleared.trackBorderColor, isNull);
      expect(cleared.crossAxisMargin, isNull);
      expect(cleared.mainAxisMargin, isNull);
      expect(cleared.minThumbLength, isNull);
      expect(cleared.interactive, isNull);

      final replaced = barStyle.copyWith(
        crossAxisMargin: 3,
        mainAxisMargin: 5,
        minThumbLength: 30,
      );
      expect(replaced.crossAxisMargin, 3.0);
      expect(replaced.mainAxisMargin, 5.0);
      expect(replaced.minThumbLength, 30.0);
      expect(
        () => barStyle.copyWith(minThumbLength: 'x'),
        throwsA(isA<TypeError>()),
      );
    });
  });

  group('Remaining mz_table immutable copyWith sentinel clearing', () {
    test('MzTableBorder preserves, clears, replaces, and validates', () {
      const base = MzTableBorder(
        column: side,
        row: side,
        header: side,
        footer: side,
        pinned: side,
        rowTop: side,
        headerTop: side,
        footerBottom: side,
        group: side,
        groupTop: side,
      );
      expect(base.copyWith(), base);
      final cleared = base.copyWith(
        column: null,
        row: null,
        header: null,
        footer: null,
        pinned: null,
        rowTop: null,
        headerTop: null,
        footerBottom: null,
        group: null,
        groupTop: null,
      );
      expect(cleared.column, isNull);
      expect(cleared.row, isNull);
      expect(cleared.header, isNull);
      expect(cleared.footer, isNull);
      expect(cleared.pinned, isNull);
      expect(cleared.rowTop, isNull);
      expect(cleared.headerTop, isNull);
      expect(cleared.footerBottom, isNull);
      expect(cleared.group, isNull);
      expect(cleared.groupTop, isNull);
      expect(() => base.copyWith(row: 'bad'), throwsA(isA<TypeError>()));
    });

    test('MzRowDecoration preserves, clears, replaces, and validates', () {
      const base = MzRowDecoration(
        color: red,
        gradient: grad,
        border: Border(bottom: side),
        borderRadius: BorderRadius.all(Radius.circular(4)),
        blendMode: BlendMode.srcOver,
      );
      expect(base.copyWith(), base);
      final cleared = base.copyWith(
        color: null,
        gradient: null,
        border: null,
        borderRadius: null,
        blendMode: null,
      );
      expect(cleared.color, isNull);
      expect(cleared.gradient, isNull);
      expect(cleared.border, isNull);
      expect(cleared.borderRadius, isNull);
      expect(cleared.blendMode, isNull);
      expect(base.copyWith(color: blue).color, blue);
      expect(() => base.copyWith(blendMode: 'x'), throwsA(isA<TypeError>()));
    });

    test('MzRowStyle preserves, clears, replaces, and validates', () {
      void onEnter(PointerEnterEvent e) {}
      void onExit(PointerExitEvent e) {}
      final base = MzRowStyle(
        decoration: const WidgetStatePropertyAll<MzRowDecoration?>(rowDec1),
        overlay: const WidgetStatePropertyAll<MzRowDecoration?>(rowDec2),
        textStyle: const WidgetStatePropertyAll<TextStyle?>(style1),
        cursor: SystemMouseCursors.click,
        padding: pad1,
        onEnter: onEnter,
        onExit: onExit,
      );
      expect(base.copyWith(), base);
      final cleared = base.copyWith(
        decoration: null,
        overlay: null,
        textStyle: null,
        cursor: null,
        padding: null,
        onEnter: null,
        onExit: null,
      );
      expect(cleared.decoration, isNull);
      expect(cleared.overlay, isNull);
      expect(cleared.textStyle, isNull);
      expect(cleared.cursor, isNull);
      expect(cleared.padding, isNull);
      expect(cleared.onEnter, isNull);
      expect(cleared.onExit, isNull);
      expect(() => base.copyWith(onEnter: 1), throwsA(isA<TypeError>()));
    });

    test('MzSwipeActionThemeData preserves, clears, replaces, validates', () {
      const base = MzSwipeActionThemeData(
        color: red,
        foregroundColor: blue,
        destructiveColor: green,
        actionWidth: 80,
        textStyle: style1,
      );
      expect(base.copyWith(), base);
      final cleared = base.copyWith(
        color: null,
        foregroundColor: null,
        destructiveColor: null,
        actionWidth: null,
        textStyle: null,
      );
      expect(cleared.color, isNull);
      expect(cleared.foregroundColor, isNull);
      expect(cleared.destructiveColor, isNull);
      expect(cleared.actionWidth, isNull);
      expect(cleared.textStyle, isNull);
      expect(base.copyWith(actionWidth: 96).actionWidth, 96.0);
      expect(() => base.copyWith(actionWidth: 'x'), throwsA(isA<TypeError>()));
    });

    test('MzTreeNode preserves, clears, replaces, and validates', () {
      const base = MzTreeNode(
        depth: 2,
        hasChildren: true,
        expanded: true,
        ancestorLines: [true, false],
      );
      expect(base.copyWith(), base);
      expect(base.copyWith(ancestorLines: null).ancestorLines, isNull);
      expect(base.copyWith(ancestorLines: const [true]).ancestorLines, [true]);
      expect(
        () => base.copyWith(ancestorLines: 'x'),
        throwsA(isA<TypeError>()),
      );
    });

    test('MzCheckboxStyle preserves, clears, replaces, and validates', () {
      const base = MzCheckboxStyle(
        activeColor: red,
        checkColor: blue,
        borderColor: green,
      );
      expect(base.copyWith(), base);
      final cleared = base.copyWith(
        activeColor: null,
        checkColor: null,
        borderColor: null,
      );
      expect(cleared.activeColor, isNull);
      expect(cleared.checkColor, isNull);
      expect(cleared.borderColor, isNull);
      expect(base.copyWith(activeColor: blue).activeColor, blue);
      expect(() => base.copyWith(activeColor: 1), throwsA(isA<TypeError>()));
    });

    test('MzColumnResizeThemeData preserves, clears, replaces, validates', () {
      const base = MzColumnResizeThemeData(
        hoverIndicator: side,
        indicator: side,
      );
      expect(base.copyWith(), base);
      final cleared = base.copyWith(hoverIndicator: null, indicator: null);
      expect(cleared.hoverIndicator, isNull);
      expect(cleared.indicator, isNull);
      expect(() => base.copyWith(indicator: 'x'), throwsA(isA<TypeError>()));
    });

    test('MzHeaderLabelStyle & MzHeaderCellParts sentinel clearing', () {
      const labelStyle = MzHeaderLabelStyle(
        sorted: style1,
        filtered: style1,
        hovered: style1,
        focused: style1,
      );
      expect(labelStyle.copyWith(), labelStyle);
      final clearedLabel = labelStyle.copyWith(
        sorted: null,
        filtered: null,
        hovered: null,
        focused: null,
      );
      expect(clearedLabel.sorted, isNull);
      expect(clearedLabel.filtered, isNull);
      expect(clearedLabel.hovered, isNull);
      expect(clearedLabel.focused, isNull);
      expect(() => labelStyle.copyWith(sorted: 'x'), throwsA(isA<TypeError>()));

      const col = MzColumn(id: 'a', title: 'A');
      const parts = MzHeaderCellParts(
        column: col,
        label: SizedBox.shrink(),
        sortOrder: MzSortOrder.ascending,
        filtered: true,
        sortIcon: SizedBox(key: Key('s')),
        filterIcon: SizedBox(key: Key('f')),
        menuButton: SizedBox(key: Key('m')),
        menuShown: true,
        sortIconPosition: MzSortIconPosition.afterLabel,
        padding: pad1,
        alignment: Alignment.centerLeft,
      );
      expect(parts.copyWith().sortIcon, isNotNull);
      final clearedParts = parts.copyWith(
        sortIcon: null,
        filterIcon: null,
        menuButton: null,
      );
      expect(clearedParts.sortIcon, isNull);
      expect(clearedParts.filterIcon, isNull);
      expect(clearedParts.menuButton, isNull);
      expect(() => parts.copyWith(sortIcon: 'x'), throwsA(isA<TypeError>()));
    });

    test('MzPinShadow, MzTablePinThemeData & MzTablePinning clearing', () {
      void shadowPainter(
        Canvas c,
        Rect r,
        MzPinShadowSide s,
        double o, {
        required bool fadeRight,
      }) {}
      final shadow = MzPinShadow(painter: shadowPainter);
      expect(shadow.copyWith().painter, same(shadowPainter));
      expect(shadow.copyWith(painter: null).painter, isNull);
      expect(() => shadow.copyWith(painter: 1), throwsA(isA<TypeError>()));

      const pinTheme = MzTablePinThemeData(
        shadow: MzPinShadow(),
        fill: red,
        minimizedFill: blue,
      );
      expect(pinTheme.copyWith(), pinTheme);
      final clearedPinTheme = pinTheme.copyWith(
        shadow: null,
        fill: null,
        minimizedFill: null,
      );
      expect(clearedPinTheme.shadow, isNull);
      expect(clearedPinTheme.fill, isNull);
      expect(clearedPinTheme.minimizedFill, isNull);
      expect(() => pinTheme.copyWith(fill: 'x'), throwsA(isA<TypeError>()));

      MzRowPin? rowPin(int i) => null;
      void onPin(MzColumnPinChange c) {}
      final pinning = MzTablePinning(
        rowPin: rowPin,
        budget: const MzPinBudget(),
        fit: MzScrollAreaFit.extent,
        leadingExtent: const MzPinExtent.pixels(200),
        trailingExtent: const MzPinExtent.pixels(150),
        leadingFit: MzScrollAreaFit.extent,
        trailingFit: MzScrollAreaFit.content,
        minimizedExtent: 32,
        onPinChanged: onPin,
      );
      expect(pinning.copyWith(), pinning);
      final clearedPinning = pinning.copyWith(
        rowPin: null,
        budget: null,
        fit: null,
        leadingExtent: null,
        trailingExtent: null,
        leadingFit: null,
        trailingFit: null,
        minimizedExtent: null,
        onPinChanged: null,
      );
      expect(clearedPinning.rowPin, isNull);
      expect(clearedPinning.budget, isNull);
      expect(clearedPinning.fit, isNull);
      expect(clearedPinning.leadingExtent, isNull);
      expect(clearedPinning.trailingExtent, isNull);
      expect(clearedPinning.leadingFit, isNull);
      expect(clearedPinning.trailingFit, isNull);
      expect(clearedPinning.minimizedExtent, isNull);
      expect(clearedPinning.onPinChanged, isNull);
      expect(pinning.copyWith(minimizedExtent: 40).minimizedExtent, 40.0);
      expect(
        () => pinning.copyWith(minimizedExtent: 'x'),
        throwsA(isA<TypeError>()),
      );
    });

    test('MzTableSemanticsLabels copyWith clears and merge preserves', () {
      String sortPrio(int i) => '$i';
      String cellPos({
        required String header,
        required int row,
        required int rowCount,
        required int column,
        required int columnCount,
      }) => header;
      String rowPos(int r, int rc) => '$r/$rc';
      String summary(int r, int c) => '$r x $c';

      final base = MzTableSemanticsLabels(
        sortedAscending: 'asc',
        sortedDescending: 'desc',
        filtered: 'filt',
        sortHint: 'hint',
        sortPriority: sortPrio,
        cellPosition: cellPos,
        rowPosition: rowPos,
        tableSummary: summary,
      );
      expect(base.copyWith(), base);
      final cleared = base.copyWith(
        sortedAscending: null,
        sortedDescending: null,
        filtered: null,
        sortHint: null,
        sortPriority: null,
        cellPosition: null,
        rowPosition: null,
        tableSummary: null,
      );
      expect(cleared.sortedAscending, isNull);
      expect(cleared.sortedDescending, isNull);
      expect(cleared.filtered, isNull);
      expect(cleared.sortHint, isNull);
      expect(cleared.sortPriority, isNull);
      expect(cleared.cellPosition, isNull);
      expect(cleared.rowPosition, isNull);
      expect(cleared.tableSummary, isNull);

      // merge must NOT clear fields when other leaves them null.
      final merged = base.merge(const MzTableSemanticsLabels(filtered: 'F2'));
      expect(merged.sortedAscending, 'asc');
      expect(merged.filtered, 'F2');
      expect(merged.sortPriority, same(sortPrio));

      expect(
        () => base.copyWith(sortedAscending: 1),
        throwsA(isA<TypeError>()),
      );
    });

    test('MzTableColors, MzTableTypography & MzTableIcons clearing', () {
      final colors = MzTableTokens.fallback.colors.copyWith(
        selection: red,
        hover: blue,
        focus: green,
      );
      expect(colors.selection, red);
      expect(colors.hover, blue);
      expect(colors.focus, green);
      final reset = colors.copyWith(selection: null, hover: null, focus: null);
      expect(reset.selection, colors.primary.withValues(alpha: 0.2));
      expect(reset.hover, colors.primary.withValues(alpha: 0.08));
      expect(reset.focus, colors.primary.withValues(alpha: 0.12));
      expect(() => colors.copyWith(selection: 'x'), throwsA(isA<TypeError>()));

      const typo = MzTableTypography(
        body: style1,
        label: style1,
        caption: style1,
      );
      expect(typo.copyWith(), typo);
      final clearedTypo = typo.copyWith(body: null, label: null, caption: null);
      expect(clearedTypo.body, isNull);
      expect(clearedTypo.label, isNull);
      expect(clearedTypo.caption, isNull);
      expect(() => typo.copyWith(body: 1), throwsA(isA<TypeError>()));

      Widget iconBuilder(
        BuildContext c,
        MzTableIconRole r,
        IconData d, {
        double? size,
        Color? color,
      }) => const SizedBox.shrink();
      final icons = MzTableIcons(builder: iconBuilder);
      expect(icons.copyWith().builder, same(iconBuilder));
      expect(icons.copyWith(builder: null).builder, isNull);
      expect(() => icons.copyWith(builder: 'x'), throwsA(isA<TypeError>()));
    });

    test('MzCellPosition preserves, clears, and replaces rowKey & column', () {
      const pos = MzCellPosition(row: 2, rowKey: 'rk', column: 'col');
      expect(pos.copyWith(), pos);
      final cleared = pos.copyWith(rowKey: null, column: null);
      expect(cleared.row, 2);
      expect(cleared.rowKey, isNull);
      expect(cleared.column, isNull);
      final replaced = pos.copyWith(rowKey: 'rk2', column: 'col2');
      expect(replaced.rowKey, 'rk2');
      expect(replaced.column, 'col2');
    });
  });
}
