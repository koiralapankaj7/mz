import 'package:flutter/material.dart';
import 'package:mz_collection_example/data/file_entry.dart';

/// A compact row for a [FileEntry] in the tree pages.
class FileRow extends StatelessWidget {
  const FileRow({
    required this.entry,
    this.leading = const [],
    this.selected = false,
    this.trailing,
    this.onTap,
    super.key,
  });

  final FileEntry entry;
  final List<Widget> leading;
  final bool selected;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 36,
          child: Row(
            children: [
              ...leading,
              Icon(
                entry.isFolder
                    ? Icons.folder_outlined
                    : Icons.description_outlined,
                size: 18,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(entry.name, overflow: TextOverflow.ellipsis),
              ),
              DefaultTextStyle.merge(
                style: theme.textTheme.bodySmall,
                child:
                    trailing ??
                    Text(
                      entry.isFolder
                          ? entry.id
                          : '${entry.size} B · ${entry.id}',
                    ),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}
