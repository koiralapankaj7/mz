// Relative imports used intentionally for package-internal references.
// ignore_for_file: always_use_package_imports
// ignore_for_file: lines_longer_than_80_chars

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
import 'event_errors.dart';
import 'event_log_tracking.dart';
import 'event_ownership.dart';
import 'event_queue_pump.dart';
import 'event_state.dart';
import 'event_state_store.dart';
import 'event_token.dart';
import 'execution_mode.dart';
import 'overflow_policy.dart';
import 'retry_policy.dart';

part 'batch_event.dart';
part 'event_logger.dart';
part 'event_manager.dart';
part 'operation_tracker.dart';
part 'optimistic_event.dart';
part 'property_store.dart';
part 'queued_event.dart';
part 'undoable_event.dart';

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

/// Callback for event state changes.
///
/// Listeners receive the new [EventState] and can use pattern matching
/// to filter which states they care about.
typedef StateListener = void Function(EventState? state);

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
  /// remain keyless and can use the zero-Future synchronous fast path. They run
  /// one after the other, but for those with a [keylessLane].
  ///
  /// An event keeps the key it is accepted with until it has ended.
  Object? get concurrencyKey => null;

  /// The lane of an event without a [concurrencyKey] that can take long, in
  /// [Keyed] execution mode.
  ///
  /// Events without a key and without a lane wait for each other. So one of
  /// them that awaits a server holds up all the others, also those that only
  /// change what is on screen. An event with a lane waits for the ones with an
  /// equal lane and for no others, and no others wait for it. Return a constant
  /// to have such events run in the order they were added.
  ///
  /// A lane is no key: [conflictPolicy] does not apply to it and
  /// [EventManager.operations] does not tell of it.
  Object? get keylessLane => null;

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

  // Whether it can only run with what [_accept] returns.
  bool get _needsAdmission => false;

  _EventRun<T>? _accept(
    _QueuedEvent<T, BaseEvent<T>> admission,
    EventManager<T> manager,
  ) => null;

  /// The state controller for testing purposes.
  @visibleForTesting
  EventController get stateController => _stateController;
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
    final owner = _admissionOwner;
    Object? listenerError;
    StackTrace? listenerStack;
    try {
      value = EventState.pause();
    } on Object catch (e, s) {
      listenerError = e;
      listenerStack = s;
    }
    if (owner case final _QueuedEvent<dynamic, dynamic> queued) {
      if (listenerError != null) {
        try {
          queued._onPaused();
        } on Object catch (pauseError, pauseStack) {
          Zone.current.handleUncaughtError(pauseError, pauseStack);
        }
        Error.throwWithStackTrace(listenerError, listenerStack!);
      }
      queued._onPaused();
    } else if (listenerError != null) {
      Error.throwWithStackTrace(listenerError, listenerStack!);
    }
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
