// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

import 'collection_controller.dart';

/// What an application lays over the items it is given, such as edits that the
/// server has not stored yet.
///
/// A [CollectionController] with one ([CollectionController.overlay]) stores
/// what [lay] makes of the items, wherever they come from, so an item that is
/// given again does not take an edit off the screen.
abstract interface class CollectionOverlay<T> {
  /// Whether there is nothing to lay over items now, and nothing to learn from
  /// them. [lay] is not called then.
  bool get isEmpty;

  /// Returns what to store for the new or changed [items], by key.
  ///
  /// Items that are left out are not stored. When [replaces], the result takes
  /// the place of everything that is stored, in its order.
  Map<String, T> lay(Map<String, T> items, {required bool replaces});

  /// The items with [keys] are removed, stored or not.
  ///
  /// An item that only is not in a list that [CollectionController.replaceAll]
  /// or a page brings is not removed: that list can be a part, or an old one.
  void removed(Iterable<String> keys);

  /// Items are asked for, or come from a bound stream.
  ///
  /// The result is called once, when they are there, with the function that
  /// stores them. That does nothing when none came.
  void Function(void Function() store) startLoad();
}
