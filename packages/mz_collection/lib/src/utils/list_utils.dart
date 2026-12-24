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

/// Removes the elements of [list] at ascending distinct [indices], moving each
/// run of elements between them once.
void compactRemove<E>(List<E> list, List<int> indices) {
  if (indices.isEmpty) return;
  debugCountShifts(list.length - indices.first);
  var write = indices.first;
  for (var i = 0; i < indices.length; i++) {
    final from = indices[i] + 1;
    final end = i + 1 < indices.length ? indices[i + 1] : list.length;
    list.setRange(write, write + end - from, list, from);
    write += end - from;
  }
  list.length = write;
}

/// Inserts each of [added] before the element of [list] at its index in
/// [places], which ascend, moving each run of elements between them once.
void insertEach<E>(List<E> list, List<int> places, List<E> added) {
  if (added.isEmpty) return;
  var end = list.length;
  if (places.first == end) return list.addAll(added);
  debugCountShifts(end - places.first + added.length);
  // Grows the list (the added elements as placeholders) for the shifts.
  list.addAll(added);
  for (var j = added.length - 1; j >= 0; j--) {
    final place = places[j];
    list
      ..setRange(place + j + 1, end + j + 1, list, place)
      ..[place + j] = added[j];
    end = place;
  }
}

/// Merges [added] into [list], both ordered by [compare]; an added element goes
/// after the ones it ties with.
void mergeOrdered<E>(
  List<E> list,
  List<E> added,
  int Function(E a, E b) compare,
) {
  if (added.isEmpty) return;
  // Where [element] goes from [low] on.
  int placeOf(E element, int low) {
    var high = list.length;
    var place = low;
    while (place < high) {
      final mid = (place + high) >> 1;
      if (compare(list[mid], element) <= 0) {
        place = mid + 1;
      } else {
        high = mid;
      }
    }
    return place;
  }

  // Elements before the first added one stay where they are.
  final first = placeOf(added.first, 0);
  if (first == list.length) {
    list.addAll(added);
  } else if (added.length * 32 < list.length - first) {
    // A few elements: find each place by binary search (O(k log n)
    // comparisons instead of one per element after the first place), then
    // insert from the last so each place stays valid.
    final places = List<int>.filled(added.length, first);
    for (var j = 1; j < added.length; j++) {
      places[j] = placeOf(added[j], places[j - 1]);
    }
    insertEach(list, places, added);
  } else {
    final tail = list.sublist(first);
    debugCountShifts(tail.length + added.length);
    list.length = first;
    var i = 0;
    var j = 0;
    while (i < tail.length && j < added.length) {
      list.add(compare(tail[i], added[j]) <= 0 ? tail[i++] : added[j++]);
    }
    while (i < tail.length) {
      list.add(tail[i++]);
    }
    while (j < added.length) {
      list.add(added[j++]);
    }
  }
}

/// Which of [values] make up a longest increasing series, by index.
///
/// The others are the fewest that have to move to put all in order.
List<bool> longestIncreasing(List<int> values) {
  // The index of the lowest end of a series of each length, and of the value
  // before each one in its series.
  final ends = <int>[];
  final before = List<int>.filled(values.length, -1);
  for (var i = 0; i < values.length; i++) {
    var low = 0;
    // Most values go on after the last one.
    var high = ends.isEmpty || values[ends.last] < values[i] ? 0 : ends.length;
    if (high == 0) low = ends.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (values[ends[mid]] < values[i]) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    if (low > 0) before[i] = ends[low - 1];
    low == ends.length ? ends.add(i) : ends[low] = i;
  }
  final inSeries = List<bool>.filled(values.length, false);
  for (var i = ends.isEmpty ? -1 : ends.last; i >= 0; i = before[i]) {
    inSeries[i] = true;
  }
  return inSeries;
}

/// Calls [call] with each of [listeners] that is still among them when its
/// turn comes: one may add and remove others.
@internal
void callEach<F>(List<F> listeners, void Function(F listener) call) {
  for (final listener in List.of(listeners)) {
    if (listeners.contains(listener)) call(listener);
  }
}
