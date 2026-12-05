import 'package:flutter/material.dart';
import 'package:mz_sliver_example/shell/gallery_app.dart';

/// Runs the mz_sliver feature gallery. `?page=<id>` opens a page directly.
void main() =>
    runApp(GalleryApp(initialPageId: Uri.base.queryParameters['page']));
