import 'package:flutter/material.dart';
import 'package:mz_collection_example/data/employee.dart';

/// A dense row for one [Employee].
class EmployeeTile extends StatelessWidget {
  const EmployeeTile({
    required this.employee,
    this.selected = false,
    this.dirty = false,
    this.leading,
    this.trailing,
    this.onTap,
    this.subtitle,
    super.key,
  });

  final Employee employee;
  final bool selected;

  /// Marks rows with unaccepted edits.
  final bool dirty;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      selected: selected,
      selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.35),
      tileColor: dirty ? scheme.tertiaryContainer.withValues(alpha: 0.4) : null,
      leading:
          leading ??
          CircleAvatar(
            radius: 14,
            child: Text(
              employee.name.substring(0, 1),
              style: const TextStyle(fontSize: 12),
            ),
          ),
      title: Text(
        '${employee.name}  ·  ${employee.id}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        subtitle ??
            '${employee.department} · ${employee.role} · '
                '\$${employee.salary} · '
                '${employee.rating == null ? 'unrated' : '★${employee.rating}'}'
                '${employee.tags.isEmpty ? '' : ' · '}'
                '${employee.tags.join(', ')}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: trailing,
      onTap: onTap,
    );
  }
}
