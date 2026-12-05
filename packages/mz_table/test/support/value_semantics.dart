import 'package:flutter_test/flutter_test.dart';

/// Checks the value semantics of an immutable settings class: [base]
/// equals [same] (a distinct instance with the same values) with the same
/// hash code, and differs from each of [changed] (one field changed each,
/// keyed by the field's name).
///
/// Tables compare these values to decide what to rebuild or repaint: an
/// equal value must not count as a change, and a changed field must.
void expectValueSemantics(
  Object base,
  Object same, {
  required Map<String, Object> changed,
}) {
  expect(identical(base, same), isFalse, reason: 'same must be a new value');
  expect(same, base);
  expect(same.hashCode, base.hashCode, reason: 'equal values hash alike');
  for (final MapEntry(key: field, value: other) in changed.entries) {
    expect(other == base, isFalse, reason: 'changing $field');
    expect(base == other, isFalse, reason: 'changing $field (reversed)');
  }
}
