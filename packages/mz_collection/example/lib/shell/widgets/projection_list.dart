import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';

/// Renders a [CollectionProjection] with a plain [ListView]: group headers,
/// direct items (indented by depth) and load-more rows.
///
/// The owning page rebuilds this widget when the projection notifies.
class ProjectionList<T> extends StatelessWidget {
  const ProjectionList({
    required this.projection,
    required this.itemBuilder,
    this.headerTrailing,
    this.onLoadMore,
    this.emptyText = 'No rows',
    this.scrollController,
    super.key,
  });

  final CollectionProjection<T> projection;

  /// Builds the row for the direct item at a position.
  final Widget Function(BuildContext context, T item, int index) itemBuilder;

  /// Extra widget at the end of a group header (checkbox, aggregates...).
  final Widget? Function(GroupInfo<T> info, int index)? headerTrailing;

  /// Called by a load-more row with its section id.
  final void Function(String sectionId)? onLoadMore;
  final String emptyText;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final count = projection.totalSlots;
    if (count == 0) return Center(child: Text(emptyText));
    return ListView.builder(
      controller: scrollController,
      itemCount: count,
      itemBuilder: (context, index) {
        if (projection.headerAt(index) case final info?) {
          return GroupHeaderRow<T>(
            info: info,
            onToggle: () => projection.toggleCollapse(info.groupId),
            trailing: headerTrailing?.call(info, index),
          );
        }
        if (projection.loadMoreAt(index) case final section?) {
          return LoadMoreRow(
            sectionId: section,
            depth: projection.depthAt(index),
            pagination: projection.controller.pagination,
            onLoadMore: onLoadMore,
          );
        }
        final item = projection.getItem(index);
        if (item == null) return const SizedBox.shrink();
        final indent = projection.controller.isTree
            ? 0.0
            : projection.depthAt(index) * 12.0;
        return Padding(
          padding: EdgeInsetsDirectional.only(start: indent),
          child: itemBuilder(context, item, index),
        );
      },
    );
  }
}

/// A group header: chevron, label, item counts and an optional trailing.
class GroupHeaderRow<T> extends StatelessWidget {
  const GroupHeaderRow({
    required this.info,
    required this.onToggle,
    this.trailing,
    super.key,
  });

  final GroupInfo<T> info;
  final VoidCallback onToggle;

  static String _prefix(GroupInfo<Object?> info) {
    final label = info.option?.label ?? '';
    return label.isEmpty ? '' : '$label: ';
  }

  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest.withValues(
        alpha: (0.6 - info.depth * 0.2).clamp(0.15, 0.6),
      ),
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            8.0 + info.depth * 16,
            6,
            8,
            6,
          ),
          child: Row(
            children: [
              Icon(
                info.isCollapsed ? Icons.chevron_right : Icons.expand_more,
                size: 20,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  '${_prefix(info)}${info.label}   '
                  '(${info.itemCount} direct / ${info.totalCount} total)',
                  style: theme.textTheme.titleSmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// The row a projection with `loadMore: true` puts at the end of a section
/// that may have more children: loading, error-with-retry or a button.
class LoadMoreRow extends StatelessWidget {
  const LoadMoreRow({
    required this.sectionId,
    required this.depth,
    required this.pagination,
    this.onLoadMore,
    super.key,
  });

  final String sectionId;
  final int depth;
  final PaginationState pagination;
  final void Function(String sectionId)? onLoadMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Widget child;
    final stateId = PaginationEdge.node(sectionId).id;
    if (pagination.isLoading(stateId)) {
      child = const Row(
        children: [
          SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 8),
          Text('Loading…'),
        ],
      );
    } else if (pagination.hasError(stateId)) {
      child = Row(
        children: [
          Icon(Icons.error_outline, size: 16, color: theme.colorScheme.error),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'Failed: ${pagination.getError(stateId)}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () => onLoadMore?.call(sectionId),
            child: Text('Retry $sectionId'),
          ),
        ],
      );
    } else {
      child = Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          icon: const Icon(Icons.expand_circle_down_outlined, size: 18),
          onPressed: () => onLoadMore?.call(sectionId),
          label: Text('Load more in $sectionId'),
        ),
      );
    }
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(24.0 + depth * 16, 2, 8, 2),
      child: child,
    );
  }
}

/// Leading chevron (or spacer) and indentation for an item-tree row.
class TreeRowLeading extends StatelessWidget {
  const TreeRowLeading({
    required this.projection,
    required this.index,
    required this.itemKey,
    super.key,
  });

  final CollectionProjection<Object?> projection;
  final int index;
  final String itemKey;

  @override
  Widget build(BuildContext context) {
    final row = projection.treeAt(index);
    final depth = row?.depth ?? 0;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: depth * 18.0),
      child: SizedBox(
        width: 28,
        child: row?.isBranch ?? false
            ? IconButton(
                padding: EdgeInsets.zero,
                iconSize: 20,
                tooltip: row!.isExpanded ? 'Collapse' : 'Expand',
                icon: Icon(
                  row.isExpanded ? Icons.expand_more : Icons.chevron_right,
                ),
                onPressed: () => projection.toggleCollapse(itemKey),
              )
            : const Icon(Icons.remove, size: 10),
      ),
    );
  }
}
