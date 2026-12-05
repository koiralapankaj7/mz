import 'package:flutter/material.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// Navigation groups of the pagination gallery.
abstract final class Areas {
  /// End-to-end walkthrough.
  static const start = GalleryArea('Start here', Icons.flag_outlined);

  /// Paginator lifecycle features.
  static const paginator = GalleryArea('Paginator', Icons.sync_alt);

  /// Item storage.
  static const storage = GalleryArea('Storage', Icons.inventory_2_outlined);

  /// Requests, responses, tokens and edges.
  static const requests = GalleryArea(
    'Requests & tokens',
    Icons.swap_vert_circle_outlined,
  );

  /// Trigger-scoped state.
  static const triggers = GalleryArea(
    'Trigger state',
    Icons.account_tree_outlined,
  );
}
