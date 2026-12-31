import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mz_table_example/pages/showcase/showcase_widgets.dart';

/// The tag cell: whole chips (text never wraps inside a chip) on at
/// most [maxRows] rows; what does not fit becomes one "+N More" chip whose
/// tooltip lists the rest. Labels longer than [maxLabel] characters end in
/// "…" with the whole label in a tooltip.
class ShowcaseTags extends StatelessWidget {
  const ShowcaseTags({
    required this.tags,
    this.maxRows = 2,
    this.maxLabel = 24,
    super.key,
  });

  final List<String> tags;
  final int maxRows;
  final int maxLabel;

  // The design's tag chip (Figma: Responsive Design, Tags): 32px high,
  // 16px each side, label/large, surface-variant with an outline-variant
  // border and 8px corners; 8px between chips and between rows.
  static const double _spacing = 8;
  static const double _chipHeight = 32;
  static const double _chipPadding = 16;
  static const TextStyle _style = ShowcaseText.label;

  String _label(String tag) => tag.length <= maxLabel
      ? tag
      : '${tag.substring(0, maxLabel - 1).trimRight()}…';

  double _chipWidth(String text, TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width + 2 * _chipPadding + 2;
    painter.dispose();
    return width;
  }

  /// How many tags fit on [maxRows] rows of [width], keeping room for the
  /// "+N More" chip when some do not fit.
  int _fitting(double width, TextStyle style, TextScaler scaler) {
    final widths = [for (final t in tags) _chipWidth(_label(t), style, scaler)];
    int place(int count, {double? reserve}) {
      var row = 0;
      var x = 0.0;
      var placed = 0;
      for (var i = 0; i < count; i++) {
        final w = math.min(widths[i], width);
        final needed = x == 0 ? w : x + _spacing + w;
        final last = row == maxRows - 1;
        final limit = last && reserve != null
            ? width - _spacing - reserve
            : width;
        if (needed <= limit) {
          x = needed;
        } else {
          if (last) return placed;
          row++;
          x = w;
          final newLast = row == maxRows - 1;
          if (newLast && reserve != null && w > width - _spacing - reserve) {
            return placed;
          }
        }
        placed++;
      }
      return placed;
    }

    final all = place(tags.length);
    if (all == tags.length) return all;
    final more = _chipWidth('+ ${tags.length} More', style, scaler);
    return place(tags.length, reserve: more);
  }

  Widget _chip(BuildContext context, String text, {String? tooltip}) {
    final c = ShowcaseColors.of(context);
    final chip = Container(
      height: _chipHeight,
      padding: const EdgeInsets.symmetric(horizontal: _chipPadding),
      decoration: BoxDecoration(
        color: c.surfaceVariant,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.outlineVariant),
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: _style.copyWith(color: c.onSurface),
        ),
      ),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip, child: chip);
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    // Measure with the style the chips really paint with.
    final style = DefaultTextStyle.of(context).style.merge(_style);
    return LayoutBuilder(
      builder: (context, constraints) {
        final shown = _fitting(constraints.maxWidth, style, scaler);
        final hidden = tags.skip(shown).toList();
        return Wrap(
          spacing: _spacing,
          runSpacing: _spacing,
          children: [
            for (final tag in tags.take(shown))
              _chip(
                context,
                _label(tag),
                tooltip: tag.length > maxLabel ? tag : null,
              ),
            if (hidden.isNotEmpty)
              _chip(
                context,
                '+ ${hidden.length} More',
                tooltip: hidden.join(', '),
              ),
          ],
        );
      },
    );
  }
}
