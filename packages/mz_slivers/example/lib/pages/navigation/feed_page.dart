import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/feed.dart';
import 'package:mz_sliver_example/data/keyed_rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// A message feed with measured rows and `scrollAnchoring`: inserting or
/// removing messages above the viewport keeps the visible ones still.
class FeedPage extends StatefulWidget {
  /// Creates the page.
  const FeedPage({super.key});

  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  Feed _feed = Feed(0);
  int _count = -1;
  bool _anchoring = true;
  bool _reverse = false;
  Timer? _live;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount.clamp(10, 5000);
    if (count != _count) {
      _count = count;
      _feed = Feed(count);
    }
  }

  @override
  void dispose() {
    _live?.cancel();
    super.dispose();
  }

  void _edit(void Function(Feed feed) change) => setState(() => change(_feed));

  void _setLive(bool on) {
    _live?.cancel();
    _live = on
        ? Timer.periodic(
            const Duration(milliseconds: 800),
            (_) => _edit((f) => f.prepend(1)),
          )
        : null;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => DemoPage(
    title: 'Feed & scroll anchoring',
    description:
        'With scrollAnchoring the first visible row keeps its position '
        'when items are inserted or removed above it (live feeds, history '
        'loading above). Anchoring is skipped at the very top so new rows '
        'there stay visible. Reverse makes a bottom-anchored chat.',
    tryThis: const [
      'scroll down, then Add 5 / Remove 5',
      'turn anchoring off and compare',
      'start the live feed while reading',
    ],
    apis: const ['scrollAnchoring', 'CustomScrollView.reverse', 'dataVersion'],
    controls: [
      ControlSection(
        title: 'Anchoring',
        children: [
          SwitchControl(
            label: 'Scroll anchoring',
            value: _anchoring,
            onChanged: (v) => setState(() => _anchoring = v),
          ),
          SwitchControl(
            label: 'Reverse (chat)',
            value: _reverse,
            onChanged: (v) => setState(() => _reverse = v),
          ),
          SwitchControl(
            label: 'Live: one message every 0.8 s',
            value: _live != null,
            onChanged: _setLive,
          ),
        ],
      ),
      ControlSection(
        title: 'Edits at the top',
        children: [
          ButtonsControl(
            children: [
              TextButton(
                onPressed: () => _edit((f) => f.prepend(5)),
                child: const Text('Add 5'),
              ),
              TextButton(
                onPressed: () => _edit((f) => f.removeTop(5)),
                child: const Text('Remove 5'),
              ),
              TextButton(
                onPressed: () => _edit((f) => f.prepend(50)),
                child: const Text('Load 50 older'),
              ),
              TextButton(
                onPressed: () => _edit((f) => f.append(5)),
                child: const Text('Append 5 at end'),
              ),
            ],
          ),
          ReadoutControl(label: 'Messages', value: '${_feed.length}'),
        ],
      ),
    ],
    child: CustomScrollView(
      reverse: _reverse,
      slivers: [
        MzSliver(
          scrollAnchoring: _anchoring,
          // Keyed by message: a prepended page keeps the rows measured.
          delegate: keyedRows(
            itemCount: _feed.length,
            keyAt: (i) => _feed[i].id,
            dataVersion: (_feed, _feed.version),
            itemBuilder: (context, i) => MessageRow(message: _feed[i]),
          ),
          layout: MzListLayout(
            divider: MzSliverDivider(color: GalleryPalette.of(context).divider),
          ),
        ),
      ],
    ),
  );
}

/// One feed message: author and measured body text.
class MessageRow extends StatelessWidget {
  /// Creates a row for [message].
  const MessageRow({super.key, required this.message});

  /// The message shown.
  final FeedMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message.author.name, style: theme.textTheme.labelMedium),
          Text(message.text),
        ],
      ),
    );
  }
}
