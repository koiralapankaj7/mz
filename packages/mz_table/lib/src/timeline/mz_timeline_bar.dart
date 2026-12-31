// What a timeline draws for a row: its bar, the bar's spans and its lane.

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/timeline/mz_time_scale.dart';
import 'package:mz_table/src/timeline/mz_timeline_theme.dart';

const Object _unset = Object();
T? _opt<T>(Object? value, T? current) =>
    identical(value, _unset) ? current : value as T?;
double? _optDouble(Object? value, double? current) =>
    identical(value, _unset) ? current : (value as num?)?.toDouble();

/// The bar of one row on a timeline.
@immutable
class MzTimelineBar with Diagnosticable {
  /// Creates a bar from [start] to [end], both days included.
  MzTimelineBar({
    required this.start,
    required this.end,
    this.label,
    this.color,
    this.progress,
    this.milestone = false,
    this.striped = false,
    this.baselineStart,
    this.baselineEnd,
  }) : assert(
         mzDayOf(end) >= mzDayOf(start),
         'end ($end) must not be before start ($start)',
       ),
       assert(
         progress == null || (progress >= 0 && progress <= 1),
         'progress must be within 0..1, got $progress',
       ),
       assert(
         baselineEnd == null ||
             (baselineStart != null &&
                 mzDayOf(baselineEnd) >= mzDayOf(baselineStart)),
         'baselineEnd needs a baselineStart on or before it',
       );

  /// A milestone: a diamond on [date].
  MzTimelineBar.milestone(DateTime date, {this.label, this.color})
    : start = date,
      end = date,
      progress = null,
      milestone = true,
      striped = false,
      baselineStart = null,
      baselineEnd = null;

  /// The first day.
  final DateTime start;

  /// The last day (included).
  final DateTime end;

  /// Text drawn on the bar, or after it when the bar is too short.
  final String? label;

  /// The bar's colour; [MzTimelineThemeData.barColor] when null.
  final Color? color;

  /// How much is done, 0 to 1; shown as a line along the bar's bottom.
  final double? progress;

  /// Draws a diamond on [start] instead of a bar.
  final bool milestone;

  /// Draws the bar with diagonal stripes (for example, dates that are
  /// estimated or come from the children).
  final bool striped;

  /// The planned first day, drawn as a thin line under the bar.
  final DateTime? baselineStart;

  /// The planned last day; [baselineStart] when null.
  final DateTime? baselineEnd;

  /// A copy with the given fields replaced.
  ///
  /// Pass `null` explicitly for nullable fields ([label], [color], [progress],
  /// [baselineStart], [baselineEnd]) to clear them; omit them to preserve the
  /// current values.
  MzTimelineBar copyWith({
    DateTime? start,
    DateTime? end,
    Object? label = _unset,
    Object? color = _unset,
    Object? progress = _unset,
    bool? milestone,
    bool? striped,
    Object? baselineStart = _unset,
    Object? baselineEnd = _unset,
  }) => MzTimelineBar(
    start: start ?? this.start,
    end: end ?? this.end,
    label: _opt(label, this.label),
    color: _opt(color, this.color),
    progress: _optDouble(progress, this.progress),
    milestone: milestone ?? this.milestone,
    striped: striped ?? this.striped,
    baselineStart: _opt(baselineStart, this.baselineStart),
    baselineEnd: _opt(baselineEnd, this.baselineEnd),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTimelineBar &&
          other.start == start &&
          other.end == end &&
          other.label == label &&
          other.color == color &&
          other.progress == progress &&
          other.milestone == milestone &&
          other.striped == striped &&
          other.baselineStart == baselineStart &&
          other.baselineEnd == baselineEnd;

  @override
  int get hashCode => Object.hash(
    start,
    end,
    label,
    color,
    progress,
    milestone,
    striped,
    baselineStart,
    baselineEnd,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<DateTime>('start', start))
      ..add(DiagnosticsProperty<DateTime>('end', end))
      ..add(StringProperty('label', label, defaultValue: null))
      ..add(ColorProperty('color', color, defaultValue: null))
      ..add(DoubleProperty('progress', progress, defaultValue: null))
      ..add(FlagProperty('milestone', value: milestone, ifTrue: 'milestone'))
      ..add(FlagProperty('striped', value: striped, ifTrue: 'striped'))
      ..add(
        DiagnosticsProperty('baselineStart', baselineStart, defaultValue: null),
      )
      ..add(
        DiagnosticsProperty('baselineEnd', baselineEnd, defaultValue: null),
      );
  }
}

/// A dated span in a header lane, such as a sprint or a release.
@immutable
class MzTimelineSpan with Diagnosticable {
  /// Creates a span from [start] to [end], both days included.
  MzTimelineSpan({
    required this.start,
    required this.end,
    required this.label,
    this.color,
  }) : assert(
         mzDayOf(end) >= mzDayOf(start),
         'end ($end) must not be before start ($start)',
       );

  /// The first day.
  final DateTime start;

  /// The last day (included); the same as [start] for a single-day
  /// marker such as a release.
  final DateTime end;

  /// The text shown in the span.
  final String label;

  /// The span's colour; [MzTimelineThemeData.laneColor] when null.
  final Color? color;

  /// A copy with the given fields replaced.
  ///
  /// Pass `color: null` explicitly to clear [color]; omit it to keep the
  /// current value.
  MzTimelineSpan copyWith({
    DateTime? start,
    DateTime? end,
    String? label,
    Object? color = _unset,
  }) => MzTimelineSpan(
    start: start ?? this.start,
    end: end ?? this.end,
    label: label ?? this.label,
    color: _opt(color, this.color),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTimelineSpan &&
          other.start == start &&
          other.end == end &&
          other.label == label &&
          other.color == color;

  @override
  int get hashCode => Object.hash(start, end, label, color);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<DateTime>('start', start))
      ..add(DiagnosticsProperty<DateTime>('end', end))
      ..add(StringProperty('label', label))
      ..add(ColorProperty('color', color, defaultValue: null));
  }
}

/// A row of dated spans under the header's time units, such as the
/// sprints or the releases of a plan.
@immutable
class MzTimelineLane with Diagnosticable {
  /// Creates a lane, copying [spans] into an unmodifiable list so later caller
  /// mutations cannot violate immutability.
  MzTimelineLane({required this.label, required List<MzTimelineSpan> spans})
    : spans = List<MzTimelineSpan>.unmodifiable(spans);

  /// The lane's name, for showing next to it (for example in the header
  /// of a column beside the timeline).
  final String label;

  /// The spans, in any order.
  final List<MzTimelineSpan> spans;

  /// A copy with the given fields replaced.
  MzTimelineLane copyWith({String? label, List<MzTimelineSpan>? spans}) =>
      MzTimelineLane(label: label ?? this.label, spans: spans ?? this.spans);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTimelineLane &&
          other.label == label &&
          listEquals(other.spans, spans);

  @override
  int get hashCode => Object.hash(label, Object.hashAll(spans));

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(StringProperty('label', label))
      ..add(IterableProperty<MzTimelineSpan>('spans', spans));
  }
}
