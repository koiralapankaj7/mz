import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/shell/event_log.dart';

/// Shared plumbing for gallery pages: an [EventLog], rebuilds on library
/// notifications, and logged actions that catch and show errors instead of
/// crashing the page.
mixin FeatureState<W extends StatefulWidget> on State<W> {
  final EventLog log = EventLog();
  final List<(ChangeListenable, ChangeListener)> _watched = [];

  /// Rebuilds this page whenever [listenable] notifies; when [describe] is
  /// given, its result is logged as a change line on every notification.
  void watch(ChangeListenable listenable, [String Function()? describe]) {
    void listener() {
      if (describe != null) log.change(describe());
      if (mounted) setState(() {});
    }

    listenable.addChangeListener(listener);
    _watched.add((listenable, listener));
  }

  /// Stops watching everything (call before replacing watched owners).
  void unwatchAll() {
    for (final (listenable, listener) in _watched) {
      listenable.removeChangeListener(listener);
    }
    _watched.clear();
  }

  /// Logs [label], runs [body] and logs its non-null result; errors are
  /// logged (the library's StateError / ArgumentError contracts are part of
  /// what the pages demonstrate).
  void run(String label, dynamic Function() body) {
    log.action(label);
    try {
      final Object? result = body();
      if (result != null) log.result('$label → ${_describe(result)}');
    } on Object catch (error) {
      log.error(error);
    }
    if (mounted) setState(() {});
  }

  /// [run] for asynchronous work; the returned future never throws.
  Future<void> runAsync(String label, Future<void> Function() body) async {
    log.action(label);
    final watch = Stopwatch()..start();
    try {
      await body();
      log.result('$label done in ${watch.elapsedMilliseconds} ms');
    } on Object catch (error) {
      log.error(error);
    }
    if (mounted) setState(() {});
  }

  /// Starts [runAsync] without awaiting it (for button callbacks).
  void launch(String label, Future<void> Function() body) =>
      unawaited(runAsync(label, body));

  static String _describe(Object result) {
    final text = result is Iterable ? result.toList().toString() : '$result';
    return text.length > 160 ? '${text.substring(0, 157)}...' : text;
  }

  @override
  void dispose() {
    unwatchAll();
    log.dispose();
    super.dispose();
  }
}

/// Short descriptions of [CollectionController.changes] for logging.
String describeCollectionChanges(List<CollectionChange> changes) {
  if (changes.isEmpty) return 'notified (no structural change)';
  return changes
      .map(
        (change) => switch (change) {
          CollectionRebuilt() => 'Rebuilt',
          CollectionItemInserted(:final nodeId, :final index) =>
            'Inserted($nodeId @$index)',
          CollectionItemRemoved(:final nodeId, :final index) =>
            'Removed($nodeId @$index)',
          CollectionItemUpdated(:final nodeId, :final index) =>
            'Updated($nodeId @$index)',
          CollectionSectionMoved(:final nodeId, :final from, :final to) =>
            'SectionMoved($nodeId $from -> $to)',
          CollectionPagingChanged() => 'PagingChanged',
          CollectionExpansionChanged(:final nodeId) => 'Expansion($nodeId)',
        },
      )
      .join(', ');
}

/// Short descriptions of [CollectionProjection.changes] for logging.
String describeProjectionChanges(List<ProjectionChange> changes) =>
    changes.map((change) => change.toString()).join(', ');
