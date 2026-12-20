import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meta/meta.dart';
import 'package:mz_table/src/columns/mz_column_type.dart' show MzColumnType;
import 'package:mz_table/src/filtering/mz_table_filtering.dart';
import 'package:mz_table/src/filtering/mz_typed_filter_box.dart';
import 'package:mz_table/src/filtering/mz_value_checklist.dart';
import 'package:mz_table/src/header/mz_header_cell.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/table/mz_table_semantics.dart';
import 'package:mz_table/src/theme/mz_table_slots.dart';

// ============================================================================
// The column menu's Material "Filter…" dialogs
// ============================================================================
//
// The value checklist (the values with a search box, the number of rows of
// each, "(Select all)" and "(Blanks)") and the "contains" dialog of a column
// with too many values to list, on a route (showDialog), as the 1.x table
// showed them; each reports through MzColumnFilterDetails.onChanged and closes
// its route. Ported from the 1.x table
// material/mz_material_value_checklist.dart and mz_material_table_slots .dart
// (the filter dialog).

@internal
void mzPopMaterialDialog(BuildContext context, ModalRoute<dynamic>? route) {
  if (context.mounted && (route?.isCurrent ?? true)) Navigator.pop(context);
}

/// Shows the Material "Filter…" dialog of [details] on the nearest
/// navigator (`MzMaterialTableSlots.showFilterDialog`): the value
/// checklist with values to list, else a "contains" field.
@internal
Future<void> mzShowMaterialFilterDialog(
  BuildContext context,
  MzColumnFilterDetails details,
) {
  final semantics = MzTableSemantics.maybeOf(context);
  final scopeId = MzTableSemantics.scopeIdOf(context);
  return showDialog<void>(
    context: context,
    useRootNavigator: false,
    builder: (_) {
      final Widget dialog = details.values == null || details.checklist == null
          ? _MzFilterDialog(details: details)
          : _MzValueFilterDialog(details: details);
      return semantics != null || scopeId != null
          ? MzTableSemantics(
              resolver: semantics ?? MzTableSemanticsResolver.disabled,
              scopeId: scopeId,
              child: dialog,
            )
          : dialog;
    },
  );
}

// A "contains" field and, when the details list them, a checklist of
// the values; Clear reports an empty input, Apply the form's
// ([MzColumnFilterDetails.inputOf]). The form is the dialog's draft, as a
// `TextField`'s text is, until it applies.
class _MzFilterDialog extends StatefulWidget {
  const _MzFilterDialog({required this.details});

  final MzColumnFilterDetails details;

  @override
  State<_MzFilterDialog> createState() => _MzFilterDialogState();
}

class _MzFilterDialogState extends State<_MzFilterDialog> {
  late final _text = TextEditingController(text: widget.details.query);
  late final Set<Object?> _checked = {...widget.details.checked};
  bool _closed = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _apply(MzColumnFilterInput input) {
    if (_closed) return;
    _closed = true;
    final route = ModalRoute.of(context);
    widget.details.onChanged(input);
    mzPopMaterialDialog(context, route);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.details;
    final s = MzTableLocalizations.of(context);
    return AlertDialog(
      title: Text(d.title),
      scrollable: true,
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            mzWrapTableSemantics(
              context,
              target: (scopeId) => MzTableFilterFieldTarget(
                scopeId: scopeId,
                columnId: d.column.id,
              ),
              child: TextField(
                controller: _text,
                autofocus: true,
                autofillHints: null,
                decoration: InputDecoration(
                  hintText: s.containsHint,
                  hintTextDirection: mzTextDirectionOf(s.containsHint),
                ),
                onSubmitted: (t) => _apply(d.inputOf(t, _checked)),
              ),
            ),
            for (final v in d.values ?? const <Object?>[])
              CheckboxListTile(
                dense: true,
                value: mzFilterSetHas(_checked, v),
                title: Text(d.format(v)),
                onChanged: (on) => setState(
                  () => on ?? false
                      ? _checked.add(v)
                      : mzFilterSetRemove(_checked, v),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => _apply(MzColumnFilterInput(columnId: d.column.id)),
          child: Text(s.clear),
        ),
        TextButton(
          onPressed: () => _apply(d.inputOf(_text.text, _checked)),
          child: Text(s.apply),
        ),
      ],
    );
  }
}

// The height of a value entry at the normal text size: about half of it
// is the label's line, which grows with the text scale (see build).
const double _kEntryExtent = 40;

// The value checklist: a search box over the values, each with its
// count, "(Select all)" over the shown ones and "(Blanks)". The checks
// are the dialog's draft until it applies ([MzColumnFilterDetails.kept]);
// Enter in the search box applies, as Apply does.
class _MzValueFilterDialog extends StatefulWidget {
  const _MzValueFilterDialog({required this.details});

  final MzColumnFilterDetails details;

  @override
  State<_MzValueFilterDialog> createState() => _MzValueFilterDialogState();
}

class _MzValueFilterDialogState extends State<_MzValueFilterDialog> {
  late final _search = TextEditingController(text: widget.details.query)
    ..addListener(_narrow);
  late final Set<Object?> _checked = {...widget.details.checked};

  // Every entry: "(Blanks)" first, then the values in the app's order.
  late final List<MzValueChecklistEntry> _entries = widget.details.entries(
    MzTableLocalizations.of(context).filterBlanks,
  );

  // The entries the search box shows.
  late List<MzValueChecklistEntry> _shown = _matching(_search.text);
  bool _closed = false;

  List<MzValueChecklistEntry> _matching(String text) => [
    for (final entry in _entries)
      if (entry.matches(text)) entry,
  ];

  void _narrow() {
    final shown = _matching(_search.text);
    if (shown.length == _shown.length &&
        shown.indexed.every((e) => identical(e.$2, _shown[e.$1]))) {
      return;
    }
    setState(() => _shown = shown);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  // True when every shown entry is checked, false when none, else null.
  bool? get _allShown {
    if (_shown.isEmpty) return false;
    final n = _shown.where((e) => e.isChecked(_checked)).length;
    return n == _shown.length ? true : (n == 0 ? false : null);
  }

  void _set(Iterable<MzValueChecklistEntry> entries, {required bool checked}) =>
      setState(() {
        for (final e in entries) {
          if (checked) {
            _checked.addAll(e.values);
          } else {
            for (final v in e.values) {
              mzFilterSetRemove(_checked, v);
            }
          }
        }
      });

  void _close(Set<Object?>? kept) {
    if (_closed) return;
    _closed = true;
    final route = ModalRoute.of(context);
    final d = widget.details;
    d.onChanged(MzColumnFilterInput(columnId: d.column.id, values: kept));
    mzPopMaterialDialog(context, route);
  }

  Set<Object?>? get _kept =>
      MzColumnFilterDetails.kept(_entries, _shown, _checked);

  Widget _tile(
    BuildContext context, {
    required String label,
    required bool? checked,
    required ValueChanged<bool?> onChanged,
    int? count,
  }) {
    final theme = Theme.of(context);
    return Builder(
      builder: (context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (focused) {
          if (!focused) return;
          if (context.findRenderObject() case final RenderBox box
              when box.attached && box.hasSize) {
            box.showOnScreen();
          }
        },
        child: CheckboxListTile(
          dense: true,
          tristate: checked == null,
          value: checked,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          onChanged: onChanged,
          title: Row(
            children: [
              Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
              if (count != null)
                Text(
                  MzTableLocalizations.of(context).formatCount(count),
                  key: const ValueKey('mz.valueCount'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = MzTableLocalizations.of(context);
    final theme = Theme.of(context);
    final shown = _shown;
    final all = _allShown;
    // "(Select all)" and up to seven entries without scrolling; more
    // scroll, and only the visible ones are built. Where that does not fit
    // (a landscape phone, the keyboard up, large text) the search field
    // and the buttons still show: the list takes the room left, and the
    // title gives way first ([_MzValueFilterLayout]).
    //
    // The label's half of an entry follows the text scale, so a large
    // label stays inside its entry (and centred on its checkbox).
    final extent =
        _kEntryExtent / 2 +
        MediaQuery.textScalerOf(context).scale(_kEntryExtent / 2);
    final title = widget.details.title;
    final text = theme.textTheme;
    final titleStyle =
        DialogTheme.of(context).titleTextStyle ??
        (theme.useMaterial3 ? text.headlineSmall : text.titleLarge) ??
        const TextStyle();
    return AlertDialog(
      semanticLabel: title,
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      content: SizedBox(
        width: 320,
        child: _MzValueFilterLayout(
          entryExtent: extent,
          children: [
            DefaultTextStyle(style: titleStyle, child: Text(title)),
            mzWrapTableSemantics(
              context,
              target: (scopeId) => MzTableFilterFieldTarget(
                scopeId: scopeId,
                columnId: widget.details.column.id,
              ),
              child: TextField(
                controller: _search,
                autofocus: true,
                autofillHints: null,
                onSubmitted: (_) {
                  if (_shown.isNotEmpty) _close(_kept);
                },
                decoration: InputDecoration(
                  hintText: strings.filterSearchHint,
                  hintTextDirection: mzTextDirectionOf(
                    strings.filterSearchHint,
                  ),
                  prefixIcon: const Icon(Icons.search, size: 18),
                  isDense: true,
                ),
              ),
            ),
            SizedBox(
              height: (math.min(shown.length, 7) + 1) * extent,
              child: shown.isEmpty
                  ? Center(
                      child: Text(
                        'No matching values',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : FocusTraversalGroup(
                      policy: WidgetOrderTraversalPolicy(),
                      child: ListView.builder(
                        primary: false,
                        itemCount: shown.length + 1,
                        itemExtent: extent,
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            final bottom = Divider.createBorderSide(context);
                            return DecoratedBox(
                              position: .foreground,
                              decoration: BoxDecoration(
                                border: Border(bottom: bottom),
                              ),
                              child: _tile(
                                context,
                                label: strings.filterSelectAll,
                                checked: all,
                                onChanged: (_) =>
                                    _set(shown, checked: all != true),
                              ),
                            );
                          }
                          final entry = shown[index - 1];
                          return _tile(
                            context,
                            label: entry.label,
                            checked: entry.isChecked(_checked),
                            count: entry.count,
                            onChanged: (on) =>
                                _set([entry], checked: on ?? false),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => _close(null), child: Text(strings.clear)),
        TextButton(
          onPressed: shown.isEmpty ? null : () => _close(_kept),
          child: Text(strings.apply),
        ),
      ],
    );
  }
}

// The value filter's title, search field and list ([children], in that
// order), from the top, in the height the dialog leaves them beside its
// buttons. With room, each at its own height. Short of it (a landscape
// phone, the keyboard up, large text), the search field always shows
// and, in turn: the space under the field narrows, the list shrinks to
// two and a half entries, the title gives way (with the space above it),
// and the list shrinks to nothing. The list scrolls in what it gets.
class _MzValueFilterLayout extends MultiChildRenderObjectWidget {
  const _MzValueFilterLayout({
    required this.entryExtent,
    required super.children,
  });

  final double entryExtent;

  @override
  _RenderMzValueFilterLayout createRenderObject(BuildContext context) =>
      _RenderMzValueFilterLayout(entryExtent);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMzValueFilterLayout renderObject,
  ) {
    renderObject.entryExtent = entryExtent;
  }
}

class _MzValueFilterSlot extends ContainerBoxParentData<RenderBox> {
  bool shown = true;
}

class _RenderMzValueFilterLayout extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _MzValueFilterSlot>,
        RenderBoxContainerDefaultsMixin<RenderBox, _MzValueFilterSlot> {
  _RenderMzValueFilterLayout(this._entryExtent);

  // The dialog's own spaces: above the title, between it and the field,
  // under the field (before the list) and under the list; the least each
  // narrows to.
  static const double _top = 24;
  static const double _titleGap = 16;
  static const double _fieldGap = 8;
  static const double _bottom = 24;
  static const double _least = 8;

  double get entryExtent => _entryExtent;
  double _entryExtent;
  set entryExtent(double value) {
    if (value == _entryExtent) return;
    _entryExtent = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _MzValueFilterSlot) {
      child.parentData = _MzValueFilterSlot();
    }
  }

  final LayerHandle<ClipRectLayer> _clip = LayerHandle<ClipRectLayer>();
  bool _overflows = false;

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _layout(constraints, dry: true);

  @override
  void performLayout() => size = _layout(constraints, dry: false);

  static _MzValueFilterSlot _slot(RenderBox c) =>
      c.parentData! as _MzValueFilterSlot;

  Size _layout(BoxConstraints constraints, {required bool dry}) {
    final title = firstChild!;
    final field = childAfter(title)!;
    final list = childAfter(field)!;
    final w = constraints.maxWidth;
    final loose = BoxConstraints(maxWidth: w);
    Size sizeOf(RenderBox child, BoxConstraints c) => dry
        ? child.getDryLayout(c)
        : (child..layout(c, parentUsesSize: true)).size;
    final fieldH = sizeOf(field, loose).height;
    final titleH = sizeOf(title, loose).height;
    final listH = list.getDryLayout(loose).height;
    final room = constraints.maxHeight;
    var (top, fieldGap, bottom, showTitle) = (_top, _fieldGap, _bottom, true);
    double used() =>
        top + (showTitle ? titleH + _titleGap : 0) + fieldH + fieldGap + bottom;
    if (room - used() < listH) {
      fieldGap = bottom = _least;
      if (room - used() < math.min(listH, 2.5 * _entryExtent)) {
        showTitle = false;
        top = _least;
      }
    }
    final listSize = sizeOf(
      list,
      BoxConstraints.tightFor(
        width: w,
        height: (room - used()).clamp(0.0, listH),
      ),
    );
    if (!dry) {
      var y = top;
      _slot(title)
        ..shown = showTitle
        ..offset = Offset(0, y);
      if (showTitle) y += titleH + _titleGap;
      _slot(field).offset = Offset(0, y);
      _slot(list).offset = Offset(0, y + fieldH + fieldGap);
    }
    final h = used() + listSize.height;
    final result = constraints.constrain(Size(w, h));
    if (!dry) _overflows = h > result.height;
    return result;
  }

  void _paintChildren(PaintingContext context, Offset offset) {
    for (var c = firstChild; c != null; c = childAfter(c)) {
      if (_slot(c).shown) context.paintChild(c, offset + _slot(c).offset);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) {
      _clip.layer = null;
      return;
    }
    if (_overflows) {
      _clip.layer = context.pushClipRect(
        needsCompositing,
        offset,
        Offset.zero & size,
        _paintChildren,
        oldLayer: _clip.layer,
      );
      return;
    }
    _clip.layer = null;
    _paintChildren(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    for (var c = lastChild; c != null; c = childBefore(c)) {
      if (!_slot(c).shown) continue;
      if (result.addWithPaintOffset(
        offset: _slot(c).offset,
        position: position,
        hitTest: (r, p) => c!.hitTest(r, position: p),
      )) {
        return true;
      }
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (var c = firstChild; c != null; c = childAfter(c)) {
      if (_slot(c).shown) visitor(c);
    }
  }
}

// ============================================================================
// Material typed filter boxes and the "Filter…" box dialog
// ============================================================================
//
// A dense text field's look around the table's typed box (text, number,
// date), with an error icon for text the app could not read and a date
// range picker for a date box; and the column menu's dialog with the
// column's box. Each reports an MzColumnFilterInput; nothing is parsed
// here. Ported from the 1.x table material/mz_material_filter_field.dart.

/// The Material look of a typed filter box (`MzMaterialTableSlots
/// .filterBox`): a dense, borderless [InputDecorator] around the box's
/// text, with the hint, an error icon while the app cannot read the text
/// and, for a date box, a button that picks a date range and reports it
/// as the input's `min` and `max`.
@internal
Widget mzMaterialFilterBox(BuildContext context, MzFilterBoxDetails details) {
  final strings = MzTableLocalizations.of(context);
  final field = details.field;
  final suffix = [
    if (field.invalid)
      // The box's semantics say it; the icon is for the eye.
      Tooltip(
        message: strings.invalidFilter,
        excludeFromSemantics: true,
        child: Icon(
          Icons.error_outline,
          size: 16,
          color: Theme.of(context).colorScheme.error,
        ),
      ),
    if (field.kind == MzFilterInputKind.date)
      IconButton(
        icon: const Icon(Icons.date_range, size: 16),
        tooltip: strings.pickDateRange,
        visualDensity: VisualDensity.compact,
        onPressed: () => _pickDates(context, field),
      ),
  ];
  final direction = Directionality.of(context);
  return InputDecorator(
    key: ValueKey(direction),
    isEmpty: details.empty,
    textAlign: direction == TextDirection.rtl
        ? TextAlign.right
        : TextAlign.left,
    decoration: InputDecoration(
      isDense: true,
      border: InputBorder.none,
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      hintText: details.hint,
      hintTextDirection: mzTextDirectionOf(details.hint),
      hintMaxLines: 1,
      suffixIconConstraints: const BoxConstraints(),
      suffixIcon: switch (suffix) {
        [] => null,
        [final one] => one,
        _ => Row(mainAxisSize: MainAxisSize.min, children: suffix),
      },
    ),
    child: details.child,
  );
}

Future<void> _pickDates(BuildContext context, MzColumnFilterField field) async {
  final (first, last) = (DateTime(1900), DateTime(2100));
  DateTime clamp(DateTime d) =>
      d.isBefore(first) ? first : (d.isAfter(last) ? last : d);
  DateTimeRange? initial;
  if (field.input case MzColumnFilterInput(
    min: final DateTime start,
    max: final DateTime end,
  )) {
    final (a, b) = (clamp(start), clamp(end));
    initial = a.isAfter(b)
        ? DateTimeRange(start: b, end: a)
        : DateTimeRange(start: a, end: b);
  }
  final range = await showDateRangePicker(
    context: context,
    useRootNavigator: false,
    firstDate: first,
    lastDate: last,
    initialDateRange: initial,
    builder: (context, child) {
      final media = MediaQuery.of(context);
      if (media.size.width >= 460) return child!;
      return MediaQuery(
        data: media.copyWith(textScaler: TextScaler.noScaling),
        child: child!,
      );
    },
  );
  if (range == null || !context.mounted) return;
  field.onChanged(
    MzColumnFilterInput(
      columnId: field.column.id,
      text:
          '${MzColumnType.isoDate(range.start)}..'
          '${MzColumnType.isoDate(range.end)}',
      min: range.start,
      max: range.end,
    ),
  );
}

/// Shows the column menu's "Filter…" dialog of [field] on the nearest
/// navigator (`MzMaterialTableSlots.showFilterBox`): the column's box,
/// which reports as it is used (the dialog stays open), with Clear and
/// Apply; Enter in a typed box closes it, and dismissing without Apply
/// restores the initial filter input.
@internal
Future<void> mzShowMaterialFilterBox(
  BuildContext context,
  MzColumnFilterField field,
) async {
  final initial = field.input;
  var applied = false;
  var dirty = false;
  final semantics = MzTableSemantics.maybeOf(context);
  final scopeId = MzTableSemantics.scopeIdOf(context);
  await showDialog<void>(
    context: context,
    useRootNavigator: false,
    builder: (context) {
      final Widget dialog = Builder(
        builder: (context) {
          final strings = MzTableLocalizations.of(context);
          var closed = false;
          var current = field.input;
          var invalid = field.invalid;
          return StatefulBuilder(
            builder: (context, setState) {
              void finish([MzColumnFilterInput? cleared]) {
                if (closed) return;
                closed = true;
                applied = true;
                final route = ModalRoute.of(context);
                if (cleared != null) {
                  setState(() {
                    current = cleared;
                    invalid = false;
                  });
                  field.onChanged(cleared);
                }
                mzPopMaterialDialog(context, route);
              }

              final live = MzColumnFilterField(
                column: field.column,
                kind: field.kind,
                input: current,
                onChanged: (next) {
                  dirty = true;
                  setState(() {
                    current = next;
                    invalid = false;
                  });
                  field.onChanged(next);
                },
                values: field.values,
                label: field.label,
                invalid: invalid,
              );
              return AlertDialog(
                title: Text(field.column.labelOr(strings.untitledColumn)),
                content: SizedBox(
                  width: 280,
                  child: switch (field.kind) {
                    MzFilterInputKind.text ||
                    MzFilterInputKind.number ||
                    MzFilterInputKind.date => MzTypedFilterBox(
                      field: live,
                      autofocus: true,
                      delay: Duration.zero,
                      onSubmitted: finish,
                    ),
                    _ => switch (mzMaterialFilterInput(live)) {
                      final input? => mzWrapTableSemantics(
                        context,
                        target: (s) => MzTableFilterFieldTarget(
                          scopeId: s,
                          columnId: field.column.id,
                        ),
                        child: input,
                      ),
                      null => const SizedBox.shrink(),
                    },
                  },
                ),
                actions: [
                  TextButton(
                    onPressed: () =>
                        finish(MzColumnFilterInput(columnId: field.column.id)),
                    child: Text(strings.clear),
                  ),
                  TextButton(onPressed: finish, child: Text(strings.apply)),
                ],
              );
            },
          );
        },
      );
      return semantics != null || scopeId != null
          ? MzTableSemantics(
              resolver: semantics ?? MzTableSemanticsResolver.disabled,
              scopeId: scopeId,
              child: dialog,
            )
          : dialog;
    },
  );
  if (!applied && dirty && context.mounted) {
    field.onChanged(initial ?? MzColumnFilterInput(columnId: field.column.id));
  }
}

// ============================================================================
// Material set and boolean filter boxes
// ============================================================================
//
// A checklist menu for set boxes and an any / yes / no dropdown for
// boolean boxes, in the filter row (MzTableFiltering.inputBuilder,
// MzMaterialTableSlots.filterInput); each reports what it holds as an
// MzColumnFilterInput. Ported from the 1.x table
// material/mz_material_filter_inputs.dart.

const _kFilterInputPadding = EdgeInsets.symmetric(horizontal: 8);

Widget _filterLabel(String label) => MzHeaderPartsLabel(
  child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
);

/// The Material box of [field] for a set or boolean column, null for the
/// other kinds (the filter row keeps its own typed box for them).
@internal
Widget? mzMaterialFilterInput(MzColumnFilterField field) =>
    switch (field.kind) {
      MzFilterInputKind.set => MzFilterSetInput(field: field),
      MzFilterInputKind.boolean => MzFilterBooleanInput(field: field),
      _ => null,
    };

/// The set (multi-select) filter box: a button opening a checklist of the
/// column's values ([MzColumnFilterField.values], read as it opens).
///
/// It reports the values left ticked, null when every one is.
@internal
class MzFilterSetInput extends StatefulWidget {
  /// Creates an [MzFilterSetInput] representing the box of [field].
  const MzFilterSetInput({required this.field, super.key});

  /// The column's filter box.
  final MzColumnFilterField field;

  @override
  State<MzFilterSetInput> createState() => _MzFilterSetInputState();
}

mixin _MzScrollDismissMenuMixin<T extends StatefulWidget> on State<T> {
  final MenuController _menu = MenuController();
  Map<ViewportOffset, double>? _scrollOffsets;

  void _attachScrollListeners() {
    _detachScrollListeners();
    final offsets = _scrollOffsets ??= {};
    void watch(ViewportOffset? offset) {
      if (offset == null || offsets.containsKey(offset)) return;
      offsets[offset] = offset.hasPixels ? offset.pixels : 0;
      offset.addListener(_onScroll);
    }

    if (context.getInheritedWidgetOfExactType<MzTableScope>()
        case final scope?) {
      watch(scope.horizontal.body);
      watch(scope.horizontal.leading);
      watch(scope.horizontal.trailing);
    }
    context.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        watch((element.state as ScrollableState).position);
      }
      return true;
    });
  }

  void _detachScrollListeners() {
    final offsets = _scrollOffsets;
    if (offsets == null) return;
    for (final offset in offsets.keys) {
      offset.removeListener(_onScroll);
    }
    offsets.clear();
  }

  void _onScroll() {
    final offsets = _scrollOffsets;
    if (offsets == null) return;
    for (final MapEntry(key: offset, value: initial) in offsets.entries) {
      if (offset.hasPixels && offset.pixels != initial) {
        _detachScrollListeners();
        if (mounted && _menu.isOpen) _menu.close();
        return;
      }
    }
  }

  @override
  void deactivate() {
    _detachScrollListeners();
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    if (_menu.isOpen) _attachScrollListeners();
  }

  @override
  void dispose() {
    _detachScrollListeners();
    super.dispose();
  }
}

class _MzFilterSetInputState extends State<MzFilterSetInput>
    with _MzScrollDismissMenuMixin<MzFilterSetInput> {
  // The offered values, read when the menu opens.
  List<Object?> _values = const [];

  MzColumnFilterField get _field => widget.field;

  void _report(Set<Object?>? values) => _field.onChanged(
    MzColumnFilterInput(columnId: _field.column.id, values: values),
  );

  void _open(MenuController menu) {
    if (menu.isOpen) {
      menu.close();
      return;
    }
    setState(() => _values = _field.values() ?? const []);
    menu.open();
  }

  void _toggle(Object? value, {required bool on}) {
    final kept = <Object?>{...(_field.input?.values ?? _values)};
    on ? kept.add(value) : mzFilterSetRemove(kept, value);
    _report(
      kept.length >= _values.length &&
              _values.every((v) => mzFilterSetHas(kept, v))
          ? null
          : kept,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = MzTableLocalizations.of(context);
    final selected = _field.input?.values;
    String format(Object? value) => mzIsBlankFilterValue(value)
        ? strings.filterBlanks
        : _field.column.format?.call(value) ?? '$value';
    final label = switch (selected) {
      null => strings.filterAll,
      final s when s.length == 1 => format(s.single),
      final s => strings.filterSelected(s.length),
    };
    final allChecked = selected == null
        ? true
        : selected.isEmpty
        ? false
        : _values.isNotEmpty &&
              _values.every((v) => mzFilterSetHas(selected, v))
        ? true
        : null;
    return MenuAnchor(
      controller: _menu,
      onOpen: _attachScrollListeners,
      onClose: _detachScrollListeners,
      menuChildren: [
        CheckboxMenuButton(
          value: allChecked,
          tristate: true,
          closeOnActivate: false,
          onChanged: _values.isEmpty
              ? null
              : (_) => _report((allChecked ?? false) ? const {} : null),
          child: Text(strings.filterAll),
        ),
        for (final value in _values)
          CheckboxMenuButton(
            value: selected == null || mzFilterSetHas(selected, value),
            closeOnActivate: false,
            onChanged: (on) => _toggle(value, on: on ?? false),
            child: Text(format(value)),
          ),
      ],
      builder: (context, menu, _) => Semantics(
        label: _field.label,
        button: true,
        child: InkWell(
          onTap: () => _open(menu),
          child: Padding(
            padding: _kFilterInputPadding,
            child: MzHeaderPartsClip(
              child: Row(
                children: [
                  Expanded(child: _filterLabel(label)),
                  const Icon(Icons.arrow_drop_down, size: 18),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The boolean filter box: any, yes or no.
@internal
class MzFilterBooleanInput extends StatefulWidget {
  /// Creates an [MzFilterBooleanInput] representing the box of [field].
  const MzFilterBooleanInput({required this.field, super.key});

  /// The column's filter box.
  final MzColumnFilterField field;

  @override
  State<MzFilterBooleanInput> createState() => _MzFilterBooleanInputState();
}

class _MzFilterBooleanInputState extends State<MzFilterBooleanInput>
    with _MzScrollDismissMenuMixin<MzFilterBooleanInput> {
  MzColumnFilterField get _field => widget.field;

  void _report(bool? value) => _field.onChanged(
    MzColumnFilterInput(
      columnId: _field.column.id,
      values: value == null ? null : {value},
    ),
  );

  @override
  Widget build(BuildContext context) {
    final strings = MzTableLocalizations.of(context);
    final current = switch (_field.input?.values) {
      final values? when values.length == 1 && values.single is bool =>
        values.single! as bool,
      _ => null,
    };
    final label = switch (current) {
      null => strings.filterAll,
      true => strings.filterYes,
      false => strings.filterNo,
    };
    return MenuAnchor(
      controller: _menu,
      onOpen: _attachScrollListeners,
      onClose: _detachScrollListeners,
      menuChildren: [
        for (final (v, text) in [
          (null, strings.filterAll),
          (true, strings.filterYes),
          (false, strings.filterNo),
        ])
          MenuItemButton(
            onPressed: () => _report(v),
            child: _filterLabel(text),
          ),
      ],
      builder: (context, menu, _) => Semantics(
        label: _field.label,
        button: true,
        child: InkWell(
          onTap: () => menu.isOpen ? menu.close() : menu.open(),
          child: Padding(
            padding: _kFilterInputPadding,
            child: MzHeaderPartsClip(
              child: Row(
                children: [
                  Expanded(child: _filterLabel(label)),
                  const Icon(Icons.arrow_drop_down, size: 18),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
