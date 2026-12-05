/// Scheduling for timelines: dependencies between dated tasks, which
/// dependencies the dates break, the critical path, moving tasks so every
/// dependency holds, and parent dates from their children.
///
/// Pure Dart with no dependency on the collection controller, so any
/// timeline renderer can use it on its own. Dates are whole days.
library;

import 'package:meta/meta.dart';

part 'src/scheduling/schedule.dart';
