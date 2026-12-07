import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Ways to describe the same grouped rows.
enum RowVariant {
  /// `MzSliver.list` with `MzSliverGroup`s, like `ListView(children:)`.
  list('MzSliver.list + groups'),

  /// `MzSliver.builder` with `itemKindBuilder`, like
  /// `ListView.builder`.
  builder('MzSliver.builder + kinds'),

  /// A delegate of your own (`MzSliverChildDelegate` subclass).
  delegate('Custom MzSliverChildDelegate'),

  /// A row type of the app's own: a header with a badge is a widget, and
  /// its kind only says how the list pins it.
  badge('Custom header widget');

  const RowVariant(this.label);

  /// Display text.
  final String label;
}

/// A delegate of the app's own over a [SectionPlan]: it reads each row's
/// kind and declared extent from the plan's entries.
class PlanDelegate extends MzSliverChildDelegate {
  /// Creates a delegate over [plan].
  const PlanDelegate(this.plan);

  /// The rows.
  final SectionPlan plan;

  @override
  int get childCount => plan.length;

  @override
  Widget build(BuildContext context, int index) => KeyedSubtree(
    key: ValueKey<String>(plan[index].id),
    child: buildPlanItem(plan[index]),
  );

  @override
  MzSliverItemKind kindOf(int index) => plan[index].kind;

  @override
  double? extentOf(int index) => plan[index].isItem ? kPersonRowExtent : null;

  @override
  Object? get dataVersion => plan;
}

/// The ways in: `MzSliver.list` with `MzSliverGroup`,
/// `MzSliverHeader` and `MzSliverFooter`; `MzSliver.builder` with
/// `MzSliverItemKind`; a custom `MzSliverChildDelegate`; and
/// `findIndexByKey`.
class ItemApiPage extends StatefulWidget {
  /// Creates the page.
  const ItemApiPage({super.key});

  @override
  State<ItemApiPage> createState() => _ItemApiPageState();
}

class _ItemApiPageState extends State<ItemApiPage> {
  RowVariant _variant = RowVariant.list;
  SectionPlan _plan = SectionPlan([]);
  late MzSliverChildDelegate _delegate;
  int _count = -1;
  String _lookup = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount.clamp(0, 2000);
    if (count != _count) {
      _count = count;
      _plan = SectionPlan.grouped(itemCount: count, footers: true);
      _rebuild();
    }
  }

  void _rebuild() {
    _delegate = switch (_variant) {
      RowVariant.list => MzSliverChildListDelegate(_children(0, 0).$1),
      RowVariant.builder => _plan.toData(
        itemBuilder: (context, i) => buildPlanItem(_plan[i]),
        extentAt: (i) => _plan[i].isItem ? kPersonRowExtent : null,
      ),
      RowVariant.delegate => PlanDelegate(_plan),
      RowVariant.badge => _plan.toData(
        itemBuilder: (context, i) => _plan[i].kind.isHeader
            ? _BadgeHeader(entry: _plan[i])
            : buildPlanItem(_plan[i]),
        extentAt: (i) => _plan[i].isItem ? kPersonRowExtent : null,
      ),
    };
  }

  /// The plan's rows from [start] as widgets: a header and the rows up to
  /// its footer become an [MzSliverGroup], nested by level. Returns the
  /// widgets and the index after the last row read.
  (List<Widget>, int) _children(int start, int level) {
    final children = <Widget>[];
    var i = start;
    while (i < _plan.length) {
      final entry = _plan[i];
      if (entry.kind.isFooter || (entry.kind.isHeader && entry.depth < level)) {
        break;
      }
      if (entry.kind.isHeader) {
        final (rows, end) = _children(i + 1, entry.depth + 1);
        var next = end;
        MzSliverFooter? footer;
        if (next < _plan.length && _plan[next].kind.isFooter) {
          footer = MzSliverFooter(child: GroupFooter(entry: _plan[next]));
          next++;
        }
        children.add(
          MzSliverGroup(
            key: ValueKey<String>(entry.id),
            header: MzSliverHeader(child: GroupHeader(entry: entry)),
            footer: footer,
            children: rows,
          ),
        );
        i = next;
      } else {
        children.add(
          KeyedSubtree(
            key: ValueKey<String>(entry.id),
            child: buildPlanItem(entry),
          ),
        );
        i++;
      }
    }
    return (children, i);
  }

  void _find() {
    final key = ValueKey<String>('p${_count ~/ 2}');
    final index = _plan.toData(itemBuilder: _none).findIndexByKey(key);
    setState(() => _lookup = '${key.value} → row $index');
  }

  /// A reversed copy needs a new delegate, whose key lookup is built
  /// afresh.
  void _reverse() {
    final key = ValueKey<String>('p${_count ~/ 2}');
    final before = _plan.toData(itemBuilder: _none).findIndexByKey(key);
    final reversed = SectionPlan(_plan.entries.reversed.toList());
    final after = reversed.toData(itemBuilder: _none).findIndexByKey(key);
    setState(() => _lookup = 'reversed: row $before → row $after');
  }

  static Widget _none(BuildContext context, int index) =>
      const SizedBox.shrink();

  @override
  Widget build(BuildContext context) => DemoPage(
    title: 'Row API',
    description:
        'A row is any widget; its kind says how the list lays it out. '
        'MzSliver.list takes children like ListView, with MzSliverGroup '
        '(a header, rows and a footer) for groups; MzSliver.builder '
        'takes an itemKindBuilder like ListView.builder. A header pins to '
        'the top and a footer to the bottom while their group is in view. '
        'All variants render the same grouped list.',
    tryThis: const [
      'switch variants: the list looks the same',
      'precompile the index',
      'look up a row by key',
    ],
    apis: const [
      'MzSliver.list',
      'MzSliverGroup',
      'MzSliverHeader',
      'MzSliverFooter',
      'MzSliverItemKind',
      'MzSliver.builder',
      'MzSliverChildDelegate',
      'findIndexByKey',
    ],
    controls: [
      ControlSection(
        title: 'Variant',
        children: [
          ChoiceControl<RowVariant>(
            label: 'Rows described with',
            values: RowVariant.values,
            value: _variant,
            labelOf: (v) => v.label,
            onChanged: (v) => setState(() {
              _variant = v;
              _rebuild();
            }),
          ),
        ],
      ),
      ControlSection(
        title: 'Lookup',
        children: [
          ButtonsControl(
            children: [
              OutlinedButton(
                onPressed: _find,
                child: const Text('findIndexByKey(middle row)'),
              ),
              OutlinedButton(
                onPressed: _reverse,
                child: const Text('Reverse + new delegate'),
              ),
            ],
          ),
          ReadoutControl(label: 'Result', value: _lookup),
          ReadoutControl(label: 'Rows', value: '${_plan.length}'),
        ],
      ),
    ],
    child: CustomScrollView(slivers: [MzSliver(delegate: _delegate)]),
  );
}

/// A header of the app's own: the group header with a badge.
class _BadgeHeader extends StatelessWidget {
  const _BadgeHeader({required this.entry});

  final ItemEntry entry;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      GroupHeader(entry: entry),
      PositionedDirectional(
        end: 120,
        top: 8,
        child: Badge(label: Text('#${entry.id}')),
      ),
    ],
  );
}
