import 'package:flutter/material.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';

/// App bar actions for the global options: theme, direction, text scale and
/// sample size.
class GalleryToolbar extends StatelessWidget {
  /// Creates the actions.
  const GalleryToolbar({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = GalleryScope.of(context);
    final dark = settings.themeMode == ThemeMode.dark;
    // Phone widths keep the app bar title: the menus show their value.
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PopupMenuButton<int>(
          key: const ValueKey('toolbar:count'),
          tooltip: 'Sample size',
          initialValue: settings.sampleCount,
          onSelected: (value) => settings.sampleCount = value,
          itemBuilder: (context) => [
            for (final count in GallerySettings.sampleCounts)
              PopupMenuItem(value: count, child: Text('$count rows')),
          ],
          child: _ToolbarChip(
            icon: Icons.dataset_outlined,
            label: compact ? null : '${settings.sampleCount} rows',
          ),
        ),
        PopupMenuButton<double>(
          key: const ValueKey('toolbar:scale'),
          tooltip: 'Text scale',
          initialValue: settings.textScale,
          onSelected: (value) => settings.textScale = value,
          itemBuilder: (context) => [
            for (final scale in GallerySettings.textScales)
              PopupMenuItem(value: scale, child: Text('${scale}x text')),
          ],
          child: _ToolbarChip(
            icon: Icons.format_size,
            label: compact ? null : '${settings.textScale}x',
          ),
        ),
        IconButton(
          key: const ValueKey('toolbar:direction'),
          tooltip: settings.isRtl ? 'Switch to LTR' : 'Switch to RTL',
          isSelected: settings.isRtl,
          icon: const Icon(Icons.format_textdirection_l_to_r),
          selectedIcon: const Icon(Icons.format_textdirection_r_to_l),
          onPressed: () => settings.direction = settings.isRtl
              ? TextDirection.ltr
              : TextDirection.rtl,
        ),
        IconButton(
          key: const ValueKey('toolbar:theme'),
          tooltip: dark ? 'Switch to light' : 'Switch to dark',
          icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode),
          onPressed: () =>
              settings.themeMode = dark ? ThemeMode.light : ThemeMode.dark,
        ),
        const SizedBox(width: 8),
      ],
    );
  }
}

class _ToolbarChip extends StatelessWidget {
  const _ToolbarChip({required this.icon, this.label});

  final IconData icon;
  final String? label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18),
        if (label case final label?) ...[const SizedBox(width: 4), Text(label)],
        const Icon(Icons.arrow_drop_down, size: 18),
      ],
    ),
  );
}
