import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/build_counter.dart';
import 'package:mz_sliver_example/data/people.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// `MzSliver.builder` identity hints: `revisionBuilder` reuses
/// unchanged rows, `dataVersion` skips re-indexing, and
/// `findChildIndexCallback` (`findIndexByKey`) finds a keyed row again.
class IndexedDataPage extends StatefulWidget {
  /// Creates the page.
  const IndexedDataPage({super.key});

  @override
  State<IndexedDataPage> createState() => _IndexedDataPageState();
}

class _IndexedDataPageState extends State<IndexedDataPage> {
  final _builds = BuildCounter();
  final _log = ValueNotifier<List<String>>([]);
  List<int> _ids = [];
  final Set<int> _starred = {};
  final Map<int, int> _revisions = {};
  bool _useRevisions = true;
  bool _useKeyLookup = true;
  int _version = 0;
  int _count = -1;
  int _nextId = 0;
  late MzSliverChildDelegate _data;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount;
    if (count != _count) {
      _count = count;
      _ids = [for (var i = 0; i < count; i++) i];
      _nextId = count;
      _version++;
      _publish();
    }
  }

  @override
  void dispose() {
    _builds.dispose();
    _log.dispose();
    super.dispose();
  }

  /// A new data instance; whether mounted rows rebuild depends on
  /// [_useRevisions].
  void _publish() {
    final ids = _ids;
    final position = {for (var i = 0; i < ids.length; i++) ids[i]: i};
    _data = MzSliverChildBuilderDelegate(
      childCount: ids.length,
      itemExtent: kPersonRowExtent,
      revisionBuilder: _useRevisions ? (i) => _revisions[ids[i]] ?? 0 : null,
      findChildIndexCallback: _useKeyLookup
          ? (key) => key is ValueKey<int> ? position[key.value] : null
          : null,
      dataVersion: _version,
      builder: (context, i) => _RevisionRow(
        key: ValueKey<int>(ids[i]),
        person: People.at(ids[i]),
        starred: _starred.contains(ids[i]),
        counter: _builds,
        onStar: _toggleStar,
      ),
    );
  }

  /// Rows reused through `revisionBuilder` keep their callbacks, so the id is
  /// passed back rather than a captured index.
  void _toggleStar(int id) => setState(() {
    _starred.contains(id) ? _starred.remove(id) : _starred.add(id);
    _revisions[id] = (_revisions[id] ?? 0) + 1;
    logEvent(_log, 'star p$id → revision ${_revisions[id]}');
    _publish();
  });

  void _sameContent() => setState(() {
    logEvent(_log, 'new instance, same version and revisions');
    _publish();
  });

  void _insertTop() => setState(() {
    _ids.insert(0, _nextId++);
    _version++;
    logEvent(_log, 'insert p${_ids.first} at 0 (version $_version)');
    _publish();
  });

  void _removeTop() => setState(() {
    if (_ids.isEmpty) return;
    final id = _ids.removeAt(0);
    _version++;
    logEvent(_log, 'remove p$id (version $_version)');
    _publish();
  });

  void _lookup() {
    if (_ids.isEmpty) return;
    final id = _ids[_ids.length ~/ 2];
    final watch = Stopwatch()..start();
    final index = _data.findIndexByKey(ValueKey<int>(id));
    watch.stop();
    logEvent(
      _log,
      'findIndexByKey(p$id) = $index in ${watch.elapsedMicroseconds} µs',
    );
  }

  @override
  Widget build(BuildContext context) => DemoPage(
    title: 'Indexed data & revisions',
    description:
        'Every new delegate normally rebuilds the mounted rows. With '
        'revisionBuilder, a row whose key and revision are unchanged keeps '
        'its widget. Each row shows how often it was built. dataVersion '
        'tells the list whether structure changed; findChildIndexCallback '
        'finds a keyed row again after it moves.',
    tryThis: const [
      'star a row: only that row rebuilds',
      'turn revisions off and repeat',
      'new instance with revisions on: nothing rebuilds',
      'insert at top: rows are found again by key',
    ],
    apis: const [
      'revisionBuilder',
      'dataVersion',
      'findChildIndexCallback',
      'findIndexByKey',
      'dataChanged',
    ],
    controls: [
      ControlSection(
        title: 'Identity hints',
        children: [
          SwitchControl(
            label: 'revisionBuilder',
            value: _useRevisions,
            onChanged: (v) => setState(() {
              _useRevisions = v;
              _publish();
            }),
          ),
          SwitchControl(
            label: 'findChildIndexCallback',
            value: _useKeyLookup,
            onChanged: (v) => setState(() {
              _useKeyLookup = v;
              _publish();
            }),
          ),
        ],
      ),
      ControlSection(
        title: 'Edits',
        children: [
          ButtonsControl(
            children: [
              OutlinedButton(
                onPressed: _ids.length > 2 ? () => _toggleStar(_ids[2]) : null,
                child: const Text('Star row 3'),
              ),
              OutlinedButton(
                onPressed: _sameContent,
                child: const Text('New instance'),
              ),
              OutlinedButton(
                onPressed: _insertTop,
                child: const Text('Insert at top'),
              ),
              OutlinedButton(
                onPressed: _removeTop,
                child: const Text('Remove top'),
              ),
              OutlinedButton(
                onPressed: _lookup,
                child: const Text('findIndexByKey'),
              ),
            ],
          ),
        ],
      ),
      ControlSection(
        title: 'Builds',
        children: [
          ListenableBuilder(
            listenable: _builds,
            builder: (context, _) =>
                ReadoutControl(label: 'Row builds', value: '${_builds.total}'),
          ),
          ButtonsControl(
            children: [
              TextButton(
                onPressed: _builds.reset,
                child: const Text('Reset counter'),
              ),
            ],
          ),
          EventLogControl(log: _log),
        ],
      ),
    ],
    child: CustomScrollView(slivers: [MzSliver(delegate: _data)]),
  );
}

class _RevisionRow extends StatelessWidget {
  const _RevisionRow({
    required this.person,
    super.key,
    required this.starred,
    required this.counter,
    required this.onStar,
  });

  final Person person;
  final bool starred;
  final BuildCounter counter;
  final ValueChanged<int> onStar;

  @override
  Widget build(BuildContext context) {
    final key = 'p${person.id}';
    counter.record(key);
    return PersonRow(
      person: person,
      leading: IconButton(
        tooltip: starred ? 'Unstar' : 'Star',
        icon: Icon(starred ? Icons.star : Icons.star_border),
        onPressed: () => onStar(person.id),
      ),
      trailing: Padding(
        padding: const EdgeInsetsDirectional.only(start: 12),
        child: Chip(
          label: Text('built ${counter.countOf(key)}×'),
          visualDensity: VisualDensity.compact,
        ),
      ),
    );
  }
}
