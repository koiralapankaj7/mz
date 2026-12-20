/// @docImport 'package:flutter/semantics.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSemanticsAnnotation;
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/table/mz_table_semantics.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart'
    show MzTableIconRole, MzTableTokens;

/// Material pagination bar displaying a page-size selector, current row range,
/// and first/previous/next/last navigation controls.
///
/// This widget is stateless with respect to row data: it reports user choices
/// via [onPageChanged] and [onPageSizeChanged], while the caller supplies the
/// slice of rows shown in the accompanying [MzTable]. Requires a [Material]
/// ancestor.
///
/// For accessibility, the displayed row range is marked as a live region
/// ([SemanticsProperties.liveRegion]) so screen readers announce page changes.
/// When a keyboard-focused navigation button reaches the first or last page
/// and becomes disabled, focus moves automatically to the adjacent button that
/// navigates in the opposite direction.
///
/// ```dart
/// MzTablePager(
///   page: currentPage,
///   pageSize: pageSize,
///   totalRows: allOrders.length,
///   pageSizes: const [25, 50, 100],
///   onPageChanged: (nextPage) => setState(() => currentPage = nextPage),
///   onPageSizeChanged: (nextSize) => setState(() {
///     pageSize = nextSize;
///     currentPage = 0;
///   }),
/// )
/// ```
///
/// See also:
///
///  * [MzTableLocalizations], which supplies the pager labels, button
///    tooltips, and range formatting.
///  * [MzTableTokens], which supplies the pager's typography, colors, spacing,
///    and navigation icons.
class MzTablePager extends StatefulWidget {
  /// Creates an [MzTablePager] for zero-based [page] of [totalRows] rows with
  /// [pageSize] rows per page.
  ///
  /// Asserts that [pageSize] is positive, [page] and [totalRows] are
  /// non-negative, and either `page == 0` or `page * pageSize < totalRows`.
  const MzTablePager({
    required this.page,
    required this.pageSize,
    required this.totalRows,
    required this.onPageChanged,
    super.key,
    this.pageSizes = const [],
    this.onPageSizeChanged,
  }) : assert(pageSize > 0, 'pageSize must be positive, got $pageSize'),
       assert(page >= 0, 'page must not be negative, got $page'),
       assert(totalRows >= 0, 'totalRows must not be negative, got $totalRows'),
       assert(
         page == 0 || page * pageSize < totalRows,
         'page must be below the page count, got $page of $totalRows rows '
         'by $pageSize',
       );

  /// The zero-based index of the currently displayed page.
  ///
  /// Must be non-negative and strictly less than [pageCount] (or `0` when
  /// [totalRows] is `0`). Callers are responsible for clamping [page] when
  /// [totalRows] shrinks (for example, after applying a filter).
  final int page;

  /// The number of rows displayed per page; must be strictly positive.
  final int pageSize;

  /// The total number of rows across all pages; must be non-negative.
  final int totalRows;

  /// Callback that is called with the zero-based target page index when a
  /// navigation button is activated.
  final ValueChanged<int> onPageChanged;

  /// The selectable page-size options displayed in the rows-per-page dropdown.
  ///
  /// Duplicate and non-positive values are ignored. The dropdown is shown only
  /// when [onPageSizeChanged] is non-null and at least one positive size is
  /// provided. Defaults to an empty list.
  final List<int> pageSizes;

  /// Callback that is called with the newly selected page size from
  /// [pageSizes].
  ///
  /// Defaults to `null`, which hides the page-size dropdown.
  final ValueChanged<int>? onPageSizeChanged;

  /// The total number of pages required to display [totalRows] at [pageSize]
  /// rows per page (always at least `1`).
  int get pageCount =>
      pageSize <= 0 ? 1 : math.max(1, (totalRows + pageSize - 1) ~/ pageSize);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IntProperty('page', page))
      ..add(IntProperty('pageSize', pageSize))
      ..add(IntProperty('totalRows', totalRows))
      ..add(
        IterableProperty('pageSizes', pageSizes, defaultValue: const <int>[]),
      );
  }

  @override
  State<MzTablePager> createState() => _MzTablePagerState();
}

class _MzTablePagerState extends State<MzTablePager> {
  // Focus nodes for the first, previous, next, and last page buttons.
  final List<FocusNode> _nodes = [for (var i = 0; i < 4; i++) FocusNode()];
  ({int from, int to, int target})? _pendingFocus;

  @override
  void didUpdateWidget(MzTablePager oldWidget) {
    super.didUpdateWidget(oldWidget);
    final pending = _pendingFocus;
    if (pending == null) return;
    _pendingFocus = null;
    if (widget.page == oldWidget.page ||
        widget.page != pending.target ||
        !_nodes[pending.from].hasFocus) {
      return;
    }
    final canEnable =
        (pending.to < 2 && widget.page > 0) ||
        (pending.to >= 2 && widget.page < widget.pageCount - 1);
    if (canEnable) {
      _nodes[pending.to]
        ..canRequestFocus = true
        ..requestFocus();
    }
  }

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    assert(debugCheckHasMaterial(context), 'MzTablePager needs a Material');
    final MzTablePager(
      :page,
      :pageSize,
      :totalRows,
      :pageSizes,
      :onPageChanged,
      :onPageSizeChanged,
    ) = widget;
    final pageCount = widget.pageCount;
    final tokens = MzTableTokens.of(context);
    final words = MzTableLocalizations.of(context);
    final style = tokens.typography.label ?? DefaultTextStyle.of(context).style;
    final color = tokens.colors.onSurface;
    final last = pageCount - 1;
    final first = totalRows == 0 ? 0 : page * pageSize + 1;
    final end = math.min(totalRows, (page + 1) * pageSize);
    final resolver = MzTableSemantics.maybeOf(context);
    final scopeId = MzTableSemantics.scopeIdOf(context);
    final hasSemantics = resolver != null && !resolver.isDisabled;
    Widget wrap(MzTablePagerControl control, Widget child) => hasSemantics
        ? MzSemanticsAnnotation<MzTableSemanticTarget>(
            resolver: resolver,
            target: MzTablePagerTarget(scopeId: scopeId, control: control),
            child: child,
          )
        : child;
    // The buttons that go back (0, 1) and on (2, 3).
    Widget button(
      int at,
      MzTablePagerControl control,
      MzTableIconRole role,
      String tooltip,
      int? target,
    ) => wrap(
      control,
      IconButton(
        focusNode: _nodes[at],
        tooltip: tooltip,
        onPressed: target == null
            ? null
            : () {
                // At the end this way the button turns off: the focus
                // goes to the one beside it that pages the other way.
                final other = at < 2 ? 2 : 1;
                if (_nodes[at].hasFocus &&
                    target == (at < 2 ? 0 : last) &&
                    last > 0) {
                  if (_nodes[other].canRequestFocus) {
                    _nodes[other].requestFocus();
                  } else {
                    // On a 2-page table, the opposite button is disabled
                    // until onPageChanged rebuilds with the new page.
                    _pendingFocus = (from: at, to: other, target: target);
                  }
                }
                onPageChanged(target);
              },
        icon: tokens.icons.widget(
          context,
          role,
          color: target == null ? color.withValues(alpha: 0.38) : color,
        ),
      ),
    );
    return wrap(
      MzTablePagerControl.pager,
      DefaultTextStyle(
        style: style.copyWith(color: color),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: tokens.spacing),
          child: Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: tokens.spacing * 2,
            children: [
              if (onPageSizeChanged != null)
                if ([
                      for (final s in pageSizes.toSet())
                        if (s > 0) s,
                    ]
                    case final sizes when sizes.isNotEmpty)
                  wrap(
                    MzTablePagerControl.pageSize,
                    MergeSemantics(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: tokens.spacing,
                        children: [
                          Text(words.rowsPerPage),
                          DropdownButton<int>(
                            value: sizes.contains(pageSize) ? pageSize : null,
                            underline: const SizedBox.shrink(),
                            items: [
                              for (final s in sizes)
                                DropdownMenuItem(
                                  value: s,
                                  child: Text(words.formatCount(s)),
                                ),
                            ],
                            onChanged: (s) {
                              if (s != null) onPageSizeChanged(s);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
              MzSemanticsAnnotation<MzTableSemanticTarget>(
                resolver: resolver,
                target: MzTablePagerTarget(
                  scopeId: scopeId,
                  control: MzTablePagerControl.summary,
                ),
                describeBase: (config) {
                  config.liveRegion = true;
                },
                child: Text(words.pageRange(first, end, totalRows)),
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  button(
                    0,
                    MzTablePagerControl.first,
                    MzTableIconRole.firstPage,
                    words.firstPage,
                    page > 0 ? 0 : null,
                  ),
                  button(
                    1,
                    MzTablePagerControl.previous,
                    MzTableIconRole.previousPage,
                    words.previousPage,
                    page > 0 ? page - 1 : null,
                  ),
                  button(
                    2,
                    MzTablePagerControl.next,
                    MzTableIconRole.nextPage,
                    words.nextPage,
                    page < last ? page + 1 : null,
                  ),
                  button(
                    3,
                    MzTablePagerControl.last,
                    MzTableIconRole.lastPage,
                    words.lastPage,
                    page < last ? last : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
