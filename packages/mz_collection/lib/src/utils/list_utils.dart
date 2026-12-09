// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

import 'package:meta/meta.dart';

/// Number of elements shifted by sorted-structure patches since the last reset.
///
/// Counted only while assertions are enabled so tests can assert patch shift
/// budgets; release builds incur zero overhead.
@internal
int debugShiftedElements = 0;

/// Adds [count] to [debugShiftedElements] while assertions are enabled.
@internal
void debugCountShifts(int count) {
  assert(() {
    debugShiftedElements += count;
    return true;
  }(), 'counting never fails');
}

/// Number of elements visited linearly by lookups since the last reset.
///
/// Counted only while assertions are enabled so tests can assert lookup scan
/// budgets; release builds incur zero overhead.
@internal
int debugScannedElements = 0;

/// Adds [count] to [debugScannedElements] while assertions are enabled.
@internal
void debugCountScans(int count) {
  assert(() {
    debugScannedElements += count;
    return true;
  }(), 'counting never fails');
}

/// Moves the element at [from] to [to] in [list] and stores [item] there.
///
/// Shifts only the elements strictly between [from] and [to].
void moveWithin<E>(List<E> list, int from, int to, E item) {
  if (from < to) {
    list.setRange(from, to, list, from + 1);
  } else if (to < from) {
    list.setRange(to + 1, from + 1, list, to);
  }
  list[to] = item;
  debugCountShifts((to - from).abs());
}

/// Removes the elements of [list] at ascending distinct [indices] by shifting
/// surviving elements down in a single pass.
void compactRemove<E>(List<E> list, List<int> indices) {
  if (indices.isEmpty) return;
  debugCountShifts(list.length - indices.first);
  var write = indices.first;
  var next = 0;
  for (var read = write; read < list.length; read++) {
    if (next < indices.length && indices[next] == read) {
      next++;
      continue;
    }
    list[write++] = list[read];
  }
  list.length = write;
}
