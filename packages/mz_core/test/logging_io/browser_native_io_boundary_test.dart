@TestOn('browser')
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('native filesystem boundary is explicitly unsupported in browsers', () {
    expect(() => Directory.systemTemp, throwsUnsupportedError);
  });
}
