import 'dart:async';
import 'dart:collection';

import 'package:meta/meta.dart';

import '../core/core.dart' show ChangeListenable, ChangeListener;
import '../core/query_string.dart';

part 'model/page_errors.dart';
part 'model/pagination_request.dart';
part 'model/pagination_state.dart';
part 'paginator/page_store.dart';
part 'paginator/paginator.dart';

/// An asynchronous retry action.
typedef PageRetryCallback = Future<void> Function();
