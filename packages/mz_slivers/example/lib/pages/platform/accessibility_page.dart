import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/keyed_rows.dart';
import 'package:mz_sliver_example/data/people.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Accessibility: semantic indexes, reorder announcements, reorder without
/// dragging (`MzSliverState.moveItem` from row buttons), `Text`
/// semantics and large text.
class AccessibilityPage extends StatefulWidget {
  /// Creates the page.
  const AccessibilityPage({super.key});

  @override
  State<AccessibilityPage> createState() => _AccessibilityPageState();
}

class _AccessibilityPageState extends State<AccessibilityPage> {
  final _log = ValueNotifier<List<String>>([]);
  final _overlay = OverlayPortalController();
  List<int> _ids = [];
  int _count = -1;
  int _version = 0;
  bool _semanticIndexes = true;
  bool _debugger = false;
  bool _announce = true;
  double _scale = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount.clamp(0, 2000);
    if (count != _count) {
      _count = count;
      _ids = [for (var i = 0; i < count; i++) i];
      _version++;
    }
  }

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  String? _announcement(
    MzReorderSemanticEvent event,
    int source,
    int? destination,
  ) {
    if (!_announce) return null;
    // A drop is announced after onReorder moved the row to [destination];
    // a move while the row is still at [source].
    final at = event == MzReorderSemanticEvent.drop
        ? destination ?? source
        : source;
    final name = at < _ids.length ? People.at(_ids[at]).name : '?';
    final text = switch (event) {
      MzReorderSemanticEvent.pickup => 'Picked up $name',
      MzReorderSemanticEvent.move =>
        'Moving $name to position ${(destination ?? source) + 1}',
      MzReorderSemanticEvent.drop =>
        'Moved $name to position '
            '${(destination ?? source) + 1}',
      MzReorderSemanticEvent.cancel => 'Cancelled moving $name',
    };
    logEvent(_log, 'announce: $text');
    return text;
  }

  @override
  Widget build(BuildContext context) {
    final list = CustomScrollView(
      slivers: [
        MzSliver(
          key: ValueKey(_semanticIndexes),
          addSemanticIndexes: _semanticIndexes,
          // Keyed by person, so a reordered row keeps its focus.
          delegate: keyedRows(
            itemCount: _ids.length,
            keyAt: (i) => _ids[i],
            dataVersion: _version,
            itemBuilder: (context, i) => AccessibleRow(
              person: People.at(_ids[i]),
              last: _ids.length - 1,
            ),
          ),
          reorder: MzReorderConfig(
            semanticAnnouncementBuilder: _announcement,
            onReorder: (drop) => setState(() {
              _ids.insert(drop.toIndex, _ids.removeAt(drop.fromIndex));
              _version++;
            }),
          ),
        ),
      ],
    );
    return DemoPage(
      title: 'Accessibility',
      description:
          'Each item is wrapped in IndexedSemantics (addSemanticIndexes) so '
          'screen readers report position. Reorder announces pickup, the '
          'target once it holds still, drop and cancel through '
          'semanticAnnouncementBuilder (only while a screen reader is on), '
          'and the row buttons reorder without dragging via '
          'MzSliverState.moveItem.',
      tryThis: const [
        'turn on the semantics overlay',
        'use Move up / Move down and read the log',
        'raise the local text scale',
      ],
      apis: const [
        'addSemanticIndexes',
        'semanticAnnouncementBuilder',
        'MzReorderSemanticEvent',
        'MzSliver.of',
        'moveItem',
        'MzReorderableItemInfo.of',
      ],
      controls: [
        ControlSection(
          title: 'Semantics',
          children: [
            SwitchControl(
              label: 'addSemanticIndexes',
              value: _semanticIndexes,
              onChanged: (v) => setState(() => _semanticIndexes = v),
            ),
            SwitchControl(
              label: 'Semantics overlay',
              help: 'SemanticsDebugger over the window',
              value: _debugger,
              onChanged: (v) => setState(() {
                _debugger = v;
                v ? _overlay.show() : _overlay.hide();
              }),
            ),
            SwitchControl(
              label: 'Announcements',
              value: _announce,
              onChanged: (v) => setState(() => _announce = v),
            ),
            SliderControl(
              label: 'Local text scale',
              value: _scale,
              min: 1,
              max: 3,
              divisions: 8,
              format: (v) => '${v.toStringAsFixed(2)}x',
              onChanged: (v) => setState(() => _scale = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Announcements',
          children: [EventLogControl(log: _log)],
        ),
      ],
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(
            MediaQuery.textScalerOf(context).scale(1) * _scale,
          ),
        ),
        // SemanticsDebugger paints the whole semantics tree in window
        // coordinates, so it covers the window from the overlay; taps pass
        // through to the page.
        child: OverlayPortal(
          controller: _overlay,
          overlayChildBuilder: (context) => const IgnorePointer(
            child: SemanticsDebugger(child: SizedBox.expand()),
          ),
          child: list,
        ),
      ),
    );
  }
}

/// A measured row with buttons that reorder it without dragging.
class AccessibleRow extends StatelessWidget {
  /// Creates a row for [person]; [last] is the final item index.
  const AccessibleRow({super.key, required this.person, required this.last});

  /// The record shown.
  final Person person;

  /// The final item index, to disable Move down.
  final int last;

  @override
  Widget build(BuildContext context) {
    final info = MzReorderableItemInfo.maybeOf(context);
    final index = info?.index ?? 0;
    final theme = Theme.of(context);
    return ColoredBox(
      color: GalleryPalette.of(context).rowBackground,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            const MzDragHandle(child: Icon(Icons.drag_indicator)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(person.name, style: theme.textTheme.bodyLarge),
                  Text(
                    '${person.role} at ${person.company}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Move up',
              icon: const Icon(Icons.arrow_upward),
              onPressed: info == null || index == 0
                  ? null
                  : () => MzSliver.of(context).moveItem(index, index - 1),
            ),
            IconButton(
              tooltip: 'Move down',
              icon: const Icon(Icons.arrow_downward),
              onPressed: info == null || index >= last
                  ? null
                  : () => MzSliver.of(context).moveItem(index, index + 1),
            ),
          ],
        ),
      ),
    );
  }
}
