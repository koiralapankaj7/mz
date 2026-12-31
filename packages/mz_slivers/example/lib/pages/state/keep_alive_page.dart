import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/people.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Lifetime counters shared by the page's rows.
class RowLifecycle extends ChangeNotifier {
  int _created = 0;
  int _disposed = 0;

  /// States created so far.
  int get created => _created;

  /// States disposed so far.
  int get disposed => _disposed;

  /// States currently alive.
  int get alive => _created - _disposed;

  /// Records a created state.
  void onCreate() {
    _created++;
    _notifyLater();
  }

  /// Records a disposed state.
  void onDispose() {
    _disposed++;
    _notifyLater();
  }

  bool _scheduled = false;

  void _notifyLater() {
    if (_scheduled) return;
    _scheduled = true;
    unawaited(
      Future<void>.microtask(() {
        _scheduled = false;
        if (hasListeners) notifyListeners();
      }),
    );
  }
}

/// Row state across scrolling: `addAutomaticKeepAlives` with rows that
/// opt in through `AutomaticKeepAliveClientMixin`, and focused fields that
/// stay alive.
class KeepAlivePage extends StatefulWidget {
  /// Creates the page.
  const KeepAlivePage({super.key});

  @override
  State<KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<KeepAlivePage> {
  final _lifecycle = RowLifecycle();
  bool _keepAlives = true;
  bool _rowsWantKeepAlive = true;
  bool _onlyTouched = true;
  int _count = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _count = GalleryScope.of(context).sampleCount;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DemoPage(
    title: 'Keep-alive & row state',
    description:
        'Rows are virtualized: scrolled far enough away, they unmount and '
        'lose their state. With addAutomaticKeepAlives (default) a row can '
        'ask to stay alive (AutomaticKeepAliveClientMixin), and a row whose '
        'text field holds focus stays alive. Off saves an element per row.',
    tryThis: const [
      'bump a few counters, scroll to the end and back',
      'turn addAutomaticKeepAlives off and repeat',
      'focus a field, scroll away, keep typing',
    ],
    apis: const [
      'addAutomaticKeepAlives',
      'AutomaticKeepAliveClientMixin',
      'ValueKey(item id)',
    ],
    controls: [
      ControlSection(
        title: 'Keep-alive',
        children: [
          SwitchControl(
            label: 'addAutomaticKeepAlives',
            value: _keepAlives,
            onChanged: (v) => setState(() => _keepAlives = v),
          ),
          SwitchControl(
            label: 'Rows want keep-alive',
            value: _rowsWantKeepAlive,
            onChanged: (v) => setState(() => _rowsWantKeepAlive = v),
          ),
          SwitchControl(
            label: 'Only rows with a count',
            help: 'Untouched rows may still be released',
            value: _onlyTouched,
            onChanged: (v) => setState(() => _onlyTouched = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Row states',
        children: [
          ListenableBuilder(
            listenable: _lifecycle,
            builder: (context, _) => Column(
              children: [
                ReadoutControl(label: 'Alive', value: '${_lifecycle.alive}'),
                ReadoutControl(
                  label: 'Created',
                  value: '${_lifecycle.created}',
                ),
                ReadoutControl(
                  label: 'Disposed',
                  value: '${_lifecycle.disposed}',
                ),
              ],
            ),
          ),
        ],
      ),
    ],
    child: CustomScrollView(
      slivers: [
        MzSliver(
          // The wrapper flag applies when items mount: start afresh.
          key: ValueKey(_keepAlives),
          addAutomaticKeepAlives: _keepAlives,
          delegate: MzSliverChildBuilderDelegate(
            childCount: _count,
            itemExtent: 56,
            dataVersion: (_count, _rowsWantKeepAlive, _onlyTouched),
            builder: (context, i) => StatefulRow(
              person: People.at(i),
              lifecycle: _lifecycle,
              wantKeepAlive: _rowsWantKeepAlive,
              onlyWhenTouched: _onlyTouched,
            ),
          ),
        ),
      ],
    ),
  );
}

/// A row with local state: a counter, a checkbox and a text field.
class StatefulRow extends StatefulWidget {
  /// Creates a row for [person].
  const StatefulRow({
    super.key,
    required this.person,
    required this.lifecycle,
    required this.wantKeepAlive,
    required this.onlyWhenTouched,
  });

  /// The record shown.
  final Person person;

  /// Receives create and dispose events.
  final RowLifecycle lifecycle;

  /// Whether the row asks to be kept alive.
  final bool wantKeepAlive;

  /// Whether only rows with a non-zero count ask.
  final bool onlyWhenTouched;

  @override
  State<StatefulRow> createState() => _StatefulRowState();
}

class _StatefulRowState extends State<StatefulRow>
    with AutomaticKeepAliveClientMixin<StatefulRow> {
  int _taps = 0;
  bool _checked = false;
  final _note = TextEditingController();

  @override
  bool get wantKeepAlive =>
      widget.wantKeepAlive &&
      (!widget.onlyWhenTouched || _taps > 0 || _checked);

  @override
  void initState() {
    super.initState();
    widget.lifecycle.onCreate();
  }

  @override
  void didUpdateWidget(StatefulRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    updateKeepAlive();
  }

  @override
  void dispose() {
    widget.lifecycle.onDispose();
    _note.dispose();
    super.dispose();
  }

  void _change(VoidCallback change) {
    setState(change);
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final palette = GalleryPalette.of(context);
    return ColoredBox(
      color: _taps > 0 ? palette.sectionTint(0) : palette.rowBackground,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              Checkbox(
                value: _checked,
                onChanged: (v) => _change(() => _checked = v!),
                semanticLabel: 'Select ${widget.person.name}',
              ),
              Expanded(
                child: Text(
                  widget.person.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              FilledButton.tonal(
                onPressed: () => _change(() => _taps++),
                child: Text('Count $_taps'),
              ),
              const SizedBox(width: 12),
              SizedBox(
                // Narrower on phones so the row never overflows.
                width: (constraints.maxWidth * 0.4).clamp(0, 180),
                child: TextField(
                  controller: _note,
                  decoration: const InputDecoration(hintText: 'Note'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
