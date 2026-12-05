import 'package:mz_collection_example/pagination/pages/paginator/application_page.dart';
import 'package:mz_collection_example/pagination/pages/paginator/errors_page.dart';
import 'package:mz_collection_example/pagination/pages/paginator/generations_page.dart';
import 'package:mz_collection_example/pagination/pages/paginator/infinite_paginator_page.dart';
import 'package:mz_collection_example/pagination/pages/paginator/lifecycle_page.dart';
import 'package:mz_collection_example/pagination/pages/paginator/manual_paginator_page.dart';
import 'package:mz_collection_example/pagination/pages/requests/edges_page.dart';
import 'package:mz_collection_example/pagination/pages/requests/requests_page.dart';
import 'package:mz_collection_example/pagination/pages/requests/tokens_page.dart';
import 'package:mz_collection_example/pagination/pages/start/ticket_feed_page.dart';
import 'package:mz_collection_example/pagination/pages/storage/page_store_page.dart';
import 'package:mz_collection_example/pagination/pages/triggers/lazy_tree_page.dart';
import 'package:mz_collection_example/pagination/pages/triggers/pagination_state_page.dart';
import 'package:mz_collection_example/pagination/pages/triggers/snapshot_page.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// The pagination engine's pages (`package:mz_collection/pagination.dart`),
/// in navigation order.
final List<GalleryPage> paginationPages = [
  ticketFeedPage,
  manualPaginatorPage,
  infinitePaginatorPage,
  generationsPage,
  errorsPage,
  applicationPage,
  lifecyclePage,
  pageStorePage,
  tokensPage,
  requestsPage,
  edgesPage,
  paginationStatePage,
  lazyTreePage,
  snapshotPage,
];
