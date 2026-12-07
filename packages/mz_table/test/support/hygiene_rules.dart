// The hygiene rules of one tree of the package: its lib files gain no frame
// workaround or Material import outside the Material library: a post-frame
// callback, a microtask, a delayed future or timer, an Expando, a scheduler
// phase check or a frame callback, a layout callback (invokeLayoutCallback
// or runLayoutCallback: only for adopting or building children, or
// measuring them, before they lay out, as a sliver list or a LayoutBuilder
// does), a mutable static or top-level variable (state shared outside the
// widget and render trees), or a Scrollable.ensureVisible (reveal with
// showOnScreen), a hand-written listener list (ObserverList), an import of
// package:material_ui/material_ui.dart outside lib/material.dart and
// lib/src/material/ (and never cupertino_ui or deprecated
// package:flutter/material.dart / package:flutter/cupertino.dart anywhere in
// lib/). What lib/ has already is listed by its test
// (test/lib_hygiene_test), each with the reason it stays; a new one needs
// a reason too, written next to it.
//
// Contract A7: screen state that outlives its event (a State, a mixin on
// one, a notifier or controller, a private class beside one) keeps
// pointers only ([MzScreenPointer]: row key or index and row kind, column
// id, how it began), plain screen values and Flutter objects that are no
// app data; every other field type is a value read from the app
// ([screenStateValues], by the field's type, not by its name or text).
// What a tree has is listed by its test with the reason it stays.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The patterns a frame workaround uses.
const _patterns = <String, String>{
  'addPostFrameCallback': r'\baddPostFrameCallback\b',
  'scheduleMicrotask': r'\bscheduleMicrotask\b',
  'Future.microtask': r'\bFuture\s*\.\s*microtask\b',
  'Future.delayed': r'\bFuture\s*(<[^>]*>)?\s*\.\s*delayed\b',
  'Timer': r'\bTimer\s*(\.\s*(run|periodic)\s*)?\(',
  'Expando': r'\bExpando\b',
  'schedulerPhase': r'\b[sS]chedulerPhase\b',
  'scheduleFrameCallback': r'\bscheduleFrameCallback\b',
  'endOfFrame': r'\bendOfFrame\b',
  'invokeLayoutCallback': r'\binvokeLayoutCallback\b',
  'runLayoutCallback': r'(?<!///.*)\brunLayoutCallback\(\)',
  // A static field, or a variable at the top of a file, that is neither
  // const nor final.
  'mutable static':
      r'^(\s+static\s+|(?=[A-Za-z_]))(late\s+)?(?!const\b|final\b|late\b|'
      r'static\b|typedef\b|class\b|return\b|import\b|export\b|part\b|library\b)'
      r'[A-Za-z_][\w<>?,. ]*?\s+[a-zA-Z_]\w*\s*(=(?![=>])|;)',
  // Revealing is RenderObject.showOnScreen (mzRevealCellOnFocus), the
  // minimum scroll, as EditableText and focus traversal do it; not
  // ensureVisible requests one per alignment policy.
  'ensureVisible': r'\bensureVisible\s*\(',
  // A notifier is a ChangeNotifier with an owner that disposes it, not a
  // hand-written listener list (which the leak tracker cannot see).
  'ObserverList': r'\b(Hashed)?ObserverList\b',
  'flutter material/cupertino import':
      r'''^\s*import\s+['"]package:flutter/(?:material|cupertino)\.dart['"]''',
  'cupertino import':
      r'''^\s*import\s+['"]package:cupertino_ui/cupertino_ui\.dart['"]''',
  'material import':
      r'''^\s*import\s+['"]package:material_ui/material_ui\.dart['"]''',
  // Hooks that synced copies of the rows into features: a delegate that
  // changes in place is a Listenable the table listens to, and the rows
  // stamp decides what changed (stage 7).
  'liveRowsChanged': r'\bliveRowsChanged\b',
  'rowsChanged': r'\browsChanged\s*\(',
  'feature listenable': r'\bListenable\?\s+get\s+listenable\b',
  // The controller holds the cursor, the range and the draft, nothing of
  // the table's view, focus or column fitting (stage 7).
  'controller view':
      r'\bcontroller\s*\.\s*(view|hasView|requestFocus|'
      r'autoFitColumns|sizeColumnsToFit|commitFilterInputs)\b',
  // A feature never finds another (contract rule 9): what it reads of the
  // table is in the frame the table makes for its build (MzTableFrame),
  // typed, and the screen-state holders are the table's, made from the
  // settings that are on (stage 7).
  'feature lookup':
      r'\.features\s*\.\s*(whereType|any|where|firstWhere)\b|'
      r'\bwhereType\s*<\s*Mz\w*Feature\b|\bhost\s*\.\s*features\b',
  'table part': r'\bpart\s*<|\bMzTablePart\b|\.part\s*\(',
  'feature takeover': r'for\s*\(\s*final\s+old\s+in\b',
  // A feature is made with its host (createFeature), never handed it later.
  'feature attach': r'\battach\s*\(\s*MzTableFeatureHost\b',
  // An edit is active while its cell shows, a pure read of the stored
  // cell and the table's rows and columns (MzCellCursorHost.activeShown):
  // nothing writes the cursor as the rows or columns go (stage 7).
  'dropGone': r'\bdropGone\b',
  // The controller holds only the cursor, the range and the draft: the
  // columns are the table's widget parameter and the layout is the
  // table's (or the app's MzSliverTable.columnLayout), contract rules 2,
  // 3 and 5 (stage 7).
  'controller layout': r'\bcontroller\s*\.\s*(layout|columns)\b',
  'controller internals': r'\bMzTableInternals\b|\binternals\s*\.',
  // The group panel and the column panel take the app's columns and
  // grouping; nothing keeps grouped columns beside them.
  'grouped columns': r'\bMzGroupedColumns\b',
  // Column styles are a pure read of the styles and the columns: nothing
  // sets the painted columns as the table builds or as columns move
  // (MzColumnStyleMemory); the rows repaint for new styles through their
  // scope (MzCellRowRole.columnStyles).
  'column style refresh':
      r'\bhighlighted\.value\s*=|\.bind\s*\(\s*_layout\.structure\b',
  // The row renderer reports its height as it lays out
  // (SizeChangedLayoutNotifier) and lets the mouse tracker find the cell
  // under a still mouse (per-cell annotations): no re-check scheduled.
  'hover re-check':
      r'\bscheduleHoverRecheck\b|_hoverRecheckScheduled|'
      '_heightReportScheduled',
};

/// [source] without comments, so that docs may name what code may not do.
String _code(String source) => source
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .split('\n')
    .map((line) {
      // A // outside a string starts a comment (lib/ has no // in a
      // string on a line that also uses a pattern).
      final at = line.indexOf('//');
      return at < 0 ? line : line.substring(0, at);
    })
    .join('\n');

/// What one allowed pattern of one file is: how many times it is there,
/// and the reason it stays.
typedef Allowed = (int, String);

/// The hygiene tests of the lib [files] (paths from the package root,
/// `lib/...`), with [allowed] patterns per file; [material] are the paths
/// (a file, or a folder ending in `/`) that may import Material;
/// [patterns] adds rules of the tree's own (by name, as [_patterns]).
void hygieneTests({
  required List<String> files,
  required Map<String, Map<String, Allowed>> allowed,
  required Set<String> material,
  Map<String, String> patterns = const {},
  Map<String, String> stored = const {},
}) {
  test('screen state holds pointers, not app values (A7), beyond the '
      'listed ones', () {
    final sources = {for (final p in files) p: File(p).readAsStringSync()};
    final holders = screenStateHolders(sources.values);
    final found = {
      for (final MapEntry(key: path, value: source) in sources.entries)
        for (final field in screenStateValues(source, holders: holders))
          '$path $field',
    };
    expect(found.difference(stored.keys.toSet()), isEmpty, reason: 'new');
    expect(stored.keys.toSet().difference(found), isEmpty, reason: 'gone');
    expect(stored.values.where((r) => r.trim().isEmpty), isEmpty);
  });

  test('lib/ has no frame workaround or stray Material import beyond the '
      'listed ones', () {
    final found = <String, Map<String, int>>{};
    for (final path in files) {
      final code = _code(File(path).readAsStringSync());
      for (final MapEntry(key: name, value: pattern) in {
        ..._patterns,
        ...patterns,
      }.entries) {
        if (name == 'material import' &&
            material.any(
              (m) => m.endsWith('/') ? path.startsWith(m) : path == m,
            )) {
          continue;
        }
        final count = RegExp(pattern, multiLine: true).allMatches(code).length;
        if (count > 0) (found[path] ??= {})[name] = count;
      }
    }
    final problems = <String>[
      for (final MapEntry(key: path, value: counts) in found.entries)
        for (final MapEntry(key: name, value: count) in counts.entries)
          if ((allowed[path]?[name]?.$1 ?? 0) != count)
            '$path: $count × $name, allowed ${allowed[path]?[name]?.$1 ?? 0}',
      for (final MapEntry(key: path, value: names) in allowed.entries)
        for (final name in names.keys)
          if (found[path]?[name] == null)
            '$path: no $name any more; take it off the list',
    ];
    expect(problems, isEmpty);
  });

  test('every allowed entry has a reason', () {
    for (final names in allowed.values) {
      for (final (count, reason) in names.values) {
        expect(count, greaterThan(0));
        expect(reason.trim(), isNotEmpty);
      }
    }
  });
}

/// What a field of a screen-state holder may be (A7), by the names its
/// type is made of: the pointer (`MzScreenPointer`, and the tip that holds
/// one), plain screen values (geometry, flags, counts, times), Flutter
/// objects that are no app data (focus, animation, scroll, menu and
/// text-input objects, keys, States, timers, listenables, gestures,
/// actions), the table's own screen values (the addresses the controller
/// holds, a cursor's position, a cell range, a cell, each found again
/// where it is read, and a drag's preview) and the table's own parts that
/// hold none of the app's (its gestures, focus order, auto scroller, text
/// cache, horizontal scroll). Any other name (a text, an app column or
/// callback or style or group, a widget, `Object`) may be a value read
/// from the app: listed with its reason, unless the class it names is a
/// holder the rule checks itself.
final _screenTypes = RegExp(
  '^(MzScreenPointer|MzOpenedBy|MzCellTip|MzCellPosition|MzCellRange|'
  'MzTableVicinity|MzColumnPreview|MzTableViewClient|MzRowGestureBuilder|'
  'MzRowSelectionInput|MzEdgeAutoScroller|MzTableTraversalPolicy|'
  r'MzSliverFocus|MzTextCache|MzTableHorizontal\w*|\w*State|TextScaler|'
  'SemanticsAction|ContextAction|LayerLink|'
  'bool|int|double|num|Duration|'
  'Offset|Size|Rect|Velocity|Matrix4|Axis|AxisDirection|TextDirection|'
  'BoxConstraints|FocusNode|FocusScopeNode|FocusAttachment|GlobalKey|Key|'
  'AnimationController|Animation|CurvedAnimation|Ticker|Timer|'
  'ScrollController|ScrollPosition|ViewportOffset|ScrollHoldController|'
  'ScrollDragController|Drag|ScrollContext|ScrollBehavior|ScrollPhysics|'
  'MenuController|OverlayPortalController|TextEditingController|'
  'TextEditingValue|TextInputClient|TextInputConnection|Listenable|'
  'ValueListenable|'
  r'ValueNotifier|ChangeNotifier|\w*GestureRecognizer|Action|Intent|Type|'
  r'List|Set|Map|Iterable|void|Null|Never)$',
);

/// The holders of [code] (their names, and where their bodies start):
/// the long-lived mutable objects screen state lives in, a State
/// (`extends ...State`, a `RawTooltipState` too) or a mixin on one (or on
/// another holder of [known]), a notifier or a controller that is no
/// widget, and, beside one, a private class of its own (no `extends`,
/// `with` or `implements`: a holder a State keeps).
List<(String, int)> _holders(String code, [Set<String> known = const {}]) {
  final (states, plains) = (<(String, int)>[], <(String, int)>[]);
  for (final m in RegExp(
    r'(?:(?:abstract|base|final|sealed)\s+)*(class|mixin)\s+(\w+)([^{;]*)\{',
  ).allMatches(code)) {
    final (name, head) = (m[2]!, m[3]!);
    final widget = RegExp(r'extends\s+\w*(Widget|Element)\b').hasMatch(head);
    final state =
        RegExp(r'extends\s+\w*State\b|\bState<|Notifier\b|Controller\b')
            .hasMatch(head) ||
        RegExp(r'(Notifier|Controller)$').hasMatch(name) ||
        (m[1] == 'mixin' &&
            RegExp(r'\w+').allMatches(head).any((w) => known.contains(w[0])));
    final plain =
        name.startsWith('_') &&
        !RegExp(r'\b(extends|with|implements|on)\b').hasMatch(head);
    if (state && !widget) states.add((name, m.end));
    if (plain) plains.add((name, m.end));
  }
  return [...states, if (states.isNotEmpty) ...plains];
}

/// The names a holder's field may name besides [_screenTypes], in
/// [sources] (each a library's source): the holders themselves (the
/// rule checks their fields), the enums (plain screen values), and the
/// classes that extend or mix in one of those or of [_screenTypes] (a
/// `FocusNode` or a gesture recognizer of the package's own).
Set<String> screenStateHolders(Iterable<String> sources) {
  final codes = [for (final s in sources) _code(s)];
  final known = <String>{
    for (final code in codes)
      for (final m in RegExp(r'\benum\s+(\w+)').allMatches(code)) m[1]!,
  };
  final supers = <String, List<String>>{
    for (final code in codes)
      for (final m in RegExp(
        r'class\s+(\w+)(?:<[^{]*?>)?\s+(?:extends|with)\s+([^{]*)\{',
      ).allMatches(code))
        m[1]!: [for (final w in RegExp(r'\b[A-Z]\w*').allMatches(m[2]!)) w[0]!],
  };
  for (var size = -1; size != known.length;) {
    size = known.length;
    for (final code in codes) {
      known.addAll([for (final (name, _) in _holders(code, known)) name]);
    }
    for (final MapEntry(key: name, value: names) in supers.entries) {
      if (names.any((n) => _screenTypes.hasMatch(n) || known.contains(n))) {
        known.add(name);
      }
    }
  }
  return known;
}

/// The fields of the screen-state holders of [source] (`Class.field`)
/// that may keep a value read from the app (A7): every field whose type
/// names anything but the pointer, plain screen values, Flutter objects
/// that are no app data ([_screenTypes]) or a name of [holders]
/// ([screenStateHolders] of the whole tree). A field without a type is
/// judged by what makes its value. Structural: the shape of a new breach
/// (an `Object?` set in `setState`, a holder class, an index, an app
/// column or callback) is a field type like any other.
List<String> screenStateValues(
  String source, {
  Set<String> holders = const {},
}) {
  final code = _code(source);
  return [
    for (final (name, start) in _holders(code, holders))
      for (final (field, type) in _fieldsOf(code, start))
        if (type.any((t) => !_screenTypes.hasMatch(t) && !holders.contains(t)))
          '$name.$field',
  ];
}

/// The fields (name, type names) of the class body of [code] that starts
/// at [start].
Iterable<(String, List<String>)> _fieldsOf(String code, int start) sync* {
  // The class body's statements: braces in parentheses or brackets (a
  // named parameter list) or in a field's value (a closure, a collection)
  // are no body.
  var (depth, nested, statement) = (1, 0, StringBuffer());
  for (var i = start; depth > 0 && i < code.length; i++) {
    final c = code[i];
    final inValue = nested > 0 || (depth == 1 && _inValue(statement));
    if ('(['.contains(c) || (c == '{' && inValue)) {
      nested++;
    } else if (')]'.contains(c) || (c == '}' && nested > 0)) {
      nested--;
    } else if (nested == 0 && (c == '{' || c == '}')) {
      depth += c == '{' ? 1 : -1;
      if (depth == 1) statement = StringBuffer();
      continue;
    } else if (depth == 1 && nested == 0 && c == ';') {
      if (_fieldType(statement.toString()) case final field?) yield field;
      statement = StringBuffer();
      continue;
    }
    if (depth == 1) statement.write(c);
  }
}

/// Whether [statement] is in a field's value: it has an `=` (not `==`,
/// `=>`, `<=`, `>=` or `!=`) outside parentheses, or ends with `=>`.
bool _inValue(StringBuffer statement) {
  var flat = '$statement';
  for (var last = ''; last != flat;) {
    last = flat;
    flat = flat.replaceAll(RegExp(r'\([^()]*\)'), '');
  }
  return RegExp(r'(?<![=!<>])=(?![=>])|=>\s*$').hasMatch(flat);
}

/// The name and type names of the field [statement] declares, or null
/// for a statement that is no field (a method, a getter, a constant, a
/// constructor). An untyped field's type is what makes its value.
(String, List<String>)? _fieldType(String statement) {
  // The declaration: up to its value's `=` (not one in parentheses or a
  // generic, nor `==`, `=>`, `<=`, `>=`, `!=`).
  var (nested, at, arrow) = (0, -1, false);
  for (var i = 0; i < statement.length && at < 0; i++) {
    final c = statement[i];
    if ('([<{'.contains(c)) nested++;
    if (')]>}'.contains(c) && !(c == '>' && i > 0 && statement[i - 1] == '=')) {
      nested--;
    }
    if (nested != 0 || c != '=') continue;
    final next = i + 1 < statement.length ? statement[i + 1] : '';
    final last = i > 0 ? statement[i - 1] : '';
    if (next == '>') arrow = true;
    if (next != '=' && next != '>' && !'=<>!'.contains(last)) at = i;
  }
  final declared = (at < 0 ? statement : statement.substring(0, at)).trim();
  final value = at < 0 ? '' : statement.substring(at + 1).trim();
  if (arrow ||
      declared.isEmpty ||
      declared.endsWith(')') ||
      declared.contains(':') ||
      RegExp(r'\b(get|set|static|const|typedef|return|operator|factory)\b')
          .hasMatch(declared)) {
    return null;
  }
  final words = declared
      .replaceAll(RegExp(r'@\w+'), '')
      .replaceAll(RegExp(r'\b(late|final|var|covariant|external)\b'), '')
      .trim();
  final name = RegExp(r'(\w+)$').firstMatch(words)?[1];
  if (name == null) return null;
  final type = words.substring(0, words.length - name.length).trim();
  final names = type.isEmpty
      ? [?RegExp(r'^(?:const\s+|new\s+)?([A-Z]\w*)').firstMatch(value)?[1]]
      : [
          for (final m in RegExp(r'\w+').allMatches(type))
            // A record's field names are no types.
            if (!RegExp('^[a-z]').hasMatch(m[0]!) ||
                RegExp(r'^(int|bool|double|num|dynamic|void)$').hasMatch(m[0]!))
              m[0]!,
        ];
  return (name, names.isEmpty ? ['dynamic'] : names);
}
