import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mz_collection_example/shell/event_log.dart';

/// The layout every gallery page shares: what the feature is, what to try,
/// a control panel, a live status line, the data view and the event log.
class FeatureScaffold extends StatelessWidget {
  const FeatureScaffold({
    required this.title,
    required this.summary,
    required this.tryThis,
    required this.log,
    required this.body,
    this.controls = const [],
    this.status,
    super.key,
  });

  final String title;
  final String summary;

  /// Things to try, one per line.
  final String tryThis;
  final EventLog log;
  final Widget body;
  final List<Widget> controls;
  final Widget? status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final header = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(summary, style: theme.textTheme.bodyMedium),
            if (tryThis.isNotEmpty) ...[
              const SizedBox(height: 4),
              for (final step in tryThis.split('\n'))
                Text(
                  '• $step',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ],
        );
        final controlWrap = FocusTraversalGroup(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: controls,
          ),
        );
        // Tab finishes the controls, then the data view, then the log
        // (reading order alone would alternate rows of data and log).
        final logView = FocusTraversalGroup(child: EventLogView(log: log));
        final data = FocusTraversalGroup(
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: body,
          ),
        );
        final statusLine = status == null
            ? null
            : DefaultTextStyle.merge(
                style: theme.textTheme.bodySmall,
                child: status!,
              );
        if (!wide) {
          // Narrow (phones, large text): the page scrolls, and the data view
          // and log keep a usable height however tall the controls get.
          final height = constraints.maxHeight;
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(title, style: theme.textTheme.titleMedium),
                subtitle: Text(
                  summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                children: [header],
              ),
              const SizedBox(height: 8),
              controlWrap,
              if (statusLine != null) ...[
                const SizedBox(height: 8),
                statusLine,
              ],
              const SizedBox(height: 8),
              SizedBox(height: math.max(height * 0.6, 320), child: data),
              const SizedBox(height: 8),
              SizedBox(height: math.max(height * 0.4, 240), child: logView),
            ],
          );
        }
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header, controls and status scroll together, so the data
              // view and log keep half the height even with large text.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * 0.5,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      const SizedBox(height: 8),
                      controlWrap,
                      if (statusLine != null) ...[
                        const SizedBox(height: 8),
                        statusLine,
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: data),
                    const SizedBox(width: 12),
                    SizedBox(width: 380, child: logView),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
