import 'package:flutter/material.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/data/paginator_probe.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';
import 'package:mz_collection_example/pagination/shell/dart_listenable_builder.dart';

/// The class name of [paginator], spelled out because release builds minify
/// `runtimeType`.
String paginatorTypeName(Paginator<Object?> paginator) => switch (paginator) {
  GalleryInfinitePaginator() => 'GalleryInfinitePaginator',
  GalleryManualPaginator() => 'GalleryManualPaginator',
  InfinitePaginator() => 'InfinitePaginator',
  ManualPaginator() => 'ManualPaginator',
  _ => 'Paginator',
};

/// Live view of a paginator's public state.
class PaginatorStatePanel extends StatelessWidget {
  /// Creates the panel.
  const PaginatorStatePanel({
    required this.paginator,
    required this.store,
    super.key,
  });

  /// Paginator to inspect.
  final Paginator<Object?> paginator;

  /// Store to count.
  final PageStore<Object?> store;

  @override
  Widget build(BuildContext context) {
    return DartListenableBuilder(
      sources: [paginator, store],
      builder: (context) {
        final p = paginator;
        return ControlSection(
          title: 'Paginator state',
          children: [
            StateTable(
              rows: {
                'type': paginatorTypeName(p),
                'isLoading': p.isLoading,
                'hasMore': p.hasMore,
                'hasMoreFor(trailing)': p.hasMoreFor(PaginationEdge.trailing),
                'hasMoreFor(leading)': p.hasMoreFor(PaginationEdge.leading),
                'hasError(trailing)': p.hasError(key: PaginationEdge.trailing),
                'hasError(leading)': p.hasError(key: PaginationEdge.leading),
                'hasError() (null key)': p.hasError(),
                'currentOffset': p.currentOffset,
                'maxOffset': p.maxOffset,
                'isFirstOffset': p.isFirstOffset,
                'isLastOffset': p.isLastOffset,
                'ignoreError': p.ignoreError,
                if (p is InfinitePaginator<Object?>) ...{
                  'hasPrev': p.hasPrev,
                  'direction': p.direction.id,
                },
                if (p is PaginatorProbe<Object?>)
                  'next tokens': {
                    for (final MapEntry(:key, :value) in p.nextTokens.entries)
                      key.id: '$value',
                  },
                'store.itemCount': store.itemCount,
                'store.isEmpty': store.isEmpty,
                'isDisposed': p.isDisposed,
              },
            ),
          ],
        );
      },
    );
  }
}
