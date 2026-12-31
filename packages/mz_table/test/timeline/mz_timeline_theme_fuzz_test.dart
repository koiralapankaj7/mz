// Seeded random timeline themes: MzTimelineThemeData's lerp, ==,
// hashCode, copyWith, merge and debugFillProperties cover every field and
// keep the fields apart (changing one field changes nothing else). The
// field list below names every field: a new field goes into it. Moved
// from mz_table's theme fuzz test with the timeline; the checks are
// mz_table's (its support/theme_fuzz.dart).

import 'dart:math';
import 'dart:ui';

import 'package:flutter/src/painting/text_style.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/timeline.dart';

import '../support/fuzz_seeds.dart';
import '../support/theme_fuzz.dart';

const Color Function(Random r) _color = fuzzColor;
const double Function(Random r) _double = fuzzDouble;
const TextStyle Function(Random r) _textStyle = fuzzTextStyle;

Map<Symbol, Object?> _argsMzTimelineStyle(Random r, {bool full = false}) => {
  #gridColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #majorGridColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #weekendColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #todayColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #barColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #barHeight: full || r.nextInt(3) != 0 ? _double(r) : null,
  #barRadius: full || r.nextInt(3) != 0 ? _double(r) : null,
  #barTextStyle: full || r.nextInt(3) != 0 ? _textStyle(r) : null,
  #progressColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #progressTrackColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #baselineColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #headerColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #headerTextStyle: full || r.nextInt(3) != 0 ? _textStyle(r) : null,
  #headerMinorTextStyle: full || r.nextInt(3) != 0 ? _textStyle(r) : null,
  #laneColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #laneTextStyle: full || r.nextInt(3) != 0 ? _textStyle(r) : null,
  #linkColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #linkConflictColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #linkCriticalColor: full || r.nextInt(3) != 0 ? _color(r) : null,
  #linkWidth: full || r.nextInt(3) != 0 ? _double(r) : null,
};

MzTimelineThemeData _genMzTimelineStyle(Random r, {bool full = false}) =>
    Function.apply(
      MzTimelineThemeData.new,
      const [],
      _argsMzTimelineStyle(r, full: full),
    ) as MzTimelineThemeData;

final _fieldsMzTimelineStyle =
    <(Symbol, Object? Function(MzTimelineThemeData))>[
      (#gridColor, (o) => o.gridColor),
      (#majorGridColor, (o) => o.majorGridColor),
      (#weekendColor, (o) => o.weekendColor),
      (#todayColor, (o) => o.todayColor),
      (#barColor, (o) => o.barColor),
      (#barHeight, (o) => o.barHeight),
      (#barRadius, (o) => o.barRadius),
      (#barTextStyle, (o) => o.barTextStyle),
      (#progressColor, (o) => o.progressColor),
      (#progressTrackColor, (o) => o.progressTrackColor),
      (#baselineColor, (o) => o.baselineColor),
      (#headerColor, (o) => o.headerColor),
      (#headerTextStyle, (o) => o.headerTextStyle),
      (#headerMinorTextStyle, (o) => o.headerMinorTextStyle),
      (#laneColor, (o) => o.laneColor),
      (#laneTextStyle, (o) => o.laneTextStyle),
      (#linkColor, (o) => o.linkColor),
      (#linkConflictColor, (o) => o.linkConflictColor),
      (#linkCriticalColor, (o) => o.linkCriticalColor),
      (#linkWidth, (o) => o.linkWidth),
    ];

void main() {
  final seeds = fuzzSeeds(500);
  test('MzTimelineThemeData', () {
    checkThemeFuzz<MzTimelineThemeData>(
      'MzTimelineThemeData',
      gen: _genMzTimelineStyle,
      fields: _fieldsMzTimelineStyle,
      make: MzTimelineThemeData.new,
      seeds: seeds,
      lerp: (a, b, t) => a!.lerp(b, t),
      nullableLerp: false,

      nullable: const {
        #gridColor,
        #majorGridColor,
        #weekendColor,
        #todayColor,
        #barColor,
        #barHeight,
        #barRadius,
        #barTextStyle,
        #progressColor,
        #progressTrackColor,
        #baselineColor,
        #headerColor,
        #headerTextStyle,
        #headerMinorTextStyle,
        #laneColor,
        #laneTextStyle,
        #linkColor,
        #linkConflictColor,
        #linkCriticalColor,
        #linkWidth,
      },
      merge: (a, b) => (a! as dynamic).merge(b),
    );
  });
}
