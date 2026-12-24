// Relative imports used intentionally for package-internal references;
// RetryBackoff is a nominal strategy class and EventState subclasses expose
// release-mode singletons via static getters without detaching doc comments.
// ignore_for_file: always_use_package_imports
// ignore_for_file: lines_longer_than_80_chars
// ignore_for_file: one_member_abstracts
// ignore_for_file: prefer_constructors_over_static_methods

/// {@template mz_core.event_manager_library}
/// An event queue engine for Dart and Flutter applications.
///
/// ## Why EventManager?
///
/// Traditional state management solutions handle UI state well, but fall short when applications need:
///
/// - **Ordered execution** of async operations (API calls, database writes)
/// - **Cancellable operations** with token-based group cancellation
/// - **Undo/Redo support** for user actions
/// - **Automatic retry** with configurable backoff strategies
/// - **Timeout handling** for long-running operations
/// - **Progress reporting** for UI feedback during execution
/// - **Priority-based processing** for urgent events
/// - **AI-compatible architecture** where agents emit structured intents
/// - **Audit trails** with full event lifecycle logging
///
/// EventManager combines what typically requires 5-6 separate packages into a unified, performant solution.
///
/// ## Key Features
///
/// | Feature              | Description                                        |
/// |----------------------|----------------------------------------------------|
/// | **Priority Queue**   | Higher priority events processed first             |
/// | **Timeout Support**  | Automatic cancellation of long-running events      |
/// | **Auto Retry**       | Exponential/linear/constant backoff on failure     |
/// | **Progress**         | Real-time progress updates during execution        |
/// | **Token Cancel**     | Cancel groups of related events                    |
/// | **Batch Processing** | Process multiple events with [BatchEvent]          |
/// | **Undo/Redo**        | Full undo/redo with event merging support          |
/// | **Backpressure**     | Configurable queue limits and overflow policies    |
/// | **Performance**      | Time-based batching for UI responsiveness          |
/// | **Logging**          | Integrated [EventLogger] with colored output       |
/// | **Execution Modes**  | Sequential, concurrent, or rate-limited processing |
///
/// ## System Architecture
///
/// ```text
/// ┌────────────────────────────────────────────────────────────────────────────────────────────────────────────────┐
/// │                                              EventManager<T>                                                   │
/// │                                                                                                                │
/// │  ┌──────────────────────────────────────────────────────────────────────────────────────────────────────────┐  │
/// │  │                                           EVENT QUEUE                                                    │  │
/// │  │                                                                                                          │  │
/// │  │    ┌─────────┐   ┌─────────┐   ┌─────────┐   ┌─────────┐   ┌─────────┐                                   │  │
/// │  │    │ Event   │   │ Event   │   │ Event   │   │ Event   │   │ Event   │      ← Priority Sorted (High→Low) │  │
/// │  │    │ P: 100  │   │ P: 50   │   │ P: 10   │   │ P: 1    │   │ P: 0    │                                   │  │
/// │  │    └─────────┘   └─────────┘   └─────────┘   └─────────┘   └─────────┘                                   │  │
/// │  │         ↑                                                                                                │  │
/// │  │         │  Backpressure Control: maxQueueSize + OverflowPolicy (dropNewest/dropOldest/error)             │  │
/// │  └─────────┼────────────────────────────────────────────────────────────────────────────────────────────────┘  │
/// │            │                                                                                                   │
/// │   ┌────────┴────────┐                                                                                          │
/// │   │ addEventToQueue │                                                                                          │
/// │   │    (event)      │                                                                                          │
/// │   └────────┬────────┘                                                                                          │
/// │            │                                                                                                   │
/// │            ▼                                                                                                   │
/// │  ┌──────────────────────────────────────────────────────────────────────────────────────────────────────────┐  │
/// │  │                                        EVENT PROCESSOR                                                   │  │
/// │  │                                                                                                          │  │
/// │  │   ┌─────────────────────────────────────────────────────────────────────────────────────────────────┐    │  │
/// │  │   │  ExecutionMode: Sequential | Concurrent(maxConcurrency) | RateLimited(limit, window)            │    │  │
/// │  │   └─────────────────────────────────────────────────────────────────────────────────────────────────┘    │  │
/// │  │                                                                                                          │  │
/// │  │   ┌─────────────────┐      ┌─────────────────┐      ┌─────────────────┐      ┌─────────────────┐         │  │
/// │  │   │  Check Token    │ ───► │  Execute with   │ ───► │    Report       │ ───► │ Handle Result   │         │  │
/// │  │   │  Pause/Cancel   │      │    Timeout      │      │   Progress      │      │ Success/Error   │         │  │
/// │  │   └────────┬────────┘      └─────────────────┘      └─────────────────┘      └────────┬────────┘         │  │
/// │  │            │                                                                          │                  │  │
/// │  │            │ Token Canceled?                                               ┌──────────┴──────────┐       │  │
/// │  │            ▼                                                               │                     │       │  │
/// │  │   ┌─────────────────┐                                              Has RetryPolicy?         No Retry     │  │
/// │  │   │  EventCancel    │                                                      │                     │       │  │
/// │  │   │   (reason)      │                                                      ▼                     ▼       │  │
/// │  │   └─────────────────┘                                              ┌───────────────┐     ┌─────────────┐ │  │
/// │  │                                                                    │  EventRetry   │     │ Terminal    │ │  │
/// │  │                                                                    │  (attempt, N) │     │   State     │ │  │
/// │  │                                                                    │  (delay, Xms) │     └─────────────┘ │  │
/// │  │                                                                    └───────┬───────┘                     │  │
/// │  │                                                                            │                             │  │
/// │  │                                                                      Re-queue with delay                 │  │
/// │  │                                                                            │                             │  │
/// │  │                                                                            └─────────────► Event Queue   │  │
/// │  └──────────────────────────────────────────────────────────────────────────────────────────────────────────┘  │
/// │            │                                                                                                   │
/// │            ▼                                                                                                   │
/// │  ┌──────────────────────────────────────────────────────────────────────────────────────────────────────────┐  │
/// │  │                                        TERMINAL STATES                                                   │  │
/// │  │                                                                                                          │  │
/// │  │      ┌─────────────────┐          ┌─────────────────┐          ┌─────────────────┐                       │  │
/// │  │      │  EventComplete  │          │   EventError    │          │  EventCancel    │                       │  │
/// │  │      │                 │          │                 │          │                 │                       │  │
/// │  │      │   data: T       │          │   error: E      │          │   reason: R     │                       │  │
/// │  │      └────────┬────────┘          └────────┬────────┘          └─────────────────┘                       │  │
/// │  │               │                            │                                                             │  │
/// │  │               ▼                            ▼                                                             │  │
/// │  │      ┌─────────────────┐          ┌─────────────────┐                                                    │  │
/// │  │      │ onDone Callback │          │ onError Callback│                                                    │  │
/// │  │      │  (event, data)  │          │    (error)      │                                                    │  │
/// │  │      └─────────────────┘          └─────────────────┘                                                    │  │
/// │  └──────────────────────────────────────────────────────────────────────────────────────────────────────────┘  │
/// │            │                                                                                                   │
/// │            ▼                                                                                                   │
/// │  ┌─────────────────────────────────────────────┐    ┌─────────────────────────────────────────────┐           │
/// │  │            UndoRedoManager                  │    │               EventLogger                   │           │
/// │  │                                             │    │                                             │           │
/// │  │   ┌─────────────┐     ┌─────────────┐       │    │   ┌───────────────────────────────────┐     │           │
/// │  │   │ Undo Stack  │     │ Redo Stack  │       │    │   │  • Lifecycle state tracking       │     │           │
/// │  │   │             │     │             │       │    │   │  • Colored console output         │     │           │
/// │  │   │ [History]   │     │ [History]   │       │    │   │  • Bounded history (circular)     │     │           │
/// │  │   │ [Entry  ]   │     │ [Entry  ]   │       │    │   │  • Custom output handlers         │     │           │
/// │  │   │ [...]    ]  │     │ [...]    ]  │       │    │   └───────────────────────────────────┘     │           │
/// │  │   └─────────────┘     └─────────────┘       │    │                                             │           │
/// │  │                                             │    │   maxHistorySize: prevents memory leaks     │           │
/// │  │   • Event merging for consecutive actions   │    │                                             │           │
/// │  │   • maxHistorySize circular buffer          │    │                                             │           │
/// │  └─────────────────────────────────────────────┘    └─────────────────────────────────────────────┘           │
/// └────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Event Lifecycle States
///
/// ```text
///                                         ┌─────────────────────┐
///                                         │      CREATED        │
///                                         │    (state: null)    │
///                                         └──────────┬──────────┘
///                                                    │
///                                         addEventToQueue(event)
///                                                    │
///                                                    ▼
///                                         ┌─────────────────────┐
///                                         │     EventQueue      │
///                                         │                     │
///                                         │  Waiting in queue   │
///                                         │  (priority sorted)  │
///                                         └──────────┬──────────┘
///                                                    │
///                       ┌────────────────────────────┼────────────────────────────┐
///                       │                            │                            │
///                       ▼                            ▼                            ▼
///              ┌─────────────────┐         ┌─────────────────┐         ┌─────────────────┐
///              │   EventPause    │         │  EventCancel    │         │   EventStart    │
///              │                 │         │                 │         │                 │
///              │  Token paused   │         │ Token canceled  │         │    Executing    │
///              │  (skip event)   │         │    (reason)     │         │   buildAction   │
///              └─────────────────┘         └─────────────────┘         └─────────┬───────┘
///                                                                                │
///                       ┌───────────────────────────┬────────────────────────────┤
///                       │                           │                            │
///                       ▼                           ▼                            ▼
///              ┌─────────────────┐         ┌─────────────────┐         ┌─────────────────┐
///              │  EventCancel    │         │  EventProgress  │         │  EventComplete  │
///              │                 │         │                 │         │   or            │
///              │    (timeout)    │         │  value: 0.0-1.0 │         │  EventError     │
///              │                 │         │  message: "..." │         │                 │
///              └─────────────────┘         └─────────────────┘         └────────┬────────┘
///                                                                               │
///                                                               ┌───────────────┴───────────────┐
///                                                               │                               │
///                                                               ▼                               ▼
///                                                      ┌─────────────────┐             ┌─────────────────┐
///                                                      │   EventRetry    │             │    TERMINAL     │
///                                                      │                 │             │                 │
///                                                      │  attempt: N     │             │  EventComplete  │
///                                                      │  delay: Xms     │             │  EventError     │
///                                                      └────────┬────────┘             │  EventCancel    │
///                                                               │                      └─────────────────┘
///                                                               │
///                                                          Re-queue
///                                                               │
///                                                               └──────────────────► EventQueue
/// ```
///
/// ## Event Types Hierarchy
///
/// ```text
///                                              ┌───────────────────┐
///                                              │     BaseEvent     │  (Dart engine)
///                                              └─────────┬─────────┘
///                                                        │
///                                              ┌─────────┴─────────┐
///                                              │     BaseEvent     │
///                                              │                   │
///                                              │  • token          │
///                                              │  • priority       │
///                                              │  • timeout        │
///                                              │  • retryPolicy    │
///                                              │  • buildAction()  │
///                                              │  • reportProgress │
///                                              └─────────┬─────────┘
///                                                        │
///                ┌───────────────────────────────────────┼───────────────────────────────────────┐
///                │                                       │                                       │
///                ▼                                       ▼                                       ▼
///      ┌───────────────────┐               ┌───────────────────┐               ┌───────────────────┐
///      │   UndoableEvent   │               │    BatchEvent     │               │   YourCustomEvent │
///      │                   │               │                   │               │                   │
///      │  • captureState() │               │  • events[]       │               │   Extend BaseEvent│
///      │  • undo()         │               │  • eagerError     │               │   to create your  │
///      │  • redo()         │               │                   │               │   own events      │
///      │  • canMergeWith() │               │  Process multiple │               │                   │
///      │  • mergeWith()    │               │  events as batch  │               │                   │
///      │  • undoDescription│               │                   │               │                   │
///      └───────────────────┘               └───────────────────┘               └───────────────────┘
/// ```
///
/// ## Token-Based Cancellation
///
/// ```text
///      ┌───────────────────────────────────────────────────────────────────────────────────────────┐
///      │                                      EventToken                                           │
///      │                                                                                           │
///      │   Token groups multiple events for collective control:                                    │
///      │                                                                                           │
///      │      token.pause()   ──►  All events with this token are skipped                          │
///      │      token.resume()  ──►  Processing resumes for paused events                            │
///      │      token.cancel()  ──►  All events with this token are canceled                         │
///      │                                                                                           │
///      │   ┌─────────────────┐     ┌─────────────────┐     ┌─────────────────┐                     │
///      │   │    Event A      │     │    Event B      │     │    Event C      │                     │
///      │   │                 │     │                 │     │                 │                     │
///      │   │  token: myToken │     │  token: myToken │     │  token: myToken │                     │
///      │   └────────┬────────┘     └────────┬────────┘     └────────┬────────┘                     │
///      │            │                       │                       │                              │
///      │            └───────────────────────┼───────────────────────┘                              │
///      │                                    │                                                      │
///      │                                    ▼                                                      │
///      │                          ┌─────────────────────┐                                          │
///      │                          │     EventToken      │                                          │
///      │                          │                     │                                          │
///      │                          │  • isPaused         │                                          │
///      │                          │  • isCancelled      │                                          │
///      │                          │  • whenCancel       │ ◄── Future that completes on cancel      │
///      │                          │  • cancelData       │                                          │
///      │                          └─────────────────────┘                                          │
///      └───────────────────────────────────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Retry Flow with Backoff
///
/// ```text
///      Event Execution Fails
///               │
///               ▼
///      ┌─────────────────────────────────────────────────┐
///      │              Check RetryPolicy                  │
///      │                                                 │
///      │   retryPolicy = RetryPolicy(                    │
///      │     maxAttempts: 3,                             │
///      │     backoff: RetryBackoff.exponential(          │
///      │       initial: Duration(seconds: 1),            │
///      │       maxDelay: Duration(seconds: 30),          │
///      │     ),                                          │
///      │   )                                             │
///      └────────────────────┬────────────────────────────┘
///                           │
///            ┌──────────────┴──────────────┐
///            │                             │
///            ▼                             ▼
///     attempt < maxAttempts?        attempt >= maxAttempts?
///            │                             │
///            ▼                             ▼
///   ┌─────────────────┐           ┌─────────────────┐
///   │   EventRetry    │           │   EventError    │
///   │                 │           │                 │
///   │  attempt: N     │           │  Final failure  │
///   │  delay: Xms     │           │  (no more retry)│
///   └────────┬────────┘           └─────────────────┘
///            │
///            │   Wait for delay...
///            │
///            │   ┌─────────────────────────────────────────────────────┐
///            │   │              Backoff Strategies                     │
///            │   │                                                     │
///            │   │   constant:    [1s]  [1s]  [1s]  [1s]  [1s]         │
///            │   │   linear:      [1s]  [2s]  [3s]  [4s]  [5s]         │
///            │   │   exponential: [1s]  [2s]  [4s]  [8s]  [16s]        │
///            │   └─────────────────────────────────────────────────────┘
///            │
///            ▼
///   Re-queue Event ────────────────────────────────────────────► Event Queue
/// ```
///
/// ## Backpressure Handling
///
/// ```text
///      Queue reaches maxQueueSize
///               │
///               ▼
///      ┌─────────────────────────────────────────────────────────────────────────────┐
///      │                            OverflowPolicy                                   │
///      │                                                                             │
///      │   ┌─────────────────┐                                                       │
///      │   │   dropNewest    │ ──►  New events are silently discarded                │
///      │   │                 │      Best for: analytics, logging, non-critical       │
///      │   └─────────────────┘                                                       │
///      │                                                                             │
///      │   ┌─────────────────┐                                                       │
///      │   │   dropOldest    │ ──►  Oldest events removed to make room for new       │
///      │   │                 │      Best for: real-time updates, latest data wins    │
///      │   └─────────────────┘                                                       │
///      │                                                                             │
///      │   ┌─────────────────┐                                                       │
///      │   │     error       │ ──►  QueueOverflowError thrown                        │
///      │   │                 │      Best for: critical events that must not be lost  │
///      │   └─────────────────┘                                                       │
///      └─────────────────────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Execution Modes
///
/// ```text
///      ┌─────────────────────────────────────────────────────────────────────────────┐
///      │                            ExecutionMode                                    │
///      │                                                                             │
///      │   ┌─────────────────┐                                                       │
///      │   │   Sequential    │ ──►  Process one event at a time (default)            │
///      │   │                 │      Best for: ordered operations, state mutations    │
///      │   └─────────────────┘                                                       │
///      │                                                                             │
///      │   ┌─────────────────┐                                                       │
///      │   │   Concurrent    │ ──►  Process multiple events simultaneously           │
///      │   │ (maxConcurrency)│      Best for: independent API calls, I/O operations  │
///      │   └─────────────────┘                                                       │
///      │                                                                             │
///      │   ┌─────────────────┐                                                       │
///      │   │  RateLimited    │ ──►  Process up to N events per time window           │
///      │   │ (limit, window) │      Best for: API rate limits, throttling            │
///      │   └─────────────────┘                                                       │
///      └─────────────────────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Undo/Redo System
///
/// ```text
///      ┌─────────────────────────────────────────────────────────────────────────────────────────┐
///      │                                  UndoRedoManager                                        │
///      │                                                                                         │
///      │   ┌─────────────────────────────┐         ┌─────────────────────────────┐               │
///      │   │        UNDO STACK           │         │        REDO STACK           │               │
///      │   │                             │         │                             │               │
///      │   │   ┌─────────────────────┐   │         │   ┌─────────────────────┐   │               │
///      │   │   │    HistoryEntry     │   │         │   │    HistoryEntry     │   │               │
///      │   │   │  • event            │   │         │   │  • event            │   │               │
///      │   │   │  • timestamp        │   │         │   │  • timestamp        │   │               │
///      │   │   └─────────────────────┘   │         │   └─────────────────────┘   │               │
///      │   │   ┌─────────────────────┐   │         │   ┌─────────────────────┐   │               │
///      │   │   │    HistoryEntry     │   │         │   │    HistoryEntry     │   │               |
///      │   │   └─────────────────────┘   │         │   └─────────────────────┘   │               │
///      │   │           ...               │         │           ...               │               │
///      │   └─────────────────────────────┘         └─────────────────────────────┘               │
///      │                                                                                         │
///      │   ┌─────────────────────────────────────────────────────────────────────────────────┐   │
///      │   │                              EVENT MERGING                                      │   │
///      │   │                                                                                 │   │
///      │   │   Consecutive similar events are merged to reduce history size:                 │   │
///      │   │                                                                                 │   │
///      │   │   TypeCharEvent('H') ─┐                                                         │   │
///      │   │   TypeCharEvent('e') ─┤                                                         │   │
///      │   │   TypeCharEvent('l') ─┼──────►  Merged: TypeCharEvent(characters: "Hello")      │   │
///      │   │   TypeCharEvent('l') ─┤                                                         │   │
///      │   │   TypeCharEvent('o') ─┘                                                         │   │
///      │   │                                                                                 │   │
///      │   │   One undo reverts all 5 characters instead of one at a time                    │   │
///      │   └─────────────────────────────────────────────────────────────────────────────────┘   │
///      │                                                                                         │
///      │   maxHistorySize: Circular buffer automatically removes oldest entries when full        │
///      └─────────────────────────────────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Performance Characteristics
///
/// - Handles **10,000+ events/second** for sync operations
/// - **Priority queue** ensures urgent events processed first
/// - **Time-based batching** yields to UI thread every ~8ms (configurable)
/// - **Circular buffer** for event history prevents memory leaks
/// - **Zero allocations** in hot paths where possible
///
/// ## Quick Start
///
/// ```dart
/// // 1. Define your event
/// class FetchUserEvent extends BaseEvent<AppState> {
///   FetchUserEvent(this.userId);
///
///   final String userId;
///
///   @override
///   Duration? get timeout => const Duration(seconds: 30);
///
///   @override
///   int get priority => 10; // Higher = processed first
///
///   @override
///   RetryPolicy? get retryPolicy => RetryPolicy(
///     maxAttempts: 3,
///     backoff: RetryBackoff.exponential(initial: Duration(seconds: 1)),
///   );
///
///   @override
///   Future<User> buildAction(EventManager<AppState> manager) async {
///     reportProgress(0.0, message: 'Connecting...');
///     final user = await api.fetchUser(userId);
///     reportProgress(1.0, message: 'Done');
///     return user;
///   }
/// }
///
/// // 2. Create manager and dispatch
/// final manager = EventManager<AppState>(
///   maxQueueSize: 1000,
///   overflowPolicy: OverflowPolicy.dropOldest,
///   undoManager: UndoRedoManager(maxHistorySize: 50),
///   logger: EventLogger(maxHistorySize: 100),
/// );
///
/// manager.addEventToQueue(
///   FetchUserEvent('123'),
///   onDone: (event, user) => print('Got: $user'),
///   onError: (error) => print('Failed: $error'),
/// );
/// ```
///
/// ## Undo/Redo Support
///
/// ```dart
/// class UpdateNameEvent extends UndoableEvent<AppState> {
///   UpdateNameEvent(this.user, this.newName);
///
///   final User user;
///   final String newName;
///   String? _previousName;
///
///   @override
///   void captureState(EventManager<AppState> manager) {
///     _previousName = user.name;
///   }
///
///   @override
///   Future<void> buildAction(EventManager<AppState> manager) async {
///     user.name = newName;
///   }
///
///   @override
///   Future<void> undo(EventManager<AppState> manager) async {
///     user.name = _previousName!;
///   }
///
///   @override
///   String get undoDescription => 'Change name to "$newName"';
/// }
///
/// // Usage
/// manager.addEventToQueue(UpdateNameEvent(user, 'John'));
///
/// // Later...
/// await manager.undoManager?.undo(manager);   // Reverts to previous
/// await manager.undoManager?.redo(manager);   // Re-applies 'John'
/// await manager.undoManager?.undo(manager, count: 3); // Undo 3 actions
/// ```
///
/// ## Comparison with Other Solutions
///
/// ```text
/// ┌────────────────────┬──────────────┬──────┬───────────┬──────────┐
/// │      Feature       │ EventManager │ BLoC │ queue pkg │ undo pkg │
/// ├────────────────────┼──────────────┼──────┼───────────┼──────────┤
/// │ Priority Queue     │      ●       │  ○   │     ○     │    ○     │
/// │ Execution Modes    │      ●       │  ○   │     ○     │    ○     │
/// │ Timeout Support    │      ●       │  ○   │     ○     │    ○     │
/// │ Auto Retry         │      ●       │  ○   │     ○     │    ○     │
/// │ Progress Reporting │      ●       │  ○   │     ○     │    ○     │
/// │ Token Cancellation │      ●       │  ○   │     ○     │    ○     │
/// │ Undo/Redo          │      ●       │  ○   │     ○     │    ●     │
/// │ Batch Events       │      ●       │  ○   │     ○     │    ○     │
/// │ Backpressure       │      ●       │  ○   │     ●     │    ○     │
/// │ State Tracking     │      ●       │  ●   │     ○     │    ○     │
/// │ Logging            │      ●       │  ○   │     ○     │    ○     │
/// └────────────────────┴──────────────┴──────┴───────────┴──────────┘
///                       ● = Supported    ○ = Not Supported
/// ```
///
/// See also:
///
/// * [BaseEvent], which defines the base class for queued events.
/// * [UndoableEvent], which supports undo and redo history.
/// * [BatchEvent], which processes multiple events as a unit.
/// * [EventManager], which schedules and executes queued events.
/// * [UndoRedoManager], which manages undo and redo stacks.
/// * [EventToken], which controls cancellation and pause for event groups.
/// * [EventLogger], which records event lifecycle transitions.
/// * [RetryPolicy], which configures automatic retry attempts.
/// * [RetryBackoff], which computes delays between retries.
/// * [OverflowPolicy], which controls queue backpressure behavior.
/// * [EventState], which models event lifecycle states.
/// * [ExecutionMode], which selects sequential, concurrent, keyed, or
///   rate-limited scheduling.
/// {@endtemplate}
library;

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:listen/listen.dart' show Listenable;
import 'package:meta/meta.dart';

import '../controllers/controllers.dart';
import '../logging/log_values.dart';
import '../logging/logger.dart';
import '../optimistic/optimistic_ledger.dart';
import '../undo_history.dart';
import 'event_admission.dart';
import 'event_admission_gate.dart';
import 'event_batch_execution.dart';
import 'event_log_tracking.dart';
import 'event_ownership.dart';
import 'event_queue_pump.dart';
import 'event_state_store.dart';

part 'operation_tracker.dart';

/// Receives an event token state change.
typedef EventCallback = void Function();

/// Callback function type for handling successful event completion.
///
/// [event] is the completed event instance.
/// [data] is the result data returned by the event's buildAction.
typedef OnDone<T, E extends BaseEvent<T>> =
    void Function(E event, Object? data);

/// Callback function type for handling event errors.
///
/// [error] contains the error details and optional retry functionality.
typedef OnError<T> = void Function(BaseError error);

/// Callback function type for retrying failed events.
typedef RetryCallback = FutureOr<Object?> Function();

/// Type representing a failed event and its error.
typedef PendingEvent<T, E extends BaseEvent<T>> = ({E event, BaseError? error});

/// Record type for token cancellation data.
typedef TokenCancellation = ({Object? reason, bool retriable});

/// Callback for event state changes.
///
/// Listeners receive the new [EventState] and can use pattern matching
/// to filter which states they care about.
typedef StateListener = void Function(EventState? state);

// ======================= Overflow Policy ==========================

/// {@template mz_core.OverflowPolicy}
/// Policy for handling queue overflow when [EventManager.maxQueueSize] is
/// reached.
///
/// Used to prevent unbounded memory growth in high-throughput scenarios.
///
/// ## Choosing a Policy
///
/// Configuring an overflow policy for different workloads:
///
/// ```dart
/// // For analytics/logging - drop new events silently
/// final analytics = EventManager<AppState>(
///   maxQueueSize: 1000,
///   overflowPolicy: OverflowPolicy.dropNewest,
/// );
///
/// // For real-time updates - keep latest data
/// final realTime = EventManager<AppState>(
///   maxQueueSize: 100,
///   overflowPolicy: OverflowPolicy.dropOldest,
/// );
///
/// // For critical events - fail loudly
/// final critical = EventManager<AppState>(
///   maxQueueSize: 500,
///   overflowPolicy: OverflowPolicy.error,
/// );
/// ```
///
/// See also:
///
/// * [EventManager.maxQueueSize], which bounds the queue capacity.
/// * [QueueOverflowError], which is thrown under [OverflowPolicy.error].
/// {@endtemplate}
enum OverflowPolicy {
  /// Silently drops new events when the queue is full.
  ///
  /// Best for: Fire-and-forget events like analytics, logging.
  dropNewest,

  /// Removes the oldest queued events to make room for new ones.
  ///
  /// Best for: Real-time updates where latest data is most important.
  dropOldest,

  /// Throws [QueueOverflowError] when the queue is full.
  ///
  /// Best for: Critical events that must not be silently dropped.
  error,
}

/// {@template mz_core.QueueOverflowError}
/// Error thrown when event queue exceeds [EventManager.maxQueueSize] and
/// [OverflowPolicy.error] is configured.
///
/// ## Handling Overflow
///
/// Catch and handle overflow errors:
///
/// ```dart
/// try {
///   manager.addEventToQueue(myEvent);
/// } on QueueOverflowError catch (e) {
///   print('Queue full: ${e.queueSize}/${e.maxQueueSize}');
///   // Handle backpressure - maybe pause upstream
/// }
/// ```
///
/// See also:
///
/// * [OverflowPolicy], which defines queue overflow strategies.
/// * [EventManager.maxQueueSize], which configures the maximum queue size.
/// {@endtemplate}
class QueueOverflowError extends Error {
  /// Creates a queue overflow error.
  QueueOverflowError({
    required this.queueSize,
    required this.maxQueueSize,
    this.event,
  });

  /// Current queue size when overflow occurred.
  final int queueSize;

  /// Maximum allowed queue size.
  final int maxQueueSize;

  /// The event that caused the overflow (if available).
  final BaseEvent<dynamic>? event;

  @override
  String toString() =>
      'QueueOverflowError: Queue size ($queueSize) exceeds max ($maxQueueSize)';
}

// ======================= Base Events ==========================

/// {@template mz_core.EventToken}
/// Token used to group and collectively control related events.
///
/// Events can be associated with a token by passing it to their constructor.
/// The token allows pausing, resuming, or canceling all associated events
/// as a group.
///
/// ## Basic Usage
///
/// Associate multiple events with a token for group control:
///
/// ```dart
/// final token = EventToken();
///
/// // Associate events with the token
/// manager.addEventToQueue(FetchDataEvent(token: token));
/// manager.addEventToQueue(ProcessDataEvent(token: token));
/// manager.addEventToQueue(SaveDataEvent(token: token));
///
/// // Pause all events in this group
/// token.pause();
///
/// // Resume processing
/// token.resume();
///
/// // Cancel all events at once
/// token.cancel(reason: 'User navigated away');
/// ```
///
/// ## Cancellation Options
///
/// Controlling whether canceled events can be retried:
///
/// ```dart
/// // Cancel but mark the events as retriable (default behavior)
/// token.cancel(reason: 'Network timeout', retriable: true);
///
/// // Cancel permanently - event cannot be re-added
/// token.cancel(reason: 'Invalid session', retriable: false);
/// ```
///
/// A canceled token stays canceled. Events that still hold it are canceled
/// again as soon as they are re-added, whatever `retriable` was. To retry the
/// work, create the events again with a new [EventToken].
///
/// ## Awaiting Cancellation
///
/// Awaiting token cancellation with [whenCancel]:
///
/// ```dart
/// final token = EventToken();
///
/// // In async code
/// token.whenCancel.then((data) {
///   print('Token canceled: ${data.reason}');
///   if (data.retriable) {
///     // Safe to retry operations
///   }
/// });
/// ```
///
/// See also:
///
/// * [BaseEvent], which can be associated with an [EventToken].
/// * [EventManager], which processes events and honors token states.
/// {@endtemplate}
class EventToken {
  bool _isPaused = false;
  TokenCancellation? _cancelData;
  Completer<TokenCancellation>? _cancelCompleter;

  final _managerListeners = <EventCallback>{};

  /// Number of registered state listeners, exposed for lifecycle tests.
  @visibleForTesting
  int get stateListenerCount => _managerListeners.length;

  /// Observes pause, resume and cancellation transitions.
  ///
  /// Registering the same callback twice keeps one registration. Callers
  /// unregister with [removeStateListener] when the owner is disposed.
  /// Notification visits a snapshot, skips callbacks removed during delivery
  /// and attempts every remaining callback before rethrowing the first
  /// observer error.
  void addStateListener(EventCallback callback) =>
      _managerListeners.add(callback);

  /// Removes a callback registered with [addStateListener].
  void removeStateListener(EventCallback callback) =>
      _managerListeners.remove(callback);

  void _notifyListeners() {
    if (_managerListeners.isEmpty) return;
    final errors = EventCallbackErrors();
    for (final callback in _managerListeners.toList()) {
      if (_managerListeners.contains(callback)) errors.invoke(callback);
    }
    errors.rethrowIfPresent();
  }

  /// Pauses all events associated with this token.
  ///
  /// Paused events remain in the queue but are skipped during processing.
  /// Calling [resume] continues processing paused events.
  ///
  /// ## When to use `pause()` vs `cancel()`
  ///
  /// Calling `pause()` **temporarily stops** processing so work can
  /// **resume later from where it left off**:
  /// - User switches tabs/screens temporarily
  /// - Waiting for a condition (network, user input)
  /// - Throttling during high load
  ///
  /// Calling `cancel()` **stops permanently** or **starts fresh**:
  /// - User explicitly cancels an operation
  /// - Operation is no longer relevant
  /// - Error requires starting over (with `retriable: true`)
  ///
  /// Has no effect if the token is already paused or canceled.
  void pause() {
    if (_isPaused || isCancelled) return;
    _isPaused = true;
    _notifyListeners();
  }

  /// Resumes processing of events associated with this token.
  ///
  /// Events will continue processing from where they were paused.
  /// The [EventManager] automatically restarts queue processing when
  /// a token is resumed.
  ///
  /// Has no effect if the token is not paused or has been canceled.
  void resume() {
    if (!_isPaused || isCancelled) return;
    _isPaused = false;
    _notifyListeners();
  }

  /// Cancels all events associated with this token.
  ///
  /// Canceled events are removed from the queue and will not be processed.
  ///
  /// ## Parameters
  ///
  /// - [reason]: Optional explanation for the cancellation.
  /// - [retriable]: Whether canceled events can be re-added to the queue
  ///   (default: `true`).
  ///
  /// ## When to use `retriable`
  ///
  /// - `retriable: true` (default): Affected events report a retriable
  ///   [EventCancel] and [BaseEvent.canRetry] returns `true`. Suitable when
  ///   cancellation is temporary or error-driven (for example, a network
  ///   timeout that can be retried).
  ///
  /// - `retriable: false`: The events are permanently canceled. Suitable when
  ///   the operation should never be attempted again (for example, invalid data
  ///   or an unauthorized action).
  ///
  /// The token itself stays canceled either way: an event that still holds
  /// it is canceled again immediately when re-added. Retrying requires
  /// creating the event again with a new [EventToken] (or without a token).
  ///
  /// ## Difference from `pause()`
  ///
  /// - `pause()` + `resume()`: Continues from paused state, event stays in
  ///   queue
  /// - `cancel(retriable: true)`: Stops the events; retry with a new token
  ///
  /// Has no effect if the token is already canceled.
  void cancel({Object? reason, bool retriable = true}) {
    if (isCancelled) return;
    _isPaused = false;
    _cancelData = (
      reason: reason ?? 'Cancelled by token',
      retriable: retriable,
    );
    _cancelCompleter?.complete(_cancelData);
    try {
      _notifyListeners();
    } finally {
      _managerListeners.clear();
    }
  }

  /// Whether this token is paused.
  bool get isPaused => _isPaused && !isCancelled;

  /// Whether this token has been canceled.
  bool get isCancelled => _cancelData != null;

  /// The cancellation data, or `null` if not canceled.
  TokenCancellation? get cancelData => _cancelData;

  /// Future that completes when this token is canceled.
  ///
  /// The completer is created lazily on first access.
  Future<TokenCancellation> get whenCancel {
    if (_cancelCompleter != null) return _cancelCompleter!.future;
    _cancelCompleter = Completer<TokenCancellation>();
    // If already cancelled, complete immediately
    if (_cancelData != null) {
      _cancelCompleter!.complete(_cancelData);
    }
    return _cancelCompleter!.future;
  }
}

// ======================= Retry Policy ==========================

/// {@template mz_core.RetryBackoff}
/// Strategy for calculating delay between retry attempts.
///
/// ## Backoff Strategies
///
/// Three backoff strategies are available:
///
/// ```dart
/// // Constant - same delay every time
/// final constant = RetryBackoff.constant(Duration(seconds: 1));
///
/// // Exponential - delays double: 1s, 2s, 4s, 8s...
/// final exponential = RetryBackoff.exponential(
///   initial: Duration(seconds: 1),
///   maxDelay: Duration(seconds: 30),
/// );
///
/// // Linear - delays increase by fixed amount: 1s, 2s, 3s, 4s...
/// final linear = RetryBackoff.linear(
///   initial: Duration(seconds: 1),
///   increment: Duration(seconds: 1),
/// );
/// ```
///
/// See also:
///
/// * [RetryPolicy], which combines backoff with retry attempt limits.
/// * [BaseEvent.retryPolicy], which attaches a retry policy to an event.
/// {@endtemplate}
abstract class RetryBackoff {
  /// Creates a constant backoff with fixed delay between retries.
  const factory RetryBackoff.constant(Duration delay) = _ConstantBackoff;

  /// Creates an exponential backoff with increasing delays.
  ///
  /// Delay doubles after each attempt: initial, 2x, 4x, 8x...
  /// Capped at [maxDelay] if provided.
  const factory RetryBackoff.exponential({
    required Duration initial,
    Duration? maxDelay,
    double multiplier,
  }) = _ExponentialBackoff;

  /// Creates a linear backoff with linearly increasing delays.
  ///
  /// Delay increases by [increment] after each attempt.
  const factory RetryBackoff.linear({
    required Duration initial,
    required Duration increment,
    Duration? maxDelay,
  }) = _LinearBackoff;

  /// Calculates the delay before the given retry attempt.
  ///
  /// [attempt] is 0-based (0 = first retry, 1 = second retry, etc.)
  Duration delay(int attempt);
}

// Maximum safe integer shared across Dart VM (64-bit) and JS/Web (53-bit).
const double _maxSafeDelayMicros = 9007199254740991;
const Duration _maxSafeDelay = Duration(microseconds: 9007199254740991);

class _ConstantBackoff implements RetryBackoff {
  const _ConstantBackoff(this._delay);
  final Duration _delay;

  @override
  Duration delay(int attempt) {
    if (attempt < 0) {
      throw ArgumentError.value(attempt, 'attempt', 'Must be non-negative');
    }
    return _delay.isNegative ? Duration.zero : _delay;
  }
}

class _ExponentialBackoff implements RetryBackoff {
  const _ExponentialBackoff({
    required this.initial,
    this.maxDelay,
    this.multiplier = 2.0,
  });

  final Duration initial;
  final Duration? maxDelay;
  final double multiplier;

  @override
  Duration delay(int attempt) {
    if (attempt < 0) {
      throw ArgumentError.value(attempt, 'attempt', 'Must be non-negative');
    }
    final cap = maxDelay;
    if (initial <= Duration.zero) return Duration.zero;
    final raw = initial.inMicroseconds * math.pow(multiplier, attempt);
    if (raw.isNaN || raw <= 0) return Duration.zero;
    if (!raw.isFinite || raw >= _maxSafeDelayMicros) {
      return cap != null && !cap.isNegative ? cap : _maxSafeDelay;
    }
    final duration = Duration(microseconds: raw.toInt());
    if (cap != null && duration > cap) {
      return cap.isNegative ? Duration.zero : cap;
    }
    return duration;
  }
}

class _LinearBackoff implements RetryBackoff {
  const _LinearBackoff({
    required this.initial,
    required this.increment,
    this.maxDelay,
  });

  final Duration initial;
  final Duration increment;
  final Duration? maxDelay;

  @override
  Duration delay(int attempt) {
    if (attempt < 0) {
      throw ArgumentError.value(attempt, 'attempt', 'Must be non-negative');
    }
    final cap = maxDelay;
    final raw =
        initial.inMicroseconds.toDouble() +
        increment.inMicroseconds.toDouble() * attempt;
    if (raw.isNaN || raw <= 0) return Duration.zero;
    if (!raw.isFinite || raw >= _maxSafeDelayMicros) {
      return cap != null && !cap.isNegative ? cap : _maxSafeDelay;
    }
    final duration = Duration(microseconds: raw.toInt());
    if (cap != null && duration > cap) {
      return cap.isNegative ? Duration.zero : cap;
    }
    return duration;
  }
}

/// {@template mz_core.RetryPolicy}
/// Policy for automatic event retries on failure.
///
/// Controls how many times an event should be retried and the delay
/// between attempts.
///
/// ## Basic Usage
///
/// Configuring retry with exponential backoff:
///
/// ```dart
/// RetryPolicy(
///   maxAttempts: 3,
///   backoff: RetryBackoff.exponential(
///     initial: Duration(seconds: 1),
///     maxDelay: Duration(seconds: 30),
///   ),
/// )
/// ```
///
/// ## Conditional Retry
///
/// Retry only specific errors:
///
/// ```dart
/// RetryPolicy(
///   maxAttempts: 3,
///   backoff: RetryBackoff.constant(Duration(seconds: 1)),
///   retryIf: (error) {
///     // Only retry network errors thrown by the action itself
///     return error is SocketException || error is TimeoutException;
///   },
/// )
/// ```
///
/// The policy only sees errors thrown by the event's action. When the
/// event's own [BaseEvent.timeout] elapses, the attempt is canceled
/// (an [EventCancel] with reason `'Event timed out'`) and the policy is not
/// consulted; a [TimeoutException] in `retryIf` matches only timeouts the
/// action raises itself, such as an HTTP client timeout.
///
/// See also:
///
/// * [RetryBackoff], which calculates delays between retry attempts.
/// * [BaseEvent.retryPolicy], which configures automatic retries for events.
/// * [EventRetry], which represents a pending retry state.
/// {@endtemplate}
class RetryPolicy {
  /// Creates a retry policy.
  ///
  /// [maxAttempts] is the maximum number of retry attempts (not including
  /// the initial attempt). Must be >= 1.
  ///
  /// [backoff] determines the delay between attempts.
  ///
  /// [retryIf] is an optional predicate to determine if a specific error
  /// should be retried. Defaults to retrying all errors.
  const RetryPolicy({
    required this.maxAttempts,
    required this.backoff,
    this.retryIf,
  }) : assert(maxAttempts >= 1, 'maxAttempts must be >= 1');

  /// Maximum number of retry attempts.
  final int maxAttempts;

  /// Strategy for calculating delay between attempts.
  final RetryBackoff backoff;

  /// Optional predicate to determine if an error should be retried.
  ///
  /// If `null`, all errors are retried. If provided, only errors where
  /// this returns `true` trigger a retry.
  final bool Function(Object error)? retryIf;

  /// Returns whether [error] should be retried on the given [attempt].
  bool shouldRetry(int attempt, Object error) {
    if (maxAttempts < 1 || attempt < 0 || attempt >= maxAttempts) return false;
    if (retryIf != null && !retryIf!(error)) return false;
    return true;
  }

  /// Returns the delay before the given retry [attempt].
  Duration getDelay(int attempt) => backoff.delay(attempt);
}

/// {@template mz_core.BaseEvent}
/// Abstract base class for creating custom events that can be processed by
/// [EventManager].
///
/// Events can be synchronous or asynchronous, cancellable, and support full
/// lifecycle state tracking.
///
/// ## Overview
///
/// Subclasses extend [BaseEvent] and override [buildAction] to define the
/// event's behavior.
///
/// ## Lifecycle States
///
/// Events go through these states:
/// 1. **Created** - `state = null`
/// 2. **Queued** - [EventQueue]
/// 3. **Started** - [EventStart]
/// 4. **Terminal** - [EventComplete], [EventError], or [EventCancel]
///
/// ## Basic Usage
///
/// Defining a simple async event:
///
/// ```dart
/// class FetchUserEvent extends BaseEvent<AppState> {
///   FetchUserEvent(this.userId, {super.debugKey});
///
///   final String userId;
///
///   @override
///   Future<User> buildAction(EventManager<AppState> manager) async {
///     return await api.fetchUser(userId);
///   }
/// }
///
/// // Usage
/// manager.addEventToQueue(
///   FetchUserEvent('123', debugKey: 'fetch-user'),
///   onDone: (event, user) => print('Fetched: $user'),
///   onError: (error) => print('Failed: $error'),
/// );
/// ```
///
/// ## Using Cancellation Tokens
///
/// Associate events with a token for group cancellation:
///
/// ```dart
/// final token = EventToken();
///
/// class UploadEvent extends BaseEvent<AppState> {
///   UploadEvent({super.token});
///
///   @override
///   Future<void> buildAction(EventManager<AppState> manager) async {
///     // Long-running operation
///   }
/// }
///
/// manager.addEventToQueue(UploadEvent(token: token));
///
/// // Cancel all events with this token
/// token.cancel(reason: 'User canceled');
/// ```
///
/// ## Timeout Support
///
/// Overriding [timeout] to set a maximum execution time:
///
/// ```dart
/// class ApiCallEvent extends BaseEvent<AppState> {
///   @override
///   Duration? get timeout => const Duration(seconds: 30);
///
///   @override
///   Future<Response> buildAction(EventManager<AppState> manager) async {
///     return await api.call(); // Times out after 30s
///   }
/// }
/// ```
///
/// ## Priority Queue
///
/// Overriding [priority] to process urgent events first:
///
/// ```dart
/// class UrgentEvent extends BaseEvent<AppState> {
///   @override
///   int get priority => 100; // Higher = processed first
///
///   @override
///   void buildAction(EventManager<AppState> manager) {
///     // Processed before events with lower priority
///   }
/// }
/// ```
///
/// ## Automatic Retry
///
/// Overriding [retryPolicy] for automatic retries on failure:
///
/// ```dart
/// class NetworkEvent extends BaseEvent<AppState> {
///   @override
///   RetryPolicy? get retryPolicy => RetryPolicy(
///     maxAttempts: 3,
///     backoff: RetryBackoff.exponential(
///       initial: Duration(seconds: 1),
///       maxDelay: Duration(seconds: 30),
///     ),
///   );
///
///   @override
///   Future<Data> buildAction(EventManager<AppState> manager) async {
///     return await api.fetchData(); // Retries on failure
///   }
/// }
/// ```
///
/// ## Progress Reporting
///
/// Report progress during long-running operations:
///
/// ```dart
/// class DownloadEvent extends BaseEvent<AppState> {
///   @override
///   Future<File> buildAction(EventManager<AppState> manager) async {
///     for (var i = 0; i <= 100; i += 10) {
///       await downloadChunk(i);
///       reportProgress(i / 100, message: 'Downloading: $i%');
///     }
///     return downloadedFile;
///   }
/// }
///
/// // Listen to progress
/// event.listen(
///   onProgress: (value, message) => print('Progress: $value - $message'),
///   onDone: (data) => print('Downloaded: $data'),
/// );
/// ```
///
/// ## Retry Behavior
///
/// By default, all events are retriable - even completed or errored events
/// can be re-executed by re-adding to the queue. Only events canceled with
/// `retriable: false` cannot be retried.
///
/// See also:
///
/// * [UndoableEvent], which adds undo and redo support to events.
/// * [BatchEvent], which processes multiple events as a batch.
/// * [EventManager], which executes queued events.
/// * [EventToken], which groups and controls related events.
/// * [EventState], which represents event lifecycle states.
/// {@endtemplate}
abstract class BaseEvent<T> with PropertyStore {
  /// Creates a new event with optional debugging key and cancellation token.
  ///
  /// [debugKey] is used for identifying the event during debugging.
  /// [token] can be used to control this event along with other events sharing
  /// the same token.
  BaseEvent({this.debugKey, EventToken? token}) : _token = token;

  /// A key used for debugging purposes to identify this event.
  final String? debugKey;

  // The token associated with this event, if any.
  final EventToken? _token;

  // Lazily materialized state controller for tracking event lifecycle.
  EventController? _stateControllerField;
  EventState? _inlineState;
  Object? _fastOwner;
  String? _cachedId;

  EventController get _stateController {
    var controller = _stateControllerField;
    if (controller == null) {
      controller = EventController._withState(debugKey, _inlineState);
      _inlineState = null;
      final owner = _fastOwner;
      controller._admissionOwner = owner;
      _stateControllerField = controller;
      if (owner case final _QueuedEvent<dynamic, dynamic> queued
          when !queued.isTerminated && !queued._observingState) {
        queued._observingState = true;
        controller.addListener(queued._onStateChange);
      }
    }
    return controller;
  }

  Object? get _currentAdmissionOwner => _stateControllerField != null
      ? _stateControllerField!._admissionOwner
      : _fastOwner;

  void _setAdmissionOwner(Object? owner) {
    _fastOwner = owner;
    _stateControllerField?._admissionOwner = owner;
  }

  /// Builds an error object when the event fails.
  ///
  /// Subclasses can override this method to customize error handling.
  BaseError buildError(
    Object error,
    StackTrace? stackTrace,
    EventManager<T> manager,
  ) {
    if (error is BaseError) return error;
    return BaseError(
      asyncError: AsyncError(error, stackTrace),
      onRetry: () => manager._addAgain(_forRetry()),
    );
  }

  /// Returns whether the event can be processed.
  ///
  /// Subclasses can override this method to add custom enabling logic.
  bool isEnabled(EventManager<T> manager) => manager.isInitialized;

  /// Adds listeners for various event states and returns an unsubscribe
  /// callback.
  ///
  /// - [onQueue]: Called when event is queued
  /// - [onPause]: Called when event is paused (not terminal, listener kept)
  /// - [onStart]: Called when event starts processing
  /// - [onProgress]: Called when event reports progress
  /// - [onDone]: Called when event completes successfully
  /// - [onError]: Called when event fails
  /// - [onCancel]: Called when event is canceled
  /// - [onRetry]: Called when event schedules an automatic retry
  ///
  /// The registration ends automatically at the first terminal state, which is
  /// delivered once even when a callback re-adds the event. Calling the
  /// returned function unsubscribes early and is idempotent.
  void Function() listen({
    void Function()? onQueue,
    void Function()? onPause,
    void Function()? onStart,
    void Function(double value, String? message)? onProgress,
    void Function(Object? data)? onDone,
    void Function(BaseError error)? onError,
    void Function(Object? reason)? onCancel,
    void Function(int attempt, Duration delay)? onRetry,
  }) {
    var settled = false;
    void listener(EventState? state) {
      // Nested deliveries can still reach a listener removed while settling.
      if (settled) return;
      if (state?.isTerminal ?? false) settled = true;
      if (state is EventError && onError != null) state._markReceived();
      state?.map(
        onQueue: onQueue,
        onPause: onPause, // Note: doesn't remove listener (not terminal)
        onStart: onStart,
        onProgress: onProgress,
        onRetry: onRetry,
        onDone: (data) {
          _stateController.removeListener(listener);
          return onDone?.call(data);
        },
        onError: (error) {
          _stateController.removeListener(listener);
          return onError?.call(error);
        },
        onCancel: (reason) {
          _stateController.removeListener(listener);
          return onCancel?.call(reason);
        },
      );
    }

    _stateController.addListener(listener);
    return () {
      if (settled) return;
      settled = true;
      _stateController.removeListener(listener);
    };
  }

  /// Executes the main action for this event.
  ///
  /// Concrete event subclasses implement this method.
  @protected
  FutureOr<Object?> buildAction(EventManager<T> manager);

  /// Captures physical settlement for the action returned by [buildAction].
  ///
  /// Usually identical to the result future. Composite events may report an
  /// earlier logical result while their children remain active. The returned
  /// future must settle only when that attempt's caller-owned work settles.
  @protected
  Future<Object?> physicalCompletion(Future<Object?> action) => action;

  /// Optional timeout for this event's execution.
  ///
  /// If an attempt takes longer than this duration, the event is canceled:
  /// its state becomes an [EventCancel] with reason `'Event timed out'` and
  /// `retriable: true`. A timeout is a cancellation, not an error, so it is
  /// not passed to [retryPolicy] and does not trigger an automatic retry.
  ///
  /// Dart cannot abort a running [Future]. The timed-out event resolves to
  /// `null` and gives up its place, so the next event of its key or of the
  /// queue starts while the future of [buildAction] may still be running.
  /// [EventManager.physicalActionCount] counts it until it ends.
  ///
  /// Subclasses can override this getter to set a timeout:
  ///
  /// ```dart
  /// class MyApiEvent extends BaseEvent<String> {
  ///   @override
  ///   Duration? get timeout => const Duration(seconds: 30);
  /// }
  /// ```
  ///
  /// Returns `null` by default (no timeout).
  Duration? get timeout => null;

  /// The priority of this event in the queue.
  ///
  /// Higher values are processed first. Default is 0.
  /// Events with equal priority are processed in FIFO order.
  ///
  /// ```dart
  /// class UrgentEvent extends BaseEvent<String> {
  ///   @override
  ///   int get priority => 100; // High priority
  /// }
  /// ```
  int get priority => 0;

  /// Optional retry policy for automatic retries on failure.
  ///
  /// If set, the event automatically retries on error according to the policy.
  /// Subclasses can override this getter to enable automatic retries:
  ///
  /// ```dart
  /// class MyApiEvent extends BaseEvent<String> {
  ///   @override
  ///   RetryPolicy? get retryPolicy => RetryPolicy(
  ///     maxAttempts: 3,
  ///     backoff: RetryBackoff.exponential(
  ///       initial: Duration(seconds: 1),
  ///     ),
  ///   );
  /// }
  /// ```
  ///
  /// Returns `null` by default (no automatic retry).
  RetryPolicy? get retryPolicy => null;

  /// Optional concurrency lane key for [Keyed] execution mode and
  /// [EventManager.operations] tracking.
  ///
  /// Events with distinct non-null keys run concurrently (up to
  /// [Keyed.maxConcurrency]), while events sharing the same key obey
  /// [conflictPolicy] (or [Keyed.defaultConflict]). Events with a `null` key
  /// remain keyless and can use the zero-Future synchronous fast path.
  ///
  /// An event keeps the key it is accepted with until it has ended.
  Object? get concurrencyKey => null;

  /// Optional per-event conflict policy override when [EventManager.mode] is
  /// [Keyed] and [concurrencyKey] is non-null.
  ///
  /// When `null`, [Keyed.defaultConflict] is used.
  KeyConflictPolicy? get conflictPolicy => null;

  /// Returns the event instance to enqueue when retried via
  /// [BaseError.onRetry] or [OperationTracker.retryKey].
  ///
  /// Defaults to returning `this`. Subclasses can override this method when
  /// retries require a fresh instance (for example with a new [EventToken]).
  BaseEvent<T> cloneForRetry() => this; // ignore: avoid_returning_this

  /// The event to add for a retry, which knows what this one has written.
  BaseEvent<T> _forRetry() => cloneForRetry();

  /// Reports progress during event execution.
  ///
  /// Called from within [buildAction] to notify listeners of progress.
  /// Progress [value] must be between 0.0 and 1.0.
  ///
  /// ```dart
  /// @override
  /// Future<String> buildAction(EventManager<AppState> manager) async {
  ///   for (var i = 0; i <= 100; i += 10) {
  ///     await processChunk(i);
  ///     reportProgress(i / 100, message: 'Processing: $i%');
  ///   }
  ///   return 'Done';
  /// }
  /// ```
  ///
  /// Listeners receive progress via [listen] or [EventState.map]:
  /// ```dart
  /// event.listen(
  ///   onProgress: (value, message) => print('$value: $message'),
  /// );
  /// ```
  ///
  /// Progress is only published while the event is running. Reports made
  /// before the event starts, while it waits for a retry, or after it has
  /// completed, failed or been canceled are ignored, so a late report cannot
  /// reopen a finished event.
  void reportProgress(double value, {String? message}) {
    if (!(state?.isRunning ?? false)) return;
    final progress = EventState.progress(value: value, message: message);
    try {
      _stateController.value = progress;
    } on Object catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }

  /// Pauses this event.
  ///
  /// Paused events remain in the queue but are skipped during processing.
  /// Calling [resume] continues processing.
  ///
  /// ## When to use `pause()` vs `cancel()`
  ///
  /// Calling `pause()` **temporarily stops** execution so it can **resume
  /// later**:
  /// ```dart
  /// // Pause during background state
  /// event.pause();
  ///
  /// // Resume when app returns to foreground
  /// event.resume();
  /// ```
  ///
  /// Calling `cancel()` **stops permanently** or **starts fresh**:
  /// ```dart
  /// // Cancel and potentially retry later
  /// event.cancel(reason: 'Network error', retriable: true);
  /// manager.addEventToQueue(event); // Re-adds as new
  /// ```
  ///
  /// Pausing during an automatic retry wait holds the retry: if the wait
  /// elapses while paused, the next attempt starts after [resume].
  ///
  /// An event paused before it is added is queued paused and starts after
  /// [resume].
  ///
  /// Has no effect if the event is already paused, running (including while
  /// it reports progress), or in a terminal state.
  void pause() {
    final current = state;
    if (current != null && (current.isTerminal || current.isRunning)) return;
    _stateController._onPause();
  }

  /// Resumes this event from paused state.
  ///
  /// The event will continue processing from where it was paused.
  ///
  /// Has no effect if the event is not paused.
  void resume() {
    if (_stateControllerField == null && _inlineState is! EventPause) return;
    _stateController._onResume();
  }

  /// Cancels this event.
  ///
  /// Canceled events are removed from the queue and will not be processed.
  ///
  /// ## Parameters
  ///
  /// - [reason]: Optional explanation for the cancellation.
  /// - [retriable]: Whether the event can be re-added to the queue later
  ///   (default: `true`).
  ///
  /// ## When to use `retriable`
  ///
  /// - `retriable: true` (default): Event can be re-added to queue, starting
  ///   fresh. Suitable for temporary or recoverable cancellations.
  ///
  /// - `retriable: false`: Event is permanently canceled. Suitable when the
  ///   operation should never be retried.
  ///
  /// ## Example
  ///
  /// ```dart
  /// // Cancel but allow retry later (default)
  /// event.cancel(reason: 'User navigated away');
  /// // Later: manager.addEventToQueue(event); // Works
  ///
  /// // Cancel permanently
  /// event.cancel(reason: 'Invalid data', retriable: false);
  /// // Later: manager.addEventToQueue(event); // Does nothing
  /// ```
  ///
  /// Dart cannot abort a running [Future]. The canceled event resolves to
  /// `null` and gives up its place, so the next event of its key or of the
  /// queue starts while the future of [buildAction] may still be running.
  ///
  /// ## Difference from `pause()`
  ///
  /// | | `pause()` + `resume()` | `cancel()` + re-add |
  /// |---|---|---|
  /// | Event location | Stays in queue | Removed, then re-added |
  /// | State on continue | Resumes from paused | Starts fresh |
  /// | Use case | Temporary hold | Stop and optionally retry |
  void cancel({Object? reason, bool retriable = true}) {
    // Don't cancel if already in a terminal state
    if (isUsed) return;
    _stateController._onCancel(
      reason: reason ?? 'Event cancelled',
      retriable: retriable,
    );
  }

  /// Adds this event to the event manager.
  ///
  /// Convenience method that calls [EventManager.enqueue].
  FutureOr<Object?> addTo(EventManager<T> manager) {
    return manager.enqueue(this);
  }

  /// The current state of this event.
  EventState? get state => _stateControllerField != null
      ? _stateControllerField!.value
      : _inlineState;

  /// Whether this event is paused.
  ///
  /// An event is paused if either:
  /// - It was directly paused via [pause]
  /// - Its [token] was paused
  bool get isPaused =>
      (_stateControllerField != null
          ? _stateControllerField!.isPaused
          : (_inlineState?.isPaused ?? false)) ||
      (token?.isPaused ?? false);

  /// Whether this event has been canceled.
  bool get isCancelled =>
      (_stateControllerField != null
          ? _stateControllerField!.isCancelled
          : (_inlineState?.isCancelled ?? false)) ||
      (token?.isCancelled ?? false);

  /// Whether this event has reached a terminal state (completed, errored,
  /// or canceled).
  bool get isUsed => _stateControllerField != null
      ? _stateControllerField!.isTerminal
      : (_inlineState?.isTerminal ?? false);

  /// Whether this event can be retried.
  ///
  /// Returns `true` for:
  /// - Fresh events (not yet processed)
  /// - Completed events
  /// - Errored events
  /// - Canceled events with `retriable: true`
  ///
  /// Returns `false` for:
  /// - Events currently in queue, running (including while reporting
  ///   progress), waiting for an automatic retry, or paused while admitted
  /// - Canceled events with `retriable: false`
  ///
  /// When the event's [token] is canceled, this reports the token's
  /// `retriable` flag. The token itself stays canceled, so re-adding an
  /// event that still holds it is canceled again immediately; retrying
  /// requires creating the event again with a new [EventToken].
  bool get canRetry {
    // Check token cancellation first (lazy check)
    if (token?.cancelData case final TokenCancellation cancelData) {
      return cancelData.retriable;
    }
    return switch (state) {
      EventQueue() ||
      EventStart() ||
      EventProgress() ||
      EventRetry() => false, // In progress
      EventPause() => switch (_currentAdmissionOwner) {
        _QueuedEvent() => false,
        final EventManager<dynamic> m => !m._isFastActiveEvent(this),
        _ => true,
      },
      EventCancel(:final retriable) => retriable, // Check retriable flag
      _ => true, // Completed/errored - always retriable
    };
  }

  /// The token associated with this event, if any.
  EventToken? get token => _token;

  static Type? _lastType;
  static late String _lastTypeName;
  static late String _lastInstanceString;
  static final _typeNameCache = HashMap<Type, String>();
  static final _instanceStringCache = HashMap<Type, String>();

  @pragma('vm:prefer-inline')
  String get _typeName {
    final t = runtimeType;
    if (identical(_lastType, t)) return _lastTypeName;
    final name = _typeNameCache[t] ??= t.toString();
    _lastType = t;
    _lastTypeName = name;
    _lastInstanceString = _instanceStringCache[t] ??= "Instance of '$name'";
    return name;
  }

  /// A human-readable name for this event, defaults to the event's type.
  String get name => debugKey ?? _typeName;

  /// A detailed description of this event.
  String get description => toString();

  @override
  String toString() {
    final t = runtimeType;
    if (identical(_lastType, t)) return _lastInstanceString;
    final name = _typeNameCache[t] ??= t.toString();
    final str = _instanceStringCache[t] ??= "Instance of '$name'";
    _lastType = t;
    _lastTypeName = name;
    _lastInstanceString = str;
    return str;
  }

  // Internal non-generic flag avoiding parameterized `is UndoableEvent<T>` checks.
  bool get _isUndoable => false;

  bool get _isOptimistic => false;

  // Whether it can only run with what [_accept] returns.
  bool get _needsAdmission => _isOptimistic;

  _EventRun<T>? _accept(
    _QueuedEvent<T, BaseEvent<T>> admission,
    EventManager<T> manager,
  ) => null;

  /// The state controller for testing purposes.
  @visibleForTesting
  EventController get stateController => _stateController;
}

// ======================= Execution Mode ==========================

/// Policy governing how [Keyed] execution handles a new event whose
/// [BaseEvent.concurrencyKey] already has an active or queued event.
enum KeyConflictPolicy {
  /// Queues the new event behind existing work for the same key (FIFO per key).
  queue,

  /// Cancels active and queued events for the same key and runs the latest
  /// event immediately.
  supersede,

  /// Ignores the new event when the same key is already active or queued.
  drop,
}

/// {@template mz_core.ExecutionMode}
/// Defines how [EventManager] processes events from its queue.
///
/// ## Available Modes
///
/// * [Sequential] - Process events one at a time, in order (default).
/// * [Concurrent] - Process multiple events simultaneously.
/// * [Keyed] - Run distinct concurrency keys in parallel while serializing,
///   superseding, or dropping conflicts on the same key.
/// * [RateLimited] - Limit event processing to a maximum rate.
///
/// ## Example
///
/// ```dart
/// // Sequential queue processing (default)
/// EventManager(mode: const Sequential());
///
/// // Process up to 5 events concurrently
/// EventManager(mode: const Concurrent(maxConcurrency: 5));
///
/// // Run distinct row/cell keys concurrently, superseding edits to the same cell
/// EventManager(
///   mode: const Keyed(
///     maxConcurrency: 8,
///     defaultConflict: KeyConflictPolicy.supersede,
///   ),
/// );
///
/// // Rate limit to 60 events per minute
/// EventManager(mode: const RateLimited(limit: 60, window: Duration(minutes: 1)));
/// ```
///
/// See also:
///
/// * [EventManager.mode], which configures queue execution on [EventManager].
/// {@endtemplate}
@immutable
sealed class ExecutionMode {
  /// Creates an execution mode.
  const ExecutionMode();

  /// Creates a [Sequential] execution mode.
  const factory ExecutionMode.sequential() = Sequential;

  /// Creates a [Concurrent] execution mode.
  const factory ExecutionMode.concurrent({int? maxConcurrency}) = Concurrent;

  /// Creates a [Keyed] execution mode.
  const factory ExecutionMode.keyed({
    int? maxConcurrency,
    KeyConflictPolicy defaultConflict,
    bool allowKeylessSyncBypass,
  }) = Keyed;

  /// Creates a [RateLimited] execution mode.
  const factory ExecutionMode.rateLimited({
    required int limit,
    required Duration window,
  }) = RateLimited;
}

/// {@template mz_core.Sequential}
/// Processes events one at a time, in order.
///
/// This is the default [ExecutionMode] for [EventManager]. Events are
/// processed sequentially, preserving execution order.
///
/// **Re-entrancy note:** Non-awaited `manager.enqueue(followUp)` from inside an
/// action is supported and runs after the current event finishes. Do **not**
/// `await manager.enqueue(...)` on the same [Sequential] manager from inside a
/// running action: the outer event holds the single sequential slot while
/// waiting for the inner event, causing a deadlock. Await such an event on a
/// manager of its own, or call what it does directly.
///
/// ## Example
///
/// ```dart
/// final manager = EventManager<AppState>(
///   mode: const Sequential(), // This is the default
/// );
/// ```
/// {@endtemplate}
final class Sequential extends ExecutionMode {
  /// Creates a sequential execution mode.
  const Sequential();

  @override
  bool operator ==(Object other) => other is Sequential;

  @override
  int get hashCode => runtimeType.hashCode;

  @override
  String toString() => 'Sequential()';
}

/// {@template mz_core.Concurrent}
/// Processes multiple events simultaneously.
///
/// Controls how many events [EventManager] can process at the same time
/// from its queue.
///
/// ## Example
///
/// ```dart
/// // Process up to 5 events concurrently
/// final pooled = EventManager<AppState>(
///   mode: const Concurrent(maxConcurrency: 5),
/// );
///
/// // Unlimited concurrency
/// final unlimited = EventManager<AppState>(
///   mode: const Concurrent(),
/// );
/// ```
/// {@endtemplate}
final class Concurrent extends ExecutionMode {
  /// Creates a concurrent execution mode.
  ///
  /// If [maxConcurrency] is `null` (default), unlimited events can run
  /// simultaneously. Otherwise, at most [maxConcurrency] events run at once.
  const Concurrent({this.maxConcurrency});

  /// Maximum number of concurrent executions, or `null` for unlimited.
  final int? maxConcurrency;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Concurrent && other.maxConcurrency == maxConcurrency;

  @override
  int get hashCode => Object.hash(runtimeType, maxConcurrency);

  @override
  String toString() => 'Concurrent(maxConcurrency: $maxConcurrency)';
}

/// {@template mz_core.Keyed}
/// Processes events with distinct [BaseEvent.concurrencyKey] values
/// concurrently while enforcing [defaultConflict] (or per-event
/// [BaseEvent.conflictPolicy]) for events sharing the same key.
///
/// When [allowKeylessSyncBypass] is `true` (the default), synchronous events
/// with a `null` [BaseEvent.concurrencyKey] execute inline on the zero-Future
/// fast path even while keyed asynchronous operations are in flight.
///
/// ## Example
///
/// ```dart
/// final manager = EventManager<String>(
///   mode: const Keyed(
///     maxConcurrency: 4,
///     defaultConflict: KeyConflictPolicy.supersede,
///   ),
/// );
/// ```
///
/// See also:
///
/// * [KeyConflictPolicy], which defines same-key conflict resolution.
/// * [OperationTracker], which tracks reactive per-key operation status.
/// * [ExecutionMode], which is the sealed base class for execution strategies.
/// {@endtemplate}
final class Keyed extends ExecutionMode {
  /// Creates a keyed execution mode.
  ///
  /// [maxConcurrency] must be `null` (unlimited) or greater than `0`.
  /// [defaultConflict] defaults to [KeyConflictPolicy.queue], and
  /// [allowKeylessSyncBypass] defaults to `true`.
  const Keyed({
    this.maxConcurrency,
    this.defaultConflict = KeyConflictPolicy.queue,
    this.allowKeylessSyncBypass = true,
  }) : assert(
         maxConcurrency == null || maxConcurrency > 0,
         'maxConcurrency must be greater than 0',
       );

  /// Maximum number of concurrent executions across distinct keys, or `null`
  /// for unlimited concurrency.
  final int? maxConcurrency;

  /// Default conflict policy for events sharing the same non-null
  /// [BaseEvent.concurrencyKey] when [BaseEvent.conflictPolicy] is `null`.
  ///
  /// Defaults to [KeyConflictPolicy.queue].
  final KeyConflictPolicy defaultConflict;

  /// Whether keyless synchronous events (`concurrencyKey == null`) may bypass
  /// in-flight keyed work on the zero-Future synchronous fast path.
  ///
  /// Defaults to `true`.
  final bool allowKeylessSyncBypass;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Keyed &&
          other.maxConcurrency == maxConcurrency &&
          other.defaultConflict == defaultConflict &&
          other.allowKeylessSyncBypass == allowKeylessSyncBypass;

  @override
  int get hashCode => Object.hash(
    runtimeType,
    maxConcurrency,
    defaultConflict,
    allowKeylessSyncBypass,
  );

  @override
  String toString() =>
      'Keyed(maxConcurrency: $maxConcurrency, '
      'defaultConflict: $defaultConflict, '
      'allowKeylessSyncBypass: $allowKeylessSyncBypass)';
}

/// {@template mz_core.RateLimited}
/// Processes up to [limit] events per [window] duration.
///
/// Events beyond the limit are queued and processed when the window resets.
/// No events are dropped—they're delayed until allowed.
///
/// Common scenarios include:
///
/// * API rate limits (for example, 100 requests/minute)
/// * Payment gateway restrictions
/// * Email/SMS sending limits
/// * Database write batching
/// * Throttling (`limit: 1` for one event per interval)
///
/// ## Example
///
/// ```dart
/// // Rate limit API calls to 60 per minute
/// final api = EventManager<AppState>(
///   mode: const RateLimited(
///     limit: 60,
///     window: Duration(minutes: 1),
///   ),
/// );
///
/// // Throttle to one event per 100ms
/// final throttled = EventManager<AppState>(
///   mode: const RateLimited(
///     limit: 1,
///     window: Duration(milliseconds: 100),
///   ),
/// );
/// ```
/// {@endtemplate}
final class RateLimited extends ExecutionMode {
  /// Creates a rate-limited execution mode.
  ///
  /// At most [limit] events are processed per [window] duration.
  /// A [limit] of `1` produces throttle-like behavior.
  const RateLimited({required this.limit, required this.window});

  /// Maximum number of events allowed per window.
  final int limit;

  /// Time window for rate limiting.
  final Duration window;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RateLimited && other.limit == limit && other.window == window;

  @override
  int get hashCode => Object.hash(runtimeType, limit, window);

  @override
  String toString() => 'RateLimited(limit: $limit, window: $window)';
}

/// {@template mz_core.BatchEvent}
/// An event that processes multiple sub-events as a batch.
///
/// [BatchEvent] groups related events and processes them together.
/// It can be configured to fail fast on the first error or collect all errors.
///
/// ## Basic Usage
///
/// Process multiple events as a batch:
///
/// <!-- not checked: SaveItemEvent is the app's own event -->
/// ```dart
/// final events = [
///   SaveItemEvent(item1),
///   SaveItemEvent(item2),
///   SaveItemEvent(item3),
/// ];
///
/// manager.addEventToQueue(
///   BatchEvent(events),
///   onDone: (event, results) => print('All saved: $results'),
///   onError: (error) => print('Batch failed: $error'),
/// );
/// ```
///
/// ## Eager vs Lazy Error Handling
///
/// Controlling error handling behavior:
///
/// ```dart
/// // Fail fast - stop on first error (default)
/// final failFast = BatchEvent(events, eagerError: true);
///
/// // Collect all errors - process all events, then report failures
/// final collectAll = BatchEvent(events, eagerError: false);
/// ```
///
/// ## The Events of a Batch
///
/// They run beside the queue, each with its own [BaseEvent.retryPolicy],
/// [BaseEvent.timeout], token and listeners. A canceled one gives the result
/// `null`. They end with the batch: a batch that is canceled or times out
/// cancels them, and a batch that fails cancels the ones it never started. When
/// its own [BaseEvent.retryPolicy] runs it again, it leaves out the events that
/// have succeeded, also those of a batch in it, and waits for what still runs.
///
/// What its [UndoableEvent]s have done is one step for the [UndoRedoManager].
///
/// ## Handling Batch Errors
///
/// Access failed events from [BatchError]:
///
/// ```dart
/// manager.addEventToQueue(
///   BatchEvent(events, eagerError: false),
///   onError: (error) {
///     if (error is BatchError) {
///       for (final pending in error.pendingEvents) {
///         print('Failed: ${pending.event} - ${pending.error}');
///       }
///       // Retry failed events
///       error.onRetry?.call();
///     }
///   },
/// );
/// ```
///
/// See also:
///
/// * [BaseEvent], which defines individual queued events.
/// * [BatchError], which collects failed batch events.
/// {@endtemplate}
class BatchEvent<T, E extends BaseEvent<T>> extends BaseEvent<T> {
  /// Creates a new batch event.
  ///
  /// [events] is the collection of events to process.
  /// [eagerError] determines if the batch should fail on first error or
  /// collect all errors.
  /// [concurrent] determines whether all events start simultaneously (`true`)
  /// or run one at a time (`false`, the default).
  BatchEvent(
    this.events, {
    this.eagerError = true,
    this.concurrent = false,
    super.debugKey,
    super.token,
  });

  /// The collection of events to process in this batch.
  final Iterable<E> events;

  /// Whether to fail immediately on the first error.
  ///
  /// If `true`, remaining events are not processed after an error.
  /// If `false`, all events are processed and errors are collected.
  final bool eagerError;

  /// Whether to execute events concurrently.
  ///
  /// If `true`, all events start simultaneously using [Future.wait].
  /// If `false` (default), events run one at a time in order.
  final bool concurrent;

  @override
  bool isEnabled(EventManager<T> manager) =>
      events.isNotEmpty && events.any((e) => e.isEnabled(manager));

  @override
  bool get _isUndoable => events.any((event) => event._isUndoable);

  @override
  bool get _needsAdmission => true;

  /// Whether [events] have failed in another batch, and are added again.
  bool _hasFailedEvents = false;

  _BatchRun<T, E>? _lastRun;

  @override
  _BatchRun<T, E> _accept(
    _QueuedEvent<T, BaseEvent<T>> admission,
    EventManager<T> manager,
  ) => _lastRun = _BatchRun<T, E>(
    this,
    admission,
    manager,
    admission.isAgain ? _lastRun : null,
  );

  @override
  FutureOr<List<Object?>> buildAction(EventManager<T> manager) {
    final admission = _currentAdmissionOwner;
    if (admission is! _QueuedEvent<T, BaseEvent<T>>) {
      throw StateError('A batch only runs when it is added to a manager');
    }
    final run = (admission._run! as _BatchRun<T, E>)..hasFailed = false;
    final attempt = EventBatchExecution<_BatchChild<T, E>, BaseError>(
      events: run.children,
      eagerError: eagerError,
      concurrent: concurrent,
      action: (child) => child.run(manager),
      physicalCompletion: (child, action) => child.physicalEnd ?? action,
      failure: (child, error, stackTrace) => error is BaseError
          ? error
          : child.event.buildError(error, stackTrace, manager),
      batchFailure: (failed) {
        final known = {for (final (:event, error: _) in failed) event};
        final pending = List<PendingEvent<T, E>>.unmodifiable([
          for (final (event: child, :error) in failed)
            if (error != null || child.isDue)
              (event: child.event, error: error),
          if (concurrent && eagerError)
            for (final child in run.children)
              if (child.isDue && !known.contains(child))
                (event: child.event, error: child.failure),
        ]);
        return BatchError<T, E>(
          pendingEvents: pending,
          onRetry: () => manager.addEventToQueue(
            BatchEvent<T, E>(
              pending.map((item) => item.event),
              eagerError: eagerError,
              concurrent: concurrent,
              token: token,
              debugKey: debugKey,
            ).._hasFailedEvents = true,
          ),
        );
      },
    );
    final action = attempt.run();
    _settlement.completion = attempt.completionFor(action);
    return action;
  }

  final _settlement = EventBatchSettlement();

  @override
  Future<Object?> physicalCompletion(Future<Object?> action) =>
      _settlement.completionFor(action);
}

/// What an event needs from being accepted by a manager to its end.
abstract interface class _EventRun<T> {
  /// The event is accepted.
  void begin();

  /// Completes when the events outside of its batch that it comes after have
  /// ended, or `null` when there are none.
  Future<void>? get turn;

  /// Runs [action] when all events that it comes after have ended.
  FutureOr<Object?> inTurn(FutureOr<Object?> Function() action);

  /// The admission ends, in [state] unless the event was canceled directly or
  /// its lifecycle failed.
  void end(EventState? state);

  /// The state it ended in is known to those who watch the event.
  void ended();
}

/// The events of one admission of a [BatchEvent].
///
/// They are accepted with the batch and run as part of it, each with its own
/// retries, timeout and listeners.
class _BatchRun<T, E extends BaseEvent<T>> implements _EventRun<T> {
  /// Goes on where [earlier] has failed, if there is one.
  _BatchRun(
    BatchEvent<T, E> batch,
    this._admission,
    this._manager,
    _BatchRun<T, E>? earlier,
  ) : _isEager = batch.eagerError {
    children = [
      if (earlier == null)
        for (final (index, event) in batch.events.indexed)
          _BatchChild(this, event, index, isAgain: batch._hasFailedEvents)
      else
        for (final child in earlier.children)
          if (child.isDone)
            child
          else
            _BatchChild(this, child.event, child.index, isAgain: true),
    ];
  }

  final _QueuedEvent<T, BaseEvent<T>> _admission;
  final EventManager<T> _manager;

  final bool _isEager;
  late final List<_BatchChild<T, E>> children;

  /// What to undo as one step, in the order it was done.
  final _undoable = <UndoableEvent<T>>[];
  bool _hasEnded = false;

  /// Whether an event has failed in this attempt of the batch.
  bool hasFailed = false;

  /// Whether the events that still wait for others do not start any more.
  bool get isStopped => _isEager && hasFailed;

  /// Whether the batch and all its events have ended.
  bool isSettled = false;

  @override
  void begin() {
    for (final child in children) {
      if (!child.isDone) child.accept(_manager);
    }
  }

  @override
  Future<void>? get turn =>
      children.any((child) => child.turn != null) ? _turnOfAll() : null;

  Future<void> _turnOfAll() async {
    for (final child in children) {
      for (var turn = child.turn; turn != null; turn = child.turn) {
        await turn;
      }
    }
  }

  @override
  FutureOr<Object?> inTurn(FutureOr<Object?> Function() action) => action();

  @override
  void end(EventState? state) {
    final errors = EventCallbackErrors();
    for (final child in children) {
      errors.invoke(() => child.endWith(_admission, state, _manager));
    }
    _hasEnded = true;
    errors
      ..invoke(settle)
      ..rethrowIfPresent();
  }

  @override
  void ended() {}

  /// Makes one undo step of what was done, once nothing runs any more.
  void settle() {
    if (!_hasEnded || isSettled || !children.every((c) => c.isSettled)) return;
    isSettled = true;
    try {
      if (_undoable.isNotEmpty) {
        _admission._recordUndo(
          _undoable.length == 1 ? _undoable.single : _UndoableBatch(_undoable),
          _manager,
        );
      }
    } finally {
      _admission._leaveUndoTurn();
    }
  }
}

/// An event of a [_BatchRun], across the attempts of the batch.
class _BatchChild<T, E extends BaseEvent<T>> {
  _BatchChild(this._batch, this.event, this.index, {required this.isAgain});

  final _BatchRun<T, E> _batch;
  final E event;
  final int index;

  /// Whether [event] is added again because it failed.
  bool isAgain;
  _QueuedEvent<T, BaseEvent<T>>? _admission;
  _RunElsewhere<T>? _elsewhere;
  bool _isStarted = false;

  /// Completes when the action of [event] has ended, while it runs or waits for
  /// its turn.
  Future<void>? physicalEnd;

  Future<void>? get turn => _admission?._run?.turn;

  bool get isSettled => _admission?.isSettled ?? true;

  /// Why [event] gave no result, once it has ended.
  BaseError? get failure => _elsewhere?.failure ?? _admission?.failure;

  /// Whether [event] has not run yet, and was not canceled either.
  bool get isDue =>
      !_isStarted && (failure != null || !(_admission?.isTerminated ?? false));

  /// Whether a batch that goes on where it failed has nothing to do for it.
  bool get isDone =>
      failure == null &&
      (_admission?.isTerminated ?? _elsewhere?._outcome.isCompleted ?? false);

  /// Readies [event] or, when it is under way elsewhere, joins that run.
  void accept(EventManager<T> manager) {
    _isStarted = false;
    physicalEnd = null;
    _admission = null;
    _elsewhere = null;
    if (event._currentAdmissionOwner case final owner?) {
      _elsewhere = _RunElsewhere(_batch, event, owner);
      return;
    }
    manager._beginAccepting();
    try {
      _admission = _QueuedEvent<T, E>(
        event: event,
        batch: _batch,
        order: index,
        isAgain: isAgain,
        onError: _ignore,
      )..enqueue(manager);
    } finally {
      manager._endAccepting();
    }
  }

  // The batch reports it.
  static void _ignore(BaseError error) {}

  /// Runs [event], unless an earlier attempt of the batch has done so or still
  /// does, or it was under way already.
  FutureOr<Object?> run(EventManager<T> manager) {
    if (_isStarted && failure != null) {
      isAgain = true;
      accept(manager);
    }
    if (_elsewhere case final run?) {
      _isStarted = true;
      return run.outcome;
    }
    final admission = _admission!;
    if (!admission.isTerminated && physicalEnd == null) {
      FutureOr<Object?> start() {
        _isStarted = true;
        return admission.execute();
      }

      final action = switch (admission._run) {
        final run? => run.inTurn(start),
        null => start(),
      };
      if (action is Future<Object?>) {
        late final Future<void> end;
        end = physicalEnd = action
            .then<void>((_) {}, onError: admission.handleAsyncError)
            .whenComplete(() {
              if (identical(physicalEnd, end)) physicalEnd = null;
            });
      }
    }
    Object? outcome(Object? data) => switch (admission.failure) {
      final failure? => throw failure,
      null => data,
    };
    final result = admission.result;
    if (result is Future<Object?>) return result.then(outcome);
    // The batch asks for the physical end of what returns a future.
    return physicalEnd == null
        ? outcome(result)
        : Future.sync(() => outcome(result));
  }

  /// Ends [event] when its batch ends, unless the batch only failed and the
  /// event has started.
  void endWith(
    _QueuedEvent<T, BaseEvent<T>> batch,
    EventState? state,
    EventManager<T> manager,
  ) {
    final admission = _admission;
    if (admission == null || admission.isTerminated) return;
    if (!_isStarted && batch.failure != null) {
      admission._failure = BaseError(
        asyncError: AsyncError(
          StateError('Event batch failed'),
          StackTrace.current,
        ),
        debugKey: event.debugKey,
      );
    }
    switch (state ?? batch._event.state) {
      case EventCancel() when batch.hasTimedOut && _isStarted:
        admission.timeOut(manager);
      case EventCancel(:final reason, :final retriable):
        admission.cancel(reason, manager, retriable: retriable);
      case _ when !_isStarted:
        admission.cancel('Event batch failed', manager);
      case _:
        break;
    }
  }
}

/// A run of an event that was under way when a batch with it began.
class _RunElsewhere<T> {
  _RunElsewhere(this._batch, this._event, this._owner) {
    _event._stateController.addListener(_onState);
  }

  final _BatchRun<T, BaseEvent<T>> _batch;
  final BaseEvent<T> _event;
  final Object _owner;
  final _outcome = Completer<Object?>();
  bool _isAwaited = false;

  /// Why it gave no result, once it has ended.
  BaseError? failure;

  /// What it returns.
  Future<Object?> get outcome {
    if (_owner case _QueuedEvent(
      isRunning: false,
      isTerminated: false,
      :final batch,
    ) when !identical(batch, _batch)) {
      throw StateError('$_event is waiting in a queue');
    }
    _isAwaited = true;
    return _outcome.future;
  }

  void _onState(EventState? state) {
    if (_outcome.isCompleted) return;
    switch (state) {
      case EventComplete(:final data):
        _outcome.complete(data);
      case EventError(:final error):
        // The batch reports what it waits for.
        if (_isAwaited) state._markReceived();
        failure = error;
      case EventCancel():
        if (_owner case _QueuedEvent(failure: final reason?)) failure = reason;
        if (failure == null) _outcome.complete();
      case _:
        return;
    }
    if (failure case final failure?) {
      _batch.hasFailed = true;
      _outcome
        ..future.ignore()
        ..completeError(failure);
    }
    _event._stateController.removeListener(_onState);
  }
}

/// The undoable events that one batch has done.
class _UndoableBatch<T> extends UndoableEvent<T> {
  _UndoableBatch(this.events) : _done = events.length;

  final List<UndoableEvent<T>> events;

  /// How many of [events] are in effect, so that an undo or redo that failed
  /// goes on where it stopped.
  int _done;

  @override
  void captureState(EventManager<T> manager) {}

  @override
  FutureOr<Object?> buildAction(EventManager<T> manager) => redo(manager);

  @override
  Future<void> undo(EventManager<T> manager) async {
    while (_done > 0) {
      final undone = events[_done - 1].undo(manager);
      if (undone is Future<void>) await undone;
      _done--;
    }
  }

  @override
  Future<void> redo(EventManager<T> manager) async {
    while (_done < events.length) {
      final redone = events[_done].redo(manager);
      if (redone is Future<void>) await redone;
      _done++;
    }
  }

  @override
  String get undoDescription =>
      {for (final event in events) event.undoDescription}.join(', ');
}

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

/// {@template mz_core.OptimisticEvent}
/// An event that shows values before the server has stored them.
///
/// It names the [values] to save, how to [read] and [show] the value of a key,
/// and the call that stores them ([commit]). What to show from then on, and
/// which keys to mark as saving or failed, follows from the [ledger], whatever
/// order the replies arrive in:
///
/// | When | What happens |
/// |---|---|
/// | The event is added to a manager | [show] gets the [values] |
/// | [commit] returns, at any time | [show], then [onConfirmed] |
/// | It throws and [retryPolicy] does not run it again | [show], then [onFailed] |
/// | It takes longer than [timeout] | the same; a late reply still counts |
/// | [show] throws for the [values] | nothing is sent, then [onFailed] |
/// | The event is canceled | [show], then [onFailed] |
/// | A newer event takes its place ([replaces]) | [show] |
/// | The manager is disposed | nothing |
///
/// Writes that share a scope of the [ledger] are sent one after the other, in
/// the order the events were added, in every [ExecutionMode] and whatever their
/// [priority]. An event that waits for that holds up no other work. In a
/// [Keyed] manager an event without a [concurrencyKey] has a key of its own.
///
/// A [BatchEvent] that its [retryPolicy] runs again keeps its place: its writes
/// go before those of events that were added later and have not started.
///
/// Of two calls that run at once, after a timeout or when an event took the
/// place of one that was on its way, only the server knows which it handles
/// last.
///
/// Adding a failed event again, as [BaseError.onRetry] and
/// [OperationTracker.retryKey] do, writes the values that still show as failed,
/// and so does a [BatchEvent] that runs it again. What a later event has written
/// stays. It is canceled when there are none.
///
/// ## Example
///
/// ```dart
/// class RenameItem extends OptimisticEvent<void, String, String> {
///   RenameItem(this.names, this.ledger, this.id, this.name);
///
///   final Map<String, String> names;
///   @override
///   final OptimisticLedger<String, String> ledger;
///   final String id;
///   final String name;
///
///   @override
///   Map<String, String> get values => {id: name};
///
///   @override
///   String read(String key) => names[key]!;
///
///   @override
///   void show(Map<String, String> values) => names.addAll(values);
///
///   @override
///   Future<void> commit(
///     EventManager<void> manager,
///     OptimisticWrite<String, String> write,
///   ) async {
///     // Send write.values to the server.
///   }
/// }
/// ```
///
/// See also:
///
/// * [OptimisticLedger], the record of what is under way and what has failed.
/// * [OperationTracker], which tells how the operation of a key fares.
/// * [BatchEvent], which saves the values of several events as one step.
/// {@endtemplate}
abstract class OptimisticEvent<T, K, V> extends BaseEvent<T> {
  /// Creates an optimistic event with optional debugging key and cancellation
  /// token.
  OptimisticEvent({super.debugKey, super.token});

  /// What this event failed to save the last time, which it is to make good when
  /// it is added again. The reply to it can still come.
  OptimisticWrite<K, V>? _failedWrite;

  /// Whether the last admission of this event left nothing to make good: its
  /// values were stored, or it was given up without a failure.
  bool _isSettled = false;

  @override
  bool get _isOptimistic => true;

  /// The record of the values this event writes. All events that write them
  /// share it, and run in one manager.
  OptimisticLedger<K, V> get ledger;

  /// What to save.
  Map<K, V> get values;

  /// The value the application holds for [key] now.
  V read(K key);

  /// Puts [values] on screen.
  ///
  /// They hold every key whose value or mark may have changed. The value can be
  /// the one that is shown already.
  @protected
  void show(Map<K, V> values);

  /// Stores the values of [write].
  ///
  /// Returning means that the server has stored them, also when the event was
  /// canceled in the meantime. Throw when it has not.
  @protected
  FutureOr<Object?> commit(
    EventManager<T> manager,
    OptimisticWrite<K, V> write,
  );

  /// What [result] says about whole scopes of the [ledger]: for each of them,
  /// what reads the value of a key from it.
  ///
  /// Override it when the server returns the new state, such as the saved row.
  @protected
  Map<Object?, V Function(K key)> returned(Object? result) => const {};

  /// Shows what [reply] changed, with the [result] of [commit] at hand.
  ///
  /// Override it to take over what [result] holds besides the values of the
  /// [ledger], for the `newestScopes` of [reply].
  @protected
  void showReply(OptimisticReply<K, V> reply, Object? result) =>
      show(reply.shown);

  /// Shows [values] after a save that failed or was canceled.
  ///
  /// Override it to know which change of what is shown is due to that. It is
  /// not called when a newer event took the place of this one.
  @protected
  void showRefused(Map<K, V> values) => show(values);

  /// Whether a value that the server refused stays on screen, marked, instead
  /// of going back to the confirmed one.
  ///
  /// [OperationTracker.dismissKey] and [OptimisticLedger.revert] show the
  /// confirmed one after all.
  bool get keepsFailure => false;

  /// The save that this event failed with the last time, as long as one of the
  /// refused values is still there: neither taken back nor stored or replaced
  /// since.
  @protected
  OptimisticWrite<K, V>? get refusedWrite => switch (_failedWrite) {
    final write? when write.isRefused => write,
    _ => null,
  };

  bool _marks(K key, OptimisticWrite<K, V> write) =>
      _refuses(key, write) &&
      switch (ledger[key]!.failure) {
        final failure? => failure.sequence <= write.sequence,
        null => false,
      };

  /// Whether the refused value of [write] for [key] was neither taken back nor
  /// replaced since.
  bool _refuses(K key, OptimisticWrite<K, V> write) =>
      ledger[key]?.failedWrites.contains(write) ?? false;

  void _takeBack(OptimisticWrite<K, V> write, EventManager<T> manager) {
    final refused = [
      for (final key in write.values.keys)
        if (_refuses(key, write)) key,
    ];
    final unmarked = {
      for (final key in refused)
        if (!_marks(key, write)) key: ledger[key]!.shown,
    };
    _changing(manager, refused, () {
      final values =
          {
            for (final key in refused) ...ledger.revert(key, only: write),
          }..removeWhere(
            (key, value) =>
                unmarked.containsKey(key) && identical(unmarked[key], value),
          );
      if (values.isNotEmpty) showRefused(values);
    });
  }

  /// What to save when this event is added again after its save failed.
  ///
  /// [failed] holds its values that still show as failed. Override this when
  /// one of them has others in it that may have changed since, such as a row
  /// that has its cells.
  @protected
  Map<K, V> valuesForRetry(Map<K, V> failed) => failed;

  /// Whether [write], which is what this event saves now, decides about the
  /// value of [key].
  ///
  /// With [KeyConflictPolicy.supersede] it takes the place of an earlier write
  /// that has not been stored when that is so for every key of that write.
  @protected
  bool replaces(OptimisticWrite<K, V> write, K key) =>
      write.values.containsKey(key);

  /// Called when the values were stored, unless a newer event took the place of
  /// this one. After a timeout or a cancel that can be later than [onFailed].
  @protected
  void onConfirmed(EventManager<T> manager, Object? result) {}

  /// Called when the event failed for good, timed out or was canceled, unless a
  /// newer event took its place.
  @protected
  void onFailed(EventManager<T> manager, BaseError error) {}

  KeyConflictPolicy _policyIn(EventManager<T> manager) =>
      conflictPolicy ??
      switch (manager.mode) {
        Keyed(:final defaultConflict) => defaultConflict,
        _ => KeyConflictPolicy.queue,
      };

  /// What to save now.
  Map<K, V> get _toSave => switch (_failedWrite) {
    final failed? => valuesForRetry(ledger.failedValuesOf(failed)),
    null => values,
  };

  /// Whether [KeyConflictPolicy.drop] keeps this event out of [manager].
  bool _isRefusedBy(EventManager<T> manager) {
    if (_policyIn(manager) != KeyConflictPolicy.drop) return false;
    final key = concurrencyKey;
    if (key != null && manager._pump.hasKey(key)) return true;
    try {
      return _toSave.keys.any((key) => ledger[key]?.isPending ?? false);
    } on Object {
      // It is accepted, and fails with this when it begins.
      return false;
    }
  }

  void _changing(
    EventManager<T> manager,
    Iterable<K> keys,
    void Function() change,
  ) => switch (manager._operations) {
    final operations? => operations.changeLedger(ledger, keys, change),
    null => change(),
  };

  @override
  BaseEvent<T> _forRetry() {
    final next = cloneForRetry();
    if (next is OptimisticEvent<T, K, V>) {
      next
        .._failedWrite = _failedWrite
        .._isSettled = _isSettled;
    }
    return next;
  }

  @override
  _OptimisticSave<T, K, V> _accept(
    _QueuedEvent<T, BaseEvent<T>> admission,
    EventManager<T> manager,
  ) => _OptimisticSave<T, K, V>(this, admission, manager);

  @override
  FutureOr<Object?> buildAction(EventManager<T> manager) {
    final admission = _currentAdmissionOwner;
    if (admission is! _QueuedEvent<T, BaseEvent<T>>) {
      throw StateError('A save only runs when it is added to a manager');
    }
    return (admission._run! as _OptimisticSave<T, K, V>).commit();
  }
}

/// One admission of an [OptimisticEvent], and the reply to its call.
class _OptimisticSave<T, K, V> implements _EventRun<T> {
  _OptimisticSave(this._event, this._admission, this._manager);

  final OptimisticEvent<T, K, V> _event;
  final _QueuedEvent<T, BaseEvent<T>> _admission;
  final EventManager<T> _manager;

  /// `null` when there was nothing to write.
  OptimisticWrite<K, V>? _write;

  /// The failed write that [_write] is to make good.
  OptimisticWrite<K, V>? _failed;
  bool _isCalling = false;
  bool _hasEnded = false;
  Object? _result;

  /// The events that go before this one although they were accepted later.
  final _overtakenBy = <_QueuedEvent<T, BaseEvent<T>>>[];

  /// Why the values were not stored, once it has ended without a reply.
  late BaseError _error;

  /// What code of the application threw when the values were to be shown. The
  /// event then fails as when its call does, but nothing is sent.
  AsyncError? _showError;

  OptimisticLedger<K, V> get _ledger => _event.ledger;

  @override
  void begin() {
    assert(
      _isOnlyManagerOf(_ledger),
      'The events of an OptimisticLedger must all run in the same manager',
    );
    if (_admission.batch != null && _event._isRefusedBy(_manager)) {
      return _giveUp('Dropped for the event under way');
    }
    try {
      if (!_show()) return _giveUp('Nothing left to save');
    } on Object catch (error, stackTrace) {
      final showError = _showError = AsyncError(error, stackTrace);
      if (_write case final write?) _failUnshown(write, showError);
      return;
    }
    final write = _write!;
    _overtake();
    if (_event._policyIn(_manager) != KeyConflictPolicy.supersede) return;
    _manager._supersede([
      for (final scope in write.scopes)
        for (final earlier in _ledger.pendingBefore(write, scope: scope))
          if (earlier.values.keys.every((key) => _event.replaces(write, key)))
            ?_admissionOf(earlier),
    ], incomingToken: _event.token);
  }

  /// Records what to save and shows it. Returns whether there is anything.
  bool _show() {
    // It has failed before that, and is only now tried again because of it.
    if (_admission.isAgain && _event._isSettled) return false;
    _failed = _event._failedWrite;
    final values = _event._toSave;
    if (values.isEmpty) return false;
    _event._changing(_manager, values.keys, () {
      final write = _write = _ledger.begin(
        values,
        before: {for (final key in values.keys) key: _event.read(key)},
        keepsFailure: _event.keepsFailure,
        tag: _event,
      );
      _event.show(write.values);
    });
    return true;
  }

  /// Marks the values of [write] as failed. They are not kept on screen, as
  /// they never got there.
  void _failUnshown(OptimisticWrite<K, V> write, AsyncError error) {
    _event._changing(_manager, write.values.keys, () {
      final before = _ledger.abandon(write);
      final unshown = _write = _ledger.begin(
        {for (final key in before.keys) key: write.values[key] as V},
        before: before,
        tag: _event,
      );
      final failure = BaseError(asyncError: error, debugKey: _event.debugKey);
      final shown = _ledger.fail(unshown, failure, isOpen: true);
      _report(() => _event.show(shown));
    });
  }

  void _giveUp(String reason) => _admission.terminate(
    _manager,
    state: _admission.cancelState(reason: reason, retriable: false),
  );

  /// Whether there was something to save.
  bool get _isSave => _write != null || _showError != null;

  static final _managers = Expando<EventManager<dynamic>>();

  bool _isOnlyManagerOf(OptimisticLedger<K, V> ledger) {
    final manager = _managers[ledger];
    if (manager == null || manager._closed) _managers[ledger] = _manager;
    return identical(_managers[ledger], _manager);
  }

  /// The admission that [write] waits in or runs in, if it was made by an event.
  static _QueuedEvent<T, BaseEvent<T>>? _admissionOf<T>(
    OptimisticWrite<Object?, Object?> write,
  ) => switch (write.tag) {
    OptimisticEvent<T, Object?, Object?>(
      _currentAdmissionOwner: final _QueuedEvent<T, BaseEvent<T>> admission,
    ) =>
      admission,
    _ => null,
  };

  /// The nearest event before this one in each scope of what it writes. It
  /// comes after the others there itself.
  Iterable<_QueuedEvent<T, BaseEvent<T>>> get _before sync* {
    final write = _write;
    if (write?.status != OptimisticWriteStatus.pending) return;
    yield* _overtakenBy.where((other) => !other.isTerminated);
    for (final scope in [...write!.scopes]) {
      for (final other in _othersBefore(write, scope)) {
        if (!other.precedes(_admission) && !other.isRunning) continue;
        yield other;
        break;
      }
    }
  }

  Iterable<_QueuedEvent<T, BaseEvent<T>>> _othersBefore(
    OptimisticWrite<K, V> write,
    Object? scope,
  ) => _ledger.pendingBefore(write, scope: scope).map(_admissionOf<T>).nonNulls;

  /// Lets this go first where a later event has not started: a batch that runs
  /// again keeps its place, but makes new writes.
  void _overtake() {
    final write = _write!;
    for (final scope in write.scopes) {
      for (final other in _othersBefore(write, scope)) {
        if (other.precedes(_admission)) break;
        if (other._run case final _OptimisticSave<T, Object?, Object?> save
            when !other.isRunning) {
          save._overtakenBy.add(_admission);
        }
      }
    }
  }

  @override
  Future<void>? get turn => _before
      .where((other) => !identical(other.outermost, _admission.outermost))
      .firstOrNull
      ?.whenEnded;

  @override
  FutureOr<Object?> inTurn(FutureOr<Object?> Function() action) =>
      _before.isEmpty ? action() : _afterOthers(action);

  Future<Object?> _afterOthers(FutureOr<Object?> Function() action) async {
    for (
      var other = _before.firstOrNull;
      other != null;
      other = _before.firstOrNull
    ) {
      await other.whenEnded;
    }
    // Its batch is about to end, and cancels what has not started.
    if (_admission.batch?.isStopped ?? false) return null;
    return action();
  }

  FutureOr<Object?> commit() {
    if (_showError case AsyncError(:final error, :final stackTrace)) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    _isCalling = true;
    final FutureOr<Object?> reply;
    try {
      reply = _event.commit(_manager, _write!);
    } on Object {
      _isCalling = false;
      rethrow;
    }
    if (reply is! Future<Object?>) {
      _stored(reply);
      return reply;
    }
    return reply.then(
      (result) {
        _stored(result);
        return result;
      },
      onError: (Object error, StackTrace stackTrace) {
        _refused(error, stackTrace);
        Error.throwWithStackTrace(error, stackTrace);
      },
    );
  }

  void _stored(Object? result) {
    _isCalling = false;
    final write = _write!;
    if (_manager._closed || !write.isOpen) return;
    _result = result;
    var returned = <Object?, V Function(K key)>{};
    _report(() => returned = _event.returned(result));
    final keys = {
      ...write.values.keys,
      for (final scope in returned.keys)
        for (final record in _ledger.recordsIn(scope)) record.key,
    };
    _event._changing(_manager, keys, () {
      OptimisticReply<K, V>? reply;
      _report(() => reply = _ledger.succeed(write, returned: returned));
      // The values are stored, whatever is wrong with the state that came back.
      final known = reply ?? _ledger.succeed(write);
      _report(() => _event.showReply(known, result));
    });
    if (_hasEnded) _report(ended);
  }

  void _refused(Object error, StackTrace stackTrace) {
    _isCalling = false;
    // Until it has ended, the engine decides whether to try again.
    if (!_hasEnded || _manager._closed) return;
    final write = _write!;
    _event._changing(_manager, write.values.keys, () {
      _report(() {
        final failure = _event.buildError(error, stackTrace, _manager);
        _event.show(_ledger.fail(write, failure));
      });
    });
  }

  /// Runs code of the application whose failure says nothing about the save.
  static void _report(void Function() callback) {
    try {
      callback();
    } on Object catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }

  @override
  void end(EventState? state) {
    _hasEnded = true;
    if (!_isSave || _manager._closed) return;
    final failure = state is EventError ? state.error : _admission.failure;
    _error = failure ?? _canceled(state ?? _event.state);
    final write = _write;
    _event
      .._failedWrite = switch (state) {
        EventComplete() => null,
        _ => failure == null ? _failed : write ?? _failed,
      }
      .._isSettled = failure == null && _event._failedWrite == null;
    if (write == null || !write.isOpen) return;
    _event._changing(_manager, write.values.keys, () {
      final values = failure != null
          ? _ledger.fail(write, failure, isOpen: _isCalling)
          : _ledger.abandon(write, isOpen: _isCalling);
      _admission._superseded ? _event.show(values) : _event.showRefused(values);
    });
  }

  BaseError _canceled(EventState? state) {
    final reason = state is EventCancel ? state.reason : null;
    return BaseError(
      asyncError: AsyncError(
        StateError('${reason ?? 'Event cancelled'}'),
        StackTrace.current,
      ),
      debugKey: _event.debugKey,
    );
  }

  @override
  void ended() {
    if (!_isSave || _manager._closed || _admission._superseded) return;
    if (_write?.status == OptimisticWriteStatus.confirmed) {
      _event.onConfirmed(_manager, _result);
    } else {
      _event.onFailed(_manager, _error);
    }
  }
}

/// {@template mz_core.EventController}
/// Lightweight event state controller for [BaseEvent] lifecycle management.
///
/// Unlike the general-purpose [Controller], this is purpose-built for
/// [BaseEvent] state management with:
/// - Simple state value tracking
/// - Single list of typed listeners
/// - Pattern matching for state filtering
/// - Minimal memory footprint
///
/// ## Basic Usage
///
/// Listen to event state changes:
///
/// ```dart
/// final controller = EventController();
///
/// controller.addListener((state) {
///   switch (state) {
///     case EventCancel(:final reason):
///       print('Canceled: $reason');
///     case EventComplete(:final data):
///       print('Done: $data');
///     default:
///       break;
///   }
/// });
/// ```
///
/// ## State Queries
///
/// Inspecting current state:
///
/// ```dart
/// if (controller.isPaused) {
///   print('Event is paused');
/// }
/// if (controller.isTerminal) {
///   print('Event has finished');
/// }
/// ```
///
/// See also:
///
/// * [BaseEvent], which uses [EventController] for lifecycle tracking.
/// * [EventState], which defines the state values tracked by this controller.
/// * [Controller], which provides general-purpose listener notification.
/// {@endtemplate}
class EventController {
  /// Creates a state controller with optional debug key.
  EventController({this.debugKey}) : _state = EventStateStore<EventState>();

  EventController._withState(this.debugKey, EventState? initialState)
    : _state = EventStateStore<EventState>(initialState);

  /// Debug key for identifying this controller.
  final String? debugKey;

  final EventStateStore<EventState> _state;
  Object? _admissionOwner;
  EventState? get _value => _state.value;

  /// The current event state.
  ///
  /// Setting this property commits a changed state before notifying every
  /// captured listener.
  EventState? get value => _state.value;

  set value(EventState? newValue) {
    if (newValue is EventCancel) {
      final owner = _admissionOwner;
      if (owner is EventManager<dynamic>) {
        final leading = owner._leadingFastCancelObserver(this, newValue);
        try {
          if (leading != null) {
            _state.setWithLeadingObserver(newValue, leading);
          } else {
            _state.value = newValue;
          }
        } finally {
          owner._onFastAsyncCancelledController(this);
        }
        return;
      }
      _state.value = newValue;
      return;
    }
    _state.value = newValue;
  }

  void _setWithLeadingObserver(EventState newValue, void Function() leading) {
    _state.setWithLeadingObserver(newValue, leading);
  }

  void _addListenerFirst(StateListener listener) =>
      _state.addListenerFirst(listener);

  // Pauses the event and notifies listeners.
  void _onPause() {
    if (isTerminal || isPaused) return;
    value = EventState.pause();
  }

  // Resumes the event from paused state and notifies listeners.
  // An event paused before admission returns to its fresh state.
  void _onResume() {
    if (!isPaused) return;
    final owner = _admissionOwner;
    Object? listenerError;
    StackTrace? listenerStack;
    try {
      value =
          (owner is _QueuedEvent ||
              (owner is EventManager && owner._isFastAdmittedController(this)))
          ? EventState.queue()
          : null;
    } on Object catch (e, s) {
      listenerError = e;
      listenerStack = s;
    }
    if (owner case final _QueuedEvent<dynamic, dynamic> queued) {
      if (listenerError != null) {
        try {
          queued._onResumed();
        } on Object catch (resumeError, resumeStack) {
          Zone.current.handleUncaughtError(resumeError, resumeStack);
        }
        Error.throwWithStackTrace(listenerError, listenerStack!);
      }
      queued._onResumed();
    } else if (listenerError != null) {
      Error.throwWithStackTrace(listenerError, listenerStack!);
    }
  }

  // Cancels the event with the given reason and retriable flag.
  void _onCancel({required Object? reason, required bool retriable}) {
    if (isTerminal) return;
    value = EventState.cancel(reason: reason, retriable: retriable);
  }

  /// Adds a listener for state changes.
  ///
  /// The listener receives all state changes and can filter handled states
  /// with pattern matching:
  ///
  /// ```dart
  /// controller.addListener((state) {
  ///   if (state is EventCancel) {
  ///     // Handle cancellation
  ///   }
  /// });
  /// ```
  void addListener(StateListener listener) => _state.addListener(listener);

  /// Removes one registration after the outermost active notification finishes.
  void removeListener(StateListener listener) =>
      _state.removeListener(listener);

  /// Number of stored event-state listener registrations.
  @visibleForTesting
  int get listenerCount => _state.listenerCount;

  /// Whether the event is paused.
  bool get isPaused => _value?.isPaused ?? false;

  /// Whether the event is currently running.
  bool get isRunning => _value?.isRunning ?? false;

  /// Whether the event has been canceled.
  bool get isCancelled => _value?.isCancelled ?? false;

  /// Whether the event has completed successfully.
  bool get isCompleted => _value?.isCompleted ?? false;

  /// Whether the event has reached a terminal state
  /// (completed, errored, or canceled).
  bool get isTerminal => _value?.isTerminal ?? false;

  /// Whether this controller has any listeners registered.
  bool get hasListeners => _state.hasListeners;
}

// ======================= Undo/Redo Manager ==========================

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
    for (final HistoryEntry(event: done) in _history.undoEntries) {
      if (identical(done, event)) return true;
      if (done is _UndoableBatch<T> && done.events.contains(event)) return true;
    }
    return false;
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
    _history.record(
      HistoryEntry<T>(event: event, timestamp: DateTime.timestamp()),
      merge: (previous, next) {
        if (!previous.event.canMergeWith(next.event)) return null;
        if (previous.event.mergeWith(next.event) case final merged?) {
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

// ======================= Event Manager ==========================

/// {@template mz_core.EventManager}
/// A manager for handling synchronous/asynchronous events in a
/// FIFO (First In, First Out) queue.
///
/// The [EventManager] provides functionality to:
/// * Queue and process events in order
/// * Pause and resume event processing
/// * Handle both synchronous and asynchronous events
/// * Support event cancellation and error handling
/// * Manage event listeners and callbacks
///
/// ## Basic Usage
///
/// Define a custom event and process it:
///
/// ```dart
/// class CustomEvent extends BaseEvent<String> {
///   CustomEvent({super.debugKey, super.token});
///
///   @override
///   FutureOr<Object?> buildAction(EventManager<String> manager) async {
///     await Future.delayed(Duration(seconds: 1));
///     return 'Hello, World!';
///   }
/// }
///
/// // Create an event manager
/// final manager = EventManager<String>();
///
/// // Add event with callbacks
/// final event = CustomEvent(debugKey: 'greeting');
/// manager.addEventToQueue(
///   event,
///   onDone: (event, result) => print('Completed: $result'),
///   onError: (error) => print('Failed: $error'),
/// );
/// ```
///
/// ## Pause and Resume
///
/// Controlling event processing:
///
/// ```dart
/// final manager = EventManager<String>();
///
/// // Queue events while paused
/// manager.pauseEvents();
/// manager.addEventToQueue(event1);
/// manager.addEventToQueue(event2);
///
/// // Resume processing
/// manager.resumeEvents();
/// ```
///
/// ## Token-Based Cancellation
///
/// Cancel events using tokens:
///
/// ```dart
/// final token = EventToken();
/// final cancellableEvent = CustomEvent(
///   debugKey: 'cancellable',
///   token: token,
/// );
/// manager.addEventToQueue(cancellableEvent);
///
/// // Cancel all events with this token
/// token.cancel();
/// ```
///
/// ## Backpressure Configuration
///
/// Configuring queue limits and overflow handling:
///
/// ```dart
/// final manager = EventManager<AppState>(
///   maxQueueSize: 1000,
///   overflowPolicy: OverflowPolicy.dropOldest,
///   frameBudget: Duration(milliseconds: 8),
/// );
/// ```
///
/// ## Undo/Redo Support
///
/// Enable undo/redo for undoable events:
///
/// ```dart
/// final undoManager = UndoRedoManager<AppState>(maxHistorySize: 50);
/// final manager = EventManager<AppState>(undoManager: undoManager);
///
/// // Later...
/// await manager.undoManager?.undo(manager);
/// await manager.undoManager?.redo(manager);
/// ```
///
/// ## Use Cases
///
/// The [EventManager] is particularly useful for workloads that need to:
/// * Ensure events are processed in order
/// * Handle a mix of sync and async operations
/// * Implement cancellable operations
/// * Manage state transitions with proper error handling
///
/// See also:
///
/// * [BaseEvent], which is the abstract base class for custom events.
/// * [EventToken], which groups and cancels related events.
/// * [UndoRedoManager], which manages undo and redo history.
/// * [EventLogger], which tracks event lifecycle transitions with logging.
/// {@endtemplate}
class EventManager<T> {
  /// Creates a new event manager.
  ///
  /// Logging is opt-in: supplying [logger] records event lifecycle entries,
  /// while leaving it `null` avoids logging overhead.
  ///
  /// **Parameters:**
  ///
  /// - [logger]: Optional event logger to track event processing (defaults to
  ///   `null`).
  /// - [debugLabel]: Optional label used for debugging purposes.
  /// - [maxBatchSize]: Maximum sync events before yielding to the event loop
  ///   (defaults to `50`).
  /// - [maxQueueSize]: Maximum queue size for backpressure (defaults to `null`
  ///   for unbounded).
  /// - [overflowPolicy]: Policy for queue overflow (defaults to
  ///   [OverflowPolicy.dropNewest]).
  /// - [frameBudget]: Time budget per batch before yielding (defaults to 8ms).
  /// - [undoManager]: Optional manager for undo/redo functionality.
  /// - [mode]: Execution mode — [Sequential] (default), [Concurrent], [Keyed],
  ///   or [RateLimited].
  /// - [onUnhandledError]: Optional manager-level fallback invoked when an
  ///   event fails with no per-call `onError` handler. When `null`, a failure
  ///   that nobody received is reported via [BaseError.onError].
  EventManager({
    this.logger,
    this.debugLabel,
    this.maxBatchSize = 50,
    this.maxQueueSize,
    this.overflowPolicy = OverflowPolicy.dropNewest,
    this.frameBudget = const Duration(milliseconds: 8),
    this.undoManager,
    this.mode = const Sequential(),
    this.onUnhandledError,
    this.turnScheduler,
    this.batchStopwatch,
    this.elapsedTime,
  }) {
    if (maxBatchSize <= 0) {
      throw ArgumentError.value(maxBatchSize, 'maxBatchSize');
    }
    if (maxQueueSize case final limit? when limit <= 0) {
      throw ArgumentError.value(limit, 'maxQueueSize');
    }
    if (frameBudget <= Duration.zero) {
      throw ArgumentError.value(frameBudget, 'frameBudget');
    }
    switch (mode) {
      case Sequential():
        break;
      case Concurrent(:final maxConcurrency):
        if (maxConcurrency != null && maxConcurrency <= 0) {
          throw ArgumentError.value(maxConcurrency, 'maxConcurrency');
        }
      case Keyed(:final maxConcurrency):
        if (maxConcurrency != null && maxConcurrency <= 0) {
          // coverage:ignore-start
          // Guarded by Keyed's const assert in debug/test builds.
          throw ArgumentError.value(maxConcurrency, 'maxConcurrency');
          // coverage:ignore-end
        }
      case RateLimited(:final limit, :final window):
        if (limit <= 0 || window <= Duration.zero) {
          throw ArgumentError.value(mode, 'mode');
        }
    }
  }

  /// Optional label used for debugging and diagnostics.
  final String? debugLabel;

  /// Optional manager-level handler for event failures when no `onError`
  /// callback was supplied to [enqueue] / [addEventToQueue].
  ///
  /// When `null`, [BaseError.onError] reports the failures nobody received.
  final OnError<T>? onUnhandledError;

  /// Hands a published failure to its handler, or reports it when nobody who
  /// was registered at this moment received it.
  void _deliverFailure(
    BaseEvent<T> event,
    EventError state,
    OnError<T>? onError,
  ) {
    if (onError ?? onUnhandledError case final handler?) {
      handler(state.error);
    } else if (!state._wasReceived) {
      BaseError.onError?.call(event, state.error);
    }
  }

  /// Publishes [state] and hands it to its handler, also when a listener of the
  /// state throws. Rethrows the first exception.
  void _publishFailure(
    BaseEvent<T> event,
    EventError state,
    OnError<T>? onError, {
    void Function()? publish,
  }) {
    EventCallbackErrors()
      ..invoke(publish ?? () => _setFinalState(event, state))
      ..invoke(() => _deliverFailure(event, state, onError))
      ..rethrowIfPresent();
  }

  void _setFinalState(BaseEvent<T> event, EventState state) {
    if (event._stateControllerField case final ctrl?) {
      ctrl.value = state;
    } else {
      event._inlineState = state;
    }
    if (_isDebug) event._recordState(state);
  }

  static bool get _isDebug {
    var inDebugMode = false;
    assert(inDebugMode = true, '');
    return inDebugMode;
  }

  /// The maximum number of synchronous events to process consecutively
  /// before yielding to the event loop.
  ///
  /// This value balances between processing efficiency and UI responsiveness:
  /// - Higher values (50-100) improve throughput for sync-heavy workloads
  ///   but may delay UI updates
  /// - Lower values (10-20) yield more frequently but add scheduling
  ///   overhead
  ///
  /// Typical usage scenarios:
  /// - **Data processing**: Use higher values (50-100)
  /// - **UI-driven apps**: Use lower values (10-30)
  /// - **Mixed workloads**: Default 50 is a good balance
  ///
  /// Defaults to `50`. Callback cost must be measured for each workload;
  /// a command count is not a guaranteed amount of frame work.
  final int maxBatchSize;

  /// Maximum number of events allowed in the queue.
  ///
  /// When `null` (default), the queue can grow unbounded; setting a positive
  /// limit prevents unbounded memory growth in high-throughput scenarios.
  ///
  /// When the limit is reached, behavior is determined by [overflowPolicy].
  ///
  /// **Example:**
  /// ```dart
  /// final manager = EventManager<AppState>(
  ///   maxQueueSize: 1000,
  ///   overflowPolicy: OverflowPolicy.dropOldest,
  /// );
  /// ```
  final int? maxQueueSize;

  /// Policy for handling new events when queue is full.
  ///
  /// Defaults to [OverflowPolicy.dropNewest]. Only applies when [maxQueueSize]
  /// is set.
  final OverflowPolicy overflowPolicy;

  /// Time budget for processing sync events before yielding to UI thread.
  ///
  /// The processor will yield after this duration even if [maxBatchSize]
  /// hasn't been reached. This ensures UI remains responsive.
  ///
  /// Defaults to 8ms. This excludes layout/raster work and cannot preempt
  /// an individual callback; tune it against measured application frame work.
  final Duration frameBudget;

  /// Optional manager for undo/redo functionality.
  ///
  /// When provided, [UndoableEvent]s will automatically be tracked and
  /// can be undone/redone through this manager.
  ///
  /// **Example:**
  /// ```dart
  /// final manager = EventManager<AppState>(
  ///   undoManager: UndoRedoManager(maxHistorySize: 50),
  /// );
  ///
  /// // Later...
  /// manager.undoManager?.undo(manager);
  /// ```
  final UndoRedoManager<T>? undoManager;

  /// The execution mode for queue processing.
  ///
  /// Controls how events are processed from the queue:
  ///
  /// * [Sequential] (default): Processes one event at a time in order.
  /// * [Concurrent]: Processes multiple events simultaneously, optionally
  ///   bounded by [Concurrent.maxConcurrency].
  /// * [Keyed]: Processes events with distinct [BaseEvent.concurrencyKey]
  ///   values concurrently while applying [Keyed.defaultConflict] (or
  ///   [BaseEvent.conflictPolicy]) on matching keys.
  /// * [RateLimited]: Caps event dispatch to [RateLimited.limit] events per
  ///   [RateLimited.window].
  ///
  /// Priority still determines **start order**, not completion order.
  /// Higher priority events start first, but multiple events may run
  /// concurrently.
  ///
  /// **Example:**
  /// ```dart
  /// // Process up to 5 events concurrently
  /// final manager = EventManager<AppState>(
  ///   mode: const Concurrent(maxConcurrency: 5),
  /// );
  ///
  /// // These can all run concurrently (up to the limit)
  /// manager.addEventToQueue(UpdateCellEvent('A1', value1));
  /// manager.addEventToQueue(UpdateCellEvent('B2', value2));
  /// manager.addEventToQueue(UpdateCellEvent('C3', value3));
  /// ```
  final ExecutionMode mode;

  final _actions = EventActionLifetime();
  final _shutdown = EventShutdown();
  final _deferredRetries =
      LinkedHashSet<_QueuedEvent<T, BaseEvent<T>>>.identity();
  OperationTracker<T>? _operations;
  BaseEvent<T>? _addedAgain;

  /// Adds [event] because it, or the event it was cloned from, has failed.
  FutureOr<Object?> _addAgain(BaseEvent<T> event) {
    final outer = _addedAgain;
    _addedAgain = event;
    try {
      return enqueue(event);
    } finally {
      _addedAgain = outer;
    }
  }

  /// Lazily initialized reactive per-key tracker for keyed operations.
  ///
  /// Nothing is allocated until this getter is accessed or an event with a
  /// non-null [BaseEvent.concurrencyKey] is enqueued.
  OperationTracker<T> get operations =>
      _operations ??= OperationTracker<T>._(this);

  /// The optional event logger used to track event processing, or `null` when
  /// logging is disabled (the default).
  ///
  /// Setting it logs events added from then on to the new logger; events
  /// already queued stay with the logger they were added to. Callers own
  /// any [EventLogger] they attach and are responsible for disposing it.
  EventLogger<T>? logger;

  /// Optional deferred event-turn scheduler; `null` preserves platform yielding.
  ///
  /// Custom schedulers return an idempotent canceler. Timer injection supports
  /// deterministic fake-clock tests while browser defaults use posted messages.
  final void Function() Function(void Function())? turnScheduler;

  /// Borrowed stopwatch reset/started/stopped by each dispatch batch.
  ///
  /// When `null`, uses the original real stopwatch. A fake clock can supply
  /// its own stopwatch without changing the configured frame budget.
  final Stopwatch? batchStopwatch;

  /// Nondecreasing elapsed clock for [RateLimited] windows.
  ///
  /// When `null`, uses the original real monotonic stopwatch. A fake clock
  /// (for example `() => fakeAsync.elapsed`) makes rate windows deterministic
  /// in tests without changing [mode].
  final Duration Function()? elapsedTime;

  late final _pump = EventQueuePump<_QueuedEvent<T, BaseEvent<T>>>(
    maxBatchSize: maxBatchSize,
    frameBudget: frameBudget,
    mode: mode,
    elapsedTime: elapsedTime,
    turnScheduler: turnScheduler,
    batchStopwatch: batchStopwatch,
  );
  late final EventAdmissionGate<_QueuedEvent<T, BaseEvent<T>>> _admissionGate =
      EventAdmissionGate(
        pump: _pump,
        maxQueueSize: maxQueueSize,
        overflowPolicy: overflowPolicy,
        overflowError: (candidate, pendingCount, limit) => QueueOverflowError(
          queueSize: pendingCount,
          maxQueueSize: limit,
          event: candidate as BaseEvent<T>,
        ),
      );
  bool get _isProcessing => _pump.isProcessing;
  bool get _isPaused => _pump.isPaused;
  bool get _closed => _pump.isClosed;
  late final _ownership = EventOwnership<_QueuedEvent<T, BaseEvent<T>>>(
    onCancelled: (admission) => admission._checkCancellation(this),
    onChanged: _onEventResumed,
  );
  final _streams = EventStreamPool();
  BaseEvent<T>? _fastActiveEvent;
  int _fastRunGen = 0;
  int _fastActiveRunGen = 0;
  Completer<Object?>? _fastActiveCompleter;
  BaseEvent<T>? _fastActiveLogEvent;
  EventLogger<T>? _fastActiveLog;
  int _fastActiveLogGen = 0;
  int _fastActiveLogStartMicros = 0;
  DateTime? _fastActiveLogQTs;
  DateTime? _fastActiveLogSTs;
  String? _fastActiveLogEventId;
  String? _fastActiveLogEventLabel;
  String? _fastActiveLogEventName;
  String? _fastActiveLogEventDescription;

  @pragma('vm:prefer-inline')
  bool _stillOwnsFastRun(BaseEvent<T> event, int runGen) =>
      identical(_fastActiveEvent, event) && _fastActiveRunGen == runGen;

  @pragma('vm:prefer-inline')
  void _clearFastActiveRun() {
    _fastActiveEvent = null;
    _fastActiveRunGen = 0;
  }

  @pragma('vm:prefer-inline')
  void _clearFastActiveLog() {
    _fastActiveLogEvent = null;
    _fastActiveLog = null;
    _fastActiveLogQTs = null;
    _fastActiveLogSTs = null;
    _fastActiveLogEventId = null;
    _fastActiveLogEventLabel = null;
    _fastActiveLogEventName = null;
    _fastActiveLogEventDescription = null;
  }

  @pragma('vm:prefer-inline')
  void _clearFastActiveLogIf(BaseEvent<T> event, int logGen) {
    if (identical(_fastActiveLogEvent, event) && _fastActiveLogGen == logGen) {
      _clearFastActiveLog();
    }
  }

  @pragma('vm:prefer-inline')
  bool _isFastActiveEvent(BaseEvent<T> event) =>
      identical(_fastActiveEvent, event);

  bool _isFastAdmittedController(EventController controller) {
    final fast = _fastActiveEvent;
    return fast != null && identical(fast._stateControllerField, controller);
  }

  void Function()? _leadingFastCancelObserver(
    EventController controller,
    EventCancel cancelState,
  ) {
    final fast = _fastActiveLogEvent;
    final log = _fastActiveLog;
    if (fast == null ||
        log == null ||
        !identical(fast._stateControllerField, controller)) {
      return null;
    }
    final logGen = _fastActiveLogGen;
    if (!isFastTrackedEvent(log, fast, logGen)) {
      _clearFastActiveLog();
      return null;
    }
    final startMicros = _fastActiveLogStartMicros;
    final qTs = _fastActiveLogQTs;
    final sTs = _fastActiveLogSTs;
    final eventId = _fastActiveLogEventId;
    final eventLabel = _fastActiveLogEventLabel;
    final eventName = _fastActiveLogEventName;
    final eventDescription = _fastActiveLogEventDescription;
    _clearFastActiveLog();
    return () {
      final elapsedMicros = readFastEventClockMicros(log) - startMicros;
      log._logFastSyncCancel(
        fast,
        logGen,
        cancelState.reason,
        qTs: qTs,
        sTs: sTs,
        cTs: cancelState.timeStamp,
        durationMicros: elapsedMicros,
        eventId: eventId,
        eventLabel: eventLabel,
        eventName: eventName,
        eventDescription: eventDescription,
      );
    };
  }

  /// Physical actions executing, including logically canceled pending Futures.
  int get activeEventCount => _pump.activeEventCount;

  /// Pending physical asynchronous actions, including direct execution.
  int get physicalActionCount => _actions.activeCount;

  /// Logically owned admissions, including retry waits.
  int get ownedAdmissionCount =>
      _ownership.admissionCount + (_fastActiveEvent != null ? 1 : 0);

  /// Owned token registrations shared across admissions.
  int get ownedTokenCount => _ownership.tokenCount;

  /// Stream subscriptions retained until completion or cancellation.
  int get ownedStreamCount => _streams.subscriptionCount;

  // Called when an individual event or token is resumed.
  void _onEventResumed() {
    final errors = EventCallbackErrors();
    if (_deferredRetries.isNotEmpty) {
      for (final admission in _deferredRetries.toList()) {
        errors.invoke(admission.resumeDeferredRetry);
      }
    }
    if (!_closed && hasEvents && !_isPaused) {
      errors.invoke(_isProcessing ? _scheduleNext : _processQueue);
    }
    errors.rethrowIfPresent();
  }

  /// Enqueues an event through the engine's admission and lifecycle rules.
  ///
  /// Synchronous actions may return synchronously. Queued or asynchronous
  /// actions return a Future; rejected, canceled, and **failed** actions
  /// resolve to `null` (failures transition the event to [EventError] and
  /// invoke `onError` if supplied, or else [onUnhandledError]; a failure that
  /// nobody received is reported via [BaseError.onError]).
  ///
  /// **Re-entrancy note:** Non-awaited `enqueue` from inside an action on the
  /// same manager is supported. Do **not** `await enqueue(...)` from inside a
  /// running action on the same [Sequential] manager, as the active event
  /// holds the single sequential slot and will deadlock.
  FutureOr<Object?> enqueue<E extends BaseEvent<T>>(
    E event, {
    OnDone<T, E>? onDone,
    OnError<T>? onError,
  }) => onDone == null
      ? _enqueueNoDone(event, onError)
      : _addEventWithDone<E>(event, onDone: onDone, onError: onError);

  /// Adds an [event] to the queue and starts processing when ready.
  ///
  /// Shares identical semantics with [enqueue], which is the preferred entry
  /// point in new code.
  ///
  /// Returns a [FutureOr] that completes with the event result, or `null` if:
  /// - Event is disabled via [BaseEvent.isEnabled]
  /// - Event was canceled or timed out
  /// - Event failed (errors are delivered to [onError], event listeners,
  ///   [onUnhandledError], or [BaseError.onError])
  /// - Queue is full and [overflowPolicy] is [OverflowPolicy.dropNewest]
  ///
  /// Do **not** `await addEventToQueue(...)` from inside a running action on
  /// the same [Sequential] manager (this self-deadlocks; non-awaited
  /// re-entrant enqueue is supported).
  ///
  /// Throws [QueueOverflowError] if queue is full and [overflowPolicy] is
  /// [OverflowPolicy.error].
  FutureOr<Object?> addEventToQueue<E extends BaseEvent<T>>(
    E event, {
    OnDone<T, E>? onDone,
    OnError<T>? onError,
  }) => onDone == null
      ? _enqueueNoDone(event, onError)
      : _addEventWithDone<E>(event, onDone: onDone, onError: onError);

  // Non-generic entry point when `onDone` is null, avoiding per-call `<E>`
  // type-argument vector instantiation and `OnDone<T, E>` runtime checks.
  FutureOr<Object?> _enqueueNoDone(BaseEvent<T> event, OnError<T>? onError) {
    if (_closed || event._currentAdmissionOwner != null) return null;
    final log = logger;
    if (log == null) {
      if (_canRunFastSyncCore(event)) {
        return _runFastNoDone(event, onError);
      }
      return _addEventGeneralNoDone(event, onError);
    }
    if (log._isDefaultEventLogger && _canRunFastSyncCore(event)) {
      if (!log.isEnabled || log.isDisposed) {
        return _runFastNoDone(event, onError);
      }
      if (maxQueueSize == null &&
          _fastActiveLogEvent == null &&
          log._canStartFastLogSync) {
        return _runFastLoggedNoDone(event, log, onError);
      }
    }
    return _addEventGeneralNoDone(event, onError);
  }

  @pragma('vm:prefer-inline')
  bool _hasNoFastToken(BaseEvent<T> event) {
    try {
      return event.token == null && !_closed;
    } on Object {
      return false;
    }
  }

  @pragma('vm:prefer-inline')
  bool _isNotFastPaused(BaseEvent<T> event) {
    try {
      return !event.isPaused && !_closed;
    } on Object {
      return false;
    }
  }

  @pragma('vm:prefer-inline')
  bool _isNotFastCancelledPreEnter(BaseEvent<T> event) {
    try {
      return !event.isCancelled && !_closed;
    } on Object {
      return false;
    }
  }

  @pragma('vm:prefer-inline')
  bool _isFastStateTerminal(BaseEvent<T> event) =>
      event._stateControllerField != null
      ? event._stateControllerField!.isTerminal
      : (event._inlineState?.isTerminal ?? false);

  @pragma('vm:prefer-inline')
  bool _isFastCancelled(
    BaseEvent<T> event, {
    required int runGen,
    EventLogger<T>? log,
    int? logGen,
    Future<Object?>? pendingAction,
    Future<Object?>? pendingSettlement,
    bool requireActive = true,
    bool enteredPump = true,
  }) {
    try {
      final cancelled = event.isCancelled;
      return cancelled ||
          _closed ||
          (requireActive && !_stillOwnsFastRun(event, runGen));
    } on Object catch (hookError, hookStack) {
      _ignoreFutureSafe(pendingAction);
      if (pendingSettlement != null &&
          !identical(pendingSettlement, pendingAction)) {
        _ignoreFutureSafe(pendingSettlement);
      }
      _abortFastSyncLifecycle(
        event,
        hookError,
        hookStack,
        runGen: runGen,
        log: log,
        logGen: logGen,
        enteredPump: enteredPump,
      );
    }
  }

  @pragma('vm:prefer-inline')
  bool _canRunFastSyncCore(BaseEvent<T> event) =>
      _fastActiveEvent == null &&
      _pump.canRunFastSync &&
      isInitialized &&
      event.concurrencyKey == null &&
      !event._needsAdmission &&
      _hasNoFastToken(event) &&
      event._stateControllerField == null &&
      (undoManager == null || !event._isUndoable) &&
      event._inlineState is! EventPause &&
      _isNotFastPaused(event) &&
      _isNotFastCancelledPreEnter(event) &&
      (event._inlineState is! EventCancel ||
          (event._inlineState! as EventCancel).retriable);

  @pragma('vm:prefer-inline')
  bool _canRunFastSyncFor(BaseEvent<T> event) =>
      _canRunFastSyncCore(event) &&
      (logger == null ||
          (logger!._isDefaultEventLogger &&
              (!logger!.isEnabled || logger!.isDisposed)));

  bool get _hasActiveLogger {
    final log = logger;
    if (log == null) return false;
    return !log._isDefaultEventLogger || (log.isEnabled && !log.isDisposed);
  }

  FutureOr<Object?> _runFastNoDone(BaseEvent<T> event, OnError<T>? onError) {
    event._fastOwner = this;
    try {
      if (!event.isEnabled(this) || _closed) {
        event._setAdmissionOwner(null);
        return null;
      }
    } on Object {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      rethrow;
    }
    if (!_hasNoFastToken(event) ||
        !_isNotFastPaused(event) ||
        !_isNotFastCancelledPreEnter(event) ||
        event._stateControllerField != null ||
        _fastActiveEvent != null ||
        !_pump.canRunFastSync ||
        _hasActiveLogger ||
        !identical(event._fastOwner, this)) {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      return _addEventGeneralNoDone(event, onError, precheckedEnabled: true);
    }

    if (event._inlineState != null) {
      event
        .._inlineState = null
        .._clearStateRecords();
    }
    if (_isDebug) {
      event
        .._recordState(EventQueue.instance)
        .._recordState(EventStart.instance);
    }
    event._inlineState = EventStart.instance;
    final runGen = ++_fastRunGen;
    _fastActiveEvent = event;
    _fastActiveRunGen = runGen;
    _pump.enterFastSync();

    FutureOr<Object?> action;
    try {
      if (event case final UndoableEvent<T> undoable) {
        undoable._capture(this, isAgain: identical(_addedAgain, event));
      }
      action = event.buildAction(this);
    } on Object catch (error, stackTrace) {
      return _handleFastSyncThrowNoDone(
        event,
        error,
        stackTrace,
        onError,
        runGen: runGen,
      );
    }

    if (action is Future<Object?>) {
      return _promoteFastAsyncNoDone(event, action, onError, runGen: runGen);
    }

    final stillOwned = _stillOwnsFastRun(event, runGen);
    if (!stillOwned || _closed || _isFastCancelled(event, runGen: runGen)) {
      if (_stillOwnsFastRun(event, runGen)) {
        _clearFastActiveRun();
        _finalizeFastCancellation(event);
        if (identical(event._currentAdmissionOwner, this)) {
          event._setAdmissionOwner(null);
        }
      }
      _pump.exitFastSync(failed: false);
      return null;
    }
    _clearFastActiveRun();
    event._setAdmissionOwner(null);
    final doneState = EventComplete(data: action);
    if (event._stateControllerField case final ctrl?) {
      var callbackFailed = false;
      try {
        ctrl.value = doneState;
        if (_isDebug) event._recordState(doneState);
      } on Object {
        callbackFailed = true;
        rethrow;
      } finally {
        _pump.exitFastSync(failed: callbackFailed);
      }
      return action;
    }
    event._inlineState = doneState;
    if (_isDebug) event._recordState(doneState);
    _pump.exitFastSync(failed: false);
    return action;
  }

  FutureOr<Object?> _runFastLoggedNoDone(
    BaseEvent<T> event,
    EventLogger<T> log,
    OnError<T>? onError,
  ) {
    event._fastOwner = this;
    try {
      if (!event.isEnabled(this) || _closed) {
        event._setAdmissionOwner(null);
        return null;
      }
    } on Object {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      rethrow;
    }
    if (!_hasNoFastToken(event) ||
        !_isNotFastPaused(event) ||
        !_isNotFastCancelledPreEnter(event) ||
        event._stateControllerField != null ||
        _fastActiveEvent != null ||
        !_pump.canRunFastSync ||
        _fastActiveLogEvent != null ||
        !identical(logger, log) ||
        !log._canStartFastLogSync ||
        !identical(event._fastOwner, this)) {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      return _addEventGeneralNoDone(event, onError, precheckedEnabled: true);
    }

    final int logGen;
    try {
      logGen = beginFastTrackedEvent(log, event);
    } on Object {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      } else if (identical(event._fastOwner, this)) {
        event._fastOwner = null;
      }
      rethrow;
    }

    if (_closed) {
      if (event._inlineState != null) {
        event
          .._inlineState = null
          .._clearStateRecords();
      }
      _finalizeFastCancellation(event);
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      } else if (identical(event._fastOwner, this)) {
        event._fastOwner = null;
      }
      finishFastTrackedEvent(log, event, logGen);
      return null;
    }

    final runGen = ++_fastRunGen;
    _fastActiveEvent = event;
    _fastActiveRunGen = runGen;

    if (event._inlineState != null) {
      event._clearStateRecords();
    }
    final EventState qState;
    DateTime? qTs;
    if (_isDebug) {
      qState = EventState.queue();
      qTs = qState.timeStamp;
    } else {
      qState = EventQueue.instance;
    }
    event._inlineState = qState;

    final String eventId;
    final String eventLabel;
    final String resolvedEventName;
    final String resolvedEventDescription;
    try {
      eventId = event.id;
      eventLabel = '$event';
      resolvedEventName = event.name;
      resolvedEventDescription = event.description;
    } on Object catch (error, stackTrace) {
      _abortFastSyncLifecycle(
        event,
        error,
        stackTrace,
        runGen: runGen,
        log: log,
        logGen: logGen,
        reason: 'Event admission failed',
        enteredPump: false,
      );
    }

    final startMicros = readFastEventClockMicros(log);
    if (isFastTrackedEvent(log, event, logGen)) {
      log._recordFastQueuedAndStarted();
    }
    _pump.enterFastSync();

    DateTime? sTs;
    if (_isDebug) {
      final sState = EventState.start();
      sTs = sState.timeStamp;
      event
        .._recordState(qState)
        .._recordState(sState)
        .._inlineState = sState;
    } else {
      event._inlineState = EventStart.instance;
    }

    _fastActiveLogEvent = event;
    _fastActiveLog = log;
    _fastActiveLogGen = logGen;
    _fastActiveLogStartMicros = startMicros;
    _fastActiveLogQTs = qTs;
    _fastActiveLogSTs = sTs;
    _fastActiveLogEventId = eventId;
    _fastActiveLogEventLabel = eventLabel;
    _fastActiveLogEventName = resolvedEventName;
    _fastActiveLogEventDescription = resolvedEventDescription;

    FutureOr<Object?> action;
    try {
      if (event case final UndoableEvent<T> undoable) {
        undoable._capture(this, isAgain: identical(_addedAgain, event));
      }
      action = event.buildAction(this);
    } on Object catch (error, stackTrace) {
      final elapsedMicros = readFastEventClockMicros(log) - startMicros;
      final stillOwned = _stillOwnsFastRun(event, runGen);
      if (!stillOwned || _closed || _isFastStateTerminal(event)) {
        if (_stillOwnsFastRun(event, runGen)) {
          _clearFastActiveRun();
          _finalizeFastCancellation(event);
          if (identical(event._currentAdmissionOwner, this)) {
            event._setAdmissionOwner(null);
          }
        }
        _clearFastActiveLogIf(event, logGen);
        try {
          if (isFastTrackedEvent(log, event, logGen)) {
            final cancelState = event.state;
            log._logFastSyncCancel(
              event,
              logGen,
              cancelState is EventCancel ? cancelState.reason : null,
              qTs: qTs,
              sTs: sTs,
              cTs: cancelState?.timeStamp,
              durationMicros: elapsedMicros,
              eventId: eventId,
              eventLabel: eventLabel,
              eventName: resolvedEventName,
              eventDescription: resolvedEventDescription,
            );
          }
        } on Object {
          // Preserve original action error if logging fails during teardown.
        }
        _pump.exitFastSync(failed: true);
        Error.throwWithStackTrace(error, stackTrace);
      }
      if (_isFastCancelled(event, runGen: runGen, log: log, logGen: logGen)) {
        if (_stillOwnsFastRun(event, runGen)) {
          _clearFastActiveRun();
          _finalizeFastCancellation(event);
          if (identical(event._currentAdmissionOwner, this)) {
            event._setAdmissionOwner(null);
          }
        }
        _clearFastActiveLogIf(event, logGen);
        var callbackFailed = false;
        try {
          if (isFastTrackedEvent(log, event, logGen)) {
            final cancelState = event.state;
            log._logFastSyncCancel(
              event,
              logGen,
              cancelState is EventCancel ? cancelState.reason : null,
              qTs: qTs,
              sTs: sTs,
              cTs: cancelState?.timeStamp,
              durationMicros: elapsedMicros,
              eventId: eventId,
              eventLabel: eventLabel,
              eventName: resolvedEventName,
              eventDescription: resolvedEventDescription,
            );
          }
        } on Object {
          callbackFailed = true;
          rethrow;
        } finally {
          _pump.exitFastSync(failed: callbackFailed);
        }
        return null;
      }

      final BaseError baseError;
      try {
        baseError = error is BaseError
            ? error
            : event.buildError(error, stackTrace, this);
      } on Object catch (hookError, hookStack) {
        _abortFastSyncLifecycle(
          event,
          hookError,
          hookStack,
          runGen: runGen,
          log: log,
          logGen: logGen,
        );
      }
      if (!_stillOwnsFastRun(event, runGen) ||
          _closed ||
          _isFastCancelled(event, runGen: runGen, log: log, logGen: logGen)) {
        if (_stillOwnsFastRun(event, runGen)) {
          _clearFastActiveRun();
          _finalizeFastCancellation(event);
          if (identical(event._currentAdmissionOwner, this)) {
            event._setAdmissionOwner(null);
          }
        }
        _clearFastActiveLogIf(event, logGen);
        var callbackFailed = false;
        try {
          if (isFastTrackedEvent(log, event, logGen)) {
            final cancelState = event.state;
            log._logFastSyncCancel(
              event,
              logGen,
              cancelState is EventCancel ? cancelState.reason : null,
              qTs: qTs,
              sTs: sTs,
              cTs: cancelState?.timeStamp,
              durationMicros: elapsedMicros,
              eventId: eventId,
              eventLabel: eventLabel,
              eventName: resolvedEventName,
              eventDescription: resolvedEventDescription,
            );
          }
        } on Object {
          callbackFailed = true;
          rethrow;
        } finally {
          _pump.exitFastSync(failed: callbackFailed);
        }
        return null;
      }

      RetryPolicy? policy;
      try {
        policy = event.retryPolicy;
      } on Object catch (hookError, hookStack) {
        _abortFastSyncLifecycle(
          event,
          hookError,
          hookStack,
          runGen: runGen,
          log: log,
          logGen: logGen,
        );
      }
      if (!_stillOwnsFastRun(event, runGen) ||
          _closed ||
          _isFastCancelled(event, runGen: runGen, log: log, logGen: logGen)) {
        if (_stillOwnsFastRun(event, runGen)) {
          _clearFastActiveRun();
          _finalizeFastCancellation(event);
          if (identical(event._currentAdmissionOwner, this)) {
            event._setAdmissionOwner(null);
          }
        }
        _clearFastActiveLogIf(event, logGen);
        var callbackFailed = false;
        try {
          if (isFastTrackedEvent(log, event, logGen)) {
            final cancelState = event.state;
            log._logFastSyncCancel(
              event,
              logGen,
              cancelState is EventCancel ? cancelState.reason : null,
              qTs: qTs,
              sTs: sTs,
              cTs: cancelState?.timeStamp,
              durationMicros: elapsedMicros,
              eventId: eventId,
              eventLabel: eventLabel,
              eventName: resolvedEventName,
              eventDescription: resolvedEventDescription,
            );
          }
        } on Object {
          callbackFailed = true;
          rethrow;
        } finally {
          _pump.exitFastSync(failed: callbackFailed);
        }
        return null;
      }

      if (policy != null) {
        _clearFastActiveLogIf(event, logGen);
        try {
          log._materializeFastToTracked(
            event,
            logGen,
            manager: this,
            runGen: runGen,
            qTs: qTs,
            sTs: sTs,
            eventId: eventId,
            eventLabel: eventLabel,
            eventName: resolvedEventName,
            eventDescription: resolvedEventDescription,
          );
        } on Object catch (hookError, hookStack) {
          _abortFastSyncLifecycle(
            event,
            hookError,
            hookStack,
            runGen: runGen,
            log: log,
            logGen: logGen,
          );
        }
        if (!_stillOwnsFastRun(event, runGen) ||
            _closed ||
            _isFastCancelled(event, runGen: runGen)) {
          if (_stillOwnsFastRun(event, runGen)) {
            _clearFastActiveRun();
            _finalizeFastCancellation(event);
            if (identical(event._currentAdmissionOwner, this)) {
              event._setAdmissionOwner(null);
            }
          }
          _pump.exitFastSync(failed: false);
          return null;
        }
        return _handleFastSyncThrowNoDone(
          event,
          error,
          stackTrace,
          onError,
          runGen: runGen,
          precomputedFailure: baseError,
          precomputedPolicy: policy,
        );
      }

      return _finishFastLoggedErrorNoDone(
        event,
        log,
        logGen,
        baseError,
        onError,
        runGen: runGen,
        qTs: qTs,
        sTs: sTs,
        elapsedMicros: elapsedMicros,
        eventId: eventId,
        eventLabel: eventLabel,
        eventName: resolvedEventName,
        eventDescription: resolvedEventDescription,
      );
    }

    if (action is Future<Object?>) {
      final stillOwned = _stillOwnsFastRun(event, runGen);
      if (!stillOwned ||
          _closed ||
          _isFastCancelled(
            event,
            runGen: runGen,
            log: log,
            logGen: logGen,
            pendingAction: action,
          )) {
        final elapsedMicros = readFastEventClockMicros(log) - startMicros;
        if (_stillOwnsFastRun(event, runGen)) {
          _finalizeFastCancellation(event);
        }
        _clearFastActiveLogIf(event, logGen);
        try {
          if (isFastTrackedEvent(log, event, logGen)) {
            final cancelState = event.state;
            log._logFastSyncCancel(
              event,
              logGen,
              cancelState is EventCancel ? cancelState.reason : null,
              qTs: qTs,
              sTs: sTs,
              cTs: cancelState?.timeStamp,
              durationMicros: elapsedMicros,
              eventId: eventId,
              eventLabel: eventLabel,
              eventName: resolvedEventName,
              eventDescription: resolvedEventDescription,
            );
          }
        } on Object catch (hookError, hookStack) {
          _ignoreFutureSafe(action);
          _abortFastSyncLifecycle(
            event,
            hookError,
            hookStack,
            runGen: runGen,
            log: log,
            logGen: logGen,
          );
        }
      } else {
        _clearFastActiveLogIf(event, logGen);
        try {
          log._materializeFastToTracked(
            event,
            logGen,
            manager: this,
            runGen: runGen,
            qTs: qTs,
            sTs: sTs,
            eventId: eventId,
            eventLabel: eventLabel,
            eventName: resolvedEventName,
            eventDescription: resolvedEventDescription,
          );
        } on Object catch (hookError, hookStack) {
          _ignoreFutureSafe(action);
          _abortFastSyncLifecycle(
            event,
            hookError,
            hookStack,
            runGen: runGen,
            log: log,
            logGen: logGen,
          );
        }
      }
      return _promoteFastAsyncNoDone(event, action, onError, runGen: runGen);
    }

    final elapsedMicros = readFastEventClockMicros(log) - startMicros;
    final stillOwned = _stillOwnsFastRun(event, runGen);
    if (!stillOwned ||
        _closed ||
        _isFastCancelled(event, runGen: runGen, log: log, logGen: logGen)) {
      if (_stillOwnsFastRun(event, runGen)) {
        _clearFastActiveRun();
        _finalizeFastCancellation(event);
        if (identical(event._currentAdmissionOwner, this)) {
          event._setAdmissionOwner(null);
        }
      }
      _clearFastActiveLogIf(event, logGen);
      var callbackFailed = false;
      try {
        if (isFastTrackedEvent(log, event, logGen)) {
          final cancelState = event.state;
          log._logFastSyncCancel(
            event,
            logGen,
            cancelState is EventCancel ? cancelState.reason : null,
            qTs: qTs,
            sTs: sTs,
            cTs: cancelState?.timeStamp,
            durationMicros: elapsedMicros,
            eventId: eventId,
            eventLabel: eventLabel,
            eventName: resolvedEventName,
            eventDescription: resolvedEventDescription,
          );
        }
      } on Object {
        callbackFailed = true;
        rethrow;
      } finally {
        _pump.exitFastSync(failed: callbackFailed);
      }
      return null;
    }
    _clearFastActiveRun();
    _clearFastActiveLog();

    event._setAdmissionOwner(null);
    final doneState = EventComplete(data: action);
    if (event._stateControllerField case final ctrl?) {
      final emitGroup = isFastTrackedEvent(log, event, logGen);
      var callbackFailed = false;
      try {
        if (_isDebug) event._recordState(doneState);
        if (emitGroup) {
          ctrl._setWithLeadingObserver(
            doneState,
            () => log._logFastSyncCompleted(
              event,
              logGen,
              action,
              qTs: qTs,
              sTs: sTs,
              cTs: doneState.timeStamp,
              durationMicros: elapsedMicros,
              eventId: eventId,
              eventLabel: eventLabel,
              eventName: resolvedEventName,
              eventDescription: resolvedEventDescription,
            ),
          );
        } else {
          ctrl.value = doneState;
        }
      } on Object {
        callbackFailed = true;
        rethrow;
      } finally {
        _pump.exitFastSync(failed: callbackFailed);
      }
      return action;
    }

    event._inlineState = doneState;
    if (_isDebug) event._recordState(doneState);
    if (isFastTrackedEvent(log, event, logGen)) {
      var callbackFailed = false;
      try {
        log._logFastSyncCompleted(
          event,
          logGen,
          action,
          qTs: qTs,
          sTs: sTs,
          cTs: doneState.timeStamp,
          durationMicros: elapsedMicros,
          eventId: eventId,
          eventLabel: eventLabel,
          eventName: resolvedEventName,
          eventDescription: resolvedEventDescription,
        );
      } on Object {
        callbackFailed = true;
        rethrow;
      } finally {
        _pump.exitFastSync(failed: callbackFailed);
      }
      return action;
    }
    _pump.exitFastSync(failed: false);
    return action;
  }

  FutureOr<Object?> _finishFastLoggedErrorNoDone(
    BaseEvent<T> event,
    EventLogger<T> log,
    int logGen,
    BaseError baseError,
    OnError<T>? onError, {
    required int runGen,
    required DateTime? qTs,
    required DateTime? sTs,
    required int elapsedMicros,
    required String eventId,
    required String eventLabel,
    required String eventName,
    required String eventDescription,
  }) {
    if (_stillOwnsFastRun(event, runGen)) _clearFastActiveRun();
    _clearFastActiveLogIf(event, logGen);
    final emitGroup = isFastTrackedEvent(log, event, logGen);
    Object? hookError;
    StackTrace? hookStack;
    try {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      final errState = EventError(baseError);
      if (_isDebug) event._recordState(errState);
      void logError() => log._logFastSyncError(
        event,
        logGen,
        errState,
        qTs: qTs,
        sTs: sTs,
        durationMicros: elapsedMicros,
        eventId: eventId,
        eventLabel: eventLabel,
        eventName: eventName,
        eventDescription: eventDescription,
      );
      _publishFailure(
        event,
        errState,
        onError,
        publish: () {
          if (event._stateControllerField case final ctrl?) {
            if (emitGroup) {
              ctrl._setWithLeadingObserver(errState, logError);
            } else {
              ctrl.value = errState;
            }
          } else {
            event._inlineState = errState;
            if (emitGroup) logError();
          }
        },
      );
    } on Object catch (e, s) {
      hookError = e;
      hookStack = s;
    }
    if (hookError != null) {
      try {
        finishFastTrackedEvent(log, event, logGen);
      } finally {
        _pump.exitFastSync(failed: true);
      }
      Error.throwWithStackTrace(hookError, hookStack!);
    }
    _pump.exitFastSync(failed: false);
    return null;
  }

  FutureOr<Object?> _handleFastSyncThrowNoDone(
    BaseEvent<T> event,
    Object error,
    StackTrace stackTrace,
    OnError<T>? onError, {
    required int runGen,
    BaseError? precomputedFailure,
    RetryPolicy? precomputedPolicy,
  }) {
    final stillOwned = _stillOwnsFastRun(event, runGen);
    if (!stillOwned || _closed || _isFastStateTerminal(event)) {
      if (_stillOwnsFastRun(event, runGen)) {
        _clearFastActiveRun();
        _finalizeFastCancellation(event);
        if (identical(event._currentAdmissionOwner, this)) {
          event._setAdmissionOwner(null);
        }
      }
      _pump.exitFastSync(failed: true);
      Error.throwWithStackTrace(error, stackTrace);
    }
    if (_isFastCancelled(event, runGen: runGen)) {
      if (_stillOwnsFastRun(event, runGen)) {
        _clearFastActiveRun();
        _finalizeFastCancellation(event);
        if (identical(event._currentAdmissionOwner, this)) {
          event._setAdmissionOwner(null);
        }
      }
      _pump.exitFastSync(failed: false);
      return null;
    }
    final BaseError baseError;
    if (precomputedFailure != null) {
      baseError = precomputedFailure;
    } else {
      try {
        baseError = error is BaseError
            ? error
            : event.buildError(error, stackTrace, this);
      } on Object catch (hookError, hookStack) {
        _abortFastSyncLifecycle(event, hookError, hookStack, runGen: runGen);
      }
      if (!_stillOwnsFastRun(event, runGen) ||
          _closed ||
          _isFastCancelled(event, runGen: runGen)) {
        if (_stillOwnsFastRun(event, runGen)) {
          _clearFastActiveRun();
          _finalizeFastCancellation(event);
          if (identical(event._currentAdmissionOwner, this)) {
            event._setAdmissionOwner(null);
          }
        }
        _pump.exitFastSync(failed: false);
        return null;
      }
    }
    RetryPolicy? policy;
    if (precomputedPolicy != null) {
      policy = precomputedPolicy;
    } else {
      try {
        policy = event.retryPolicy;
      } on Object catch (hookError, hookStack) {
        _abortFastSyncLifecycle(event, hookError, hookStack, runGen: runGen);
      }
      if (!_stillOwnsFastRun(event, runGen) ||
          _closed ||
          _isFastCancelled(event, runGen: runGen)) {
        if (_stillOwnsFastRun(event, runGen)) {
          _clearFastActiveRun();
          _finalizeFastCancellation(event);
          if (identical(event._currentAdmissionOwner, this)) {
            event._setAdmissionOwner(null);
          }
        }
        _pump.exitFastSync(failed: false);
        return null;
      }
    }
    _clearFastActiveRun();
    if (policy != null) {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      final _QueuedEvent<T, BaseEvent<T>> queued;
      try {
        queued = _QueuedEvent<T, BaseEvent<T>>._fromRunningFast(
          event: event,
          onDone: null,
          onError: onError,
          manager: this,
          alreadyTerminated: false,
        );
      } on Object catch (hookError, hookStack) {
        _abortFastSyncLifecycle(event, hookError, hookStack, runGen: runGen);
      }
      FutureOr<Object?> res;
      try {
        res = queued.handleFastError(
          error,
          stackTrace,
          this,
          waitForPhysical: true,
          precomputedFailure: baseError,
          precomputedPolicy: policy,
          hasPrecomputedPolicy: true,
        );
      } on Object {
        _pump.exitFastSync(failed: true);
        rethrow;
      }
      if (res is Future<Object?>) {
        _pump.promoteFastAsync(queued, res);
        return queued.result;
      }
      _pump.exitFastSync(failed: false);
      return res;
    }
    Object? hookError;
    StackTrace? hookStack;
    try {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      final errState = EventError(baseError);
      _publishFailure(event, errState, onError);
    } on Object catch (e, s) {
      hookError = e;
      hookStack = s;
    }
    if (hookError != null) {
      _pump.exitFastSync(failed: true);
      Error.throwWithStackTrace(hookError, hookStack!);
    }
    _pump.exitFastSync(failed: false);
    return null;
  }

  FutureOr<Object?> _promoteFastAsyncNoDone(
    BaseEvent<T> event,
    Future<Object?> action,
    OnError<T>? onError, {
    required int runGen,
  }) {
    final stillOwned = _stillOwnsFastRun(event, runGen);
    final alreadyCancelled =
        !stillOwned ||
        _closed ||
        _isFastCancelled(event, runGen: runGen, pendingAction: action);
    Future<Object?>? precomputedSettlement;
    Object? precomputedSettlementError;
    StackTrace? precomputedSettlementStack;
    Duration? precomputedTimeout;
    var hasPrecomputedTimeout = false;
    Object? precomputedTimeoutError;
    StackTrace? precomputedTimeoutStack;
    var canInlineFastAsync = false;
    if (!alreadyCancelled && event._stateControllerField == null) {
      try {
        precomputedTimeout = event.timeout;
        hasPrecomputedTimeout = true;
      } on Object catch (e, s) {
        precomputedTimeoutError = e;
        precomputedTimeoutStack = s;
      }
      if (precomputedTimeoutError == null &&
          precomputedTimeout == null &&
          _stillOwnsFastRun(event, runGen) &&
          event._stateControllerField == null &&
          !_closed &&
          !_isFastCancelled(event, runGen: runGen, pendingAction: action)) {
        canInlineFastAsync = true;
      }
    }
    if (canInlineFastAsync &&
        _stillOwnsFastRun(event, runGen) &&
        event._stateControllerField == null &&
        !_closed &&
        !_isFastCancelled(event, runGen: runGen, pendingAction: action)) {
      try {
        precomputedSettlement = event.physicalCompletion(action);
      } on Object catch (e, s) {
        precomputedSettlementError = e;
        precomputedSettlementStack = s;
      }
      if (precomputedSettlementError == null &&
          identical(precomputedSettlement, action) &&
          _stillOwnsFastRun(event, runGen) &&
          event._stateControllerField == null &&
          !_closed &&
          !_isFastCancelled(event, runGen: runGen, pendingAction: action)) {
        final completer = Completer<Object?>();
        _fastActiveEvent = event;
        _fastActiveRunGen = runGen;
        _fastActiveCompleter = completer;
        _actions.beginInline();
        _pump.beginFastAsync();
        unawaited(
          _driveFastAsyncNoDone(event, runGen, action, onError, completer),
        );
        return completer.future;
      }
    }
    final ownedNow = _stillOwnsFastRun(event, runGen);
    final terminatedNow =
        !ownedNow ||
        _closed ||
        _isFastCancelled(
          event,
          runGen: runGen,
          pendingAction: action,
          pendingSettlement: precomputedSettlement,
        );
    if (_stillOwnsFastRun(event, runGen)) {
      _clearFastActiveRun();
      if (terminatedNow) {
        _finalizeFastCancellation(event);
      }
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
    }
    final _QueuedEvent<T, BaseEvent<T>> queued;
    try {
      queued = _QueuedEvent<T, BaseEvent<T>>._fromRunningFast(
        event: event,
        onDone: null,
        onError: onError,
        manager: this,
        alreadyTerminated: terminatedNow,
      );
    } on Object catch (hookError, hookStack) {
      _ignoreFutureSafe(action);
      if (precomputedSettlement != null &&
          !identical(precomputedSettlement, action)) {
        _ignoreFutureSafe(precomputedSettlement);
      }
      _abortFastSyncLifecycle(event, hookError, hookStack, runGen: runGen);
    }
    final execution = queued.runAlreadyBuiltAsync(
      action,
      this,
      waitForPhysical: true,
      precomputedSettlement: precomputedSettlement,
      precomputedSettlementError: precomputedSettlementError,
      precomputedSettlementStack: precomputedSettlementStack,
      precomputedTimeout: precomputedTimeout,
      hasPrecomputedTimeout: hasPrecomputedTimeout,
      precomputedTimeoutError: precomputedTimeoutError,
      precomputedTimeoutStack: precomputedTimeoutStack,
    );
    _pump.promoteFastAsync(queued, execution);
    return queued.result;
  }

  void _onFastAsyncCancelledController(EventController controller) {
    final fast = _fastActiveEvent;
    if (fast == null || !identical(fast._stateControllerField, controller)) {
      return;
    }
    _clearFastActiveRun();
    final completer = _fastActiveCompleter;
    _fastActiveCompleter = null;
    if (identical(fast._currentAdmissionOwner, this)) {
      fast._setAdmissionOwner(null);
    }
    if (completer == null) return;
    _pump.finishFastAsync();
    if (!completer.isCompleted) completer.complete(null);
  }

  Future<void> _driveFastAsyncNoDone(
    BaseEvent<T> event,
    int runGen,
    Future<Object?> action,
    OnError<T>? onError,
    Completer<Object?> completer,
  ) async {
    // Ends the run, but keeps its slot in the queue.
    void endRun() {
      _clearFastActiveRun();
      _fastActiveCompleter = null;
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
    }

    // A canceled run has given up its slot already.
    void release() {
      if (!_stillOwnsFastRun(event, runGen)) return;
      endRun();
      _pump.finishFastAsync();
    }

    void deliverHookError(Object e, StackTrace s) {
      if (!completer.isCompleted) {
        completer.completeError(e, s);
      } else {
        Zone.current.handleUncaughtError(e, s);
      }
    }

    Object? data;
    var failed = false;
    Object? actionError;
    StackTrace? actionStack;
    try {
      data = await action;
    } on Object catch (e, s) {
      failed = true;
      actionError = e;
      actionStack = s;
    }
    _actions.endInline();

    var cancelled = !_stillOwnsFastRun(event, runGen) || _closed;
    if (!cancelled) {
      try {
        cancelled =
            event.isCancelled || _closed || !_stillOwnsFastRun(event, runGen);
      } on Object catch (e, s) {
        final owned = _stillOwnsFastRun(event, runGen);
        release();
        if (owned && !event.isUsed) {
          _cancelFastEventSafe(
            event,
            'Event lifecycle failed',
            retriable: false,
          );
        }
        deliverHookError(e, s);
        return;
      }
    }
    if (cancelled) {
      final owned = _stillOwnsFastRun(event, runGen);
      release();
      if (owned) _finalizeFastCancellation(event);
      if (!completer.isCompleted) completer.complete(null);
      return;
    }

    if (!failed) {
      release();
      final doneState = EventComplete(data: data);
      Object? listenerError;
      StackTrace? listenerStack;
      if (event._stateControllerField case final ctrl?) {
        try {
          ctrl.value = doneState;
        } on Object catch (e, s) {
          listenerError = e;
          listenerStack = s;
        }
        if (_isDebug) event._recordState(doneState);
      } else {
        event._inlineState = doneState;
        if (_isDebug) event._recordState(doneState);
      }
      if (!completer.isCompleted) completer.complete(data);
      if (listenerError != null) {
        Zone.current.handleUncaughtError(listenerError, listenerStack!);
      }
      return;
    }

    BaseError baseError;
    try {
      baseError = actionError is BaseError
          ? actionError
          : event.buildError(actionError!, actionStack, this);
    } on Object catch (e, s) {
      final owned = _stillOwnsFastRun(event, runGen);
      release();
      if (owned && !event.isUsed) {
        _cancelFastEventSafe(
          event,
          'Event lifecycle failed',
          retriable: false,
        );
      }
      deliverHookError(e, s);
      return;
    }
    var errCancelled = !_stillOwnsFastRun(event, runGen) || _closed;
    if (!errCancelled) {
      try {
        errCancelled =
            event.isCancelled || _closed || !_stillOwnsFastRun(event, runGen);
      } on Object catch (e, s) {
        final owned = _stillOwnsFastRun(event, runGen);
        release();
        if (owned && !event.isUsed) {
          _cancelFastEventSafe(
            event,
            'Event lifecycle failed',
            retriable: false,
          );
        }
        deliverHookError(e, s);
        return;
      }
    }
    if (errCancelled) {
      final owned = _stillOwnsFastRun(event, runGen);
      release();
      if (owned) _finalizeFastCancellation(event);
      if (!completer.isCompleted) completer.complete(null);
      return;
    }
    RetryPolicy? policy;
    try {
      policy = event.retryPolicy;
    } on Object catch (e, s) {
      final owned = _stillOwnsFastRun(event, runGen);
      release();
      if (owned && !event.isUsed) {
        _cancelFastEventSafe(
          event,
          'Event lifecycle failed',
          retriable: false,
        );
      }
      deliverHookError(e, s);
      return;
    }
    var policyCancelled = !_stillOwnsFastRun(event, runGen) || _closed;
    if (!policyCancelled) {
      try {
        policyCancelled =
            event.isCancelled || _closed || !_stillOwnsFastRun(event, runGen);
      } on Object catch (e, s) {
        final owned = _stillOwnsFastRun(event, runGen);
        release();
        if (owned && !event.isUsed) {
          _cancelFastEventSafe(
            event,
            'Event lifecycle failed',
            retriable: false,
          );
        }
        deliverHookError(e, s);
        return;
      }
    }
    if (policyCancelled) {
      final owned = _stillOwnsFastRun(event, runGen);
      release();
      if (owned) _finalizeFastCancellation(event);
      if (!completer.isCompleted) completer.complete(null);
      return;
    }
    if (policy != null) {
      endRun();
      final _QueuedEvent<T, BaseEvent<T>> queued;
      try {
        queued = _QueuedEvent<T, BaseEvent<T>>._fromRunningFast(
          event: event,
          onDone: null,
          onError: onError,
          manager: this,
          alreadyTerminated: false,
        );
      } on Object catch (e, s) {
        _pump.finishFastAsync();
        deliverHookError(e, s);
        return;
      }
      var slotReleased = false;
      void releaseSlot() {
        if (slotReleased) return;
        slotReleased = true;
        _pump.finishFastAsync();
      }

      queued.attachSlotRelease(releaseSlot);
      FutureOr<Object?> res;
      try {
        res = queued.handleFastError(
          actionError!,
          actionStack!,
          this,
          waitForPhysical: true,
          precomputedFailure: baseError,
          precomputedPolicy: policy,
          hasPrecomputedPolicy: true,
        );
      } on Object catch (e, s) {
        releaseSlot();
        if (!completer.isCompleted) {
          if (queued.hasLifecycleFailure) {
            completer.completeError(e, s);
          } else {
            completer.complete(null);
            Zone.current.handleUncaughtError(e, s);
          }
        }
        return;
      }
      if (res is Future<Object?>) {
        // Keep the concurrency slot occupied until physical completion (`res`),
        // while settling the caller's `completer` from logical completion
        // (`queued.result`) immediately on timeout or cancellation.
        unawaited(
          res.then<void>(
            (_) => releaseSlot(),
            onError: (Object _, StackTrace _) => releaseSlot(),
          ),
        );
        final logical = queued.result;
        if (logical is Future<Object?>) {
          unawaited(
            logical.then<void>(
              (value) {
                if (!completer.isCompleted) completer.complete(value);
              },
              onError: (Object e, StackTrace s) {
                if (!completer.isCompleted) completer.completeError(e, s);
              },
            ),
          );
        } else {
          if (!completer.isCompleted) completer.complete(logical);
        }
        return;
      }
      releaseSlot();
      if (!completer.isCompleted) completer.complete(res);
      return;
    }
    release();
    final errState = EventError(baseError);
    Object? listenerError;
    StackTrace? listenerStack;
    if (event._stateControllerField case final ctrl?) {
      try {
        ctrl.value = errState;
      } on Object catch (e, s) {
        listenerError = e;
        listenerStack = s;
      }
      if (_isDebug) event._recordState(errState);
    } else {
      event._inlineState = errState;
      if (_isDebug) event._recordState(errState);
    }
    if (!completer.isCompleted) completer.complete(null);
    if (listenerError != null) {
      Zone.current.handleUncaughtError(listenerError, listenerStack!);
    }
    try {
      _deliverFailure(event, errState, onError);
    } on Object catch (e, s) {
      Zone.current.handleUncaughtError(e, s);
    }
  }

  bool _reservePlace(BaseEvent<T> event) {
    if (_admissionGate.acquire(event)) {
      _beginAccepting();
      return true;
    }
    _operations?._markDropped(event);
    return false;
  }

  /// The event has its place in the queue, or was not accepted after all.
  void _leavePlace() {
    _admissionGate.release();
    _endAccepting();
  }

  /// How many events are being accepted: a batch and the ones in it.
  int _accepting = 0;

  /// The listeners of [operations] hear of nothing before [_endAccepting]. What
  /// they add comes after a batch, so all of it must have its place by then.
  void _beginAccepting() => _accepting++;

  void _endAccepting() {
    if (--_accepting == 0) _operations?._notifyHeld();
  }

  bool _resolveKeyConflict(BaseEvent<T> event) {
    if (event case final OptimisticEvent<T, dynamic, dynamic> save) {
      return !save._isRefusedBy(this);
    }
    final executionMode = mode;
    if (executionMode is! Keyed) return true;
    final key = event.concurrencyKey;
    if (key == null) return true;
    final policy = event.conflictPolicy ?? executionMode.defaultConflict;
    switch (policy) {
      case KeyConflictPolicy.queue:
        return true;
      case KeyConflictPolicy.drop:
        return !_pump.hasKey(key);
      case KeyConflictPolicy.supersede:
        _supersedeKey(key, incomingToken: event.token);
        return !_closed;
    }
  }

  void _supersedeKey(Object key, {EventToken? incomingToken}) => _supersede([
    ..._pump.removeQueuedForKey(key),
    ?_pump.activeForKey(key),
  ], incomingToken: incomingToken);

  void _supersede(
    List<_QueuedEvent<T, BaseEvent<T>>> affected, {
    EventToken? incomingToken,
  }) {
    for (final entry in affected) {
      entry._superseded = true;
      final token = entry._event.token;
      try {
        EventCallbackErrors()
          ..invoke(() {
            if (token != null &&
                !identical(token, incomingToken) &&
                !_ownership.hasOtherAdmissionsForToken(
                  token,
                  excluding: affected,
                )) {
              token.cancel(
                reason: 'Superseded by newer event',
                retriable: false,
              );
            }
          })
          ..invoke(() {
            entry.cancel('Superseded by newer event', this, retriable: false);
          })
          ..rethrowIfPresent();
      } on Object catch (error, stackTrace) {
        // What goes wrong with the old event must not keep the new one out.
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    }
  }

  bool _cancelKey(Object key, {required Object reason}) {
    var cancelled = false;
    final queued = _pump.removeQueuedForKey(key);
    final active = _pump.activeForKey(key) ?? _operations?._owners[key];
    final affected = <_QueuedEvent<T, BaseEvent<T>>>[
      ...queued,
      if (active != null && !active.isTerminated) active,
    ];
    for (final entry in queued) {
      cancelled = true;
      final token = entry._event.token;
      if (token != null &&
          !_ownership.hasOtherAdmissionsForToken(token, excluding: affected)) {
        token.cancel(reason: reason, retriable: false);
      }
      entry.cancel(reason, this, retriable: false);
      _operations?._markCancelled(key, entry);
    }
    if (active != null && !active.isTerminated) {
      cancelled = true;
      final token = active._event.token;
      if (token != null &&
          !_ownership.hasOtherAdmissionsForToken(token, excluding: affected)) {
        token.cancel(reason: reason, retriable: false);
      }
      active.cancel(reason, this, retriable: false);
      _operations?._markCancelled(key, active);
    }
    return cancelled;
  }

  FutureOr<Object?> _addEventGeneralNoDone(
    BaseEvent<T> event,
    OnError<T>? onError, {
    bool precheckedEnabled = false,
  }) {
    if (_closed || event._currentAdmissionOwner != null) return null;
    event._setAdmissionOwner(this);
    late final _QueuedEvent<T, BaseEvent<T>> queuedEvent;
    try {
      if ((!precheckedEnabled && !event.isEnabled(this)) || _closed) {
        return null;
      }
      if (!_resolveKeyConflict(event)) return null;
      if (!_reservePlace(event)) return null;
      try {
        queuedEvent = _QueuedEvent<T, BaseEvent<T>>(
          event: event,
          onError: onError,
        );
        if (!queuedEvent.enqueue(this)) return null;
      } finally {
        _leavePlace();
      }
    } finally {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
    }
    if (isInitialized) {
      if (!_isProcessing ||
          (mode is Keyed &&
              _pump.canStartImmediately(
                isKeyless: queuedEvent.concurrencyKey == null,
              ))) {
        queuedEvent.beginSyncDispatch();
        var threw = false;
        try {
          _processQueue();
        } on Object {
          threw = true;
          rethrow;
        } finally {
          queuedEvent.endSyncDispatch(readingResult: !threw);
        }
      } else {
        _scheduleNext();
      }
    }
    return queuedEvent.result;
  }

  FutureOr<Object?> _addEventWithDone<E extends BaseEvent<T>>(
    E event, {
    required OnDone<T, E> onDone,
    OnError<T>? onError,
  }) {
    if (_closed || event._currentAdmissionOwner != null) return null;
    if (_canRunFastSyncFor(event)) {
      return _addFastEvent<E>(event, onDone: onDone, onError: onError);
    }
    return _addEventGeneral<E>(event, onDone: onDone, onError: onError);
  }

  FutureOr<Object?> _addFastEvent<E extends BaseEvent<T>>(
    E event, {
    OnDone<T, E>? onDone,
    OnError<T>? onError,
  }) {
    event._fastOwner = this;
    try {
      if (!event.isEnabled(this) || _closed) {
        event._setAdmissionOwner(null);
        return null;
      }
    } on Object {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      rethrow;
    }
    if (!_hasNoFastToken(event) ||
        !_isNotFastPaused(event) ||
        !_isNotFastCancelledPreEnter(event) ||
        event._stateControllerField != null ||
        _fastActiveEvent != null ||
        !_pump.canRunFastSync ||
        _hasActiveLogger ||
        !identical(event._fastOwner, this)) {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      return _addEventGeneral(
        event,
        onDone: onDone,
        onError: onError,
        precheckedEnabled: true,
      );
    }

    if (event._inlineState != null) {
      event
        .._inlineState = null
        .._clearStateRecords();
    }
    if (_isDebug) {
      event
        .._recordState(EventQueue.instance)
        .._recordState(EventStart.instance);
    }
    event._inlineState = EventStart.instance;
    final runGen = ++_fastRunGen;
    _fastActiveEvent = event;
    _fastActiveRunGen = runGen;
    _pump.enterFastSync();

    FutureOr<Object?> action;
    try {
      if (event case final UndoableEvent<T> undoable) {
        undoable._capture(this, isAgain: identical(_addedAgain, event));
      }
      action = event.buildAction(this);
    } on Object catch (error, stackTrace) {
      final stillOwned = _stillOwnsFastRun(event, runGen);
      if (!stillOwned || _closed || _isFastStateTerminal(event)) {
        if (_stillOwnsFastRun(event, runGen)) {
          _clearFastActiveRun();
          _finalizeFastCancellation(event);
          if (identical(event._currentAdmissionOwner, this)) {
            event._setAdmissionOwner(null);
          }
        }
        _pump.exitFastSync(failed: true);
        rethrow;
      }
      if (_isFastCancelled(event, runGen: runGen)) {
        if (_stillOwnsFastRun(event, runGen)) {
          _clearFastActiveRun();
          _finalizeFastCancellation(event);
          if (identical(event._currentAdmissionOwner, this)) {
            event._setAdmissionOwner(null);
          }
        }
        _pump.exitFastSync(failed: false);
        return null;
      }
      final BaseError baseError;
      try {
        baseError = error is BaseError
            ? error
            : event.buildError(error, stackTrace, this);
      } on Object catch (hookError, hookStack) {
        _abortFastSyncLifecycle(event, hookError, hookStack, runGen: runGen);
      }
      if (!_stillOwnsFastRun(event, runGen) ||
          _closed ||
          _isFastCancelled(event, runGen: runGen)) {
        if (_stillOwnsFastRun(event, runGen)) {
          _clearFastActiveRun();
          _finalizeFastCancellation(event);
          if (identical(event._currentAdmissionOwner, this)) {
            event._setAdmissionOwner(null);
          }
        }
        _pump.exitFastSync(failed: false);
        return null;
      }
      RetryPolicy? policy;
      try {
        policy = event.retryPolicy;
      } on Object catch (hookError, hookStack) {
        _abortFastSyncLifecycle(event, hookError, hookStack, runGen: runGen);
      }
      if (!_stillOwnsFastRun(event, runGen) ||
          _closed ||
          _isFastCancelled(event, runGen: runGen)) {
        if (_stillOwnsFastRun(event, runGen)) {
          _clearFastActiveRun();
          _finalizeFastCancellation(event);
          if (identical(event._currentAdmissionOwner, this)) {
            event._setAdmissionOwner(null);
          }
        }
        _pump.exitFastSync(failed: false);
        return null;
      }
      _clearFastActiveRun();
      if (policy != null) {
        if (identical(event._currentAdmissionOwner, this)) {
          event._setAdmissionOwner(null);
        }
        final _QueuedEvent<T, E> queued;
        try {
          queued = _QueuedEvent<T, E>._fromRunningFast(
            event: event,
            onDone: onDone,
            onError: onError,
            manager: this,
            alreadyTerminated: false,
          );
        } on Object catch (hookError, hookStack) {
          _abortFastSyncLifecycle(event, hookError, hookStack, runGen: runGen);
        }
        FutureOr<Object?> res;
        try {
          res = queued.handleFastError(
            error,
            stackTrace,
            this,
            waitForPhysical: true,
            precomputedFailure: baseError,
            precomputedPolicy: policy,
            hasPrecomputedPolicy: true,
          );
        } on Object {
          _pump.exitFastSync(failed: true);
          rethrow;
        }
        if (res is Future<Object?>) {
          _pump.promoteFastAsync(queued, res);
          return queued.result;
        }
        _pump.exitFastSync(failed: false);
        return res;
      }
      Object? hookError;
      StackTrace? hookStack;
      try {
        if (identical(event._currentAdmissionOwner, this)) {
          event._setAdmissionOwner(null);
        }
        final errState = EventError(baseError);
        _publishFailure(event, errState, onError);
      } on Object catch (e, s) {
        hookError = e;
        hookStack = s;
      }
      if (hookError != null) {
        _pump.exitFastSync(failed: true);
        Error.throwWithStackTrace(hookError, hookStack!);
      }
      _pump.exitFastSync(failed: false);
      return null;
    }

    if (action is Future<Object?>) {
      final stillOwned = _stillOwnsFastRun(event, runGen);
      final alreadyCancelled =
          !stillOwned ||
          _closed ||
          _isFastCancelled(event, runGen: runGen, pendingAction: action);
      if (_stillOwnsFastRun(event, runGen)) {
        _clearFastActiveRun();
        if (alreadyCancelled) {
          _finalizeFastCancellation(event);
        }
        if (identical(event._currentAdmissionOwner, this)) {
          event._setAdmissionOwner(null);
        }
      }
      final _QueuedEvent<T, E> queued;
      try {
        queued = _QueuedEvent<T, E>._fromRunningFast(
          event: event,
          onDone: onDone,
          onError: onError,
          manager: this,
          alreadyTerminated: alreadyCancelled,
        );
      } on Object catch (hookError, hookStack) {
        _ignoreFutureSafe(action);
        _abortFastSyncLifecycle(event, hookError, hookStack, runGen: runGen);
      }
      final execution = queued.runAlreadyBuiltAsync(
        action,
        this,
        waitForPhysical: true,
      );
      _pump.promoteFastAsync(queued, execution);
      return queued.result;
    }

    final stillOwned = _stillOwnsFastRun(event, runGen);
    if (!stillOwned || _closed || _isFastCancelled(event, runGen: runGen)) {
      if (_stillOwnsFastRun(event, runGen)) {
        _clearFastActiveRun();
        _finalizeFastCancellation(event);
        if (identical(event._currentAdmissionOwner, this)) {
          event._setAdmissionOwner(null);
        }
      }
      _pump.exitFastSync(failed: false);
      return null;
    }
    _clearFastActiveRun();
    event._setAdmissionOwner(null);
    final doneState = EventComplete(data: action);
    var callbackFailed = false;
    try {
      try {
        _setFinalState(event, doneState);
      } on Object {
        try {
          onDone?.call(event, action);
        } on Object {
          // The exception of the listener came first.
        }
        rethrow;
      }
      onDone?.call(event, action);
    } on Object {
      callbackFailed = true;
      rethrow;
    } finally {
      _pump.exitFastSync(failed: callbackFailed);
    }
    return action;
  }

  void _cancelFastEvent(
    BaseEvent<T> event,
    Object reason, {
    required bool retriable,
  }) {
    _setFinalState(
      event,
      EventState.cancel(reason: reason, retriable: retriable),
    );
  }

  void _cancelFastEventSafe(
    BaseEvent<T> event,
    Object reason, {
    required bool retriable,
  }) {
    try {
      _cancelFastEvent(event, reason, retriable: retriable);
    } on Object catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }

  void _finalizeFastCancellation(BaseEvent<T> event, {bool safe = true}) {
    if (event.isUsed) return;
    final Object reason;
    final bool retriable;
    if (_closed) {
      reason = 'Event manager disposed';
      retriable = false;
    } else {
      TokenCancellation? cancelData;
      var failedRead = false;
      if (safe) {
        try {
          cancelData = event.token?.cancelData;
        } on Object catch (error, stackTrace) {
          failedRead = true;
          Zone.current.handleUncaughtError(error, stackTrace);
        }
      } else {
        cancelData = event.token?.cancelData;
      }
      if (failedRead) {
        if (event.isUsed) return;
        reason = 'Event cancelled';
        retriable = false;
      } else if (_closed) {
        if (event.isUsed) return;
        reason = 'Event manager disposed';
        retriable = false;
      } else if (cancelData != null) {
        reason = cancelData.reason ?? 'Event cancelled';
        retriable = cancelData.retriable;
      } else {
        reason = 'Event cancelled';
        retriable = true;
      }
    }
    if (safe) {
      _cancelFastEventSafe(event, reason, retriable: retriable);
    } else {
      _cancelFastEvent(event, reason, retriable: retriable);
    }
  }

  Never _abortFastSyncLifecycle(
    BaseEvent<T> event,
    Object hookError,
    StackTrace hookStack, {
    required int runGen,
    EventLogger<T>? log,
    int? logGen,
    String reason = 'Event lifecycle failed',
    bool enteredPump = true,
  }) {
    final stillOwned = _stillOwnsFastRun(event, runGen);
    if (stillOwned) {
      _clearFastActiveRun();
      if (logGen != null) {
        _clearFastActiveLogIf(event, logGen);
      } else if (identical(_fastActiveLogEvent, event)) {
        _clearFastActiveLog();
      }
    } else if (logGen != null) {
      _clearFastActiveLogIf(event, logGen);
    }
    try {
      if (stillOwned && !event.isUsed) {
        _cancelFastEventSafe(event, reason, retriable: false);
      }
    } finally {
      if (stillOwned) {
        if (identical(event._currentAdmissionOwner, this)) {
          event._setAdmissionOwner(null);
        } else if (identical(event._fastOwner, this)) {
          event._fastOwner = null;
        }
      }
      if (log != null && logGen != null) {
        try {
          finishFastTrackedEvent(log, event, logGen);
        } on Object {
          // Preserve lifecycle failure during teardown.
        }
      }
      if (enteredPump) {
        _pump.exitFastSync(failed: true);
      }
    }
    Error.throwWithStackTrace(hookError, hookStack);
  }

  FutureOr<Object?> _addEventGeneral<E extends BaseEvent<T>>(
    E event, {
    OnDone<T, E>? onDone,
    OnError<T>? onError,
    bool precheckedEnabled = false,
  }) {
    if (_closed || event._currentAdmissionOwner != null) return null;
    // Reserve identity before caller hooks can submit this event again.
    event._setAdmissionOwner(this);
    late final _QueuedEvent<T, E> queuedEvent;
    try {
      if ((!precheckedEnabled && !event.isEnabled(this)) || _closed) {
        return null;
      }
      if (!_resolveKeyConflict(event)) return null;
      if (!_reservePlace(event)) return null;
      try {
        queuedEvent = _QueuedEvent<T, E>(
          event: event,
          onDone: onDone,
          onError: onError,
        );
        if (!queuedEvent.enqueue(this)) return null;
      } finally {
        _leavePlace();
      }
    } finally {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
    }
    if (isInitialized) {
      if (!_isProcessing ||
          (mode is Keyed &&
              _pump.canStartImmediately(
                isKeyless: queuedEvent.concurrencyKey == null,
              ))) {
        queuedEvent.beginSyncDispatch();
        var threw = false;
        try {
          _processQueue();
        } on Object {
          threw = true;
          rethrow;
        } finally {
          queuedEvent.endSyncDispatch(readingResult: !threw);
        }
      } else {
        // Already processing: start more if capacity allows, or wait for
        // the rate window to expire.
        _scheduleNext();
      }
    }
    return queuedEvent.result;
  }

  /// Subscribes to a stream of events, adding each to the queue as it arrives.
  ///
  /// Returns the [StreamSubscription] for manual cancellation.
  /// The subscription is automatically canceled when the manager is disposed.
  ///
  /// ## Basic Usage
  ///
  /// Subscribe to WebSocket events:
  ///
  /// ```dart
  /// final subscription = manager.addEventStream(
  ///   webSocket.messages.map((msg) => ProcessMessageEvent(msg)),
  ///   onDone: (event, result) => print('Processed: $result'),
  ///   onStreamError: (e, s) => print('Stream error: $e'),
  /// );
  ///
  /// // Later: manual cancellation
  /// subscription.cancel();
  /// ```
  ///
  /// ## Parameters
  ///
  /// * [stream] - The stream of events to subscribe to.
  /// * [onDone] - Optional callback for when each event completes.
  /// * [onError] - Optional callback for when an event fails.
  /// * [onStreamError] - Called when the stream itself produces an error.
  /// * [onStreamDone] - Called when the stream closes.
  /// * [cancelOnError] - If `true`, cancels subscription on first stream error.
  ///
  /// See also:
  ///
  /// * [addEventToQueue], which adds a single event to the queue.
  StreamSubscription<E> addEventStream<E extends BaseEvent<T>>(
    Stream<E> stream, {
    OnDone<T, E>? onDone,
    OnError<T>? onError,
    void Function(Object error, StackTrace stackTrace)? onStreamError,
    void Function()? onStreamDone,
    bool cancelOnError = false,
  }) {
    if (_closed) throw StateError('Event manager is disposed');
    return _streams.listen(
      stream,
      onData: (event) {
        unawaited(
          Future.value(
            addEventToQueue(event, onDone: onDone, onError: onError),
          ),
        );
      },
      onError: onStreamError,
      onDone: onStreamDone,
      cancelOnError: cancelOnError,
    );
  }

  /// Processes an event instantly without entering the queue.
  ///
  /// [event] The event to execute.
  /// [onDone] Optional callback for when the event completes.
  /// [onError] Optional callback for when the event fails.
  @protected
  @visibleForTesting
  FutureOr<void> processEvent<E extends BaseEvent<T>>(
    E event, {
    OnDone<T, E>? onDone,
    OnError<T>? onError,
  }) {
    if (_closed || event._currentAdmissionOwner != null) return null;
    event._setAdmissionOwner(this);
    try {
      if (!event.isEnabled(this) || _closed) return null;
      final queuedEvent = _QueuedEvent<T, E>(
        event: event,
        onDone: onDone,
        onError: onError,
      );
      if (!queuedEvent.attach(this)) {
        queuedEvent.terminate(this);
        return null;
      }
      return queuedEvent.run(this);
    } finally {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
    }
  }

  void _processQueue() => _pump.processQueue();
  void _scheduleNext() => _pump.scheduleNext();

  /// Pauses dispatch and cancels owned dispatch timers/turns, until
  /// [resumeEvents] or [clearEvents].
  void pauseEvents() => _pump.pauseEvents();

  void _resumeDeferredRetries() {
    if (!_closed && !_isPaused && _deferredRetries.isNotEmpty) {
      final errors = EventCallbackErrors();
      for (final admission in _deferredRetries.toList()) {
        errors.invoke(admission.resumeDeferredRetry);
      }
      errors.rethrowIfPresent();
    }
  }

  /// Resumes dispatch using the configured concurrency/rate policy, including
  /// any retries whose wait elapsed while the manager was paused.
  void resumeEvents() {
    try {
      _pump.resumeEvents();
    } finally {
      _resumeDeferredRetries();
    }
  }

  /// Cancels a snapshot of queued admissions, preserving reentrant
  /// replacements, and resumes dispatch when [pauseEvents] paused it:
  /// events added afterwards run, and any retries deferred while paused resume.
  void clearEvents([Object? reason]) {
    try {
      _pump.clearEvents(reason);
    } finally {
      _resumeDeferredRetries();
    }
  }

  /// Whether this event manager has been disposed.
  /// Whether [dispose] has been called on this event manager.
  bool get isDisposed => _closed;

  /// Whether the event manager is initialized.
  bool get isInitialized => true;

  /// Whether there are any events in the queue.
  bool get hasEvents => !_pump.hasNoWork;

  /// Whether event processing is currently paused.
  bool get isPaused => _isPaused;

  /// The number of events currently in the queue.
  int get queueLength => _pump.queueLength;

  /// An unmodifiable snapshot of all events currently in the queue.
  ///
  /// Events are returned in the order they will be processed.
  Iterable<BaseEvent<T>> get pendingEvents => _pump.hasNoWork
      ? const []
      : List<BaseEvent<T>>.unmodifiable(_pump.queue.map((e) => e._event));

  /// Disposes of the event manager and its owned resources.
  ///
  /// Cancels pending events, closes managed stream subscriptions, and releases
  /// owned state. Caller-owned [logger] and [undoManager] instances are not
  /// disposed. Calling [dispose] more than once is safe and has no effect.
  void dispose() => _shutdown.start(
    _disposeResources,
    () => [_streams.close(), _actions.whenIdle, _pump.whenIdle],
  );

  /// Stops admissions immediately and waits for stream cleanup and actions.
  ///
  /// Caller-owned actions must settle; a timeout cannot cancel their futures.
  /// Awaiting this from an action that is itself being disposed deadlocks.
  Future<void> disposeAsync() => _shutdown.wait(dispose);

  void _disposeResources() {
    if (_closed) return;
    _pump.close();
    final errors = EventCallbackErrors();
    if (_fastActiveEvent case final fast?) {
      _clearFastActiveRun();
      final fastCompleter = _fastActiveCompleter;
      _fastActiveCompleter = null;
      if (!fast.isUsed) {
        errors.invoke(
          () => _cancelFastEvent(
            fast,
            'Event manager disposed',
            retriable: false,
          ),
        );
      }
      if (identical(_fastActiveLogEvent, fast)) {
        final log = _fastActiveLog;
        final logGen = _fastActiveLogGen;
        final startMicros = _fastActiveLogStartMicros;
        final qTs = _fastActiveLogQTs;
        final sTs = _fastActiveLogSTs;
        final eventId = _fastActiveLogEventId;
        final eventLabel = _fastActiveLogEventLabel;
        final eventName = _fastActiveLogEventName;
        final eventDescription = _fastActiveLogEventDescription;
        _clearFastActiveLog();
        if (log != null && isFastTrackedEvent(log, fast, logGen)) {
          final cancelState = fast.state;
          final elapsedMicros = readFastEventClockMicros(log) - startMicros;
          errors.invoke(
            () => log._logFastSyncCancel(
              fast,
              logGen,
              cancelState is EventCancel
                  ? cancelState.reason
                  : 'Event manager disposed',
              qTs: qTs,
              sTs: sTs,
              cTs: cancelState?.timeStamp,
              durationMicros: elapsedMicros,
              eventId: eventId,
              eventLabel: eventLabel,
              eventName: eventName,
              eventDescription: eventDescription,
            ),
          );
        }
      }
      if (identical(fast._currentAdmissionOwner, this)) {
        fast._setAdmissionOwner(null);
      }
      if (fastCompleter != null) {
        _pump.finishFastAsync();
        if (!fastCompleter.isCompleted) fastCompleter.complete(null);
      }
    }
    errors
      ..invoke(
        () => _ownership.close(
          (owned) =>
              owned.cancel('Event manager disposed', this, retriable: false),
        ),
      )
      ..invoke(() => clearEvents('Event manager disposed'));
    _deferredRetries.clear();
    _operations?._dispose();
    errors.rethrowIfPresent();
  }
}

// Wraps an event for queue processing with lifecycle management.
// Handles the full event lifecycle: queue -> run -> complete/error/cancel.
// Optimized to keep synchronous events synchronous (no Future overhead).
class _QueuedEvent<T, E extends BaseEvent<T>>
    extends EventAdmission<EventManager<T>, EventState, BaseError>
    implements EventQueueKeyedWork, EventQueueOrderedWork {
  _QueuedEvent({
    required E event,
    this.onDone,
    this.onError,
    this.batch,
    this.isAgain = false,
    int? order,
  }) : _event = event,
       order = order ?? _accepted++,
       _attemptCount = 0,
       super(initiallyTerminated: !event.canRetry) {
    if (!isTerminated) {
      final ctrl = event._stateControllerField;
      if (ctrl != null) {
        if (ctrl.isTerminal) {
          ctrl._state.reset();
          event._clearStateRecords();
        }
        event._setAdmissionOwner(this);
        _observingState = true;
        ctrl.addListener(_onStateChange);
      } else {
        if (event._inlineState?.isTerminal ?? false) {
          event
            .._inlineState = null
            .._clearStateRecords();
        }
        event._setAdmissionOwner(this);
      }
    }
  }

  _QueuedEvent._fromRunningFast({
    required E event,
    required this.onDone,
    required this.onError,
    required EventManager<T> manager,
    required bool alreadyTerminated,
  }) : _event = event,
       batch = null,
       isAgain = false,
       order = _accepted++,
       _attemptCount = 1,
       super(initiallyTerminated: alreadyTerminated) {
    if (alreadyTerminated) {
      giveUpSlot();
    } else {
      event._setAdmissionOwner(this);
      if (event._stateControllerField case final ctrl?) {
        ctrl.addListener(_onStateChange);
        _observingState = true;
      }
      try {
        if (!attach(manager) && !isTerminated) {
          terminate(manager);
        }
      } on Object {
        if (!isTerminated) {
          final owned = identical(event._currentAdmissionOwner, this);
          try {
            terminate(manager);
          } on Object {
            // Preserve lifecycle failure during teardown.
          }
          if (owned && !event.isUsed) {
            manager._cancelFastEventSafe(
              event,
              'Event lifecycle failed',
              retriable: false,
            );
          }
        }
        rethrow;
      }
    }
  }

  final E _event;
  final OnDone<T, E>? onDone;
  final OnError<T>? onError;

  /// The batch it runs in, beside the queue.
  final _BatchRun<T, BaseEvent<T>>? batch;

  /// Whether the event was added again because it failed.
  bool isAgain;

  /// The admission of the batch around all batches, or this one.
  _QueuedEvent<T, BaseEvent<T>> get outermost =>
      batch?._admission.outermost ?? this;
  _EventRun<T>? _run;
  bool _observingState = false;
  EventManager<T>? _owningManager;
  _UndoableEvents<T>? _undoTurn;
  bool _superseded = false;
  int _attemptCount;
  BaseError? _lastFailure;
  late EventError _errorState;

  @override
  Object? get concurrencyKey => _key ?? (_event._isOptimistic ? _event : null);

  // The key it was accepted with, which its operation has as well.
  late final Object? _key = _event.concurrencyKey;

  static int _accepted = 0;

  /// When it was accepted or, in a batch, its place there.
  @override
  final int order;

  List<int> get _places => [...?batch?._admission._places, order];

  /// Whether the turn of this comes before that of [other].
  bool precedes(_QueuedEvent<T, BaseEvent<T>> other) {
    if (batch == null && other.batch == null) return order < other.order;
    final places = _places;
    final others = other._places;
    for (var i = 0; i < places.length && i < others.length; i++) {
      if (places[i] != others[i]) return places[i] < others[i];
    }
    return false;
  }

  Completer<void>? _ended;

  /// Completes when this has ended.
  Future<void> get whenEnded => isTerminated
      ? Future<void>.value()
      : (_ended ??= Completer<void>()).future;

  @override
  Future<void>? get turn => _undoTurn?.turn ?? _run?.turn;

  /// Whether its action has started and it has not ended.
  bool get isRunning => _attemptCount > 0 && !isTerminated;

  /// Whether it has ended, with everything it started.
  bool get isSettled =>
      isTerminated &&
      switch (_run) {
        _BatchRun(:final isSettled) => isSettled,
        _ => true,
      };

  /// Why the event has failed or timed out for good, or `null`.
  BaseError? get failure => _failure ??= hasTimedOut
      ? _event.buildError(
          TimeoutException('Event timed out', _event.timeout),
          StackTrace.current,
          _owningManager!,
        )
      : null;
  BaseError? _failure;
  @override
  bool get isPaused => _event.isPaused;
  @override
  int get priority => _event.priority;
  @override
  EventToken? get token => _event.token;
  @override
  bool get isCancelled => _event.isCancelled;
  @override
  bool get needsCancelState => !_event.isUsed;
  @override
  Duration? get timeout => _event.timeout;
  @override
  RetryPolicy? get retryPolicy => _event.retryPolicy;
  @override
  bool isManagerClosed(EventManager<T> manager) => manager._closed;
  @override
  bool isManagerPaused(EventManager<T> manager) => manager._isPaused;
  @override
  void onRetryDeferred(EventManager<T> manager) {
    manager._deferredRetries.add(this);
  }

  @override
  void onRetryCleared(EventManager<T>? manager) {
    manager?._deferredRetries.remove(this);
  }

  @override
  void attachToOwner(EventManager<T> manager) {
    _owningManager = manager;
    manager._ownership.attach(this, _event.token);
    if (batch == null && _event._isUndoable) {
      if (manager.undoManager case final history?) {
        _undoTurn = history._newest..add(this);
      }
    }
    if (identical(manager._addedAgain, _event)) isAgain = true;
    (_run = _event._accept(this, manager))?.begin();
  }

  @override
  void ending(EventState? state) {
    if (state is EventError) _failure = state.error;
    if (state is EventError || hasTimedOut) batch?.hasFailed = true;
    _run?.end(state);
  }

  void _leaveUndoTurn() {
    _undoTurn?.remove(this);
    batch?.settle();
  }

  void _recordUndo(UndoableEvent<T> event, EventManager<T> manager) {
    if (batch case final batch?) {
      batch._undoable.add(event);
    } else {
      manager.undoManager?.record(event);
    }
  }

  @override
  void detachFromOwner(EventManager<T>? manager, {required bool wasQueued}) {
    try {
      if (wasQueued) manager?._pump.remove(this);
      manager?._ownership.detach(this);
    } finally {
      _ended?.complete();
      if (isSettled) _leaveUndoTurn();
      if (identical(_event._currentAdmissionOwner, this)) {
        _event._setAdmissionOwner(null);
      }
    }
  }

  @override
  void removeStateObserver() {
    if (_observingState) {
      _observingState = false;
      _event._stateControllerField?.removeListener(_onStateChange);
    }
  }

  @override
  void publishState(EventState state) {
    final ctrl = _event._stateControllerField;
    if (ctrl != null) {
      // A reentrant release cannot replace the terminal state that caused it.
      if (state.isTerminal && ctrl.isTerminal) return;
      ctrl.value = state;
    } else {
      if (state.isTerminal && (_event._inlineState?.isTerminal ?? false)) {
        return;
      }
      _event._inlineState = state;
    }
    if (EventManager._isDebug) _event._recordState(state);
    final isLive = !isTerminated && !isCancelled;
    if (state is EventStart && isLive) _attemptCount++;
    // Who hears it can cancel this, so it is told before the action starts.
    if (_key case final key?) {
      final manager = _owningManager;
      switch (state) {
        case EventStart() when isLive:
          manager!.operations._markRunning(key, this, attempt: _attemptCount);
        case EventRetry(:final attempt) when isLive:
          manager!.operations._markRetrying(
            key,
            this,
            attempt: attempt,
            error: _lastFailure,
          );
        case EventCancel():
          manager?._operations?._markCancelled(key, this);
        case _:
      }
    }
    if (state is EventCancel) _run?.ended();
  }

  @override
  EventState startState() => EventState.start();
  @override
  EventState completeState(Object? data) => EventState.complete(data: data);
  @override
  EventState errorState(BaseError failure) => _errorState = EventError(failure);
  @override
  EventState cancelState({Object? reason, bool retriable = true}) =>
      EventState.cancel(reason: reason, retriable: retriable);
  @override
  EventState retryState(int attempt, Duration delay) =>
      EventState.retry(attempt: attempt, delay: delay);

  void _onStateChange(EventState? state) {
    if (isTerminated) return;
    if (state is EventCancel) {
      EventCallbackErrors()
        ..invoke(() => terminate(attachedManager))
        ..invoke(() {
          if (_key case final key?) {
            _owningManager?._operations?._markCancelled(key, this);
          }
        })
        ..invoke(() => _run?.ended())
        ..rethrowIfPresent();
    }
  }

  void _onResumed() {
    if (!isTerminated) attachedManager?._onEventResumed();
  }

  bool _checkCancellation(EventManager<T> manager) =>
      checkCancellation(manager);

  @override
  void prepareQueue(EventManager<T> manager) {
    final pausedBeforeAdmission = _event._stateControllerField != null
        ? _event._stateControllerField!.isPaused
        : (_event._inlineState?.isPaused ?? false);
    if (batch == null) manager.logger?.addEvent(_event);
    publishState(EventState.queue());
    if (_key case final key?) {
      manager.operations._markQueued(key, this);
    }
    if (pausedBeforeAdmission) _event._stateController._onPause();
  }

  @override
  void insertIntoQueue(EventManager<T> manager) {
    if (batch == null) manager._pump.add(this);
  }

  @override
  Future<Object?> physicalCompletion(Future<Object?> action) =>
      _event.physicalCompletion(action);

  @override
  Future<void> trackAction(EventManager<T> manager, Future<Object?> action) =>
      batch == null
      ? manager._actions.track(action)
      : super.trackAction(manager, action);

  @override
  bool beginInlineAction(EventManager<T> manager) {
    if (batch == null) manager._actions.beginInline();
    return true;
  }

  @override
  void endInlineAction(EventManager<T> manager) {
    if (batch == null) manager._actions.endInline();
  }

  @override
  FutureOr<Object?> buildAction(EventManager<T> manager) {
    if (_undoTurn != null && manager.undoManager!.isDisposed) {
      throw StateError('Undo history is disposed');
    }
    if (_event case final UndoableEvent<T> undoableEvent
        when _attemptCount == 1 &&
            !(manager.undoManager?._containsInUndo(undoableEvent) ?? false)) {
      undoableEvent._capture(manager, isAgain: isAgain);
    }
    return _event.buildAction(manager);
  }

  @override
  void recordCompletion(EventManager<T> manager) {
    if (_event case final UndoableEvent<T> undoableEvent) {
      _recordUndo(undoableEvent, manager);
    }
  }

  @override
  BaseError buildFailure(
    Object error,
    StackTrace stackTrace,
    EventManager<T> manager,
  ) {
    final failure = error is BaseError
        ? error
        : _event.buildError(error, stackTrace, manager);
    _lastFailure = failure;
    return failure;
  }

  @override
  void completed(Object? data) {
    EventCallbackErrors()
      ..invoke(() => _track((ops, key) => ops._markCompleted(key, this)))
      ..invoke(() => _run?.ended())
      ..invoke(() => onDone?.call(_event, data))
      ..rethrowIfPresent();
  }

  @override
  void failed(BaseError failure) {
    final attempt = math.max(_attemptCount, 1);
    EventCallbackErrors()
      ..invoke(
        () => _track(
          (ops, key) =>
              ops._markFailed(key, this, _errorState, attempt: attempt),
        ),
      )
      ..invoke(() => _run?.ended())
      ..invoke(
        () => _owningManager!._deliverFailure(_event, _errorState, onError),
      )
      ..rethrowIfPresent();
  }

  /// Tells the operations of the manager how this ended.
  void _track(void Function(OperationTracker<T> operations, Object key) mark) {
    final manager = _owningManager;
    if (_superseded || manager == null || manager._closed) return;
    if (manager._operations case final operations?) {
      if (_key case final key?) mark(operations, key);
    }
  }
}

// ======================= Base Error ==========================

/// {@template mz_core.BaseError}
/// Base class for event errors with retry capability.
///
/// Wraps an [AsyncError] and optionally provides a retry callback that
/// allows the failed operation to be retried.
///
/// ## Handling Errors
///
/// Handle errors with optional retry:
///
/// ```dart
/// manager.addEventToQueue(
///   myEvent,
///   onError: (error) {
///     print('Failed: ${error.error}');
///     print('Stack: ${error.stackTrace}');
///
///     // Retry if callback is available
///     if (error.onRetry != null) {
///       error.onRetry!();
///     }
///   },
/// );
/// ```
///
/// See also:
///
/// * [BatchError], which collects multiple failed batch events.
/// * [BaseEvent.buildError], which customizes error creation in events.
/// {@endtemplate}
class BaseError extends Error {
  /// Creates a new error with the underlying async error and optional
  /// retry callback.
  BaseError({required this.asyncError, this.onRetry, this.debugKey});

  /// Called once for every event failure that nobody received.
  ///
  /// A failure is received when, at the moment it happens, it reaches the
  /// `onError` given with the event, [EventManager.onUnhandledError], a
  /// [BaseEvent.listen] listener with an `onError`, a listener of
  /// [EventManager.operations] for its key, or an [EventLogger] whose output
  /// has written it. What is written later can still be lost, so a failure that
  /// only reached a [LogOutput.isBuffered] output, or a logger with
  /// [AsyncLogProcessing], is reported as well. Reading [BaseEvent.state]
  /// afterwards does not count. A canceled or timed out event has not failed,
  /// and an event with a [BaseEvent.retryPolicy] fails with its last attempt.
  ///
  /// Defaults to [presentError]. Replace it to send these failures elsewhere,
  /// for example to a crash reporter; set it to `null` to ignore them. An
  /// exception thrown by a replacement surfaces like one thrown by the event's
  /// own `onError`.
  ///
  /// ```dart
  /// BaseError.onError = (event, error) {
  ///   BaseError.presentError(event, error);
  ///   crashReporter.record(error.error, error.stackTrace);
  /// };
  /// ```
  static void Function(BaseEvent<Object?> event, BaseError error)? onError =
      presentError;

  /// Prints [error] with its stack trace to the console. Never throws.
  ///
  /// The text is printed as it is, without a [LogSanitizer]. Replace [onError]
  /// where error messages can hold secrets.
  static void presentError(BaseEvent<Object?> event, BaseError error) {
    String report;
    try {
      final failures = error is BatchError ? error.errors : [error];
      report = [
        'Unhandled failure of event "${event.name}":',
        for (final failure in failures) '$failure\n${failure.stackTrace}',
        'Handle it with onError or EventManager.onUnhandledError.',
      ].join('\n');
    } on Object {
      report =
          'Unhandled failure of event ${event.runtimeType}: '
          '${error.runtimeType}, whose description throws.';
    }
    try {
      // ignore: avoid_print, the console is where an unhandled failure belongs
      print(report);
    } on Object {
      // Nowhere is left to report to.
    }
  }

  /// The underlying asynchronous error.
  final AsyncError asyncError;

  /// Optional callback to retry the failed operation.
  final RetryCallback? onRetry;

  /// Optional key for debugging purposes.
  final String? debugKey;

  /// The underlying error object.
  Object get error => asyncError.error;

  @override
  StackTrace get stackTrace => asyncError.stackTrace;

  @override
  String toString() => '${asyncError.error}';

  /// Converts this error into a JSON-encodable map for structured logging.
  Map<String, Object?> toJson() => <String, Object?>{
    'error': logTextOf(asyncError.error),
    if (debugKey != null) 'debugKey': debugKey,
    if (asyncError.stackTrace != StackTrace.empty)
      'stackTrace': asyncError.stackTrace.toString(),
  };
}

/// {@template mz_core.BatchError}
/// Exception thrown when a [BatchEvent] encounters one or more errors
/// during processing.
///
/// This exception contains information about which events failed and why. When
/// [BatchEvent.eagerError] is `true`, this exception contains the first
/// failed event and any remaining unprocessed events. When `false`, it
/// contains all failed events after attempting to process the entire batch.
///
/// ## Accessing Failed Events
///
/// Handle batch errors and access failed events:
///
/// ```dart
/// manager.addEventToQueue(
///   BatchEvent(events, eagerError: false),
///   onError: (error) {
///     if (error is BatchError) {
///       // Access all errors
///       for (final err in error.errors) {
///         print('Error: $err');
///       }
///
///       // Access failed events
///       for (final event in error.events) {
///         print('Failed event: $event');
///       }
///
///       // Retry all failed events
///       error.onRetry?.call();
///     }
///   },
/// );
/// ```
///
/// See also:
///
/// * [BatchEvent], which processes multiple sub-events as a unit.
/// * [BaseError], which is the base class for event errors.
/// {@endtemplate}
class BatchError<T, E extends BaseEvent<T>> extends BaseError {
  /// Creates a new batch event exception.
  ///
  /// [pendingEvents] contains the events that failed or weren't processed.
  BatchError({required this.pendingEvents, super.onRetry, super.debugKey})
    : super(asyncError: AsyncError('', null));

  /// The collection of events that either failed or weren't processed.
  ///
  /// When [BatchEvent.eagerError] is `true`, this includes:
  /// * The event that caused the failure
  /// * Any remaining events that weren't processed
  ///
  /// When [BatchEvent.eagerError] is `false`, this includes:
  /// * All events that failed during processing
  final Iterable<PendingEvent<T, E>> pendingEvents;

  /// All errors from the failed events.
  Iterable<BaseError> get errors => pendingEvents.map((e) => e.error).nonNulls;

  /// All events that failed or weren't processed.
  Iterable<E> get events => pendingEvents.map((e) => e.event);

  @override
  String toString() => errors.join('\n');
}

// ======================= Event State ==========================

/// {@template mz_core.EventState}
/// Sealed class representing various states an event can be in.
///
/// Events progress through these states:
/// 1. [EventQueue] - Event is queued waiting to be processed
/// 2. [EventStart] - Event is currently executing
/// 3. Terminal states:
///    - [EventComplete] - Event finished successfully
///    - [EventError] - Event failed with an error
///    - [EventCancel] - Event was canceled
///
/// Non-terminal states can also include:
/// - [EventPause] - Event is paused and will be skipped
/// - [EventProgress] - Event is reporting progress
/// - [EventRetry] - Event failed and is pending retry
///
/// ## Pattern Matching
///
/// Handling states with pattern matching:
///
/// ```dart
/// switch (event.state) {
///   case EventComplete(:final data):
///     print('Success: $data');
///   case EventError(:final error):
///     print('Failed: $error');
///   case EventCancel(:final reason):
///     print('Canceled: $reason');
///   case EventProgress(:final value, :final message):
///     print('Progress: ${value * 100}% - $message');
///   default:
///     print('State: ${event.state?.name}');
/// }
/// ```
///
/// ## Using the map Method
///
/// Functional state handling with [EventState.map]:
///
/// ```dart
/// event.state?.map(
///   onQueue: () => print('Queued'),
///   onStart: () => print('Started'),
///   onDone: (data) => print('Done: $data'),
///   onError: (error) => print('Error: $error'),
///   onCancel: (reason) => print('Canceled: $reason'),
///   onProgress: (value, msg) => print('Progress: $value'),
///   onRetry: (attempt, delay) => print('Retry #$attempt in $delay'),
/// );
/// ```
///
/// See also:
///
/// * [BaseEvent], which exposes event lifecycle state.
/// * [EventController], which manages event state transitions.
/// {@endtemplate}
@immutable
sealed class EventState {
  /// Creates a new event state with the current timestamp (in debug mode).
  EventState() : timeStamp = _isDebug ? DateTime.timestamp() : null;

  // Const constructor for singleton instances (release mode).
  const EventState._() : timeStamp = null;

  /// Creates a state indicating the event is queued.
  ///
  /// Uses a singleton in release mode for reduced allocation overhead.
  factory EventState.queue() => EventQueue.instance;

  /// Creates a state indicating the event is paused.
  ///
  /// Uses a singleton in release mode for reduced allocation overhead.
  factory EventState.pause() => EventPause.instance;

  /// Creates a state indicating the event is canceled.
  ///
  /// [reason] describes why the event was canceled.
  /// [retriable] indicates whether the event can be retried (default: `true`).
  factory EventState.cancel({Object? reason, bool retriable}) = EventCancel;

  /// Creates a state indicating the event has started.
  ///
  /// Uses a singleton in release mode for reduced allocation overhead.
  factory EventState.start() => EventStart.instance;

  /// Creates a state indicating the event has completed.
  factory EventState.complete({dynamic data}) = EventComplete;

  /// Creates a state indicating the event has failed.
  factory EventState.error(BaseError error) = EventError;

  /// Creates a state indicating the event is pending retry.
  factory EventState.retry({required int attempt, required Duration delay}) =
      EventRetry;

  /// Creates a state indicating progress during event execution.
  ///
  /// [value] is the progress from 0.0 to 1.0.
  /// [message] is an optional description of current progress.
  factory EventState.progress({required double value, String? message}) =
      EventProgress;

  /// Maps this state to a value using the provided callbacks.
  R? map<R>({
    R? Function()? onQueue,
    R? Function()? onPause,
    R? Function(Object? reason)? onCancel,
    R? Function()? onStart,
    R? Function(double value, String? message)? onProgress,
    R? Function(dynamic data)? onDone,
    R? Function(BaseError error)? onError,
    R? Function(int attempt, Duration delay)? onRetry,
  }) {
    return switch (this) {
      EventQueue() => onQueue?.call(),
      EventPause() => onPause?.call(),
      EventCancel(:final reason) => onCancel?.call(reason),
      EventStart() => onStart?.call(),
      EventProgress(:final value, :final message) => onProgress?.call(
        value,
        message,
      ),
      EventComplete(:final data) => onDone?.call(data),
      EventError(:final error) => onError?.call(error),
      EventRetry(:final attempt, :final delay) => onRetry?.call(attempt, delay),
    };
  }

  /// Whether the event is in the queue waiting to be processed.
  bool get isInQueue => this is EventQueue;

  /// Whether the event is paused.
  bool get isPaused => this is EventPause;

  /// Whether the event has been canceled.
  bool get isCancelled => this is EventCancel;

  /// Whether the event is currently running, including while it reports
  /// progress.
  bool get isRunning => this is EventStart || this is EventProgress;

  /// Whether the event has completed successfully.
  bool get isCompleted => this is EventComplete;

  /// Whether the event has errored.
  bool get hasError => this is EventError;

  /// Whether the event is pending retry after an error.
  bool get isRetrying => this is EventRetry;

  /// Whether the event is reporting progress.
  bool get hasProgress => this is EventProgress;

  /// Whether this state is terminal (completed, canceled, or errored).
  bool get isTerminal => isCompleted || isCancelled || hasError;

  /// The key identifier for this state.
  String get name => switch (this) {
    EventQueue() => EventQueue.key,
    EventPause() => EventPause.key,
    EventCancel() => EventCancel.key,
    EventStart() => EventStart.key,
    EventProgress() => EventProgress.key,
    EventComplete() => EventComplete.key,
    EventError() => EventError.key,
    EventRetry() => EventRetry.key,
  };

  /// The timestamp when this state was created.
  ///
  /// Only set in debug mode for performance. In release mode, this is `null`.
  final DateTime? timeStamp;

  static bool get _isDebug {
    var inDebugMode = false;
    assert(inDebugMode = true, '');
    return inDebugMode;
  }
}

/// Event is in queue waiting to be processed.
final class EventQueue extends EventState {
  /// Creates a new queue state.
  EventQueue() : super();

  // Private const constructor for singleton instance.
  const EventQueue._() : super._();

  // Singleton instance for release mode (no timestamp needed).
  static const EventQueue _instance = EventQueue._();

  /// The singleton instance in release mode, or a new instance in debug mode.
  static EventQueue get instance =>
      EventState._isDebug ? EventQueue() : _instance;

  /// Key used for state tracking.
  static const String key = 'Queue';

  @override
  bool operator ==(Object other) => other is EventQueue;

  @override
  int get hashCode => (EventQueue).hashCode;
}

/// Event is paused and will be skipped during processing.
///
/// Paused events remain in the queue but are not processed until resumed.
/// This is NOT a terminal state - events can transition back to [EventQueue]
/// when resumed.
final class EventPause extends EventState {
  /// Creates a new pause state.
  EventPause() : super();

  // Private const constructor for singleton instance.
  const EventPause._() : super._();

  // Singleton instance for release mode (no timestamp needed).
  static const EventPause _instance = EventPause._();

  /// The singleton instance in release mode, or a new instance in debug mode.
  static EventPause get instance =>
      EventState._isDebug ? EventPause() : _instance;

  /// Key used for state tracking.
  static const String key = 'Pause';

  @override
  bool operator ==(Object other) => other is EventPause;

  @override
  int get hashCode => (EventPause).hashCode;
}

/// Event is canceled.
///
/// By default, canceled events are retriable ([retriable] = `true`).
/// Setting [retriable] to `false` permanently prevents the event from
/// being re-added to the queue.
final class EventCancel extends EventState {
  /// Creates a canceled event state.
  ///
  /// [reason] describes why the event was canceled.
  /// [retriable] indicates whether the event can be retried (default: `true`).
  EventCancel({this.reason, this.retriable = true});

  /// Key used for state tracking.
  static const String key = 'Cancel';

  /// The reason for cancellation.
  final Object? reason;

  /// Whether this event can be retried after cancellation.
  ///
  /// Defaults to `true`, meaning events are retriable unless explicitly
  /// marked as non-retriable.
  final bool retriable;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EventCancel &&
          reason == other.reason &&
          retriable == other.retriable;

  @override
  int get hashCode => Object.hash(EventCancel, reason, retriable);

  @override
  String toString() => '$reason';
}

/// Event is executing.
final class EventStart extends EventState {
  /// Creates a new start state.
  EventStart() : super();

  // Private const constructor for singleton instance.
  const EventStart._() : super._();

  // Singleton instance for release mode (no timestamp needed).
  static const EventStart _instance = EventStart._();

  /// The singleton instance in release mode, or a new instance in debug mode.
  static EventStart get instance =>
      EventState._isDebug ? EventStart() : _instance;

  /// Key used for state tracking.
  static const String key = 'Start';

  @override
  bool operator ==(Object other) => other is EventStart;

  @override
  int get hashCode => (EventStart).hashCode;
}

/// Event is completed successfully.
///
/// This is a terminal state - once an event completes, it cannot transition
/// to any other state.
final class EventComplete extends EventState {
  /// Creates a completed event state.
  ///
  /// [data] contains the result of the event execution.
  EventComplete({this.data});

  /// Key used for state tracking.
  static const String key = 'Complete';

  /// The result data from event execution.
  final dynamic data;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is EventComplete && data == other.data;

  @override
  int get hashCode => Object.hash(EventComplete, data);
}

/// Error occurred while executing the event.
///
/// This is a terminal state unless the event is retriable.
final class EventError extends EventState {
  /// Creates an error state with the associated error.
  EventError(this.error);

  /// Key used for state tracking.
  static const String key = 'Error';

  /// The error that occurred during event execution.
  final BaseError error;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is EventError && error == other.error;

  @override
  int get hashCode => Object.hash(EventError, error);

  @override
  String toString() => '$error';
}

/// Event is pending automatic retry after an error.
///
/// This state indicates that an event has failed but will be retried
/// automatically according to its [RetryPolicy].
final class EventRetry extends EventState {
  /// Creates a retry state with the attempt number and delay until next retry.
  EventRetry({required this.attempt, required this.delay});

  /// Key used for state tracking.
  static const String key = 'Retry';

  /// The retry attempt number (1-based).
  final int attempt;

  /// The delay before the next retry attempt.
  final Duration delay;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EventRetry && other.attempt == attempt && other.delay == delay;

  @override
  int get hashCode => Object.hash(EventRetry, attempt, delay);

  @override
  String toString() => 'Retry #$attempt in ${delay.inMilliseconds}ms';
}

/// Event is reporting progress during execution.
///
/// Calling [BaseEvent.reportProgress] emits this state during long-running
/// operations. Listeners can track progress via [BaseEvent.listen] or
/// [EventState.map].
///
/// ```dart
/// class UploadEvent extends BaseEvent<String> {
///   @override
///   Future<String> buildAction(EventManager<String> manager) async {
///     for (var i = 0; i <= 100; i += 10) {
///       await uploadChunk(i);
///       reportProgress(i / 100, message: 'Uploading: $i%');
///     }
///     return 'Upload complete';
///   }
/// }
/// ```
final class EventProgress extends EventState {
  /// Creates a progress state.
  ///
  /// [value] should be between 0.0 (not started) and 1.0 (complete).
  /// [message] is an optional human-readable progress description.
  EventProgress({required this.value, this.message})
    : assert(value >= 0.0 && value <= 1.0, 'Progress must be 0.0-1.0');

  /// Key used for state tracking.
  static const String key = 'Progress';

  /// Progress value from 0.0 to 1.0.
  final double value;

  /// Optional progress message.
  final String? message;

  /// Progress as percentage (0-100).
  int get percent => value.isFinite ? (value.clamp(0.0, 1.0) * 100).round() : 0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EventProgress &&
          other.value == value &&
          other.message == message;

  @override
  int get hashCode => Object.hash(EventProgress, value, message);

  @override
  String toString() => message ?? '$percent%';
}

// +++++++++++++++++++++++++++++++++++++++++++++++++++++++++
// ======================= LOGGER ==========================
// +++++++++++++++++++++++++++++++++++++++++++++++++++++++++

/// {@template mz_core.PropertyStore}
/// A mixin for storing arbitrary key-value properties on events.
///
/// This allows attaching metadata to events that can be accessed during
/// processing or logging without modifying the event's type signature.
///
/// ## Basic Usage
///
/// Attach metadata to events:
///
/// ```dart
/// class MyEvent extends BaseEvent<AppState> {
///   @override
///   FutureOr<void> buildAction(EventManager<AppState> manager) {
///     // Store metadata during execution
///     addProperty('startTime', DateTime.now());
///     addProperty('userId', currentUser.id);
///
///     // ... perform action ...
///
///     addProperty('endTime', DateTime.now());
///   }
/// }
///
/// // Access properties later
/// final startTime = event.getProperty('startTime') as DateTime;
/// ```
///
/// In debug builds the event manager also records each [EventState] an event
/// reaches, by its state key (such as [EventStart.key]). Those records are
/// kept apart from user-defined properties: they never replace a property with
/// the same key and are not returned by [getProperties]. [getProperty] falls
/// back to them only for a key that has not been set.
///
/// See also:
///
/// * [BaseEvent], which mixes in [PropertyStore] for metadata attachment.
/// * [EventLogger], which can read event properties during logging.
/// {@endtemplate}
mixin PropertyStore {
  Map<String, dynamic>? _properties;
  Map<String, EventState>? _stateRecords;

  void _recordState(EventState state) =>
      (_stateRecords ??= <String, EventState>{})[state.name] = state;

  void _clearStateRecords() => _stateRecords?.clear();

  EventState? _recordedState(String key) => _stateRecords?[key];

  /// Adds or updates a property with the given key and value.
  void addProperty(String key, dynamic value) {
    (_properties ??= <String, dynamic>{})[key] = value;
  }

  /// Removes a property by key.
  void removeProperty(String key) => _properties?.remove(key);

  /// Removes multiple properties by their keys.
  void removeProperties(Iterable<String> keys) {
    final properties = _properties;
    if (properties != null) keys.forEach(properties.remove);
  }

  /// Returns a property value by key, or `null` if not found.
  ///
  /// A key that has not been set falls back to the debug-only state record with
  /// that key, if any.
  dynamic getProperty(String key) {
    final properties = _properties;
    if (properties != null && properties.containsKey(key)) {
      return properties[key];
    }
    return _stateRecords?[key];
  }

  /// Returns an unmodifiable snapshot of all property values (without the
  /// debug-only state records).
  Iterable<dynamic> getProperties() {
    final properties = _properties;
    if (properties == null || properties.isEmpty) return const <dynamic>[];
    return List<dynamic>.unmodifiable(properties.values);
  }

  /// Clears all stored properties (the debug-only state records stay).
  void clearProperties() {
    _properties?.clear();
  }
}

/// {@template mz_core.EventLogger}
/// Logger for tracking event lifecycle with configurable history size.
///
/// Provides colored console output and maintains a bounded event history
/// to prevent memory leaks in long-running applications.
///
/// ## Basic Usage
///
/// Creating an event logger with [EventManager]:
///
/// ```dart
/// final logger = EventLogger<AppState>(
///   debugLabel: 'app-events',
///   maxHistorySize: 100,
/// );
/// final manager = EventManager<AppState>(logger: logger);
/// ```
///
/// ## Custom Output
///
/// Send logs to a third-party service with a [LogOutput]:
///
/// ```dart
/// class BreadcrumbOutput extends LogOutput {
///   @override
///   void writeEntry(LogEntry entry) {
///     // Send to Sentry, Crashlytics, or Instabug
///     Sentry.addBreadcrumb(Breadcrumb(message: entry.message));
///   }
///
///   @override
///   Future<void> flush() async {}
/// }
///
/// final logger = EventLogger<AppState>(output: BreadcrumbOutput());
/// ```
///
/// ## Toggling Logging
///
/// Enable/disable logging at runtime:
///
/// ```dart
/// // Disable logging in release mode
/// logger.isEnabled = false;
///
/// // Toggle based on user preference
/// logger.isEnabled = userSettings.verboseLogging;
/// ```
///
/// ## Accessing Event History
///
/// Access logged events:
///
/// ```dart
/// // Get all logged events
/// final events = logger.events;
/// print('Logged ${logger.eventCount} events');
///
/// // Clear history
/// logger.clear();
/// ```
///
/// See also:
///
/// * [MZLogger], which provides the base logger with filtering support.
/// * [EventManager], which uses [EventLogger] to track event lifecycle.
/// * [Controller], which provides listener notification support.
/// {@endtemplate}
class EventLogger<T> extends MZLogger
    with EventLogTracking<BaseEvent<T>, EventState>, Controller {
  /// Creates an event logger with optional history size limit.
  ///
  /// [maxHistorySize] limits the number of events kept in memory.
  /// Defaults to 256 events; explicit `null` opts into unbounded history.
  /// A bounded value (such as 100-500) is recommended for long-running apps.
  EventLogger({
    super.debugLabel,
    super.output,
    super.filter,
    super.observer,
    super.onError,
    this.maxHistorySize = 256,
  }) {
    validateEventHistoryLimit();
  }

  /// Maximum number of events to keep in history.
  ///
  /// When set, older events are automatically removed when limit is reached.
  /// This prevents unbounded memory growth in long-running applications.
  @override
  final int? maxHistorySize;

  late final bool _isDefaultEventLogger = runtimeType == EventLogger<T>;
  late final bool _hasFastLogConfig =
      _isDefaultEventLogger &&
      filter == null &&
      observer == null &&
      sampleRate == 1.0 &&
      maxActiveGroups == null &&
      maxBufferedEntries == null &&
      maxEntriesPerGroup == null;

  @pragma('vm:prefer-inline')
  bool get _canFastLogSync =>
      _hasFastLogConfig && isEnabled && !isDisposed && !hasListeners;

  @pragma('vm:prefer-inline')
  bool get _canStartFastLogSync =>
      _canFastLogSync && !hasFastTrackedEvent(this);

  static const _ansiEsc = '\x1B[';

  BaseEvent<T>? _prependNextObserverFor;

  bool _materializePreassignedObserver(BaseEvent<T> event, int logGen) {
    final prev = _prependNextObserverFor;
    _prependNextObserverFor = event;
    try {
      return materializeFastTrackedEvent(this, event, logGen);
    } finally {
      _prependNextObserverFor = prev;
    }
  }

  @override
  void Function() observeEvent(BaseEvent<T> event, StateListener listener) {
    final state = event._stateController;
    if (identical(_prependNextObserverFor, event)) {
      _prependNextObserverFor = null;
      state._addListenerFirst(listener);
    } else {
      state.addListener(listener);
    }
    final EventToken? maybeToken;
    try {
      maybeToken = event.token;
    } on Object {
      state.removeListener(listener);
      rethrow;
    }
    if (maybeToken == null) return () => state.removeListener(listener);
    final token = maybeToken;
    // A token pauses its waiting events without changing their state
    // (BaseEvent.isPaused reads the token): log the pause, and the resume,
    // as the event's own pause and resume are.
    try {
      var paused = token.isPaused;
      void onToken() {
        if (token.isCancelled || token.isPaused == paused) return;
        paused = token.isPaused;
        if (state.value is EventQueue) {
          listener(paused ? EventState.pause() : state.value);
        }
      }

      token.addStateListener(onToken);
      return () {
        state.removeListener(listener);
        token.removeStateListener(onToken);
      };
    } on Object {
      state.removeListener(listener);
      rethrow;
    }
  }

  @override
  bool eventStateIsTerminal(EventState state) => state.isTerminal;

  @override
  bool get isDisposed => isEventTrackingDisposed || super.isDisposed;

  @override
  void logEventState(BaseEvent<T> event, EventState state) {
    if (!canRenderTrackedEvent(event)) return;
    switch (state) {
      case EventQueue():
        _logQueue(event);
        // Queued under a paused token, or resumed while its token is
        // paused: the event waits paused.
        if (event.token?.isPaused ?? false) _logPause(event);
      case EventPause():
        _logPause(event);
      case EventStart():
        _logStart(event);
      case EventComplete(:final data):
        _logDone(event, data);
      case EventError():
        _logError(event, state);
      case EventCancel(:final reason):
        _logCancel(event, reason);
      case EventProgress():
      case EventRetry():
        break;
    }
  }

  // Event-specific logging methods
  EventState? _statusOf(BaseEvent<T> event, String key) =>
      event._recordedState(key);

  DateTime _timeStampFor(BaseEvent<T> event, String key) {
    return _statusOf(event, key)?.timeStamp ?? DateTime.timestamp();
  }

  LogGroup? _groupFor(BaseEvent<T> event) {
    if (!canRenderTrackedEvent(event) || !isEnabled || isDisposed) return null;
    return activeTrackedEventGroup(this, event) ??
        tryTrackedEventGroup(
          event,
          title: event.name,
          description: event.description,
        );
  }

  void _logQueue(BaseEvent<T> event) {
    final entry = LogEntry(
      id: event.id,
      name: 'Queued',
      message: '$event',
      level: LogLevel.info,
      timestamp: _timeStampFor(event, EventQueue.key),
      color: '${_ansiEsc}33m',
    );
    if (_groupFor(event) case final group?) {
      logEntry(entry, groupId: group.id);
    }
  }

  void _logPause(BaseEvent<T> event) {
    final entry = LogEntry(
      id: event.id,
      name: 'Paused',
      level: LogLevel.info,
      timestamp: event._stateController.isPaused
          ? _timeStampFor(event, EventPause.key)
          : DateTime.timestamp(),
      color: '${_ansiEsc}33m',
    );
    if (_groupFor(event) case final group?) {
      logEntry(entry, groupId: group.id);
    }
  }

  void _logStart(BaseEvent<T> event) {
    markTrackedEventStarted(event);
    final entry = LogEntry(
      id: event.id,
      name: 'Started',
      level: LogLevel.info,
      timestamp: _timeStampFor(event, EventStart.key),
      color: '${_ansiEsc}36m',
    );
    if (_groupFor(event) case final group?) {
      logEntry(entry, groupId: group.id);
    }
  }

  void _logDone(BaseEvent<T> event, Object? data) {
    final end = _timeStampFor(event, EventComplete.key);
    final entry = LogEntry(
      id: event.id,
      name: 'Completed',
      message: data != null ? logTextOf(data) : null,
      level: LogLevel.info,
      timestamp: end,
      duration: trackedEventDuration(event),
      metadata: data != null ? ResultMetadata(data) : const <String, dynamic>{},
      color: '${_ansiEsc}32m',
    );
    _logEnd(event, entry);
  }

  void _logError(BaseEvent<T> event, EventError state) {
    final error = state.error;
    final end = _timeStampFor(event, EventError.key);
    final entry = LogEntry(
      id: event.id,
      name: 'Error',
      message: 'Error: ${logTextOf(error.error)}',
      level: LogLevel.error,
      timestamp: end,
      duration: trackedEventDuration(event),
      metadata: {'error': error.toJson()},
      color: '${_ansiEsc}31m',
    );
    if (_logEnd(event, entry) && !isBuffered) state._markReceived();
  }

  /// Whether [entry] is written with the group of the [event] it ends.
  bool _logEnd(BaseEvent<T> event, LogEntry entry) {
    final group = _groupFor(event);
    if (group == null) return false;
    final bool isLogged;
    final bool isWritten;
    try {
      isLogged = logEntry(entry, groupId: group.id);
    } finally {
      // Also when the entry is refused: the ones before it were accepted.
      isWritten = completeTrackedEventGroup(event, group);
    }
    return isLogged && isWritten;
  }

  void _logCancel(BaseEvent<T> event, Object? reason) {
    final end = _timeStampFor(event, EventCancel.key);
    final entry = LogEntry(
      id: event.id,
      name: 'Cancelled',
      message: reason != null ? logTextOf(reason) : 'Event cancelled',
      level: LogLevel.warning,
      timestamp: end,
      duration: trackedEventDuration(event),
      metadata: {'reason': _loggableReason(reason)},
      color: '${_ansiEsc}33m',
    );
    _logEnd(event, entry);
  }

  @override
  bool logEntry(LogEntry entry, {String? groupId}) {
    final isLogged = super.logEntry(entry, groupId: groupId);
    if (isLogged) notifyListeners(key: entry.name, value: entry);
    return isLogged;
  }

  @override
  bool completeGroup(String groupId) {
    if (!isEnabled || super.isDisposed) return false;
    final isWritten = super.completeGroup(groupId);
    notifyListeners(key: groupId);
    return isWritten;
  }

  /// Clears all logged events and notifies listeners.
  void clear() {
    final hadHistory = eventCount > 0;
    final errors = EventCallbackErrors()..invoke(clearEventTracking);
    if (hadHistory) errors.invoke(notifyListeners);
    errors.rethrowIfPresent();
  }

  void _materializeFastToTracked(
    BaseEvent<T> event,
    int logGen, {
    required EventManager<T> manager,
    required int runGen,
    required DateTime? qTs,
    required DateTime? sTs,
    required String eventId,
    required String eventLabel,
    required String eventName,
    required String eventDescription,
  }) {
    if (!isFastTrackedEvent(this, event, logGen)) return;
    if (isDisposed || !isEnabled || manager._closed) {
      finishFastTrackedEvent(this, event, logGen);
      return;
    }
    final now = DateTime.timestamp();
    if (isDisposed ||
        !isEnabled ||
        manager._closed ||
        !manager._stillOwnsFastRun(event, runGen) ||
        event.isUsed ||
        event.isCancelled) {
      finishFastTrackedEvent(this, event, logGen);
      return;
    }
    if (!_materializePreassignedObserver(event, logGen)) return;
    if (isDisposed || !isEnabled || manager._closed) return;
    final group = tryTrackedEventGroup(
      event,
      title: eventName,
      description: eventDescription,
    );
    if (group == null) return;
    // Queued & Started already advanced changeVersion before buildAction ran
    // (when no listeners existed and isEnabled was true); populate the group
    // buffer via super.logEntry without double-bumping changeVersion or
    // retroactively notifying listeners attached inside buildAction.
    super.logEntry(
      LogEntry(
        id: eventId,
        name: 'Queued',
        message: eventLabel,
        level: LogLevel.info,
        timestamp: qTs ?? now,
        color: '${_ansiEsc}33m',
      ),
      groupId: group.id,
    );
    markTrackedEventStarted(event);
    super.logEntry(
      LogEntry(
        id: eventId,
        name: 'Started',
        level: LogLevel.info,
        timestamp: sTs ?? now,
        color: '${_ansiEsc}36m',
      ),
      groupId: group.id,
    );
  }

  @pragma('vm:prefer-inline')
  void _recordFastQueuedAndStarted() {
    if (LogLevel.info.severity >= minimumLevel.severity) {
      // Fast sync entry guarantees !hasListeners && !isDisposed && isEnabled.
      notifyListeners();
      notifyListeners();
    }
  }

  void _logFastSyncCompleted(
    BaseEvent<T> event,
    int logGen,
    Object? data, {
    required DateTime? qTs,
    required DateTime? sTs,
    required DateTime? cTs,
    required int durationMicros,
    required String eventId,
    required String eventLabel,
    required String eventName,
    required String eventDescription,
  }) {
    if (!isFastTrackedEvent(this, event, logGen)) return;
    try {
      if (!isEnabled || isDisposed) return;
      final now = cTs ?? DateTime.timestamp();
      final id = eventId;
      final groupId = 'event-log-${nextEventLogGroupNumber()}';
      final group = LogGroup(
        id: groupId,
        title: eventName,
        description: eventDescription,
      );
      if (LogLevel.info.severity < minimumLevel.severity) {
        if (hasListeners) {
          notifyListeners(key: groupId);
        } else {
          notifyListeners();
        }
        return;
      }
      final duration = durationMicros <= 0
          ? Duration.zero
          : Duration(microseconds: durationMicros);
      final completedEntry = LogEntry(
        id: id,
        name: 'Completed',
        message: data != null ? logTextOf(data) : null,
        level: LogLevel.info,
        timestamp: now,
        duration: duration,
        metadata: data != null
            ? ResultMetadata(data)
            : const <String, dynamic>{},
        color: '${_ansiEsc}32m',
      );
      final entries = <LogEntry>[
        LogEntry(
          id: id,
          name: 'Queued',
          message: eventLabel,
          level: LogLevel.info,
          timestamp: qTs ?? now,
          color: '${_ansiEsc}33m',
        ),
        LogEntry(
          id: id,
          name: 'Started',
          level: LogLevel.info,
          timestamp: sTs ?? now,
          color: '${_ansiEsc}36m',
        ),
        completedEntry,
      ];
      if (!isFastTrackedEvent(this, event, logGen) ||
          !isEnabled ||
          isDisposed) {
        return;
      }
      if (!hasListeners) {
        notifyListeners();
      } else {
        notifyListeners(key: 'Completed', value: completedEntry);
        if (!isFastTrackedEvent(this, event, logGen) ||
            !isEnabled ||
            isDisposed) {
          return;
        }
      }
      try {
        output.writeGroup(group, entries);
      } on Object catch (e, st) {
        handleLoggingError(e, st);
      }
      if (hasListeners) {
        notifyListeners(key: groupId);
      } else {
        notifyListeners();
      }
    } finally {
      finishFastTrackedEvent(this, event, logGen);
    }
  }

  void _logFastSyncError(
    BaseEvent<T> event,
    int logGen,
    EventError state, {
    required DateTime? qTs,
    required DateTime? sTs,
    required int durationMicros,
    required String eventId,
    required String eventLabel,
    required String eventName,
    required String eventDescription,
  }) {
    if (!isFastTrackedEvent(this, event, logGen)) return;
    try {
      if (!isEnabled || isDisposed) return;
      final error = state.error;
      final now = state.timeStamp ?? DateTime.timestamp();
      final id = eventId;
      final groupId = 'event-log-${nextEventLogGroupNumber()}';
      final group = LogGroup(
        id: groupId,
        title: eventName,
        description: eventDescription,
      );
      final duration = durationMicros <= 0
          ? Duration.zero
          : Duration(microseconds: durationMicros);
      final entries = <LogEntry>[];
      if (LogLevel.info.severity >= minimumLevel.severity) {
        entries
          ..add(
            LogEntry(
              id: id,
              name: 'Queued',
              message: eventLabel,
              level: LogLevel.info,
              timestamp: qTs ?? now,
              color: '${_ansiEsc}33m',
            ),
          )
          ..add(
            LogEntry(
              id: id,
              name: 'Started',
              level: LogLevel.info,
              timestamp: sTs ?? now,
              color: '${_ansiEsc}36m',
            ),
          );
      }
      LogEntry? errorEntry;
      if (LogLevel.error.severity >= minimumLevel.severity) {
        errorEntry = LogEntry(
          id: id,
          name: 'Error',
          message: 'Error: ${logTextOf(error.error)}',
          level: LogLevel.error,
          timestamp: now,
          duration: duration,
          metadata: {'error': error.toJson()},
          color: '${_ansiEsc}31m',
        );
        entries.add(errorEntry);
      }
      if (!isFastTrackedEvent(this, event, logGen) ||
          !isEnabled ||
          isDisposed) {
        return;
      }
      if (errorEntry != null) {
        if (!hasListeners) {
          notifyListeners();
        } else {
          notifyListeners(key: errorEntry.name, value: errorEntry);
          if (!isFastTrackedEvent(this, event, logGen) ||
              !isEnabled ||
              isDisposed) {
            return;
          }
        }
      }
      if (entries.isNotEmpty) {
        try {
          output.writeGroup(group, entries);
          if (errorEntry != null && !isBuffered) state._markReceived();
        } on Object catch (e, st) {
          handleLoggingError(e, st);
        }
      }
      if (hasListeners) {
        notifyListeners(key: groupId);
      } else {
        notifyListeners();
      }
    } finally {
      finishFastTrackedEvent(this, event, logGen);
    }
  }

  void _logFastSyncCancel(
    BaseEvent<T> event,
    int logGen,
    Object? reason, {
    required DateTime? qTs,
    required DateTime? sTs,
    required DateTime? cTs,
    required int durationMicros,
    String? eventId,
    String? eventLabel,
    String? eventName,
    String? eventDescription,
  }) {
    if (!isFastTrackedEvent(this, event, logGen)) return;
    try {
      if (!isEnabled || isDisposed) return;
      final now = cTs ?? DateTime.timestamp();
      final id = eventId ?? event.id;
      final groupId = 'event-log-${nextEventLogGroupNumber()}';
      final group = LogGroup(
        id: groupId,
        title: eventName ?? event.name,
        description: eventDescription ?? event.description,
      );
      final duration = durationMicros <= 0
          ? Duration.zero
          : Duration(microseconds: durationMicros);
      final entries = <LogEntry>[];
      if (LogLevel.info.severity >= minimumLevel.severity) {
        entries
          ..add(
            LogEntry(
              id: id,
              name: 'Queued',
              message: eventLabel ?? '$event',
              level: LogLevel.info,
              timestamp: qTs ?? now,
              color: '${_ansiEsc}33m',
            ),
          )
          ..add(
            LogEntry(
              id: id,
              name: 'Started',
              level: LogLevel.info,
              timestamp: sTs ?? now,
              color: '${_ansiEsc}36m',
            ),
          );
      }
      LogEntry? cancelEntry;
      if (LogLevel.warning.severity >= minimumLevel.severity) {
        cancelEntry = LogEntry(
          id: id,
          name: 'Cancelled',
          message: reason != null ? logTextOf(reason) : 'Event cancelled',
          level: LogLevel.warning,
          timestamp: now,
          duration: duration,
          metadata: {'reason': _loggableReason(reason)},
          color: '${_ansiEsc}33m',
        );
        entries.add(cancelEntry);
      }
      if (!isFastTrackedEvent(this, event, logGen) ||
          !isEnabled ||
          isDisposed) {
        return;
      }
      if (cancelEntry != null) {
        if (!hasListeners) {
          notifyListeners();
        } else {
          notifyListeners(key: cancelEntry.name, value: cancelEntry);
          if (!isFastTrackedEvent(this, event, logGen) ||
              !isEnabled ||
              isDisposed) {
            return;
          }
        }
      }
      if (entries.isNotEmpty) {
        try {
          output.writeGroup(group, entries);
        } on Object catch (e, st) {
          handleLoggingError(e, st);
        }
      }
      if (hasListeners) {
        notifyListeners(key: groupId);
      } else {
        notifyListeners();
      }
    } finally {
      finishFastTrackedEvent(this, event, logGen);
    }
  }

  /// Releases event subscriptions, groups, timers, and controller listeners.
  ///
  /// Caller-owned output is neither flushed nor disposed. Calling [dispose]
  /// more than once is safe and has no effect.
  @override
  void dispose() {
    if (isDisposed) return;
    EventCallbackErrors()
      ..invoke(disposeLoggingResources)
      ..invoke(disposeEventTracking)
      ..invoke(super.dispose)
      ..rethrowIfPresent();
  }
}

/// A sanitizer refuses objects it cannot look into, and with them the entry.
Object? _loggableReason(Object? reason) =>
    reason is num || reason is bool || reason == null
    ? reason
    : logTextOf(reason);

void _ignoreFutureSafe(Future<Object?>? future) {
  if (future == null) return;
  try {
    future.ignore();
  } on Object {
    // Custom Future implementations whose .then() throws synchronously
    // cannot leak an unhandled async rejection through ignore().
  }
}

extension _BaseEventX<T> on BaseEvent<T> {
  String get id => _cachedId ??= '$_typeName#$hashCode';
}

// Beside the states, because a state itself is immutable.
final _receivedFailures = Expando<bool>();

extension _ReceivedFailure on EventError {
  // Whether a listener or a log output has taken this failure.
  bool get _wasReceived => _receivedFailures[this] ?? false;

  void _markReceived() => _receivedFailures[this] = true;
}
