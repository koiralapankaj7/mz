import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/extension.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/mz_cursor_range_marks.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

void main() {
  final plan = MzColumnPlan(const [MzColumn(id: 'a')]);
  final theme = MzTableThemeData.fromTokens(MzTableTokens.fallback);
  final cache = MzTextCache();
  final body = ScrollController();
  tearDownAll(body.dispose);

  MzTableScope scope({
    MzColumnPlan? newPlan,
    MzTableThemeData? newTheme,
    TextScaler scaler = TextScaler.noScaling,
    double cacheExtent = 0,
  }) => MzTableScope(
    plan: newPlan ?? plan,
    columns: (newPlan ?? plan).columns,
    theme: newTheme ?? theme,
    textCache: cache,
    textStyle: const TextStyle(),
    textScaler: scaler,
    horizontal: (body: ViewportOffset.zero(), leading: null, trailing: null),
    style: null,
    columnCacheExtent: cacheExtent,
    child: const SizedBox(),
  );

  test('the same objects notify no row', () {
    final offset = ViewportOffset.zero();
    MzTableScope at(MzColumnPlan p) => MzTableScope(
      plan: p,
      columns: p.columns,
      theme: theme,
      textCache: cache,
      textStyle: const TextStyle(),
      textScaler: TextScaler.noScaling,
      horizontal: (body: offset, leading: null, trailing: null),
      style: null,
      columnCacheExtent: 0,
      child: const SizedBox(),
    );
    expect(at(plan).updateShouldNotify(at(plan)), isFalse);
  });

  test('another plan, theme, scale or cache extent notifies', () {
    final old = scope();
    expect(
      scope(newPlan: MzColumnPlan(const [])).updateShouldNotify(old),
      isTrue,
    );
    expect(
      scope(newTheme: theme.copyWith(dataRowHeight: 3)).updateShouldNotify(old),
      isTrue,
    );
    expect(
      scope(scaler: const TextScaler.linear(2)).updateShouldNotify(old),
      isTrue,
    );
    expect(scope(cacheExtent: 4).updateShouldNotify(old), isTrue);
  });

  testWidgets('of finds the scope; maybeOf is null outside', (tester) async {
    final offset = ViewportOffset.zero();
    addTearDown(offset.dispose);
    MzTableScope? found;
    MzTableScope? outside;
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          outside = MzTableScope.maybeOf(context);
          return MzTableScope(
            plan: plan,
            columns: plan.columns,
            theme: theme,
            textCache: cache,
            textStyle: const TextStyle(),
            textScaler: TextScaler.noScaling,
            horizontal: (body: offset, leading: null, trailing: null),
            style: null,
            columnCacheExtent: 0,
            child: Builder(
              builder: (context) {
                found = MzTableScope.of(context);
                return const SizedBox();
              },
            ),
          );
        },
      ),
    );
    expect(outside, isNull);
    expect(found?.plan, same(plan));
  });

  testWidgets('planOf builds its dependent again for a new plan only', (
    tester,
  ) async {
    var builds = 0;
    MzColumnPlan? read;
    final child = Builder(
      builder: (context) {
        builds++;
        read = MzTableScope.planOf(context);
        return const SizedBox();
      },
    );
    final offset = ViewportOffset.zero();
    addTearDown(offset.dispose);
    MzTableScope scoped(MzColumnPlan p, MzTableThemeData t) => MzTableScope(
      plan: p,
      columns: p.columns,
      theme: t,
      textCache: cache,
      textStyle: const TextStyle(),
      textScaler: TextScaler.noScaling,
      horizontal: (body: offset, leading: null, trailing: null),
      style: null,
      columnCacheExtent: 0,
      child: child,
    );
    await tester.pumpWidget(scoped(plan, theme));
    expect((builds, read), (1, plan));
    // A new theme (as the table's hover, marks or style change) notifies
    // the rows, not the plan's dependents.
    await tester.pumpWidget(scoped(plan, theme.copyWith(dataRowHeight: 3)));
    expect(builds, 1);
    final other = MzColumnPlan(const [MzColumn(id: 'b')]);
    await tester.pumpWidget(scoped(other, theme));
    expect((builds, read), (2, other));
  });

  testWidgets(
    'horizontalOf, focusModeOf, textCacheOf, and updateShouldNotify',
    (tester) async {
      final plan = MzColumnPlan(const [MzColumn(id: 'a')]);
      final cache1 = MzTextCache();
      final cache2 = MzTextCache();
      final off1 = ViewportOffset.zero();
      final off2 = ViewportOffset.zero();
      addTearDown(() {
        cache1.dispose();
        cache2.dispose();
        off1.dispose();
        off2.dispose();
      });
      ViewportOffset? seenOff;
      MzCellFocusMode? seenMode;
      MzTextCache? seenCache;
      Widget build(ViewportOffset off, MzTextCache c) => Directionality(
        textDirection: TextDirection.ltr,
        child: MzTableScope(
          plan: plan,
          columns: plan.columns,
          theme: const MzTableThemeData(),
          textCache: c,
          textStyle: const TextStyle(),
          textScaler: TextScaler.noScaling,
          horizontal: (body: off, leading: null, trailing: null),
          style: null,
          columnCacheExtent: 0,
          child: Builder(
            builder: (context) {
              seenOff = MzTableScope.horizontalOf(context);
              seenMode = MzTableScope.focusModeOf(context);
              seenCache = MzTableScope.textCacheOf(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpWidget(build(off1, cache1));
      expect(seenOff, same(off1));
      expect(seenMode, MzCellFocusMode.none);
      expect(seenCache, same(cache1));
      await tester.pumpWidget(build(off2, cache2));
      expect(seenOff, same(off2));
      expect(seenCache, same(cache2));

      // Change ONLY textCache and ONLY focusMode so updateShouldNotifyDependent
      // reaches both aspects without short-circuiting on horizontal.
      var cacheBuilds = 0;
      var modeBuilds = 0;
      final cursor = MzCellCursor();
      final range = MzCellRangeController();
      final focused = ValueNotifier<bool>(false);
      final highlights = ValueNotifier<bool>(true);
      addTearDown(() {
        cursor.dispose();
        range.dispose();
        focused.dispose();
        highlights.dispose();
      });
      final isolatedChild = Column(
        children: [
          Builder(
            builder: (context) {
              cacheBuilds++;
              seenCache = MzTableScope.textCacheOf(context);
              return const SizedBox.shrink();
            },
          ),
          Builder(
            builder: (context) {
              modeBuilds++;
              seenMode = MzTableScope.focusModeOf(context);
              return const SizedBox.shrink();
            },
          ),
        ],
      );
      Widget buildIsolated(MzTextCache c, MzCellFocusMode mode) =>
          Directionality(
            textDirection: TextDirection.ltr,
            child: MzTableScope(
              plan: plan,
              columns: plan.columns,
              theme: const MzTableThemeData(),
              textCache: c,
              textStyle: const TextStyle(),
              textScaler: TextScaler.noScaling,
              horizontal: (body: off1, leading: null, trailing: null),
              style: null,
              columnCacheExtent: 0,
              cursorMarks: MzCursorRangeMarks(
                cursor: cursor,
                range: range,
                focused: focused,
                highlights: highlights,
                listenable: cursor,
                focusMode: mode,
                rowCount: 1,
                allLeaves: plan.allLeaves,
                shownRowOf: (p) => p.row,
                selectedColor: const Color(0x220000FF),
                focusColor: const Color(0x2200FF00),
              ),
              child: isolatedChild,
            ),
          );
      await tester.pumpWidget(buildIsolated(cache1, MzCellFocusMode.cell));
      expect((cacheBuilds, modeBuilds), (1, 1));
      await tester.pumpWidget(buildIsolated(cache2, MzCellFocusMode.cell));
      expect((cacheBuilds, modeBuilds), (2, 1));
      expect(seenCache, same(cache2));
      await tester.pumpWidget(buildIsolated(cache2, MzCellFocusMode.row));
      expect((cacheBuilds, modeBuilds), (2, 2));
      expect(seenMode, MzCellFocusMode.row);
    },
  );

  testWidgets('capture forwards saving animation and callbacks', (
    tester,
  ) async {
    final offset = ViewportOffset.zero();
    addTearDown(offset.dispose);
    const saving = AlwaysStoppedAnimation<double>(0.5);
    void onSeen() {}
    bool suppressing() => false;
    late MzTableScope captured;

    await tester.pumpWidget(
      MzTableScope(
        plan: plan,
        columns: plan.columns,
        theme: theme,
        textCache: cache,
        textStyle: const TextStyle(),
        textScaler: TextScaler.noScaling,
        horizontal: (body: offset, leading: null, trailing: null),
        style: null,
        columnCacheExtent: 0,
        saving: saving,
        savingReducedMotion: true,
        onSavingCellSeen: onSeen,
        isSuppressingSavingTick: suppressing,
        child: Builder(
          builder: (context) {
            captured =
                MzTableScope.capture(context, const SizedBox()) as MzTableScope;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(captured.saving, same(saving));
    expect(captured.savingReducedMotion, isTrue);
    expect(captured.onSavingCellSeen, same(onSeen));
    expect(captured.isSuppressingSavingTick, same(suppressing));
  });
}
