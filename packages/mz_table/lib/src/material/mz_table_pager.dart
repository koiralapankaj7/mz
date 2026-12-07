import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart'
    show MzTableIconRole, MzTableTokens;

/// Page navigation for a paged table: the page size choice, the rows shown
/// and first / previous / next / last buttons.
///
/// It only reports choices ([onPageChanged], [onPageSizeChanged]); the
/// page's rows come from the caller's data source. Place it under the
/// table.
///
/// A button the keyboard pressed to the first or last page, which turns
/// it off, hands the focus to the button that pages back; the range it
/// shows is a live region, read out as it changes.
class MzTablePager extends StatefulWidget {
  /// Creates a pager on page [page] (0-based) of [totalRows] rows,
  /// [pageSize] per page.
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

  /// The current page, from 0, below [pageCount]: an app whose rows
  /// shrink (a filter) moves its page back itself, as it shows the rows.
  final int page;

  /// Rows per page.
  final int pageSize;

  /// Rows in all pages.
  final int totalRows;

  /// Called with the page to show.
  final ValueChanged<int> onPageChanged;

  /// Page sizes to choose from; no choice when empty.
  final List<int> pageSizes;

  /// Called with the chosen page size.
  final ValueChanged<int>? onPageSizeChanged;

  /// Number of pages (at least 1).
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
  /// The first, previous, next and last page buttons' nodes.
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
    // The buttons that go back (0, 1) and on (2, 3).
    Widget button(int at, MzTableIconRole role, String tooltip, int? target) =>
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
        );
    return DefaultTextStyle(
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
            Semantics(
              liveRegion: true,
              child: Text(words.pageRange(first, end, totalRows)),
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                button(
                  0,
                  MzTableIconRole.firstPage,
                  words.firstPage,
                  page > 0 ? 0 : null,
                ),
                button(
                  1,
                  MzTableIconRole.previousPage,
                  words.previousPage,
                  page > 0 ? page - 1 : null,
                ),
                button(
                  2,
                  MzTableIconRole.nextPage,
                  words.nextPage,
                  page < last ? page + 1 : null,
                ),
                button(
                  3,
                  MzTableIconRole.lastPage,
                  words.lastPage,
                  page < last ? last : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
