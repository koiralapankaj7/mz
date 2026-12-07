import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/people.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Fixed extent of a [PersonRow] in its compact form.
const double kPersonRowExtent = 52;

/// Extent of a [GroupHeader].
const double kHeaderExtent = 36;

/// A person as a list row. [showBio] adds the variable-length bio, so the
/// row must be measured; without it the row fits [kPersonRowExtent].
class PersonRow extends StatelessWidget {
  /// Creates a row.
  const PersonRow({
    super.key,
    required this.person,
    this.showBio = false,
    this.leading,
    this.trailing,
    this.indent = 0,
    this.opaque = true,
  });

  /// The record shown.
  final Person person;

  /// Whether the row paints its own background; false lets a painted
  /// section background show through.
  final bool opaque;

  /// Whether to add the bio paragraph.
  final bool showBio;

  /// Widget before the avatar, such as a drag handle.
  final Widget? leading;

  /// Widget after the amount.
  final Widget? trailing;

  /// Extra start padding, for nested rows.
  final double indent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = GalleryPalette.of(context);
    Widget summaryOf(double endMaxWidth) => Row(
      children: [
        ?leading,
        CircleAvatar(
          radius: 15,
          backgroundColor: palette.tile(person.id),
          child: Text(
            person.initials,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ClipOverflow(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  person.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
                Text(
                  '${person.role} · ${person.company} · ${person.city}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: endMaxWidth),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  person.amountLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge,
                ),
              ),
              if (trailing case final trailing?) Flexible(child: trailing),
            ],
          ),
        ),
      ],
    );
    // Narrow rows (phones, large text) shorten the amount and trailing
    // widget instead of overflowing.
    final summary = LayoutBuilder(
      builder: (context, constraints) => summaryOf(constraints.maxWidth / 2),
    );
    final content = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(12 + indent, 6, 12, 6),
      child: showBio && person.bio.isNotEmpty
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                summary,
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 42),
                  child: Text(person.bio, style: theme.textTheme.bodySmall),
                ),
              ],
            )
          : summary,
    );
    return opaque
        ? ColoredBox(color: palette.rowBackground, child: content)
        : content;
  }
}

/// Lets [child] take its natural height and clips what does not fit, so
/// fixed-extent rows stay quiet at large text scales instead of reporting
/// overflow. Declared extents do not grow with text; measured rows do.
class ClipOverflow extends StatelessWidget {
  /// Creates the wrapper.
  const ClipOverflow({super.key, required this.child});

  /// The content, laid out with unbounded height.
  final Widget child;

  @override
  Widget build(BuildContext context) => UnconstrainedBox(
    constrainedAxis: Axis.horizontal,
    alignment: AlignmentDirectional.topStart,
    clipBehavior: Clip.hardEdge,
    child: child,
  );
}

/// A person as a grid or masonry tile.
class PersonTile extends StatelessWidget {
  /// Creates a tile; [extraHeight] makes masonry tiles differ in height.
  const PersonTile({
    super.key,
    required this.person,
    this.extraHeight,
    this.handle,
  });

  /// The record shown.
  final Person person;

  /// When non-null, a fixed body height added below the name.
  final double? extraHeight;

  /// Optional drag handle in the top-end corner.
  final Widget? handle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = GalleryPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: palette.tile(person.id),
        borderRadius: BorderRadius.circular(palette.cornerRadius),
      ),
      padding: const EdgeInsets.all(8),
      child: ClipOverflow(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    person.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                ?handle,
              ],
            ),
            Text(
              person.city,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
            if (extraHeight != null) SizedBox(height: extraHeight),
          ],
        ),
      ),
    );
  }
}

/// A section header coloured by its depth.
class GroupHeader extends StatelessWidget {
  /// Creates a header for [entry].
  const GroupHeader({super.key, required this.entry, this.onTap});

  /// The header item.
  final ItemEntry entry;

  /// Optional tap action, such as collapsing the group.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = GalleryPalette.of(context);
    final foreground = palette.headerForeground(entry.depth);
    final style = Theme.of(
      context,
    ).textTheme.labelLarge?.copyWith(color: foreground);
    return Material(
      color: palette.headerBackground(entry.depth),
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: kHeaderExtent,
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              start: 12 + 16.0 * entry.depth,
              end: 12,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    entry.label,
                    style: style,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(entry.countLabel, style: style),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A section footer showing the group total.
class GroupFooter extends StatelessWidget {
  /// Creates a footer for [entry].
  const GroupFooter({super.key, required this.entry});

  /// The footer item.
  final ItemEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      child: SizedBox(
        height: 30,
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: 12 + 16.0 * entry.depth,
            end: 12,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              'End of ${entry.label} · ${entry.countLabel}',
              style: theme.textTheme.labelMedium,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
  }
}

/// A grey block standing in for a row while it waits to mount.
class RowSkeleton extends StatelessWidget {
  /// Creates a skeleton of [height] (null fills the item).
  const RowSkeleton({super.key, this.height});

  /// Main-axis size; null to fill the constraints.
  final double? height;

  @override
  Widget build(BuildContext context) {
    final fill = GalleryPalette.of(context).placeholder;
    Widget bar(double? width) => Container(
      width: width,
      height: 12,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(4),
      ),
    );
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            CircleAvatar(radius: 15, backgroundColor: fill),
            const SizedBox(width: 12),
            Expanded(child: bar(null)),
            const SizedBox(width: 24),
            bar(60),
          ],
        ),
      ),
    );
  }
}

/// Builds the widget for a [SectionPlan] item: header, footer or person
/// row.
Widget buildPlanItem(
  ItemEntry entry, {
  bool showBio = false,
  Widget? leading,
  VoidCallback? onHeaderTap,
  bool opaqueRows = true,
}) => switch (entry.kind) {
  MzSliverItemKind(isHeader: true) => GroupHeader(
    entry: entry,
    onTap: onHeaderTap,
  ),
  MzSliverItemKind(isFooter: true) => GroupFooter(entry: entry),
  _ => PersonRow(
    person: entry.person,
    showBio: showBio,
    leading: leading,
    opaque: opaqueRows,
    indent: 16.0 * entry.depth,
  ),
};
