// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

import 'package:meta/meta.dart';

/// Elements the sorted-structure patches have shifted (moved within or
/// copied between lists) since the count was last reset. Counted only
/// while assertions are enabled, so tests can check that a patch costs
/// what it should; release builds count nothing.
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

/// Elements that lookups have visited one by one (linear scans of a
/// section's items or of a projection's runs) since the count was last
/// reset. Counted only while assertions are enabled, so tests can check
/// that a lookup costs what it should; release builds count nothing.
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

/// Moves the element at [from] to [to] (its index once moved), shifting
/// only the elements between, and stores [item] there in its place.
void moveWithin<E>(List<E> list, int from, int to, E item) {
  if (from < to) {
    list.setRange(from, to, list, from + 1);
  } else if (to < from) {
    list.setRange(to + 1, from + 1, list, to);
  }
  list[to] = item;
  debugCountShifts((to - from).abs());
}

/// Removes the elements of [list] at [indices] (ascending, distinct) by
/// shifting the survivors down once.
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
