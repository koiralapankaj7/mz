/// Shares with the engine when an event captures its state (`_capture`), and
/// which accepted events an undo waits for (`_newest`, `_containsInUndo`).
part of 'event_engine.dart';

/// {@template mz_core.UndoableEvent}
/// Abstract base class for events that support undo/redo operations.
///
/// Subclasses extend this class to create reversible actions. The
/// [UndoRedoManager] automatically tracks these events so users can undo or
/// redo them.
///
/// ## Implementation Guide
///
/// Subclasses typically implement undo support in four steps:
///
/// 1. [captureState] saves the current state before the action runs.
/// 2. [buildAction] performs the forward action.
/// 3. [undo] reverses the action using the captured state.
/// 4. [redo] can optionally be overridden when re-applying needs custom logic.
///
/// ## Basic Usage
///
/// Defining an undoable event:
///
/// ```dart
/// class UpdateTitleEvent extends UndoableEvent<EditorState> {
///   UpdateTitleEvent(this.editor, this.newTitle);
///
///   final EditorState editor;
///   final String newTitle;
///   String? _previousTitle;
///
///   @override
///   void captureState(EventManager<EditorState> manager) {
///     _previousTitle = editor.title;
///   }
///
///   @override
///   FutureOr<void> buildAction(EventManager<EditorState> manager) {
///     editor.title = newTitle;
///   }
///
///   @override
///   FutureOr<void> undo(EventManager<EditorState> manager) {
///     editor.title = _previousTitle!;
///   }
///
///   @override
///   String get undoDescription => 'Change title to "$newTitle"';
/// }
/// ```
///
/// ## Event Merging
///
/// Merge consecutive similar events (e.g., typing characters):
///
/// ```dart
/// class TypeCharacterEvent extends UndoableEvent<EditorState> {
///   TypeCharacterEvent(this.editor, this.character);
///
///   final EditorState editor;
///   final String character;
///   String _allCharacters = '';
///
///   @override
///   void captureState(EventManager<EditorState> manager) {}
///
///   @override
///   FutureOr<void> buildAction(EventManager<EditorState> manager) {
///     editor.text += character;
///   }
///
///   @override
///   FutureOr<void> undo(EventManager<EditorState> manager) {
///     // Remove typed characters
///   }
///
///   @override
///   bool canMergeWith(UndoableEvent<EditorState> other) {
///     return other is TypeCharacterEvent;
///   }
///
///   @override
///   UndoableEvent<EditorState>? mergeWith(UndoableEvent<EditorState> other) {
///     if (other is TypeCharacterEvent) {
///       _allCharacters += other.character;
///       return this;
///     }
///     return null;
///   }
///
///   @override
///   String get undoDescription => 'Type "$_allCharacters"';
/// }
/// ```
///
/// ## Undo/Redo Operations
///
/// Undoing and redoing events with [UndoRedoManager]:
///
/// ```dart
/// final undoManager = UndoRedoManager<EditorState>(maxHistorySize: 50);
/// final manager = EventManager<EditorState>(undoManager: undoManager);
///
/// // Execute undoable events
/// manager.addEventToQueue(UpdateTitleEvent(editor, 'New Title'));
///
/// // Undo last action
/// await undoManager.undo(manager);
///
/// // Redo the undone action
/// await undoManager.redo(manager);
///
/// // Undo multiple actions
/// await undoManager.undo(manager, count: 3);
/// ```
///
/// See also:
///
/// * [UndoRedoManager], which manages the undo and redo history.
/// * [BaseEvent], which is the non-undoable base event class.
/// * [HistoryEntry], which represents an entry in the undo/redo stack.
/// {@endtemplate}
abstract class UndoableEvent<T> extends BaseEvent<T> {
  /// Creates an undoable event.
  UndoableEvent({super.debugKey, super.token});

  @override
  bool get _isUndoable => true;

  bool _hasCaptured = false;
  bool _everRecorded = false;

  void _capture(EventManager<T> manager, {required bool isAgain}) {
    if (!isAgain || !_hasCaptured) captureState(manager);
    _hasCaptured = true;
  }

  /// Captures the current state before the action is performed.
  ///
  /// Called automatically before [buildAction]. Store any state needed
  /// to reverse this action in instance variables.
  ///
  /// A retry of this event does not call it again: a failed attempt can have
  /// changed the state already.
  ///
  /// This method is called synchronously and should be fast.
  @protected
  void captureState(EventManager<T> manager);

  /// Reverses the action performed by [buildAction].
  ///
  /// Called when an undo operation runs, restoring the previous state from
  /// data captured in [captureState].
  @protected
  FutureOr<void> undo(EventManager<T> manager);

  /// Re-applies the action after it was undone.
  ///
  /// By default, this calls [buildAction] again. Subclasses can override this
  /// method when redoing requires different behavior than initial execution.
  @protected
  FutureOr<void> redo(EventManager<T> manager) => buildAction(manager);

  /// Human-readable description of this action for UI display.
  ///
  /// Used in undo/redo menus. Example: "Delete 3 items", "Change color to red"
  String get undoDescription => name;

  /// Returns whether this event can be merged with [other].
  ///
  /// Subclasses can override this method to return `true` for events that
  /// should coalesce (for example, typing characters or slider movements).
  /// Merging reduces undo history size.
  bool canMergeWith(UndoableEvent<T> other) => false;

  /// Merges this event with another event.
  ///
  /// Only called if [canMergeWith] returns `true`. Subclasses return a new
  /// event that represents the combined action, or `null` to keep them
  /// separate.
  UndoableEvent<T>? mergeWith(UndoableEvent<T> other) => null;
}

/// {@template mz_core.HistoryEntry}
/// Entry in the undo/redo history stack.
///
/// Each entry contains the [UndoableEvent] that was executed and when
/// it was executed. [UndoableEvent.undoDescription] provides a human-readable
/// description of the action.
///
/// ## Accessing History
///
/// Iterate over history entries:
///
/// ```dart
/// for (final entry in undoManager.undoHistory) {
///   print('${entry.event.undoDescription} at ${entry.timestamp}');
/// }
/// ```
///
/// See also:
///
/// * [UndoRedoManager], which manages the history stack.
/// * [UndoableEvent], which defines events tracked in history.
/// {@endtemplate}
@immutable
class HistoryEntry<T> {
  /// Creates a history entry.
  const HistoryEntry({required this.event, required this.timestamp});

  /// The undoable event that was executed.
  final UndoableEvent<T> event;

  /// When the event was executed.
  final DateTime timestamp;

  @override
  String toString() => 'HistoryEntry(${event.undoDescription})';
}

/// {@template mz_core.UndoRedoManager}
/// Manages undo/redo history for [UndoableEvent]s.
///
/// Provides a stack-based undo/redo system with configurable history size.
/// Integrates with [EventManager] to automatically track undoable events.
///
/// ## Features
///
/// - Configurable maximum history size
/// - Undo/redo multiple steps at once
/// - Event merging for reducing history size
/// - Observable state for UI updates
///
/// ## Basic Usage
///
/// Setting up undo/redo with [EventManager]:
///
/// ```dart
/// final undoManager = UndoRedoManager<AppState>(maxHistorySize: 50);
/// final manager = EventManager<AppState>(undoManager: undoManager);
///
/// // Add undoable events
/// manager.addEventToQueue(UpdateNameEvent('John'));
/// manager.addEventToQueue(UpdateAgeEvent(30));
///
/// // Undo last action
/// await undoManager.undo(manager);
///
/// // Undo multiple actions
/// await undoManager.undo(manager, count: 3);
///
/// // Redo
/// await undoManager.redo(manager);
/// ```
///
/// ## Checking Undo/Redo State
///
/// Subscribe to [UndoRedoManager] via [addListener] (or wrap it in a Flutter
/// `ChangeNotifier` adapter for `ListenableBuilder`):
///
/// ```dart
/// final sub = undoManager.addListener(() {
///   print('Undo(${undoManager.canUndo}): ${undoManager.undoDescription}, '
///       'Redo(${undoManager.canRedo}): ${undoManager.redoDescription}');
/// });
/// // Later: sub.cancel();
/// ```
///
/// ## Order
///
/// Everything happens in the order it was asked for: an [undo] or [redo] waits
/// for the undoable events that were accepted before it and for the undos and
/// redos before it, and undoable events that are accepted later wait for it. So
/// Ctrl+Z during a save undoes that save. Other events go on meanwhile.
///
/// An undoable event must not await an undo, nor an undoable event that it adds
/// itself: that one may have to wait for an undo that waits for the first.
///
/// ## Accessing History
///
/// Access the undo/redo history stacks:
///
/// ```dart
/// // Get history entries
/// final history = undoManager.undoHistory;
/// for (final entry in history) {
///   print('${entry.event.undoDescription} at ${entry.timestamp}');
/// }
///
/// // Check counts
/// print('Can undo ${undoManager.undoCount} actions');
/// print('Can redo ${undoManager.redoCount} actions');
/// ```
///
/// See also:
///
/// * [UndoableEvent], which defines events that support undo and redo.
/// * [HistoryEntry], which represents an entry in the undo/redo stack.
/// * [EventManager], which processes events and records undoable completions.
/// {@endtemplate}
class UndoRedoManager<T> with Controller {
  /// Creates a history with a positive bound (defaults to 100).
  UndoRedoManager({this.maxHistorySize = 100}) {
    _history = UndoHistoryStore<HistoryEntry<T>>(
      maxEntries: maxHistorySize,
      onChanged: notifyListeners,
    );
  }

  /// Maximum retained history entries.
  final int maxHistorySize;

  late final UndoHistoryStore<HistoryEntry<T>> _history;

  // The undoable events accepted since the last undo or redo was asked for.
  var _newest = _UndoableEvents<T>(isOpen: true);
  int _waitingMoves = 0;

  bool _containsInUndo(UndoableEvent<T> event) {
    if (!event._everRecorded) return false;
    return _history.anyUndo((entry) {
      final done = entry.event;
      return identical(done, event) ||
          (done is _UndoableBatch<T> && done.events.contains(event));
    });
  }

  static void _markRecorded<T>(UndoableEvent<T> event) {
    event._everRecorded = true;
    if (event is _UndoableBatch<T>) {
      for (final child in event.events) {
        child._everRecorded = true;
      }
    }
  }

  /// Whether actions exist that can be undone.
  bool get canUndo => _history.undoCount > 0;

  /// Whether actions exist that can be redone.
  bool get canRedo => _history.redoCount > 0;

  /// Whether an undo or redo is running or waiting to run.
  bool get isBusy => _history.isBusy || _waitingMoves > 0;

  /// Whether this history has been disposed.
  @override
  bool get isDisposed => _history.isDisposed;

  /// Number of undo entries.
  int get undoCount => _history.undoCount;

  /// Number of redo entries.
  int get redoCount => _history.redoCount;

  /// Snapshot of undo history, oldest first.
  List<HistoryEntry<T>> get undoHistory => _history.undoEntries;

  /// Snapshot of redo history, oldest first.
  List<HistoryEntry<T>> get redoHistory => _history.redoEntries;

  /// Description of the most recent undo entry.
  String? get undoDescription => _history.lastUndo?.event.undoDescription;

  /// Description of the most recent redo entry.
  String? get redoDescription => _history.lastRedo?.event.undoDescription;

  /// Records a completed action, merging when supported by its predecessor.
  void record(UndoableEvent<T> event) {
    event._hasCaptured = false;
    _markRecorded(event);
    _history.record(
      HistoryEntry<T>(event: event, timestamp: DateTime.timestamp()),
      merge: (previous, next) {
        if (!previous.event.canMergeWith(next.event)) return null;
        if (previous.event.mergeWith(next.event) case final merged?) {
          _markRecorded(merged);
          return HistoryEntry<T>(
            event: merged,
            timestamp: DateTime.timestamp(),
          );
        }
        return null;
      },
    );
  }

  /// Undoes up to [count] actions, retaining an entry if its callback fails.
  ///
  /// Runs after everything that was asked for before it. Returns how many
  /// actions were undone.
  /// Clearing or disposing during an awaited action prevents stale history from
  /// being restored.
  Future<int> undo(EventManager<T> manager, {int count = 1}) =>
      _inTurn(() => _history.undo(_applied(manager, _undo), count: count));

  /// Redoes up to [count] actions with the same rules as [undo].
  Future<int> redo(EventManager<T> manager, {int count = 1}) =>
      _inTurn(() => _history.redo(_applied(manager, _redo), count: count));

  static FutureOr<void> _undo<T>(
    UndoableEvent<T> event,
    EventManager<T> manager,
  ) => event.undo(manager);

  static FutureOr<void> _redo<T>(
    UndoableEvent<T> event,
    EventManager<T> manager,
  ) => event.redo(manager);

  FutureOr<void> Function(HistoryEntry<T>) _applied(
    EventManager<T> manager,
    FutureOr<void> Function(UndoableEvent<T>, EventManager<T>) apply,
  ) => (entry) {
    if (manager.isDisposed) throw StateError('Event manager is disposed');
    return apply(entry.event, manager);
  };

  Future<int> _inTurn(Future<int> Function() move) {
    final before = _newest;
    final after = _newest = _UndoableEvents<T>(isOpen: false);
    Future<int> run() {
      final moved = move();
      if (_history.isBusy) {
        void open([Object? _, StackTrace? _]) => after.open();
        unawaited(moved.then(open, onError: open));
      } else {
        after.open();
      }
      return moved;
    }

    if (before.isDone) return run();
    _waitingMoves++;
    return before.whenDone.then((_) {
      _waitingMoves--;
      return run();
    });
  }

  /// Clears both stacks and invalidates a pending history transfer.
  void clear() => _history.clear();

  /// Clears redo entries, including transfers pending from an awaited undo.
  void clearRedo() => _history.clearRedo();

  /// Releases entries and listeners without canceling caller-owned callbacks.
  ///
  /// Calling [dispose] more than once is safe and has no effect.
  @override
  void dispose() {
    if (_history.isDisposed) return;
    _history.dispose();
    super.dispose();
  }
}

/// The undoable events between one undo or redo and the next. They may run once
/// the one before them has ended; the next waits until they are done.
class _UndoableEvents<T> {
  _UndoableEvents({required bool isOpen})
    : _opened = isOpen ? null : Completer<void>();

  Completer<void>? _opened;

  bool get isOpen => _opened == null;

  /// Completes when these may run, or `null` when they may now.
  Future<void>? get turn => _opened?.future;
  final _events = <_QueuedEvent<T, BaseEvent<T>>>{};
  Completer<void>? _done;

  bool get isDone => isOpen && _events.isEmpty;

  /// Completes once these are done; no event may be added any more.
  Future<void> get whenDone => (_done = Completer<void>()).future;

  void add(_QueuedEvent<T, BaseEvent<T>> event) => _events.add(event);

  void remove(_QueuedEvent<T, BaseEvent<T>> event) {
    if (_events.remove(event)) _completeIfDone();
  }

  void open() {
    _opened!.complete();
    _opened = null;
    _completeIfDone();
  }

  void _completeIfDone() {
    if (!isDone) return;
    _done?.complete();
    _done = null;
  }
}
