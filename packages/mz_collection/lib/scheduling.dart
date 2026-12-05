/// Scheduling for timelines: dependencies between dated tasks, which
/// dependencies the dates break, the critical path, moving tasks so every
/// dependency holds, and parent dates from their children.
///
/// Pure Dart: it imports only `meta` and the Dart SDK, never the
/// collection code (`python3 tool/workspace.py check` enforces this), so
/// any timeline renderer can use it on its own. Dates are whole days.
library;

import 'package:meta/meta.dart';

part 'src/scheduling/schedule.dart';
