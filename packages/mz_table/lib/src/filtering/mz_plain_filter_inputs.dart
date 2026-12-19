import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show ViewportOffset;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/filtering/mz_table_filtering.dart';
import 'package:mz_table/src/filtering/mz_value_checklist.dart'
    show mzFilterSetHas, mzFilterSetRemove, mzIsBlankFilterValue;
import 'package:mz_table/src/header/mz_header_cell.dart'
    show MzHeaderPartsClip, MzHeaderPartsLabel;
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/selection/mz_checkbox_column.dart'
    show MzCheckboxPainter, MzCheckboxStyle;
import 'package:mz_table/src/table/mz_table_scope.dart' show MzTableScope;
import 'package:mz_table/src/theme/mz_table_tokens.dart'
    show MzTableColors, MzTableTokens;

// ============================================================================
// Pure-widgets set and boolean filter boxes (zero Material / Cupertino)
// ============================================================================

const _kPlainFilterPadding = EdgeInsets.symmetric(horizontal: 8);
const _kPopupOptionPadding = EdgeInsets.symmetric(horizontal: 10, vertical: 6);

/// Pure-widgets boolean filter box ("All" / "Yes" / "No"), styled from
/// [MzTableTokens] without Material or Cupertino dependencies.
@internal
class MzPlainBooleanFilterBox extends StatelessWidget {
  /// Creates a pure-widgets boolean filter box for [field].
  const MzPlainBooleanFilterBox({required this.field, super.key});

  /// The column's filter field.
  final MzColumnFilterField field;

  bool? get _value => switch (field.input?.values) {
    final values? when values.length == 1 && values.single is bool =>
      values.single! as bool,
    _ => null,
  };

  void _select(bool? value) => field.onChanged(
    MzColumnFilterInput(
      columnId: field.column.id,
      values: value == null ? null : {value},
    ),
  );

  void _cycle() => _select(switch (_value) {
    null => true,
    true => false,
    false => null,
  });

  @override
  Widget build(BuildContext context) {
    final strings = MzTableLocalizations.of(context);
    final current = _value;
    final label = switch (current) {
      null => strings.filterAll,
      true => strings.filterYes,
      false => strings.filterNo,
    };
    return _MzPlainFilterPopup(
      semanticLabel: field.label,
      label: label,
      active: current != null,
      invalid: field.invalid,
      onActivateWithoutOverlay: _cycle,
      popupBuilder: (context, close) {
        final tokens = MzTableTokens.of(context);
        final colors = tokens.colors;
        final style = (tokens.typography.body ?? const TextStyle()).copyWith(
          color: colors.onSurface,
        );
        final options = <(bool?, String)>[
          (null, strings.filterAll),
          (true, strings.filterYes),
          (false, strings.filterNo),
        ];
        return Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            for (final (value, text) in options)
              _MzPlainFilterOption(
                autofocus: value == current,
                selected: value == current,
                colors: colors,
                onActivate: () {
                  _select(value);
                  close();
                },
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: value == current
                          ? CustomPaint(
                              painter: _MzCheckPainter(color: colors.primary),
                            )
                          : null,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        text,
                        maxLines: 1,
                        overflow: .ellipsis,
                        textDirection: mzTextDirectionOf(text),
                        style: style,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Pure-widgets set (multi-select) filter box, styled from [MzTableTokens]
/// without Material or Cupertino dependencies.
@internal
class MzPlainSetFilterBox extends StatelessWidget {
  /// Creates a pure-widgets set filter box for [field].
  const MzPlainSetFilterBox({required this.field, super.key});

  /// The column's filter field.
  final MzColumnFilterField field;

  void _report(Set<Object?>? values) => field.onChanged(
    MzColumnFilterInput(columnId: field.column.id, values: values),
  );

  void _toggleValue(List<Object?> values, Object? value, {required bool on}) {
    final kept = <Object?>{...(field.input?.values ?? values)};
    on ? kept.add(value) : mzFilterSetRemove(kept, value);
    _report(
      kept.length >= values.length &&
              values.every((v) => mzFilterSetHas(kept, v))
          ? null
          : kept,
    );
  }

  void _cycleWithoutOverlay() {
    final values = field.values() ?? const [];
    if (values.isEmpty) return;
    final selected = field.input?.values;
    if (selected == null) {
      _report({values.first});
      return;
    }
    if (selected.length == 1) {
      final index = values.indexOf(selected.single);
      if (index >= 0 && index + 1 < values.length) {
        _report({values[index + 1]});
        return;
      }
    }
    _report(null);
  }

  @override
  Widget build(BuildContext context) {
    final strings = MzTableLocalizations.of(context);
    final selected = field.input?.values;
    String format(Object? value) => mzIsBlankFilterValue(value)
        ? strings.filterBlanks
        : field.column.format?.call(value) ?? '$value';
    final label = switch (selected) {
      null => strings.filterAll,
      final s when s.length == 1 => format(s.single),
      final s => strings.filterSelected(s.length),
    };
    return _MzPlainFilterPopup(
      semanticLabel: field.label,
      label: label,
      active: selected != null,
      invalid: field.invalid,
      onActivateWithoutOverlay: _cycleWithoutOverlay,
      popupBuilder: (context, _) {
        final tokens = MzTableTokens.of(context);
        final colors = tokens.colors;
        final style = (tokens.typography.body ?? const TextStyle()).copyWith(
          color: colors.onSurface,
        );
        final values = field.values() ?? const [];
        final allChecked = selected == null
            ? true
            : selected.isEmpty
            ? false
            : values.isNotEmpty && values.every(selected.contains)
            ? true
            : null;
        final checkStyle = MzCheckboxStyle(
          activeColor: colors.primary,
          checkColor: colors.onPrimary,
          borderColor: Color.lerp(colors.surface, colors.onSurface, 0.6),
        );
        return Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            _MzPlainFilterOption(
              autofocus: true,
              selected: false,
              enabled: values.isNotEmpty,
              colors: colors,
              onActivate: values.isEmpty
                  ? null
                  : () => _report((allChecked ?? false) ? const {} : null),
              child: Row(
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CustomPaint(
                      painter: MzCheckboxPainter(
                        value: allChecked,
                        style: checkStyle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      strings.filterAll,
                      maxLines: 1,
                      overflow: .ellipsis,
                      textDirection: mzTextDirectionOf(strings.filterAll),
                      style: style,
                    ),
                  ),
                ],
              ),
            ),
            if (values.isNotEmpty) Container(height: 1, color: colors.outline),
            for (final value in values)
              _MzPlainFilterOption(
                selected: false,
                colors: colors,
                onActivate: () => _toggleValue(
                  values,
                  value,
                  on: !(selected == null || mzFilterSetHas(selected, value)),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CustomPaint(
                        painter: MzCheckboxPainter(
                          value:
                              selected == null ||
                              mzFilterSetHas(selected, value),
                          style: checkStyle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        format(value),
                        maxLines: 1,
                        overflow: .ellipsis,
                        textDirection: mzTextDirectionOf(format(value)),
                        style: style,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _MzPlainFilterPopup extends StatefulWidget {
  const _MzPlainFilterPopup({
    required this.semanticLabel,
    required this.label,
    required this.active,
    required this.invalid,
    required this.onActivateWithoutOverlay,
    required this.popupBuilder,
  });

  final String semanticLabel;
  final String label;
  final bool active;
  final bool invalid;
  final VoidCallback onActivateWithoutOverlay;
  final Widget Function(BuildContext context, VoidCallback close) popupBuilder;

  @override
  State<_MzPlainFilterPopup> createState() => _MzPlainFilterPopupState();
}

class _MzPlainFilterPopupState extends State<_MzPlainFilterPopup> {
  final _portal = OverlayPortalController(debugLabel: 'mz_table filter popup');
  final _focusNode = FocusNode(debugLabel: 'MzTable filter box');
  final Map<ViewportOffset, double> _scrollOffsets = {};
  bool _focused = false;
  bool _hovered = false;
  bool _open = false;

  void _attachScrollListeners() {
    _detachScrollListeners();
    void watch(ViewportOffset? offset) {
      if (offset == null || _scrollOffsets.containsKey(offset)) return;
      _scrollOffsets[offset] = offset.hasPixels ? offset.pixels : 0;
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
    for (final offset in _scrollOffsets.keys) {
      offset.removeListener(_onScroll);
    }
    _scrollOffsets.clear();
  }

  void _onScroll() {
    for (final MapEntry(key: offset, value: initial)
        in _scrollOffsets.entries) {
      if (offset.hasPixels && offset.pixels != initial) {
        _close(refocus: false);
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
    if (_open) _attachScrollListeners();
  }

  @override
  void dispose() {
    _detachScrollListeners();
    _focusNode.dispose();
    super.dispose();
  }

  void _close({bool refocus = true}) {
    if (!_open) return;
    _detachScrollListeners();
    if (_portal.isShowing) _portal.hide();
    if (mounted) setState(() => _open = false);
    if (refocus && mounted) _focusNode.requestFocus();
  }

  void _activate() {
    _focusNode.requestFocus();
    if (Overlay.maybeOf(context) == null) {
      widget.onActivateWithoutOverlay();
      return;
    }
    if (_open) {
      _close(refocus: false);
    } else {
      _attachScrollListeners();
      _portal.show();
      setState(() => _open = true);
    }
  }

  KeyEventResult _onTriggerKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return .ignored;
    final key = event.logicalKey;
    if (key == .enter || key == .numpadEnter || key == .space) {
      _activate();
      return .handled;
    }
    if (key == .escape && _open) {
      _close();
      return .handled;
    }
    return .ignored;
  }

  KeyEventResult _onPopupKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return .ignored;
    final key = event.logicalKey;
    if (key == .escape) {
      _close();
      return .handled;
    }
    if (key == .arrowLeft || key == .arrowRight) {
      return .handled;
    }
    if (key == .arrowDown || key == .arrowUp || key == .home || key == .end) {
      final items = node.traversalDescendants.toList();
      if (items.isNotEmpty) {
        final primary = FocusManager.instance.primaryFocus;
        final current = primary == null ? -1 : items.indexOf(primary);
        final next = switch (key) {
          .home => 0,
          .end => items.length - 1,
          .arrowDown => current < 0 ? 0 : (current + 1) % items.length,
          _ =>
            current < 0
                ? items.length - 1
                : (current - 1 + items.length) % items.length,
        };
        items[next]
          ..requestFocus()
          ..context?.findRenderObject()?.showOnScreen();
      }
      return .handled;
    }
    return .ignored;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = MzTableTokens.of(context);
    final colors = tokens.colors;
    final baseStyle = tokens.typography.body ?? const TextStyle();
    final textColor = widget.invalid
        ? colors.error
        : widget.active
        ? colors.onSurface
        : colors.onSurface.withValues(alpha: 0.7);
    final fill = _open || _focused
        ? colors.focus
        : _hovered
        ? colors.hover
        : null;
    final borderColor = widget.invalid
        ? colors.error
        : _open || _focused
        ? colors.primary
        : null;
    final hasOverlay = Overlay.maybeOf(context) != null;

    Widget trigger = Semantics(
      label: widget.semanticLabel,
      value: widget.label,
      button: true,
      enabled: true,
      onTap: _activate,
      child: Focus(
        focusNode: _focusNode,
        onFocusChange: (has) => setState(() => _focused = has),
        onKeyEvent: _onTriggerKey,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: .opaque,
            onTap: _activate,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                border: borderColor == null
                    ? null
                    : Border.all(color: borderColor),
                borderRadius: BorderRadius.circular(tokens.radii.small),
              ),
              child: Padding(
                padding: _kPlainFilterPadding,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: MzHeaderPartsClip(
                    child: Row(
                      children: [
                        Expanded(
                          child: MzHeaderPartsLabel(
                            child: Text(
                              widget.label,
                              maxLines: 1,
                              overflow: .ellipsis,
                              textScaler: mzFieldTextScalerOf(context),
                              textDirection: mzTextDirectionOf(widget.label),
                              style: baseStyle.copyWith(color: textColor),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        CustomPaint(
                          size: const Size(10, 6),
                          painter: _MzChevronPainter(
                            color: textColor,
                            expanded: _open,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (hasOverlay) {
      final direction = Directionality.of(context);
      trigger = OverlayPortal.overlayChildLayoutBuilder(
        controller: _portal,
        overlayChildBuilder: (overlayContext, info) {
          final anchor = MatrixUtils.transformRect(
            info.childPaintTransform,
            Offset.zero & info.childSize,
          );
          final radius = BorderRadius.circular(tokens.radii.small);
          return Stack(
            children: [
              Positioned.fill(
                child: Listener(
                  behavior: .translucent,
                  onPointerDown: (event) {
                    if (!anchor.contains(event.localPosition)) {
                      _close(refocus: false);
                    }
                  },
                ),
              ),
              Positioned.fill(
                child: CustomSingleChildLayout(
                  delegate: _MzFilterPopupLayout(
                    anchor: anchor,
                    direction: direction,
                  ),
                  child: Directionality(
                    textDirection: direction,
                    child: FocusTraversalGroup(
                      policy: WidgetOrderTraversalPolicy(),
                      child: FocusScope(
                        autofocus: true,
                        onKeyEvent: _onPopupKey,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.surface,
                            border: Border.all(color: colors.outline),
                            borderRadius: radius,
                            boxShadow: [
                              BoxShadow(
                                color: colors.shadow.withValues(alpha: 0.16),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: radius,
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: widget.popupBuilder(
                                overlayContext,
                                _close,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
        child: trigger,
      );
    }

    return trigger;
  }
}

class _MzPlainFilterOption extends StatefulWidget {
  const _MzPlainFilterOption({
    required this.selected,
    required this.colors,
    required this.onActivate,
    required this.child,
    this.autofocus = false,
    this.enabled = true,
  });

  final bool selected;
  final MzTableColors colors;
  final VoidCallback? onActivate;
  final Widget child;
  final bool autofocus;
  final bool enabled;

  @override
  State<_MzPlainFilterOption> createState() => _MzPlainFilterOptionState();
}

class _MzPlainFilterOptionState extends State<_MzPlainFilterOption> {
  bool _hovered = false;
  bool _focused = false;

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent || !widget.enabled) return .ignored;
    final key = event.logicalKey;
    if (key == .enter || key == .numpadEnter || key == .space) {
      widget.onActivate?.call();
      return .handled;
    }
    return .ignored;
  }

  @override
  Widget build(BuildContext context) {
    final bg = _focused
        ? widget.colors.focus
        : widget.selected
        ? widget.colors.selection
        : _hovered
        ? widget.colors.hover
        : null;
    return Semantics(
      button: true,
      enabled: widget.enabled,
      selected: widget.selected,
      onTap: widget.enabled ? widget.onActivate : null,
      child: Focus(
        autofocus: widget.autofocus,
        canRequestFocus: widget.enabled,
        onFocusChange: (has) => setState(() => _focused = has),
        onKeyEvent: _onKey,
        child: MouseRegion(
          cursor: widget.enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: .opaque,
            onTap: widget.enabled ? widget.onActivate : null,
            child: DecoratedBox(
              decoration: BoxDecoration(color: bg),
              child: Padding(
                padding: _kPopupOptionPadding,
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MzFilterPopupLayout extends SingleChildLayoutDelegate {
  _MzFilterPopupLayout({required this.anchor, required this.direction});

  final Rect anchor;
  final TextDirection direction;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: math.min(math.max(anchor.width, 140), constraints.maxWidth),
        maxWidth: math.min(math.max(anchor.width, 240), constraints.maxWidth),
        maxHeight: math.min(240, math.max(0, constraints.maxHeight - 8)),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final maxX = math.max<double>(0, size.width - childSize.width);
    final rawX = direction == .rtl
        ? anchor.right - childSize.width
        : anchor.left;
    final x = rawX.clamp(0.0, maxX);
    final maxY = math.max<double>(0, size.height - childSize.height);
    final below = anchor.bottom + 2;
    final above = anchor.top - childSize.height - 2;
    final y = below >= 0 && below + childSize.height <= size.height
        ? below
        : above >= 0 && above + childSize.height <= size.height
        ? above
        : below.clamp(0.0, maxY);
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_MzFilterPopupLayout old) =>
      old.anchor != anchor || old.direction != direction;
}

class _MzChevronPainter extends CustomPainter {
  _MzChevronPainter({required this.color, required this.expanded});

  final Color color;
  final bool expanded;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = .stroke
      ..strokeWidth = 1.5
      ..strokeCap = .round
      ..strokeJoin = .round;
    final path = Path();
    if (expanded) {
      path
        ..moveTo(1, size.height - 1)
        ..lineTo(size.width / 2, 1)
        ..lineTo(size.width - 1, size.height - 1);
    } else {
      path
        ..moveTo(1, 1)
        ..lineTo(size.width / 2, size.height - 1)
        ..lineTo(size.width - 1, 1);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_MzChevronPainter old) =>
      old.color != color || old.expanded != expanded;
}

class _MzCheckPainter extends CustomPainter {
  _MzCheckPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = .stroke
      ..strokeWidth = 1.8
      ..strokeCap = .round
      ..strokeJoin = .round;
    final path = Path()
      ..moveTo(size.width * 0.2, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.75)
      ..lineTo(size.width * 0.82, size.height * 0.28);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_MzCheckPainter old) => old.color != color;
}
