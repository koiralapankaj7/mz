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
/// @docImport 'pagination.dart';
library;

export 'src/pagination/pagination.dart';
