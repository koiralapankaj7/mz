/// Standalone generation-safe pagination over direct caller domain objects.
///
/// Provides [Paginator], [PageStore], [PaginationState], [PageToken],
/// [PaginationRequest], and [PageError] without importing collection
/// controllers, usable both independently and beneath
/// `package:mz_collection/mz_collection.dart`.
///
/// ```dart
/// import 'package:mz_collection/pagination.dart';
///
/// final store = PageStore<String>();
/// final paginator = Paginator<String>.manual(store: store);
/// const request = BasicPaginationRequest(
///   edge: PaginationEdge.trailing,
///   token: PageToken.empty,
///   limit: 20,
/// );
/// final generation = paginator.onStart(request);
/// paginator.onComplete(
///   request,
///   const PageResponse(items: ['a', 'b'], nextToken: EndToken()),
///   generation: generation,
/// );
/// paginator.dispose();
/// store.dispose();
/// ```
library;

import 'dart:async';
import 'dart:collection';

import 'package:meta/meta.dart';

import 'src/core/core.dart' show ChangeListenable, ChangeListener;
import 'src/core/query_string.dart';

part 'src/pagination/model/page_errors.dart';
part 'src/pagination/paginator/page_store.dart';
part 'src/pagination/paginator/paginator.dart';
part 'src/pagination/model/pagination_state.dart';
part 'src/pagination/model/pagination_request.dart';

/// An asynchronous retry action.
typedef PageRetryCallback = Future<void> Function();
