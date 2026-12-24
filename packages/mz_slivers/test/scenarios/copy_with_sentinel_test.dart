import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';

void main() {
  group('MzReorderConfig.copyWith sentinel clearing', () {
    void onReorderA(MzReorderDrop d) {}
    void onReorderB(MzReorderDrop d) {}
    void onStartA(int i) {}
    void onUpdateA(MzReorderDrop d) {}
    void onEndA(MzReorderEnd e) {}
    bool canDragA(int i) => true;
    bool canDropToA(MzReorderDrop d) => true;
    bool canMoveToA(int f, int t) => true;
    void onHoverA(int i) {}
    (int, int)? rangeA(int i) => null;
    List<int> dragSetA(int i) => [i];
    List<int> dragSetB(int i) => [i, i + 1];
    MzDropIndicator? sectionIndA(MzSectionInfo s) => null;
    DragBoundaryDelegate<Rect>? boundaryA(BuildContext c) => null;
    String? announceA(MzReorderSemanticEvent e, int s, int? d) => null;

    final base = MzReorderConfig(
      onReorder: onReorderA,
      onReorderStart: onStartA,
      onReorderUpdate: onUpdateA,
      onReorderEnd: onEndA,
      canDrag: canDragA,
      canDropTo: canDropToA,
      canMoveTo: canMoveToA,
      onDropIntoHover: onHoverA,
      rangeOf: rangeA,
      dragSetOf: dragSetA,
      longPressEnabled: true,
      proxyDecorator: MzProxyDecorators.original,
      dropIndicator: const MzLineDropIndicator(),
      sectionDropIndicator: sectionIndA,
      dragBoundaryProvider: boundaryA,
      semanticAnnouncementBuilder: announceA,
    );

    test('preserves all nullable fields when omitted', () {
      expect(base.copyWith(), base);
    });

    test('clears all nullable fields when explicitly null', () {
      // Clearing onReorder while enabled is true triggers the constructor
      // invariant, proving onReorder actually became null.
      expect(() => base.copyWith(onReorder: null), throwsAssertionError);

      final cleared = base.copyWith(
        enabled: false,
        onReorder: null,
        onReorderStart: null,
        onReorderUpdate: null,
        onReorderEnd: null,
        canDrag: null,
        canDropTo: null,
        canMoveTo: null,
        onDropIntoHover: null,
        rangeOf: null,
        dragSetOf: null,
        longPressEnabled: null,
        proxyDecorator: null,
        dropIndicator: null,
        sectionDropIndicator: null,
        dragBoundaryProvider: null,
        semanticAnnouncementBuilder: null,
      );
      expect(cleared.onReorder, isNull);
      expect(cleared.onReorderStart, isNull);
      expect(cleared.onReorderUpdate, isNull);
      expect(cleared.onReorderEnd, isNull);
      expect(cleared.canDrag, isNull);
      expect(cleared.canDropTo, isNull);
      expect(cleared.canMoveTo, isNull);
      expect(cleared.onDropIntoHover, isNull);
      expect(cleared.rangeOf, isNull);
      expect(cleared.dragSetOf, isNull);
      expect(cleared.longPressEnabled, isNull);
      expect(cleared.proxyDecorator, isNull);
      expect(cleared.dropIndicator, isNull);
      expect(cleared.sectionDropIndicator, isNull);
      expect(cleared.dragBoundaryProvider, isNull);
      expect(cleared.semanticAnnouncementBuilder, isNull);
    });

    test('replaces nullable fields with new values', () {
      final replaced = base.copyWith(
        onReorder: onReorderB,
        dragSetOf: dragSetB,
        longPressEnabled: false,
        proxyDecorator: MzProxyDecorators.transparent,
      );
      expect(replaced.onReorder, same(onReorderB));
      expect(replaced.dragSetOf, same(dragSetB));
      expect(replaced.longPressEnabled, isFalse);
      expect(replaced.proxyDecorator, same(MzProxyDecorators.transparent));
    });

    test('throws TypeError on wrong argument types', () {
      expect(() => base.copyWith(onReorder: 1), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(dragSetOf: 'x'), throwsA(isA<TypeError>()));
      expect(
        () => base.copyWith(longPressEnabled: 'yes'),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => base.copyWith(proxyDecorator: 42),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => base.copyWith(dropIndicator: 'line'),
        throwsA(isA<TypeError>()),
      );
    });
  });

  group('MzTreeItemInfo.copyWith sentinel clearing', () {
    const info = MzTreeItemInfo(depth: 2, ancestorLines: [true, false]);

    test('preserves, clears, replaces, and validates ancestorLines', () {
      expect(info.copyWith(), info);
      expect(info.copyWith(ancestorLines: null).ancestorLines, isNull);
      expect(info.copyWith(ancestorLines: const [false]).ancestorLines, [
        false,
      ]);
      expect(
        () => info.copyWith(ancestorLines: 'bad'),
        throwsA(isA<TypeError>()),
      );
    });
  });

  group('MzTreeGuideHighlight.copyWith sentinel clearing', () {
    const grad = LinearGradient(colors: [Color(0xFF0000FF), Color(0xFF00FF00)]);
    const grad2 = LinearGradient(
      colors: [Color(0xFFFF0000), Color(0xFFFFFF00)],
    );
    bool glowPredA(int i, MzTreeItemInfo info) => true;
    bool glowPredB(int i, MzTreeItemInfo info) => false;
    Color? effectA(double p, double l) => null;

    final base = MzTreeGuideHighlight(
      effectBuilder: effectA,
      color: const Color(0xFF112233),
      gradient: grad,
      strokeWidth: 2,
      glowColor: const Color(0xFF445566),
      glowGradient: grad,
      glowWidth: 6,
      alwaysGlowWhen: glowPredA,
    );

    test('preserves, clears, replaces, coerces int->double, and validates', () {
      expect(base.copyWith(), base);

      final cleared = base.copyWith(
        effectBuilder: null,
        color: null,
        gradient: null,
        strokeWidth: null,
        glowColor: null,
        glowGradient: null,
        glowWidth: null,
        alwaysGlowWhen: null,
      );
      expect(cleared.effectBuilder, isNull);
      expect(cleared.color, isNull);
      expect(cleared.gradient, isNull);
      expect(cleared.strokeWidth, isNull);
      expect(cleared.glowColor, isNull);
      expect(cleared.glowGradient, isNull);
      expect(cleared.glowWidth, isNull);
      expect(cleared.alwaysGlowWhen, isNull);

      final replaced = base.copyWith(
        color: const Color(0xFFABCDEF),
        gradient: grad2,
        strokeWidth: 3,
        glowWidth: 8,
        alwaysGlowWhen: glowPredB,
      );
      expect(replaced.color, const Color(0xFFABCDEF));
      expect(replaced.gradient, grad2);
      expect(replaced.strokeWidth, 3.0);
      expect(replaced.glowWidth, 8.0);
      expect(replaced.alwaysGlowWhen, same(glowPredB));

      expect(() => base.copyWith(effectBuilder: 1), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(color: 'red'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(strokeWidth: 'x'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(glowWidth: false), throwsA(isA<TypeError>()));
      expect(
        () => base.copyWith(alwaysGlowWhen: 123),
        throwsA(isA<TypeError>()),
      );
    });
  });

  group('MzTreeGuides.copyWith sentinel clearing', () {
    const grad = LinearGradient(colors: [Color(0xFF0000FF), Color(0xFF00FF00)]);
    void onTapA(int i, int l) {}
    void onHoverA(int? i, int? l) {}
    void painterA(Canvas c, Rect r, MzTreeGuideDetails d) {}

    test('preserves, clears, replaces, coerces int->double, and validates', () {
      final repaintA = ValueNotifier<int>(0);
      final repaintB = ValueNotifier<int>(1);
      addTearDown(() {
        repaintA.dispose();
        repaintB.dispose();
      });

      final base = MzTreeGuides(
        indent: 24,
        anchorX: 12,
        anchorY: 16,
        gradient: grad,
        hoverColor: const Color(0xFF111111),
        hoverGradient: grad,
        activeColor: const Color(0xFF222222),
        activeGradient: grad,
        hoverStrokeWidth: 2,
        activeStrokeWidth: 3,
        connectorLength: 10,
        railWidth: 4,
        highlight: const MzTreeGuideHighlight(),
        activeIndex: 1,
        activeLevel: 0,
        onGuideTap: onTapA,
        onGuideHover: onHoverA,
        painter: painterA,
        repaint: repaintA,
      );

      expect(base.copyWith(), base);

      final cleared = base.copyWith(
        indent: null,
        anchorX: null,
        anchorY: null,
        gradient: null,
        hoverColor: null,
        hoverGradient: null,
        activeColor: null,
        activeGradient: null,
        hoverStrokeWidth: null,
        activeStrokeWidth: null,
        connectorLength: null,
        railWidth: null,
        highlight: null,
        activeIndex: null,
        activeLevel: null,
        onGuideTap: null,
        onGuideHover: null,
        painter: null,
        repaint: null,
      );
      expect(cleared.indent, isNull);
      expect(cleared.anchorX, isNull);
      expect(cleared.anchorY, isNull);
      expect(cleared.gradient, isNull);
      expect(cleared.hoverColor, isNull);
      expect(cleared.hoverGradient, isNull);
      expect(cleared.activeColor, isNull);
      expect(cleared.activeGradient, isNull);
      expect(cleared.hoverStrokeWidth, isNull);
      expect(cleared.activeStrokeWidth, isNull);
      expect(cleared.connectorLength, isNull);
      expect(cleared.railWidth, isNull);
      expect(cleared.highlight, isNull);
      expect(cleared.activeIndex, isNull);
      expect(cleared.activeLevel, isNull);
      expect(cleared.onGuideTap, isNull);
      expect(cleared.onGuideHover, isNull);
      expect(cleared.painter, isNull);
      expect(cleared.repaint, isNull);

      final replaced = base.copyWith(
        indent: 32,
        activeIndex: 5,
        repaint: repaintB,
      );
      expect(replaced.indent, 32.0);
      expect(replaced.activeIndex, 5);
      expect(replaced.repaint, same(repaintB));

      expect(() => base.copyWith(indent: 'bad'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(activeIndex: 'x'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(highlight: 1), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(onGuideTap: 1), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(repaint: 'no'), throwsA(isA<TypeError>()));
    });
  });

  group('MzSliverFocus.copyWith sentinel clearing', () {
    FocusNode? tabA(List<FocusNode> nodes) => null;
    FocusNode? tabB(List<FocusNode> nodes) => nodes.firstOrNull;

    bool itemA(FocusNode node) => true;
    bool itemB(FocusNode node) => false;

    final base = MzSliverFocus(tabStop: tabA, isItemNode: itemA);

    test('preserves, clears, replaces, and validates tabStop', () {
      expect(base.copyWith(), base);
      expect(base.copyWith(tabStop: null).tabStop, isNull);
      expect(base.copyWith(tabStop: tabB).tabStop, same(tabB));
      expect(() => base.copyWith(tabStop: 'bad'), throwsA(isA<TypeError>()));
    });

    test('preserves, clears, replaces, and validates isItemNode', () {
      expect(base.copyWith(tabStop: tabB).isItemNode, same(itemA));
      expect(base.copyWith(isItemNode: null).isItemNode, isNull);
      expect(base.copyWith(isItemNode: itemB).isItemNode, same(itemB));
      expect(() => base.copyWith(isItemNode: 'x'), throwsA(isA<TypeError>()));
    });
  });

  group('MzMountPacing.copyWith sentinel clearing', () {
    Widget phA(BuildContext c, int i) => const SizedBox.shrink();
    Widget phB(BuildContext c, int i) => const SizedBox();

    final base = MzMountPacing(
      chunkedMountBudget: 8,
      mountTimeBudget: const Duration(milliseconds: 4),
      placeholderBuilder: phA,
      firstLayoutFrames: 2,
    );

    test('preserves, clears, replaces, and validates all nullable fields', () {
      expect(base.copyWith(), base);
      final cleared = base.copyWith(
        chunkedMountBudget: null,
        mountTimeBudget: null,
        placeholderBuilder: null,
        firstLayoutFrames: null,
      );
      expect(cleared.chunkedMountBudget, isNull);
      expect(cleared.mountTimeBudget, isNull);
      expect(cleared.placeholderBuilder, isNull);
      expect(cleared.firstLayoutFrames, isNull);

      final replaced = base.copyWith(
        chunkedMountBudget: 12,
        placeholderBuilder: phB,
        firstLayoutFrames: 3,
      );
      expect(replaced.chunkedMountBudget, 12);
      expect(replaced.placeholderBuilder, same(phB));
      expect(replaced.firstLayoutFrames, 3);

      expect(
        () => base.copyWith(chunkedMountBudget: 'x'),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => base.copyWith(mountTimeBudget: 5),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => base.copyWith(placeholderBuilder: 1),
        throwsA(isA<TypeError>()),
      );
      expect(
        () => base.copyWith(firstLayoutFrames: '2'),
        throwsA(isA<TypeError>()),
      );
    });
  });

  group('MzSliverItemReuse.copyWith sentinel clearing', () {
    Object? keyA(int i) => i;
    Object? keyB(int i) => 'b';

    final base = MzSliverItemReuse(maxPooled: 8, reuseKeyOf: keyA);

    test('preserves, clears, replaces, and validates all nullable fields', () {
      expect(base.copyWith(), base);
      final cleared = base.copyWith(maxPooled: null, reuseKeyOf: null);
      expect(cleared.maxPooled, isNull);
      expect(cleared.reuseKeyOf, isNull);

      final replaced = base.copyWith(maxPooled: 16, reuseKeyOf: keyB);
      expect(replaced.maxPooled, 16);
      expect(replaced.reuseKeyOf, same(keyB));

      expect(() => base.copyWith(maxPooled: '8'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(reuseKeyOf: 42), throwsA(isA<TypeError>()));
    });
  });

  group('MzSectionDecoration.copyWith sentinel clearing', () {
    const base = MzSectionDecoration(
      decoration: BoxDecoration(color: Color(0xFFEEEEEE)),
      clipBehavior: Clip.hardEdge,
    );

    test('preserves, clears, replaces, and validates clipBehavior', () {
      expect(base.copyWith(), base);
      expect(base.copyWith(clipBehavior: null).clipBehavior, isNull);
      expect(
        base.copyWith(clipBehavior: Clip.antiAlias).clipBehavior,
        Clip.antiAlias,
      );
      expect(
        () => base.copyWith(clipBehavior: 'clip'),
        throwsA(isA<TypeError>()),
      );

      // Builder variant clears clipBehavior lazily and validates eagerly.
      final builder = MzSectionDecoration.builder((_) => base);
      final clearedBuilder = builder.copyWith(clipBehavior: null);
      expect(
        clearedBuilder
            .resolve(
              const MzSectionInfo(
                headerIndex: 0,
                depth: 0,
                itemCount: 2,
                isInnermost: true,
              ),
            )
            ?.clipBehavior,
        isNull,
      );
      expect(
        () => builder.copyWith(clipBehavior: 99),
        throwsA(isA<TypeError>()),
      );
    });
  });
}
