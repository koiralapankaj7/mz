import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test("the skill's reference has every exported name", () {
    final library = File('lib/mz_slivers.dart').readAsStringSync();
    final reference = File(
      'skills/mz-sliver-lazy-layouts/references/api-cheatsheet.md',
    ).readAsStringSync();
    final names = [
      for (final shown in RegExp(
        r"^export '[^']+'\s+show([^;]+);",
        multiLine: true,
      ).allMatches(library))
        for (final name in RegExp(r'\w+').allMatches(shown[1]!)) name[0]!,
    ];

    expect(names, hasLength(greaterThan(90)));
    expect(
      names.where((name) => !RegExp('\\b$name\\b').hasMatch(reference)),
      isEmpty,
    );
  });
}
