import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/sample_data.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';

/// CollectionProjection inspected position by position: kinds, slot ids,
/// depth, sections, runs, key lookups and change events.
class ProjectionPage extends StatefulWidget {
  const ProjectionPage({super.key});

  @override
  State<ProjectionPage> createState() => _ProjectionPageState();
}

class _ProjectionPageState extends State<ProjectionPage>
    with FeatureState<ProjectionPage> {
  final _department = GroupOption<Employee, String>(
    id: 'department',
    valueBuilder: (e) => e.department,
  );
  final _tags = GroupOption<Employee, String>.multi(
    id: 'tags',
    valuesBuilder: (e) => e.tags,
    enabled: false,
  );
  late final _group = GroupManager<Employee>(options: [_department, _tags]);
  final _aggregations = AggregationManager<Employee>(
    aggregations: [
      Aggregation.count<Employee>(id: 'count'),
      Aggregation.sum<Employee>(id: 'salary', valueGetter: (e) => e.salary),
    ],
  );
  late final _controller = CollectionController<Employee>(
    keyOf: (e) => e.id,
    group: _group,
  )..addAll(SampleData.employees(14));
  late final _projection = CollectionProjection<Employee>(
    controller: _controller,
    aggregations: _aggregations,
  );
  final _key = TextEditingController(text: 'e0005');
  var _next = 7000;

  @override
  void initState() {
    super.initState();
    watch(
      _projection,
      () =>
          'projection v${_projection.version}: '
          '${describeProjectionChanges(_projection.changes)}',
    );
  }

  @override
  void dispose() {
    _projection.close();
    _controller.dispose();
    _group.close();
    _aggregations.close();
    _key.dispose();
    super.dispose();
  }

  String get _target => _key.text.trim();

  String? get _firstHeader {
    for (var i = 0; i < _projection.totalSlots; i++) {
      if (_projection.headerAt(i) case final info?) return info.groupId;
    }
    return null;
  }

  String _slotId(int index) =>
      _projection.slotIdAt(index).replaceAll('\u0000', '∅');

  String _kind(int index) {
    if (_projection.isHeader(index)) return 'header';
    if (_projection.loadMoreAt(index) != null) return 'more';
    return 'item';
  }

  static Widget _cell(int flex, String text) => Expanded(
    flex: flex,
    child: Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Text(text),
    ),
  );

  String _text(int index) {
    if (_projection.headerAt(index) case final info?) {
      final aggregates = _projection.aggregatesAt(index);
      return '${info.label} (${info.totalCount}) '
          '${info.isCollapsed ? 'collapsed' : 'expanded'} '
          'Σsalary ${aggregates?.get<double>('salary')?.toStringAsFixed(0)}';
    }
    return _projection.getItem(index)?.name ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    return FeatureScaffold(
      title: 'CollectionProjection',
      summary:
          'The flat, indexed view a virtualized list renders: each position '
          'is a header, an item (the original object) or a load-more row. '
          'Lookups are O(1); collapsing one section reports ProjectionRemove '
          '/ ProjectionInsert edits instead of a reset.',
      tryThis:
          'Collapse the first group: the log shows ProjectionRemove(i, n).\n'
          'Type a key and use indexOfKey / adjacentItem.\n'
          'Enable multi-value tags: slot ids become section-prefixed.',
      log: log,
      controls: [
        ControlGroup('Structure', [
          ActionButton(
            'toggle first group',
            () => run(
              'toggleCollapse(${_firstHeader ?? '-'})',
              () => _firstHeader == null
                  ? null
                  : _projection.toggleCollapse(_firstHeader!),
            ),
          ),
          ActionButton(
            'add item',
            () => run(
              'controller.add(new)',
              () => _controller.add(SampleData.employee(_next++)),
            ),
          ),
          ToggleChip(
            'multi-value tags level',
            value: _tags.enabled,
            onChanged: (v) => run('tags.enabled = $v', () => _tags.enabled = v),
          ),
          ActionButton(
            'rebuild()',
            () => run('projection.rebuild()', _projection.rebuild),
          ),
        ]),
        ControlGroup('Lookups', [
          ControlField(label: 'key', controller: _key, width: 100),
          ActionButton(
            'indexOfKey',
            () => run(
              'indexOfKey($_target)',
              () => _projection.indexOfKey(_target),
            ),
          ),
          ActionButton(
            'nextItemAfter',
            () => run(
              'nextItemAfter(indexOfKey($_target))',
              () => _projection.nextItemAfter(_projection.indexOfKey(_target)),
            ),
          ),
          ActionButton(
            'prevItemBefore',
            () => run(
              'prevItemBefore(indexOfKey($_target))',
              () => _projection.prevItemBefore(_projection.indexOfKey(_target)),
            ),
          ),
          ActionButton(
            'adjacentItem',
            () => run(
              'adjacentItem($_target)',
              () => _projection.adjacentItem(_target),
            ),
          ),
        ]),
        ControlGroup('Bulk reads', [
          ActionButton(
            'forEachRun',
            () => run('forEachRun', () {
              final runs = <String>[];
              _projection.forEachRun((
                start,
                count, {
                required header,
                section,
              }) {
                runs.add(
                  '[$start+$count ${header ? 'H' : 'I'} ${section ?? '-'}]',
                );
              });
              return runs.join(' ');
            }),
          ),
          ActionButton(
            'slotIds()',
            () => run('slotIds()', _projection.slotIds),
          ),
          ActionButton(
            'uniqueItemCount',
            () => run('uniqueItemCount', () => _projection.uniqueItemCount),
          ),
        ]),
      ],
      status: StatusLine({
        'totalSlots': _projection.totalSlots,
        'version': _projection.version,
        'last changes': describeProjectionChanges(_projection.changes),
        'isEmpty': _projection.isEmpty,
      }),
      body: ListView.builder(
        itemCount: _projection.totalSlots,
        itemBuilder: (context, index) {
          final header = _projection.isHeader(index);
          // The row color sits on a Material under the InkWell, so its
          // focus and hover highlights show on header rows too.
          return Material(
            color: header
                ? theme.colorScheme.surfaceContainerHighest
                : Colors.transparent,
            child: InkWell(
              onTap: header
                  ? () => run(
                      'toggleCollapse(${_projection.headerAt(index)!.groupId})',
                      () => _projection.toggleCollapse(
                        _projection.headerAt(index)!.groupId,
                      ),
                    )
                  : () => setState(
                      () => _key.text = _controller.keyOf(
                        _projection.getItem(index)!,
                      ),
                    ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                // Proportional cells: padding with spaces only aligns in a
                // monospace font, which the web build does not have.
                child: DefaultTextStyle.merge(
                  style: small,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: Row(
                    children: [
                      _cell(2, '$index'),
                      _cell(3, _kind(index)),
                      _cell(3, 'depth ${_projection.depthAt(index)}'),
                      _cell(
                        8,
                        'section ${_projection.sectionAt(index) ?? '-'}',
                      ),
                      _cell(9, 'id ${_slotId(index)}'),
                      _cell(12, _text(index)),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
