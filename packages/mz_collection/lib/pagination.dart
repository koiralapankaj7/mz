/// Standalone pagination over direct caller domain objects.
///
/// Provides the request engine, edge state tracking, and page store used by
/// `mz_collection.dart`'s paging, usable independently of the collection
/// controller.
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
