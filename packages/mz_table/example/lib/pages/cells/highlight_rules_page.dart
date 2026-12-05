import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/cell_marks.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Stored rules of this page, kept while the app runs (a stand-in for
/// shared preferences or a server).
abstract final class _Storage {
  static final values = <String, String>{};
}

/// Highlight rules (conditional formatting) in plain Dart: the page keeps
/// a list of rules, works out which cells each one styles and hands the
/// table the result as cell marks ([MzTable.cellMarks]). The rules are
/// edited in a rules editor (add, edit, reorder, remove) and saved as
/// JSON.
class HighlightRulesPage extends StatefulWidget {
  const HighlightRulesPage({super.key});

  @override
  State<HighlightRulesPage> createState() => _HighlightRulesPageState();
}

class _HighlightRulesPageState extends State<HighlightRulesPage>
    with EmployeeTableData {
  static const _storageKey = 'gallery.highlight-rules';
  static const _pretty = JsonEncoder.withIndent('  ');

  /// The icons saved rules refer to by name.
  static const _icons = <String, IconData>{
    'up': Icons.trending_up,
    'down': Icons.trending_down,
    'flag': Icons.flag,
    'star': Icons.star,
    'warning': Icons.warning_amber,
  };

  late List<_Rule> _rules;
  late final CellMarks _marks = CellMarks(
    formatOf: (key, column) => _styleAt(key, column)?.format,
    iconOf: (key, column) => _styleAt(key, column)?.icon,
    barOf: (key, column) => _styleAt(key, column)?.bar,
  );
  final _storageRevision = ValueNotifier<int>(0);
  Timer? _save;
  bool _enabled = true;

  /// What the rules work out once per data or rule change: each
  /// employee by id, the thresholds of rank rules, column averages and
  /// maxima, and the resolved style of each cell asked so far.
  Map<Object, Employee> _byId = const {};
  final Map<_Rule, double> _thresholds = {};
  final Map<Object, double> _averages = {};
  final Map<Object, double> _maxima = {};
  final Map<(Object, Object), _CellStyle?> _cells = {};
  MzTableColors? _resolvedColors;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(pin: MzColumnPin.leading),
    columns.department(),
    columns.city(),
    columns.startDate(),
    columns.salary(),
    columns.bonus(),
    columns.projects(),
    columns.active(),
  ];

  List<_Rule> _defaultRules() => [
    const _Rule(
      label: 'Inactive',
      kind: _Kind.inactive,
      style: _RuleStyle(
        textColor: _RuleColor.token(_PaletteColor.muted),
        italic: true,
      ),
    ),
    const _Rule(
      label: 'Top 10 % salary',
      columnId: 'salary',
      kind: _Kind.topPercent,
      operands: ['10'],
      style: _RuleStyle(
        textColor: _RuleColor.token(_PaletteColor.green),
        bold: true,
        icon: 'up',
        iconColor: _RuleColor.token(_PaletteColor.green),
      ),
      stopIfTrue: true,
    ),
    const _Rule(
      label: 'Below average salary',
      columnId: 'salary',
      kind: _Kind.belowAverage,
      style: _RuleStyle(textColor: _RuleColor.token(_PaletteColor.red)),
    ),
    const _Rule(
      label: 'Bonus bar',
      columnId: 'bonus',
      kind: _Kind.notEmpty,
      style: _RuleStyle(bar: _RuleColor.token(_PaletteColor.primary)),
    ),
    const _Rule(
      label: 'Joined this year',
      columnId: 'start',
      kind: _Kind.withinDays,
      operands: ['365'],
      style: _RuleStyle(background: _RuleColor.token(_PaletteColor.amber)),
    ),
    const _Rule(
      label: '5+ projects',
      columnId: 'projects',
      kind: _Kind.atLeast,
      operands: ['5'],
      style: _RuleStyle(
        icon: 'flag',
        iconColor: _RuleColor.token(_PaletteColor.red),
      ),
    ),
  ];

  @override
  void didCreateData() {
    final stored = _Storage.values[_storageKey];
    _rules = stored == null
        ? _defaultRules()
        : [
            for (final json in jsonDecode(stored) as List<Object?>)
              _Rule.fromJson(json! as Map<String, Object?>),
          ];
    _resolvedColors = columns.colors;
    data.addListener(_recompute);
    _recompute();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_resolvedColors != null && _resolvedColors != columns.colors) {
      _resolvedColors = columns.colors;
      _cells.clear();
      _marks.changed();
    }
  }

  @override
  void dispose() {
    // Leaving the page saves what is pending.
    if (_save?.isActive ?? false) _write();
    _save?.cancel();
    data.removeListener(_recompute);
    _marks.dispose();
    _storageRevision.dispose();
    super.dispose();
  }

  // ---- Rules --------------------------------------------------------------

  void _setRules(List<_Rule> rules) {
    setState(() => _rules = rules);
    _recompute();
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 400), _write);
  }

  void _write() {
    _Storage.values[_storageKey] = jsonEncode([
      for (final rule in _rules) rule.toJson(),
    ]);
    if (mounted) _storageRevision.value++;
  }

  void _forget() {
    _save?.cancel();
    _Storage.values.remove(_storageKey);
    _storageRevision.value++;
  }

  /// Works out the thresholds, averages and maxima again, then repaints
  /// every row.
  void _recompute() {
    final items = data.items;
    _byId = {for (final e in items) data.keyOf(e): e};
    _thresholds.clear();
    _averages.clear();
    _maxima.clear();
    _cells.clear();
    for (final rule in _rules) {
      final id = rule.columnId;
      if (!rule.enabled || id == null) continue;
      final values = [
        for (final e in items)
          if (_numberOf(id, e) case final v?) v,
      ]..sort();
      if (values.isEmpty) continue;
      _maxima[id] = values.fold(0, (a, v) => v.abs() > a ? v.abs() : a);
      _averages[id] = values.reduce((a, b) => a + b) / values.length;
      if (rule.kind.ranks) {
        final n = rule.operands.isEmpty
            ? 0
            : (int.tryParse(rule.operands.first) ?? 0);
        final count = rule.kind.percent
            ? (values.length * n.clamp(0, 100) / 100).ceil().clamp(
                0,
                values.length,
              )
            : n.clamp(0, values.length);
        if (count == 0) continue;
        _thresholds[rule] = rule.kind.highest
            ? values[values.length - count]
            : values[count - 1];
      }
    }
    // Telling the table about the new columns repaints every row.
    _marks.markedColumns = {
      for (final rule in _rules)
        if (rule.enabled)
          if (rule.columnId case final id?)
            id
          else
            for (final column in data.leaves.toList()) column.id,
    };
  }

  Object? _valueOf(Object columnId, Employee e) => data.valueOf(columnId, e);

  double? _numberOf(Object columnId, Employee e) =>
      switch (_valueOf(columnId, e)) {
        final num n => n.toDouble(),
        _ => null,
      };

  /// Whether [rule] styles the cell of [columnId] of [e].
  bool _matches(_Rule rule, Object columnId, Employee e) {
    if (rule.kind == _Kind.inactive) return !e.active;
    final value = _valueOf(columnId, e);
    final number = value is num ? value.toDouble() : null;
    final a = rule.operands.isEmpty ? null : _parse(rule.operands.first);
    final b = rule.operands.length < 2 ? null : _parse(rule.operands[1]);
    int? compare(Object? operand) => switch ((value, operand)) {
      (final num v, final num o) => v.compareTo(o),
      (final DateTime v, final DateTime o) => v.compareTo(o),
      (final Object v, final String o) => '$v'.toLowerCase().compareTo(
        o.toLowerCase(),
      ),
      _ => null,
    };
    final text = '${value ?? ''}'.toLowerCase();
    return switch (rule.kind) {
      _Kind.greaterThan || _Kind.after => (compare(a) ?? 0) > 0,
      _Kind.atLeast => (compare(a) ?? -1) >= 0,
      _Kind.lessThan || _Kind.before => (compare(a) ?? 0) < 0,
      _Kind.equals => compare(a) == 0,
      _Kind.between => (compare(a) ?? -1) >= 0 && (compare(b) ?? 1) <= 0,
      _Kind.empty => text.isEmpty,
      _Kind.notEmpty => text.isNotEmpty,
      _Kind.contains => text.contains('${a ?? ''}'.toLowerCase()),
      _Kind.startsWith => text.startsWith('${a ?? ''}'.toLowerCase()),
      _Kind.withinDays => switch ((value, a)) {
        (final DateTime d, final num days) =>
          !d.isAfter(EmployeeData.today) &&
              EmployeeData.today.difference(d).inDays <= days,
        _ => false,
      },
      _Kind.top || _Kind.topPercent => switch ((number, _thresholds[rule])) {
        (final v?, final t?) => v >= t,
        _ => false,
      },
      _Kind.bottom || _Kind.bottomPercent => switch ((
        number,
        _thresholds[rule],
      )) {
        (final v?, final t?) => v <= t,
        _ => false,
      },
      _Kind.aboveAverage => switch ((number, _averages[columnId])) {
        (final v?, final avg?) => v > avg,
        _ => false,
      },
      _Kind.belowAverage => switch ((number, _averages[columnId])) {
        (final v?, final avg?) => v < avg,
        _ => false,
      },
      _Kind.inactive => !e.active,
    };
  }

  /// The style of a cell: every matching rule in order adds what the
  /// rules before it left unset (the first wins), up to one that stops.
  _CellStyle? _styleAt(Object rowKey, Object columnId) =>
      _cells.putIfAbsent((rowKey, columnId), () {
        final e = _byId[rowKey];
        if (e == null) return null;
        _CellStyle? style;
        for (final rule in _rules) {
          if (!rule.enabled) continue;
          if (rule.columnId != null && rule.columnId != columnId) continue;
          if (!_matches(rule, columnId, e)) continue;
          style = (style ?? const _CellStyle()).add(
            rule.style,
            columns.colors,
            bar: switch ((_numberOf(columnId, e), _maxima[columnId])) {
              (final v?, final max?) when max > 0 => v.abs() / max,
              _ => null,
            },
          );
          if (rule.stopIfTrue) break;
        }
        return style;
      });

  Future<void> _edit([int? index]) async {
    final rule = await showDialog<_Rule>(
      context: context,
      builder: (context) => _RuleDialog(
        rule: index == null ? null : _rules[index],
        columns: data.leaves.toList(),
        colors: columns.colors,
      ),
    );
    if (rule == null) return;
    _setRules([
      for (final (i, r) in _rules.indexed)
        if (i == index) rule else r,
      if (index == null) rule,
    ]);
  }

  void _move(int from, int to) {
    final rules = [..._rules];
    rules.insert(to, rules.removeAt(from));
    _setRules(rules);
  }

  Widget _editor(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ReorderableListView(
        key: const ValueKey('rules-list'),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        onReorderItem: _move,
        children: [
          for (final (index, rule) in _rules.indexed)
            _RuleTile(
              key: ObjectKey(rule),
              index: index,
              rule: rule,
              onEnabled: (on) => _setRules([
                for (final r in _rules)
                  if (identical(r, rule)) r.copyWith(enabled: on) else r,
              ]),
              onEdit: () => _edit(index),
              onRemove: () => _setRules([
                for (final r in _rules)
                  if (!identical(r, rule)) r,
              ]),
            ),
        ],
      ),
      ActionsControl(
        actions: {
          'Add rule…': _edit,
          'Reset rules': () => _setRules(_defaultRules()),
          'Clear rules': () => _setRules(const []),
        },
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) => GalleryPage(
    title: 'Highlight rules',
    description:
        'Conditional formatting worked out by the page in plain Dart and '
        'handed to the table as cell marks (MzTable.cellMarks: a format, '
        'an icon and a data bar per cell). Each rule has a column (or the '
        'whole row), a condition (compare, between, empty, text, dates, '
        'top / bottom N or %, above / below average, a named predicate), '
        'a style (text colour, fill, weight, an icon, a data bar), a '
        'priority (its place in the list: the first wins) and "stop if '
        'true". Top, bottom, average and bars are worked out once per '
        'data or rule change; each cell is resolved once as it paints. '
        'Edit the rules in the panel: the table repaints its rows, and the '
        'rules save as JSON, so they come back when you leave the page '
        'and return.',
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
      cellMarks: _enabled ? _marks : null,
    ),
    controls: [
      ControlSection(
        title: 'Rules (first wins; drag to reorder)',
        children: [
          SwitchControl(
            label: 'Apply rules',
            help: 'MzTable.cellMarks (null: none)',
            value: _enabled,
            onChanged: (v) => setState(() => _enabled = v),
          ),
          _editor(context),
        ],
      ),
      ControlSection(
        title: 'Saved as JSON',
        children: [
          ReadoutControl(
            listenable: _storageRevision,
            text: () => switch (_Storage.values[_storageKey]) {
              final stored? => _pretty.convert(jsonDecode(stored)),
              null => '(nothing saved yet)',
            },
          ),
          ActionsControl(actions: {'Forget saved rules': _forget}),
        ],
      ),
    ],
  );
}

/// Named semantic palette colours resolved against the active [MzTableColors].
enum _PaletteColor {
  amber('amber'),
  green('green'),
  red('red'),
  primary('primary'),
  muted('muted');

  const _PaletteColor(this.label);

  final String label;

  Color resolve(MzTableColors colors, {bool fill = false}) => switch (this) {
    amber => colors.warning.withValues(alpha: fill ? 0.25 : 1),
    green => colors.success.withValues(alpha: fill ? 0.25 : 1),
    red => colors.error.withValues(alpha: fill ? 0.25 : 1),
    primary => colors.primary.withValues(alpha: fill ? 0.25 : 1),
    muted => colors.onSurface.withValues(alpha: 0.45),
  };
}

/// A rule colour: either a theme-adaptive [_PaletteColor] token or a fixed
/// colour loaded from legacy ARGB JSON.
@immutable
class _RuleColor {
  const _RuleColor.token(this.token) : fixed = null;
  const _RuleColor.fixed(this.fixed) : token = null;

  static _RuleColor? fromJson(Object? raw) => switch (raw) {
    final String name => switch (_PaletteColor.values
        .where((c) => c.name == name)
        .firstOrNull) {
      final token? => _RuleColor.token(token),
      null => null,
    },
    final int argb => _RuleColor.fixed(Color(argb)),
    _ => null,
  };

  final _PaletteColor? token;
  final Color? fixed;

  Color resolve(MzTableColors colors, {bool fill = false}) =>
      token?.resolve(colors, fill: fill) ?? fixed!;

  Object toJson() => token?.name ?? fixed!.toARGB32();

  @override
  bool operator ==(Object other) =>
      other is _RuleColor && other.token == token && other.fixed == fixed;

  @override
  int get hashCode => Object.hash(token, fixed);
}

/// What one rule paints.
@immutable
class _RuleStyle {
  const _RuleStyle({
    this.background,
    this.textColor,
    this.bold = false,
    this.italic = false,
    this.icon,
    this.iconColor,
    this.bar,
  });

  factory _RuleStyle.fromJson(Map<String, Object?> json) => _RuleStyle(
    background: _RuleColor.fromJson(json['background']),
    textColor: _RuleColor.fromJson(json['textColor']),
    bold: json['bold'] == true,
    italic: json['italic'] == true,
    icon: json['icon'] as String?,
    iconColor: _RuleColor.fromJson(json['iconColor']),
    bar: _RuleColor.fromJson(json['bar']),
  );

  final _RuleColor? background;
  final _RuleColor? textColor;
  final bool bold;
  final bool italic;

  /// The name of the icon in [_HighlightRulesPageState._icons].
  final String? icon;
  final _RuleColor? iconColor;

  /// The colour of a data bar.
  final _RuleColor? bar;

  Map<String, Object?> toJson() => {
    if (background case final c?) 'background': c.toJson(),
    if (textColor case final c?) 'textColor': c.toJson(),
    if (bold) 'bold': true,
    if (italic) 'italic': true,
    if (icon case final i?) 'icon': i,
    if (iconColor case final c?) 'iconColor': c.toJson(),
    if (bar case final c?) 'bar': c.toJson(),
  };
}

/// The style a cell gets from the rules that match it.
@immutable
class _CellStyle {
  const _CellStyle({this.format, this.icon, this.bar});

  final MzCellStyle? format;
  final MzCellIcon? icon;
  final MzCellBar? bar;

  /// This style with what [style] sets and this one does not.
  _CellStyle add(_RuleStyle style, MzTableColors colors, {double? bar}) {
    // A format has no states: its looks resolve with none.
    final none = MzTableStates.none;
    final format = this.format;
    final text = format?.textStyle?.resolve(none);
    final bg = style.background?.resolve(colors, fill: true);
    final fg = style.textColor?.resolve(colors);
    final iconColor = style.iconColor?.resolve(colors);
    final barColor = style.bar?.resolve(colors, fill: true);
    return _CellStyle(
      format: MzCellStyle.from(
        background: format?.background?.resolve(none) ?? bg,
        textStyle: TextStyle(
          color: text?.color ?? fg,
          fontWeight: text?.fontWeight ?? (style.bold ? FontWeight.bold : null),
          fontStyle:
              text?.fontStyle ?? (style.italic ? FontStyle.italic : null),
        ),
      ),
      icon:
          icon ??
          switch (_HighlightRulesPageState._icons[style.icon]) {
            final data? => MzCellIcon(data, color: iconColor),
            null => null,
          },
      bar:
          this.bar ??
          switch ((barColor, bar)) {
            (final color?, final fraction?) => MzCellBar(fraction, color),
            _ => null,
          },
    );
  }
}

/// A highlight rule: cells of [columnId] (every cell of the row when
/// null) that pass [kind] with [operands] get [style].
@immutable
class _Rule {
  const _Rule({
    required this.kind,
    this.columnId,
    this.operands = const [],
    this.style = const _RuleStyle(),
    this.label,
    this.stopIfTrue = false,
    this.enabled = true,
  });

  factory _Rule.fromJson(Map<String, Object?> json) => _Rule(
    kind: _Kind.values.byName(json['kind']! as String),
    columnId: json['column'],
    operands: [for (final o in json['operands']! as List<Object?>) '$o'],
    style: _RuleStyle.fromJson(json['style']! as Map<String, Object?>),
    label: json['label'] as String?,
    stopIfTrue: json['stopIfTrue'] == true,
    enabled: json['enabled'] != false,
  );

  final _Kind kind;
  final Object? columnId;

  /// What the condition compares with, as typed.
  final List<String> operands;
  final _RuleStyle style;
  final String? label;

  /// Whether later rules skip a cell this one styles.
  final bool stopIfTrue;
  final bool enabled;

  _Rule copyWith({bool? enabled}) => _Rule(
    kind: kind,
    columnId: columnId,
    operands: operands,
    style: style,
    label: label,
    stopIfTrue: stopIfTrue,
    enabled: enabled ?? this.enabled,
  );

  /// A short text for the condition.
  String get condition => switch (kind.operands) {
    0 => kind.label,
    1 => '${kind.label} ${operands.first}',
    _ => '${kind.label} ${operands.first} and ${operands[1]}',
  };

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    if (columnId case final id?) 'column': id,
    'operands': operands,
    'style': style.toJson(),
    if (label case final l?) 'label': l,
    if (stopIfTrue) 'stopIfTrue': true,
    if (!enabled) 'enabled': false,
  };
}

/// A number, a date (yyyy-mm-dd) or the text as typed.
Object _parse(String text) {
  final trimmed = text.trim();
  return num.tryParse(trimmed) ?? DateTime.tryParse(trimmed) ?? trimmed;
}

/// One rule in the editor: on/off, what it does, edit and remove.
class _RuleTile extends StatelessWidget {
  const _RuleTile({
    required this.index,
    required this.rule,
    required this.onEnabled,
    required this.onEdit,
    required this.onRemove,
    super.key,
  });

  final int index;
  final _Rule rule;
  final ValueChanged<bool> onEnabled;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final style = rule.style;
    final swatch =
        style.background?.resolve(colors, fill: true) ??
        style.bar?.resolve(colors, fill: true) ??
        style.textColor?.resolve(colors) ??
        style.iconColor?.resolve(colors);
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ReorderableDragStartListener(
            index: index,
            child: const Icon(Icons.drag_indicator, size: 18),
          ),
          Checkbox(
            value: rule.enabled,
            onChanged: (v) => onEnabled(v ?? false),
          ),
        ],
      ),
      title: Row(
        children: [
          if (swatch != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: Icon(
                _HighlightRulesPageState._icons[style.icon] ?? Icons.square,
                size: 14,
                color: swatch,
              ),
            ),
          Expanded(
            child: Text(
              rule.label ?? rule.condition,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      subtitle: Text(
        '${rule.columnId ?? 'whole row'} · ${rule.condition}'
        '${rule.stopIfTrue ? ' · stop if true' : ''}',
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined, size: 18),
            onPressed: onEdit,
          ),
          IconButton(
            tooltip: 'Remove',
            icon: const Icon(Icons.delete_outline, size: 18),
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}

/// The kinds of condition the editor offers.
enum _Kind {
  greaterThan('>'),
  atLeast('>='),
  lessThan('<'),
  equals('='),
  between('between'),
  empty('is empty'),
  notEmpty('is not empty'),
  contains('contains'),
  startsWith('starts with'),
  before('date before'),
  after('date after'),
  withinDays('within N days'),
  top('top N'),
  topPercent('top N %'),
  bottom('bottom N'),
  bottomPercent('bottom N %'),
  aboveAverage('above average'),
  belowAverage('below average'),
  inactive('named: inactive');

  const _Kind(this.label);

  final String label;

  /// How many operands the kind takes.
  int get operands => switch (this) {
    between => 2,
    empty || notEmpty || aboveAverage || belowAverage || inactive => 0,
    _ => 1,
  };

  /// Whether the kind ranks the column's values (top or bottom).
  bool get ranks =>
      this == top ||
      this == topPercent ||
      this == bottom ||
      this == bottomPercent;

  /// Whether it keeps the highest values (else the lowest).
  bool get highest => this == top || this == topPercent;

  /// Whether its count is a percentage of the rows.
  bool get percent => this == topPercent || this == bottomPercent;

  /// Whether its operand is a whole number.
  bool get counts => ranks || this == withinDays;

  /// Whether its operand is a date.
  bool get dates => this == before || this == after;
}

/// Edits one rule: where, when and how it highlights.
class _RuleDialog extends StatefulWidget {
  const _RuleDialog({
    required this.rule,
    required this.columns,
    required this.colors,
  });

  final _Rule? rule;
  final List<MzColumn> columns;
  final MzTableColors colors;

  @override
  State<_RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends State<_RuleDialog> {
  late Object? _column = widget.rule == null ? 'salary' : widget.rule!.columnId;
  late _Kind _kind = widget.rule?.kind ?? _Kind.greaterThan;
  late final _first = TextEditingController(text: _initialOperand(0));
  late final _second = TextEditingController(text: _initialOperand(1));
  late final _label = TextEditingController(text: widget.rule?.label ?? '');
  late _RuleColor? _fill = widget.rule?.style.background;
  late _RuleColor? _text = widget.rule?.style.textColor;
  late bool _bold = widget.rule?.style.bold ?? false;
  late bool _italic = widget.rule?.style.italic ?? false;
  late IconData? _icon =
      _HighlightRulesPageState._icons[widget.rule?.style.icon];
  late bool _bar = widget.rule?.style.bar != null;
  late bool _stop = widget.rule?.stopIfTrue ?? false;
  String? _error;

  static const Map<String, _RuleColor?> _palette = {
    'none': null,
    'amber': _RuleColor.token(_PaletteColor.amber),
    'green': _RuleColor.token(_PaletteColor.green),
    'red': _RuleColor.token(_PaletteColor.red),
    'primary': _RuleColor.token(_PaletteColor.primary),
    'muted': _RuleColor.token(_PaletteColor.muted),
  };

  String _initialOperand(int at) => switch (widget.rule?.operands) {
    final operands? when at < operands.length => operands[at],
    _ => '',
  };

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    _label.dispose();
    super.dispose();
  }

  void _save() {
    final operands = [
      for (final field in [_first, _second].take(_kind.operands))
        field.text.trim(),
    ];
    final valid = operands.every(
      (o) => _kind.counts
          ? int.tryParse(o) != null
          : _kind.dates
          ? DateTime.tryParse(o) != null
          : o.isNotEmpty,
    );
    if (!valid) {
      setState(() => _error = 'Enter a whole number or a yyyy-mm-dd date');
      return;
    }
    if (_kind.counts) {
      final n = int.parse(operands.first);
      if (_kind.percent && (n < 1 || n > 100)) {
        setState(() => _error = 'Enter a percentage between 1 and 100');
        return;
      }
      if (!_kind.percent && n < 1) {
        setState(() => _error = 'Enter a whole number of at least 1');
        return;
      }
    }
    if (_column == null && _kind != _Kind.inactive) {
      setState(() => _error = 'A whole-row rule needs a named condition');
      return;
    }
    final label = _label.text.trim();
    const icons = _HighlightRulesPageState._icons;
    Navigator.of(context).pop(
      _Rule(
        columnId: _kind == _Kind.inactive ? null : _column,
        kind: _kind,
        operands: operands,
        stopIfTrue: _stop,
        enabled: widget.rule?.enabled ?? true,
        label: label.isEmpty ? null : label,
        style: _RuleStyle(
          background: _fill,
          textColor: _text,
          bold: _bold,
          italic: _italic,
          icon: icons.entries
              .where((e) => e.value == _icon)
              .map((e) => e.key)
              .firstOrNull,
          iconColor: _icon == null
              ? null
              : _text ?? const _RuleColor.token(_PaletteColor.primary),
          bar: _bar ? const _RuleColor.token(_PaletteColor.primary) : null,
        ),
      ),
    );
  }

  Widget _choice<T>(
    String label,
    T value,
    Map<T, String> options,
    ValueChanged<T> onChanged,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: DropdownButtonFormField<T>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, isDense: true),
      items: [
        for (final MapEntry(:key, value: text) in options.entries)
          DropdownMenuItem<T>(
            value: key,
            child: Text(text, overflow: TextOverflow.ellipsis, maxLines: 1),
          ),
      ],
      onChanged: (v) => setState(() => onChanged(v as T)),
    ),
  );

  Widget _field(String label, TextEditingController controller) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(
      controller: controller,
      decoration: InputDecoration(labelText: label, isDense: true),
    ),
  );

  @override
  Widget build(BuildContext context) {
    String nameOf(_RuleColor? color, {bool fill = false}) {
      if (color == null) return 'none';
      if (color.token case final token?) return token.label;
      return _palette.entries
          .firstWhere(
            (e) => e.value?.resolve(widget.colors, fill: fill) == color.fixed,
            orElse: () => _palette.entries.first,
          )
          .key;
    }

    return AlertDialog(
      title: Text(widget.rule == null ? 'Add rule' : 'Edit rule'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _field('Label (optional)', _label),
              _choice<Object?>('Column', _column, {
                null: 'Whole row',
                for (final column in widget.columns)
                  column.id: column.title ?? '${column.id}',
              }, (v) => _column = v),
              _choice<_Kind>('Condition', _kind, {
                for (final kind in _Kind.values) kind: kind.label,
              }, (v) => _kind = v),
              if (_kind.operands > 0)
                _field(
                  _kind.operands == 2 ? 'From' : 'Value (number, text or date)',
                  _first,
                ),
              if (_kind.operands == 2) _field('To', _second),
              _choice<String>('Fill', nameOf(_fill, fill: true), {
                for (final name in _palette.keys) name: name,
              }, (v) => _fill = _palette[v]),
              _choice<String>('Text colour', nameOf(_text), {
                for (final name in _palette.keys) name: name,
              }, (v) => _text = _palette[v]),
              _choice<IconData?>('Icon', _icon, {
                null: 'none',
                for (final MapEntry(:key, :value)
                    in _HighlightRulesPageState._icons.entries)
                  value: key,
              }, (v) => _icon = v),
              CheckboxListTile(
                dense: true,
                title: const Text('Bold'),
                value: _bold,
                onChanged: (v) => setState(() => _bold = v ?? false),
              ),
              CheckboxListTile(
                dense: true,
                title: const Text('Italic'),
                value: _italic,
                onChanged: (v) => setState(() => _italic = v ?? false),
              ),
              CheckboxListTile(
                dense: true,
                title: const Text('Data bar (numbers)'),
                value: _bar,
                onChanged: (v) => setState(() => _bar = v ?? false),
              ),
              CheckboxListTile(
                dense: true,
                title: const Text('Stop if true'),
                subtitle: const Text('Later rules skip a cell this one styles'),
                value: _stop,
                onChanged: (v) => setState(() => _stop = v ?? false),
              ),
              if (_error case final error?)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('rule-save'),
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
