/// Recovered standalone pagination over direct caller domain objects.
///
/// The request engine behind `mz_collection.dart`'s paging. It imports only
/// `listen`, `meta`, `ChangeListenable` and the Dart SDK, never the collection
/// code (`python3 tool/workspace.py check` enforces this), so it can be split
/// into its own package again.
library;

import 'dart:async';
import 'dart:collection';

import 'package:meta/meta.dart';

import 'src/core/core.dart' show ChangeListenable, ChangeListener;

part 'src/pagination/model/page_errors.dart';
part 'src/pagination/paginator/page_store.dart';
part 'src/pagination/paginator/paginator.dart';
part 'src/pagination/model/pagination_state.dart';
part 'src/pagination/model/pagination_request.dart';

/// An asynchronous retry action.
typedef PageRetryCallback = Future<void> Function();
