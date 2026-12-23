@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _stripComments(String source) => source
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .split('\n')
    .map((line) {
      final at = line.indexOf('//');
      return at < 0 ? line : line.substring(0, at);
    })
    .join('\n');

void main() {
  test(
    'lib/ has zero Material, Cupertino, mz_collection, or mz_table imports',
    () {
      final forbidden = <String>[
        'package:flutter/material.dart',
        'package:flutter/cupertino.dart',
        'package:mz_collection/',
        'package:mz_table/',
        'package:material_ui/',
        'package:cupertino_ui/',
      ];
      final files = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));

      final violations = <String>[];
      for (final file in files) {
        final code = _stripComments(file.readAsStringSync());
        for (final banned in forbidden) {
          if (code.contains(banned)) {
            violations.add('${file.path} imports $banned');
          }
        }
      }
      expect(violations, isEmpty);
    },
  );

  test('layout_engine.dart is strictly pure Dart (zero Flutter/dart:ui)', () {
    final code = _stripComments(
      File('lib/src/layout_engine.dart').readAsStringSync(),
    );
    expect(code, isNot(contains('package:flutter/')));
    expect(code, isNot(contains('dart:ui')));
    expect(code, isNot(contains('package:mz_slivers/')));
  });

  test('lib/ has zero frame scheduling workarounds or mutable statics', () {
    const patterns = <String, String>{
      'addPostFrameCallback': r'\baddPostFrameCallback\b',
      'scheduleFrameCallback': r'\bscheduleFrameCallback\b',
      'addPersistentFrameCallback': r'\baddPersistentFrameCallback\b',
      'SchedulerBinding': r'\bSchedulerBinding\b',
      'scheduleMicrotask': r'\bscheduleMicrotask\b',
      'Future.microtask': r'\bFuture\s*\.\s*microtask\b',
      'Future.delayed': r'\bFuture\s*(<[^>]*>)?\s*\.\s*delayed\b',
      'Timer': r'\bTimer\s*(\.\s*(run|periodic)\s*)?\(',
      'Expando': r'\bExpando\b',
      'WeakReference': r'\bWeakReference\b',
    };

    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));

    final violations = <String>[];
    for (final file in files) {
      final code = _stripComments(file.readAsStringSync());
      for (final entry in patterns.entries) {
        if (RegExp(entry.value).hasMatch(code)) {
          violations.add('${file.path} uses ${entry.key}');
        }
      }
    }
    expect(violations, isEmpty);
  });
}
