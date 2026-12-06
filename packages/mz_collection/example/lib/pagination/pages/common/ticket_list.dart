import 'package:flutter/material.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/data/ticket.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';
import 'package:mz_collection_example/pagination/shell/dart_listenable_builder.dart';

/// Plain ListView over a [PageStore] with a footer below it that renders the
/// paginator's loading, error (with retry), more and end states.
///
/// The footer stays in view under the list, so its state is always visible
/// and its button keeps keyboard focus while new rows arrive above it.
class TicketList extends StatelessWidget {
  /// Creates the list.
  const TicketList({
    required this.store,
    required this.paginator,
    this.edge = PaginationEdge.trailing,
    this.onLoadMore,
    this.controller,
    super.key,
  });

  /// Items to render.
  final PageStore<Ticket> store;

  /// Source of loading/error/hasMore state.
  final Paginator<Ticket> paginator;

  /// Edge whose error the footer shows.
  final PaginationEdge edge;

  /// Called by the footer's "Load more" button; null hides the button.
  final VoidCallback? onLoadMore;

  /// Optional scroll controller.
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    return DartListenableBuilder(
      sources: [store, paginator],
      builder: (context) {
        final items = store.items.toList();
        return Column(
          crossAxisAlignment: .stretch,
          children: [
            Expanded(
              child: ListView.builder(
                controller: controller,
                itemCount: items.length,
                itemBuilder: (context, index) =>
                    TicketTile(ticket: items[index]),
              ),
            ),
            const Divider(height: 1),
            PageFooter(
              paginator: paginator,
              edge: edge,
              isEmpty: items.isEmpty,
              onLoadMore: onLoadMore,
            ),
          ],
        );
      },
    );
  }
}

/// One ticket row.
class TicketTile extends StatelessWidget {
  /// Creates the row.
  const TicketTile({required this.ticket, super.key});

  /// The ticket.
  final Ticket ticket;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    leading: CircleAvatar(radius: 14, child: Text('${ticket.id.abs() % 100}')),
    title: Text(ticket.title),
    subtitle: Text('id ${ticket.id} · ${ticket.priority.name}'),
  );
}

/// Footer for the loading / error / more / end states of one edge.
class PageFooter extends StatelessWidget {
  /// Creates the footer.
  const PageFooter({
    required this.paginator,
    required this.edge,
    required this.isEmpty,
    this.onLoadMore,
    super.key,
  });

  /// State source.
  final Paginator<Ticket> paginator;

  /// Edge whose error to show.
  final PaginationEdge edge;

  /// Whether the store is empty.
  final bool isEmpty;

  /// "Load more" action.
  final VoidCallback? onLoadMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = paginator.error(key: edge);
    final Widget child;
    if (paginator.isLoading) {
      child = const Row(
        mainAxisAlignment: .center,
        children: [
          SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              semanticsLabel: 'Loading…',
            ),
          ),
          SizedBox(width: 12),
          // The indicator announces it.
          ExcludeSemantics(child: Text('Loading…')),
        ],
      );
    } else if (error != null) {
      child = Column(
        children: [
          Text(
            'Error: ${error.error}',
            style: TextStyle(color: theme.colorScheme.error),
          ),
          const SizedBox(height: 6),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
            onPressed: error.onRetry == null ? null : () => error.onRetry!(),
          ),
        ],
      );
    } else if (paginator.hasMore && onLoadMore != null) {
      child = FilledButton(
        onPressed: onLoadMore,
        child: Text(isEmpty ? 'Load first page' : 'Load more'),
      );
    } else if (paginator.hasMore) {
      child = Text('More available', style: theme.textTheme.bodySmall);
    } else if (isEmpty) {
      child = Column(
        children: [
          const Text('No items'),
          if (onLoadMore != null) ...[
            const SizedBox(height: 6),
            OutlinedButton(
              onPressed: onLoadMore,
              child: const Text('Load first page'),
            ),
          ],
        ],
      );
    } else {
      child = Text('End of data', style: theme.textTheme.bodySmall);
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: FocusKeeper(child: Center(child: child)),
    );
  }
}
