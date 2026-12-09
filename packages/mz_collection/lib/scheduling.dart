/// Pure-Dart timeline dependency scheduling, conflict detection, critical-path
/// analysis, and cascading task movement.
///
/// Operates on whole-day dates with no dependency on the collection controller,
/// allowing any timeline or Gantt renderer to evaluate [ScheduleTask] and
/// [ScheduleLink] graphs through [Schedule].
///
/// ```dart
/// import 'package:mz_collection/scheduling.dart';
///
/// final schedule = Schedule(
///   tasks: [
///     ScheduleTask(
///       key: 'design',
///       start: DateTime.utc(2026, 1, 1),
///       end: DateTime.utc(2026, 1, 5),
///     ),
///     ScheduleTask(
///       key: 'build',
///       start: DateTime.utc(2026, 1, 6),
///       end: DateTime.utc(2026, 1, 12),
///     ),
///   ],
///   links: const [ScheduleLink(from: 'design', to: 'build')],
/// );
/// final critical = schedule.criticalPath();
/// ```
library;

import 'package:meta/meta.dart';

part 'src/scheduling/schedule.dart';
