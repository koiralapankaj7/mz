/// Which rebuild of a structure in slices runs, and who waits for its end.
library;

import 'dart:async';

import 'package:meta/meta.dart';

import 'collection_change.dart';

/// The rebuilds of a structure in slices: the one in progress, what started
/// those since the structure was last rebuilt, and who waits for the end.
///
/// A rebuild asks after each slice whether it still is the current one
/// ([isCurrent]) and gives up when a newer one, in slices or not, took its
/// place.
@internal
final class SlicedRebuilds {
  int _version = 0;

  // The version of the one in progress, if any.
  int? _running;

  final _causes = <CollectionRebuildCause>{};
  final _waiting = <Completer<void>>[];

  /// Whether one is in progress.
  bool get isRunning => _running != null && _running == _version;

  /// Starts one because of [cause] and returns its version.
  int start(CollectionRebuildCause cause) {
    _causes.add(cause);
    return _running = ++_version;
  }

  /// Whether the one with [version] has not been replaced.
  bool isCurrent(int version) => version == _version;

  /// Has the one in progress give up. It still counts as not ended
  /// ([supersede], [end]).
  void stop() => _version++;

  /// Ends the one in progress, as a rebuild in one step takes its place;
  /// returns whether there was one.
  bool supersede() {
    if (_running == null) return false;
    _version++;
    _running = null;
    return true;
  }

  /// Ends the one in progress.
  void end() => _running = null;

  /// Notes that the one in progress is also for [cause].
  void addCause(CollectionRebuildCause cause) => _causes.add(cause);

  /// The changes that a rebuild of the whole structure reports: one
  /// [CollectionRebuilt] for its own [cause] and one for each of the rebuilds
  /// in slices that it ended. They name the items to [reread].
  List<CollectionChange> takeChanges([
    CollectionRebuildCause? cause,
    List<Object?> reread = const [],
  ]) {
    final causes = {..._causes, ?cause};
    _causes.clear();
    return [
      if (causes.isEmpty) const CollectionRebuilt(),
      for (final cause in causes) CollectionRebuilt.of(cause, reread: reread),
    ];
  }

  /// Completes once none is in progress, with its error when it fails.
  Future<void> whenEnded() {
    if (!isRunning) return Future<void>.value();
    final waiter = Completer<void>();
    _waiting.add(waiter);
    return waiter.future;
  }

  /// Whether somebody waits for the end ([whenEnded]).
  bool get isAwaited => _waiting.isNotEmpty;

  /// Forgets the causes of a rebuild that failed: it reports nothing.
  void dropCauses() => _causes.clear();

  /// Tells who waits that none is in progress, or that it failed with [error].
  void release([Object? error, StackTrace? stack]) {
    if (_waiting.isEmpty) return;
    final waiting = [..._waiting];
    _waiting.clear();
    for (final waiter in waiting) {
      if (error == null) {
        waiter.complete();
      } else {
        waiter.completeError(error, stack);
      }
    }
  }

  /// Ends the one in progress for good.
  void dispose() {
    supersede();
    _causes.clear();
    release();
  }
}
