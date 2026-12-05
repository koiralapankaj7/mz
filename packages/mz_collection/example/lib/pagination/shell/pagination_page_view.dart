import 'package:flutter/material.dart';
import 'package:mz_collection_example/pagination/shell/gallery_page.dart';

/// A pagination engine page: its area, summary and steps to try above the
/// live demo.
class PaginationPageView extends StatelessWidget {
  /// Creates the view of [page].
  const PaginationPageView({required this.page, super.key});

  /// The page shown.
  final GalleryPage page;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: .stretch,
        children: [
          // Large text sizes would otherwise push the demo out of view.
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: constraints.maxHeight / 3),
            child: Material(
              color: theme.colorScheme.surfaceContainerLow,
              child: SingleChildScrollView(
                key: const ValueKey('page-header'),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      '${page.area.title} / ${page.title}',
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(page.summary),
                    const SizedBox(height: 6),
                    Text('Try this', style: theme.textTheme.labelLarge),
                    for (final step in page.tryThis)
                      Text('•  $step', style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(child: Builder(builder: page.builder)),
        ],
      ),
    );
  }
}
