import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/sample_data.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';

/// LinkManager: typed, directed relationships between item keys with
/// traversal, paths and cleanup.
class LinksPage extends StatefulWidget {
  const LinksPage({super.key});

  @override
  State<LinksPage> createState() => _LinksPageState();
}

class _LinksPageState extends State<LinksPage> with FeatureState<LinksPage> {
  final List<Employee> _people = SampleData.employees(8);
  final _links = LinkManager();
  late String _source = _people[0].id;
  late String _target = _people[3].id;
  var _type = 'reports_to';
  LinkDirection _direction = LinkDirection.outgoing;
  var _next = 0;

  static const _types = ['reports_to', 'mentors', 'blocked_by'];

  String _name(String id) =>
      _people.firstWhere((p) => p.id == id).name.split(' ').first;

  @override
  void initState() {
    super.initState();
    final ids = _people.map((p) => p.id).toList();
    _links.addAll([
      for (var i = 1; i < 6; i++)
        NodeLink(
          id: 'seed$i',
          sourceId: ids[i],
          targetId: ids[(i - 1) ~/ 2],
          type: 'reports_to',
        ),
      NodeLink(
        id: 'seed-m',
        sourceId: ids[6],
        targetId: ids[2],
        type: 'mentors',
        direction: LinkDirection.bidirectional,
        metadata: const {'since': 2024},
      ),
    ]);
    watch(_links, () => 'links changed: ${_links.length} links');
  }

  @override
  void dispose() {
    _links.close();
    super.dispose();
  }

  String _person(String id) => '${_name(id)} ($id)';

  @override
  Widget build(BuildContext context) {
    final ids = _people.map((p) => p.id).toList();
    return FeatureScaffold(
      title: 'Links between items',
      summary:
          'A LinkManager stores NodeLinks (id, source, target, type, '
          'direction, metadata) between item keys, separate from the tree: '
          'many parents, cross links, cycles. Outgoing links traverse from '
          'source to target, bidirectional ones both ways.',
      tryThis:
          'findPath from a report up to the root manager (e0000).\n'
          'Add a bidirectional "mentors" link and check getLinkedNodeIds.\n'
          'An "incoming" link traverses target → source only.',
      log: log,
      controls: [
        ControlGroup('Link', [
          LabeledDropdown<String>(
            label: 'source',
            value: _source,
            values: ids,
            describe: _person,
            onChanged: (id) => setState(() => _source = id),
          ),
          LabeledDropdown<String>(
            label: 'target',
            value: _target,
            values: ids,
            describe: _person,
            onChanged: (id) => setState(() => _target = id),
          ),
          LabeledDropdown<String>(
            label: 'type',
            value: _type,
            values: _types,
            onChanged: (t) => setState(() => _type = t),
          ),
          LabeledDropdown<LinkDirection>(
            label: 'direction',
            value: _direction,
            values: LinkDirection.values,
            describe: (d) => d.name,
            onChanged: (d) => setState(() => _direction = d),
          ),
          ActionButton(
            'add link',
            () => run('add(link $_source → $_target)', () {
              _links.add(
                NodeLink(
                  id: 'link${_next++}',
                  sourceId: _source,
                  targetId: _target,
                  type: _type,
                  direction: _direction,
                ),
              );
            }),
          ),
          ActionButton(
            'removeAllForNode(source)',
            () => run(
              'removeAllForNode($_source)',
              () => _links.removeAllForNode(_source),
            ),
          ),
          ActionButton(
            'removeAllOfType(type)',
            () => run(
              'removeAllOfType($_type)',
              () => _links.removeAllOfType(_type),
            ),
          ),
          ActionButton('clear', () => run('clear()', _links.clear)),
        ]),
        ControlGroup('Queries', [
          ActionButton(
            'getLinkedNodeIds(source)',
            () => run(
              'getLinkedNodeIds($_source)',
              () => _links.getLinkedNodeIds(_source),
            ),
          ),
          ActionButton(
            'reachable from source',
            () => run(
              'getReachableNodes($_source)',
              () => _links.getReachableNodes(_source),
            ),
          ),
          ActionButton(
            'findPath',
            () => run(
              'findPath($_source, $_target)',
              () => _links.findPath(_source, _target) ?? 'no path',
            ),
          ),
          ActionButton(
            'findAllPaths',
            () => run(
              'findAllPaths($_source, $_target)',
              () => _links.findAllPaths(_source, _target),
            ),
          ),
          ActionButton(
            'areLinked',
            () => run(
              'areLinked($_source, $_target)',
              () => _links.areLinked(_source, _target),
            ),
          ),
          ActionButton(
            'getLinkBetween',
            () => run(
              'getLinkBetween($_source, $_target)',
              () => _links.getLinkBetween(_source, _target) ?? 'none',
            ),
          ),
          ActionButton(
            'linkCount(source)',
            () => run('linkCount($_source)', () => _links.linkCount(_source)),
          ),
          ActionButton(
            'incoming / outgoing',
            () => run(
              'getIncomingLinks / getOutgoingLinks($_source)',
              () =>
                  'in ${_links.getIncomingLinks(_source).map((l) => l.id)} '
                  'out ${_links.getOutgoingLinks(_source).map((l) => l.id)}',
            ),
          ),
        ]),
      ],
      status: StatusLine({
        'links': _links.length,
        'types': _links.types.join(','),
        'linked nodes': _links.linkedNodes.length,
        'sources / targets':
            '${_links.sourceNodes.length} / ${_links.targetNodes.length}',
      }),
      body: ListView(
        children: [
          for (final link in _links.links)
            ListTile(
              dense: true,
              leading: Icon(switch (link.direction) {
                LinkDirection.outgoing => Icons.arrow_forward,
                LinkDirection.incoming => Icons.arrow_back,
                LinkDirection.bidirectional => Icons.sync_alt,
              }),
              title: Text(
                '${_name(link.sourceId)} —${link.type}→ '
                '${_name(link.targetId)}',
              ),
              subtitle: Text(
                '${link.id} · ${link.direction.name}'
                '${link.metadata == null ? '' : ' · ${link.metadata}'}',
              ),
              trailing: IconButton(
                tooltip: 'remove',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () =>
                    run('remove(${link.id})', () => _links.remove(link.id)),
              ),
            ),
        ],
      ),
    );
  }
}
