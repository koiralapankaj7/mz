import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/people.dart';
import 'package:mz_sliver_example/data/section_plan.dart';
import 'package:mz_sliver_example/pages/common/rows.dart';
import 'package:mz_sliver_example/shell/controls.dart';
import 'package:mz_sliver_example/shell/demo_page.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Pin-aware focus: Tab traversal, caret reveal and click-to-focus never
/// leave the focused field behind pinned headers or footers;
/// `MzSliverFocus.arrowKeyTraversal` maps arrow keys to directional focus.
class FocusPage extends StatefulWidget {
  /// Creates the page.
  const FocusPage({super.key});

  @override
  State<FocusPage> createState() => _FocusPageState();
}

class _FocusPageState extends State<FocusPage> {
  SectionPlan _plan = SectionPlan([]);
  late MzSliverChildDelegate _data;
  int _count = -1;
  bool _arrows = true;
  bool _grid = false;
  bool _footers = true;
  String _focused = 'nothing';

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final count = GalleryScope.of(context).sampleCount;
    if (count != _count) {
      _count = count;
      _replan();
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocus);
    super.dispose();
  }

  void _onFocus() {
    final focus = FocusManager.instance.primaryFocus;
    final label = focus == null ? null : _fieldLabels[focus];
    if (!mounted || label == null) return;
    setState(() => _focused = label);
  }

  void _replan() {
    _plan = SectionPlan.grouped(
      itemCount: _count,
      levels: 2,
      groupSize: 8,
      footers: _footers,
    );
    _data = _plan.toData(
      extentAt: (i) => _plan[i].isItem ? 56 : null,
      itemBuilder: (context, i) => _plan[i].isItem
          ? EditableRow(person: _plan[i].person, compact: _grid)
          : buildPlanItem(_plan[i]),
    );
  }

  @override
  Widget build(BuildContext context) => DemoPage(
    title: 'Focus traversal',
    description:
        'Click a field and press Tab repeatedly: the list scrolls so the '
        'focused row stays between the pinned headers and footers. With '
        'arrowKeyTraversal, Up/Down move to the next row in the same '
        'column (web otherwise scrolls on arrows).',
    tryThis: const [
      'Tab through a section boundary',
      'Shift+Tab back under the header chain',
      'Up/Down in grid mode stays in the column',
    ],
    apis: const [
      'MzSliverFocus.arrowKeyTraversal',
      'pin-aware focus traversal',
      'addAutomaticKeepAlives (focused rows)',
    ],
    controls: [
      ControlSection(
        title: 'Focus',
        children: [
          SwitchControl(
            label: 'arrowKeyTraversal',
            value: _arrows,
            onChanged: (v) => setState(() => _arrows = v),
          ),
          SwitchControl(
            label: 'Grid layout',
            value: _grid,
            onChanged: (v) => setState(() {
              _grid = v;
              _replan();
            }),
          ),
          SwitchControl(
            label: 'Pinned footers',
            value: _footers,
            onChanged: (v) => setState(() {
              _footers = v;
              _replan();
            }),
          ),
          ReadoutControl(label: 'Focused', value: _focused),
        ],
      ),
    ],
    child: FocusTraversalGroup(
      child: CustomScrollView(
        slivers: [
          MzSliver(
            delegate: _data,
            focus: MzSliverFocus(arrowKeyTraversal: _arrows),
            layout: _grid
                ? const MzGridLayout(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisExtent: 56,
                    ),
                  )
                : const MzListLayout(),
          ),
        ],
      ),
    ),
  );
}

/// Names of the fields' focus nodes for the "Focused" readout.
/// (`FocusNode.debugLabel` is only kept in debug builds.)
final _fieldLabels = Expando<String>('focus page field');

/// A row with two text fields, for focus traversal.
class EditableRow extends StatefulWidget {
  /// Creates a row for [person]; [compact] drops the label for grids.
  const EditableRow({super.key, required this.person, this.compact = false});

  /// The record edited.
  final Person person;

  /// Whether to omit the name label.
  final bool compact;

  @override
  State<EditableRow> createState() => _EditableRowState();
}

class _EditableRowState extends State<EditableRow> {
  late final _name = TextEditingController(text: widget.person.name);
  late final _amount = TextEditingController(
    text: widget.person.amount.toStringAsFixed(2),
  );
  late final FocusNode _nameFocus = _field('name');
  late final FocusNode _amountFocus = _field('amount');

  FocusNode _field(String column) {
    final node = FocusNode();
    _fieldLabels[node] = '${widget.person.name} · $column';
    return node;
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _nameFocus.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surface,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          if (!widget.compact)
            SizedBox(
              width: MediaQuery.textScalerOf(context).scale(48),
              child: Text('#${widget.person.id}'),
            ),
          Expanded(
            flex: 2,
            child: TextField(controller: _name, focusNode: _nameFocus),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _amount,
              focusNode: _amountFocus,
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    ),
  );
}
