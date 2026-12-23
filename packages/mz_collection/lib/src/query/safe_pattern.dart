// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Regular expressions that cannot freeze the isolate.
library;

import 'dart:collection';
import 'dart:math' as math;

/// Finds what the equal [RegExp] finds, without its worst cases.
///
/// [RegExp] tries one way through a pattern after another, so an ordinary
/// looking pattern such as `^(a|aa)+$` can take minutes on a short text, and
/// nothing can stop it. This follows all ways at once instead: [hasMatch]
/// reads every character once, and once more for each part that looks around.
/// [allMatches] also reads on behind a match for as long as a longer one could
/// follow, up to the end of the text for each match.
///
/// The parts of the pattern that match a single character are still tested by
/// [RegExp], so classes, escapes and letter case mean exactly the same.
///
/// [RegExp] still matches a text that it cannot take long for: one where it
/// has few ways to try. It also matches the patterns this cannot: those that
/// refer back to a group, and those that unfold to more than [maxSize] steps.
final class SafePattern {
  SafePattern._(
    this._plain,
    this._main,
    this._starts,
    this._looks, {
    required this.plainLength,
    required this.matchesEmpty,
  });

  /// Compiles [source].
  ///
  /// Throws a [FormatException] when [source] is not a valid pattern, or when
  /// only [RegExp] can match it and would try too many ways: `(a+)+\1`.
  ///
  /// Pass [plainLength] to choose which texts are left to [RegExp].
  factory SafePattern.compile(
    String source, {
    bool caseSensitive = true,
    int? plainLength,
  }) {
    final plain = RegExp(source, caseSensitive: caseSensitive);
    final parser = _Parser(source, caseSensitive: caseSensitive);
    final root = parser.choice();
    final size = parser.looks.fold(
      root.size,
      (sum, look) => sum + look.body.size,
    );
    final linear = !parser.needsPlain && size <= maxSize;
    bool fits(int length, double steps) {
      final effort = _Effort(length, steps);
      root.follow({0: 1}, effort, backward: false);
      return !effort.isTooMuch;
    }

    // Such a pattern is tried from one place, the others from every one.
    final isAnchored = switch (root) {
      _Sequence(parts: [_Leaf(op: _Edge(kind: .entry)), ...]) => true,
      _ => false,
    };
    if (!linear &&
        !(parser.needsPlain
            ? root.minLength <= _longestStart &&
                  _mostPlainSteps.entries.every(
                    (entry) => fits(
                      root.minLength.toInt() + entry.key,
                      entry.value / (isAnchored ? 1 : entry.key),
                    ),
                  )
            : fits(maxSize, 100000))) {
      throw FormatException('Pattern can take too long to match', source);
    }
    _Machine machine(_Node root, {required bool backward}) {
      final program = <_Op>[];
      root.emit(program, backward: backward);
      program.add(const _Match());
      return _Machine(program);
    }

    return SafePattern._(
      plain,
      linear ? machine(root, backward: false) : null,
      linear ? machine(root, backward: true) : null,
      [
        if (linear)
          for (final (:body, :behind) in parser.looks)
            (machine: machine(body, backward: !behind), behind: behind),
      ],
      plainLength:
          plainLength ??
          (!linear
              ? _anyLength
              : parser.hasFlags
              ? -1
              : _longest(
                  (length) => fits(
                    length,
                    math.min(
                      size * _stepCost * (isAnchored ? length + 1 : 1),
                      _mostSteps,
                    ),
                  ),
                )),
      matchesEmpty: root.minLength == 0,
    );
  }

  // The greatest text length that [fits], as every shorter one does.
  static int _longest(bool Function(int length) fits) {
    var low = -1;
    var high = _anyLength;
    if (fits(high)) return high;
    high = _mostSteps.toInt(); // A text as long takes more steps than that.
    while (high - low > 1) {
      final middle = (low + high) ~/ 2;
      fits(middle) ? low = middle : high = middle;
    }
    return low;
  }

  static const int _anyLength = 0x7fffffff;

  // The steps that a pattern which only RegExp can match may take, by how many
  // characters a text has more than its shortest match, which may have
  // [_longestStart]. Short texts come by the thousand.
  static const _mostPlainSteps = {30: 10000000.0, 400: 2000000000.0};
  static const int _longestStart = 1000;

  // How many steps of RegExp take the time of one step of a pattern that is
  // followed in all ways at once.
  static const int _stepCost = 4;

  // The most steps that are counted to choose who matches a text.
  static const double _mostSteps = 20000;

  /// The most steps a pattern may unfold to for a single pass.
  static const int maxSize = 10000;

  /// The longest text that is left to [RegExp], if this can match it as well:
  /// from one place in it [RegExp] takes no longer than following all ways at
  /// once can. -1 for none.
  final int plainLength;

  /// Whether a match can be empty, in the right place.
  final bool matchesEmpty;

  final RegExp _plain;

  // Null when only [_plain] can match.
  final _Machine? _main;

  // [_main] for a text read backward, which meets each place where a match
  // starts.
  final _Machine? _starts;

  // The parts that look around, those inside others first. One that looks
  // ahead reads the text backward, and so meets each place where it holds.
  final List<({_Machine machine, bool behind})> _looks;
  final _sights = _Sights();

  /// Whether this matches anywhere in [text], an empty match included.
  bool hasMatch(String text) {
    final main = _mainFor(text);
    if (main == null) return _plain.hasMatch(text);
    final sights = _sightsIn(text);
    var state = main.enter(_Before.start, _Search.first);
    for (var at = 0; ; at++) {
      final unit = at < text.length ? text.codeUnitAt(at) : _end;
      final step = main.step(state, unit, sights?[at]);
      if (step.matched) return true;
      if (at == text.length) return false;
      state = step.next!;
    }
  }

  /// The matches in [text] from left to right, as [RegExp.allMatches] finds
  /// them.
  Iterable<({int start, int end})> allMatches(String text) sync* {
    final main = _mainFor(text);
    if (main == null) {
      for (final match in _plain.allMatches(text)) {
        yield (start: match.start, end: match.end);
      }
      return;
    }
    final sights = _sightsIn(text);
    final starts = List.filled(text.length + 1, false);
    _pass(
      _starts!,
      text,
      sights,
      backward: true,
      (at, {required matched}) => starts[at] = matched,
    );
    for (var at = 0; at <= text.length; at++) {
      if (!starts[at]) continue;
      final end = _endOfMatchAt(main, text, at, sights);
      yield (start: at, end: end);
      if (end > at) at = end - 1;
    }
  }

  _Machine? _mainFor(String text) => text.length > plainLength ? _main : null;

  // The end of the match that starts at [start].
  static int _endOfMatchAt(
    _Machine main,
    String text,
    int start,
    List<_Sight>? sights,
  ) {
    var end = -1;
    _State? state = main.enter(_beforeIn(text, start), _Search.here);
    for (var at = start; state != null; at++) {
      final unit = at < text.length ? text.codeUnitAt(at) : _end;
      final step = main.step(state, unit, sights?[at]);
      if (step.matched) end = at;
      state = step.next;
    }
    return end;
  }

  static _Before _beforeIn(String text, int at) =>
      at == 0 ? _Before.start : _Before.of(text.codeUnitAt(at - 1));

  // What the parts that look around see from each place in [text], or null
  // when there are none.
  List<_Sight>? _sightsIn(String text) {
    if (_looks.isEmpty) return null;
    if (_sights.count > maxSize) {
      _sights.clear();
      _main!.clear();
      _starts!.clear();
      for (final look in _looks) {
        look.machine.clear();
      }
    }
    final sights = List.filled(text.length + 1, _sights.none);
    for (final (:machine, :behind) in _looks) {
      _pass(
        machine,
        text,
        sights,
        backward: !behind,
        (at, {required matched}) =>
            sights[at] = _sights.next(sights[at], holds: matched),
      );
    }
    return sights;
  }

  // Reads all of [text] with [machine] and tells [visit] for every place
  // whether a match ends there, or starts there with [backward].
  static void _pass(
    _Machine machine,
    String text,
    List<_Sight>? sights,
    void Function(int at, {required bool matched}) visit, {
    required bool backward,
  }) {
    final length = text.length;
    var state = machine.enter(_Before.start, _Search.every);
    for (var read = 0; ; read++) {
      final at = backward ? length - read : read;
      final unit = read == length
          ? _end
          : text.codeUnitAt(backward ? at - 1 : at);
      final step = machine.step(state, unit, sights?[at]);
      visit(at, matched: step.matched);
      if (read == length) return;
      state = step.next!;
    }
  }
}

// The unit read at the end of a text.
const int _end = -1;

bool _isWord(int unit) =>
    (unit >= 0x30 && unit <= 0x39) ||
    (unit >= 0x41 && unit <= 0x5a) ||
    (unit >= 0x61 && unit <= 0x7a) ||
    unit == 0x5f;

bool _isLineEnd(int unit) =>
    unit == 0x0a || unit == 0x0d || unit == 0x2028 || unit == 0x2029;

// Which matches a pass over a text is after.
enum _Search {
  // The one from where it starts.
  here,
  // Any, up to the first place where one ends.
  first,
  // Any, at every place where one ends.
  every,
}

// Which of the parts that look around hold at one place in a text.
final class _Sight {
  _Sight(this.id, this.holds);

  final int id;
  final List<bool> holds;
  _Sight? _nextHolds;
  _Sight? _nextFails;
}

// Every distinct sight met so far, one object each.
final class _Sights {
  _Sight none = _Sight(0, const []);

  // How many there are since the last [clear].
  int count = 1;

  // Never given twice: a match that goes on after a [clear] still has sights
  // from before it.
  int _nextId = 1;

  // [sight] with one more part, which [holds] or not.
  _Sight next(_Sight sight, {required bool holds}) => holds
      ? sight._nextHolds ??= _add([...sight.holds, true])
      : sight._nextFails ??= _add([...sight.holds, false]);

  _Sight _add(List<bool> holds) {
    count++;
    return _Sight(_nextId++, holds);
  }

  void clear() {
    count = 0;
    none = _add(const []);
  }
}

// Follows all ways through a program at once, and remembers where each
// character led.
final class _Machine {
  _Machine(this._program);

  final List<_Op> _program;
  final _states = HashMap<String, _State>();

  void clear() => _states.clear();

  _State enter(_Before before, _Search search) =>
      _state(const [0], before, search);

  _State _state(List<int> ways, _Before before, _Search search) =>
      _states.putIfAbsent(
        '${before.index}${search.index}${ways.join(',')}',
        () => _State(ways, before, search),
      );

  _Step step(_State state, int unit, _Sight? sight) =>
      state.steps[unit + 1 + 0x10001 * (sight?.id ?? 0)] ??= _compute(
        state,
        unit,
        sight,
      );

  // Follows every way of [state] over [unit], the preferred ways first.
  _Step _compute(_State state, int unit, _Sight? sight) {
    // Texts choose the states; a long search must not collect them forever.
    if (_states.length > SafePattern.maxSize) _states.clear();
    final next = <int>{};
    final matched = _follow(state, unit, sight, next);
    if (unit == _end) return _Step(null, matched: matched);
    if (state.search != _Search.here) next.add(0);
    return _Step(
      next.isEmpty ? null : _state([...next], _Before.of(unit), state.search),
      matched: matched,
    );
  }

  // Adds the places after [unit] to [next]; returns whether a match ends
  // before [unit]. Ways less preferred than that match are dropped, unless
  // every match counts.
  bool _follow(_State state, int unit, _Sight? sight, Set<int> next) {
    var matched = false;
    final seen = <(int, int)>{};
    for (final way in state.ways) {
      // Each entry is a place and how many of the innermost repeats around it
      // began right here, without a character since.
      final open = [(way, 0)];
      while (open.isNotEmpty) {
        final place = open.removeLast();
        if (!seen.add(place)) continue;
        final (at, begun) = place;
        switch (_program[at]) {
          case _Match():
            if (state.search != _Search.every) return true;
            matched = true;
          case _Unit(:final test):
            if (unit != _end &&
                !next.contains(at + 1) &&
                test.hasMatch(String.fromCharCode(unit))) {
              next.add(at + 1);
            }
          case _Split(:final first, :final second):
            open
              ..add((second, begun))
              ..add((first, begun));
          case _Jump(:final to):
            open.add((to, begun));
          case _Begin():
            open.add((at + 1, begun + 1));
          case _Finish():
            // An optional round that matched nothing does not count.
            if (begun == 0) open.add((at + 1, 0));
          case _Edge(:final kind):
            if (_holds(kind, state.before, unit)) open.add((at + 1, begun));
          case _Look(:final index, :final negated):
            if (sight!.holds[index] != negated) open.add((at + 1, begun));
        }
      }
    }
    return matched;
  }

  static bool _holds(_EdgeKind kind, _Before before, int unit) {
    final atWordEdge = (before == _Before.word) != _isWord(unit);
    return switch (kind) {
      _EdgeKind.entry => before == _Before.start,
      _EdgeKind.exit => unit == _end,
      _EdgeKind.lineEntry => before == _Before.start || before == _Before.line,
      _EdgeKind.lineExit => unit == _end || _isLineEnd(unit),
      _EdgeKind.word => atWordEdge,
      _EdgeKind.noWord => !atWordEdge,
    };
  }
}

// What stands before a place in the text.
enum _Before {
  start,
  line,
  word,
  other;

  static _Before of(int unit) => _isWord(unit)
      ? word
      : _isLineEnd(unit)
      ? line
      : other;
}

// The places a search can be at, the preferred first.
final class _State {
  _State(this.ways, this.before, this.search);

  final List<int> ways;
  final _Before before;
  final _Search search;

  // By the character read and the sight it was read with.
  final steps = HashMap<int, _Step>();
}

final class _Step {
  const _Step(this.next, {required this.matched});

  final _State? next;
  final bool matched;
}

sealed class _Op {
  const _Op();
}

final class _Match extends _Op {
  const _Match();
}

// One character.
final class _Unit extends _Op {
  _Unit(this.source, {required this.caseSensitive, this.flags = ''});

  final String source;

  // The beginnings of the groups around it that change the flags.
  final String flags;
  final bool caseSensitive;

  late final RegExp test = _inFlags('^$source\$');

  RegExp _inFlags(String source) => RegExp(
    '$flags$source${')' * '('.allMatches(flags).length}',
    caseSensitive: caseSensitive,
  );

  // The characters that it matches. From 256 on, all spaces count as one and
  // all others as another.
  Set<int> get units {
    // Kept, as every character typed into a search compiles its pattern again.
    if (_unitsOf.length > 1000) _unitsOf.clear();
    return _unitsOf[(flags, source, caseSensitive)] ??= _findUnits();
  }

  static final _unitsOf = <(String, String, bool), Set<int>>{};

  Set<int> _findUnits() => {
    for (var unit = 0; unit < 256; unit++)
      if (test.hasMatch(String.fromCharCode(unit))) unit,
    if (_canExceed256.hasMatch(source)) ...{
      if (_inFlags(source).hasMatch(_spaces)) 256,
      if (source != r'\s' && _inFlags(source).hasMatch(_others)) 257,
    },
  };

  // What a part needs to match any character from 256 on, in either case.
  static final _canExceed256 = RegExp(r'[^\x00-\x7f]|\\[usSWDx0-9]|[.^]');

  static final String _spaces = _from256.replaceAll(RegExp(r'\S'), '');
  static final String _others = _from256.replaceAll(RegExp(r'\s'), '');
  static final _from256 = String.fromCharCodes([
    for (var unit = 256; unit <= 0xffff; unit++) unit,
  ]);
}

// Which end of what is read, or of a word, a place must be at.
enum _EdgeKind { entry, exit, lineEntry, lineExit, word, noWord }

final class _Edge extends _Op {
  const _Edge(this.kind);

  final _EdgeKind kind;
}

// Asks the part number [index] that looks around.
final class _Look extends _Op {
  const _Look(this.index, {required this.negated});

  final int index;
  final bool negated;
}

final class _Split extends _Op {
  const _Split(this.first, this.second);

  final int first;
  final int second;
}

final class _Jump extends _Op {
  const _Jump(this.to);

  final int to;
}

// The begin and the end of one optional round of a repeat.
final class _Begin extends _Op {
  const _Begin();
}

final class _Finish extends _Op {
  const _Finish();
}

// How many ways there are to have read each number of characters.
typedef _Ways = Map<int, double>;

// The steps [RegExp] takes from one place in a text of [length] characters,
// counted until they are more than [most].
final class _Effort {
  _Effort(this.length, this.most);

  final int length;
  final double most;
  double _steps = 0;

  // What the count itself has cost: it runs while someone types a pattern.
  int _counted = 0;

  bool get isTooMuch => _steps > most || _counted > 500000;

  void add(_Ways ways) {
    _counted += ways.length;
    for (final count in ways.values) {
      _steps += count;
    }
  }
}

Set<int>? _union(Set<int>? one, Set<int>? other) =>
    one == null || other == null ? null : {...one, ...other};

sealed class _Node {
  const _Node();

  // The ways through this, from the ways that come [to] it. The steps they
  // take are added to [effort]: about the most that [RegExp] takes for a text
  // that fits as far as it can.
  // With [backward] the text is read from its end, as a look behind does.
  _Ways follow(_Ways to, _Effort effort, {required bool backward});

  // The fewest characters a match has.
  double get minLength;

  // The characters a match can begin with if it has any; null if not known.
  Set<int>? get firstUnits => null;

  // The characters that any longer match from the same place goes on with, if
  // these are known: those of `\\w` for `\\w+`.
  Set<int>? get runUnits => null;

  // How many steps this unfolds to.
  double get size;

  // Adds the steps to [out], for a text read from its end with [backward].
  void emit(List<_Op> out, {required bool backward});
}

final class _Leaf extends _Node {
  const _Leaf(this.op);

  final _Op op;

  @override
  Set<int>? get firstUnits => switch (op) {
    _Unit(:final units) => units,
    _ => const {},
  };

  @override
  Set<int>? get runUnits => const {};

  @override
  _Ways follow(_Ways to, _Effort effort, {required bool backward}) {
    effort.add(to);
    return op is _Unit
        ? {
            for (final MapEntry(key: read, value: count) in to.entries)
              if (read < effort.length) read + 1: count,
          }
        : to;
  }

  @override
  double get minLength => op is _Unit ? 1 : 0;

  @override
  double get size => 1;

  @override
  void emit(List<_Op> out, {required bool backward}) => out.add(
    switch (op) {
      _Edge(kind: _EdgeKind.entry) when backward => const _Edge(_EdgeKind.exit),
      _Edge(kind: _EdgeKind.exit) when backward => const _Edge(_EdgeKind.entry),
      _Edge(kind: _EdgeKind.lineEntry) when backward => const _Edge(
        _EdgeKind.lineExit,
      ),
      _Edge(kind: _EdgeKind.lineExit) when backward => const _Edge(
        _EdgeKind.lineEntry,
      ),
      final op => op,
    },
  );
}

// A part that looks around for [body].
final class _LookNode extends _Leaf {
  const _LookNode(super.op, this.body, {required this.behind});

  final _Node body;
  final bool behind;

  @override
  _Ways follow(_Ways to, _Effort effort, {required bool backward}) {
    // It has the text on its side of the place to itself, however much was
    // read on the way there.
    final ways = to.values.fold<double>(0, (sum, count) => sum + count);
    body.follow({0: ways}, effort, backward: behind);
    return to;
  }
}

// The text of a group again; [isSure] when that group has read something.
final class _Reference extends _Node {
  const _Reference({required this.isSure});

  final bool isSure;

  // The shorter that text, the more ways there are to go on from it.
  @override
  _Ways follow(_Ways to, _Effort effort, {required bool backward}) {
    effort.add(to);
    final ways = isSure ? <int, double>{} : {...to};
    for (final MapEntry(key: read, value: count) in to.entries) {
      if (read < effort.length) ways[read + 1] = (ways[read + 1] ?? 0) + count;
    }
    return ways;
  }

  @override
  double get minLength => isSure ? 1 : 0;

  @override
  double get size => 1;

  // Only [RegExp] can match it.
  @override
  void emit(List<_Op> out, {required bool backward}) {}
}

final class _Sequence extends _Node {
  _Sequence(this.parts);

  final List<_Node> parts;

  @override
  _Ways follow(_Ways to, _Effort effort, {required bool backward}) {
    var ways = to;
    for (final (i, part) in (backward ? parts.reversed : parts).indexed) {
      if (ways.isEmpty || effort.isTooMuch) return ways;
      final through = part.follow(ways, effort, backward: backward);
      ways = !backward && _endsOnce[i]
          ? {
              for (final MapEntry(key: read, value: count) in ways.entries)
                if (read + part.minLength <= effort.length)
                  read + part.minLength.toInt(): count,
            }
          : through;
    }
    return ways;
  }

  // Whether the rest can go on from only one of the places where a part can
  // end, as in `\w+-`. The soonest leaves the rest the most to try.
  late final List<bool> _endsOnce = [
    for (final (i, part) in parts.indexed)
      switch ((part.runUnits, _firstUnits(parts.skip(i + 1)))) {
        (final run?, final next?) =>
          run.isNotEmpty && run.intersection(next).isEmpty,
        _ => false,
      },
  ];

  // The characters that a match of [parts] begins with; null if not known, or
  // if it can be empty.
  static Set<int>? _firstUnits(Iterable<_Node> parts) {
    final units = <int>{};
    for (final part in parts) {
      final first = part.firstUnits;
      if (first == null) return null;
      units.addAll(first);
      if (part.minLength > 0) return units;
    }
    return null;
  }

  @override
  double get minLength => parts.fold(0, (sum, part) => sum + part.minLength);

  @override
  Set<int>? get firstUnits => minLength > 0
      ? _firstUnits(parts)
      : parts.fold({}, (units, part) => _union(units, part.firstUnits));

  @override
  Set<int>? get runUnits =>
      parts.isEmpty || parts.take(parts.length - 1).every((e) => e is _Leaf)
      ? parts.lastOrNull?.runUnits
      : null;

  @override
  double get size => parts.fold(0, (sum, part) => sum + part.size);

  @override
  void emit(List<_Op> out, {required bool backward}) {
    for (final part in backward ? parts.reversed : parts) {
      part.emit(out, backward: backward);
    }
  }
}

final class _Choice extends _Node {
  _Choice(this.first, this.second);

  final _Node first;
  final _Node second;

  @override
  Set<int>? get firstUnits => _union(first.firstUnits, second.firstUnits);

  // Whether the next character tells which of the two can match.
  late final bool _isDecided =
      first.minLength > 0 &&
      second.minLength > 0 &&
      switch ((first.firstUnits, second.firstUnits)) {
        (final one?, final other?) => one.intersection(other).isEmpty,
        _ => false,
      };

  @override
  _Ways follow(_Ways to, _Effort effort, {required bool backward}) {
    effort.add(to);
    final ways = {...first.follow(to, effort, backward: backward)};
    for (final MapEntry(key: read, value: count)
        in second.follow(to, effort, backward: backward).entries) {
      ways.update(
        read,
        (other) =>
            _isDecided && !backward ? math.max(other, count) : other + count,
        ifAbsent: () => count,
      );
    }
    return ways;
  }

  @override
  double get minLength => math.min(first.minLength, second.minLength);

  @override
  double get size => 2 + first.size + second.size;

  @override
  void emit(List<_Op> out, {required bool backward}) {
    final split = out.length;
    out.add(const _Match());
    first.emit(out, backward: backward);
    final jump = out.length;
    out.add(const _Match());
    out[split] = _Split(split + 1, out.length);
    second.emit(out, backward: backward);
    out[jump] = _Jump(out.length);
  }
}

final class _Repeat extends _Node {
  _Repeat(this.body, this.min, this.max, {required this.greedy});

  final _Node body;
  final int min;
  final int? max;
  final bool greedy;

  // The ways through [body] that read nothing. RegExp gives up a round after
  // [min] that does.
  late final double _emptyWays =
      body.follow({0: 1}, _Effort(0, 100000), backward: false)[0] ?? 0;

  @override
  _Ways follow(_Ways to, _Effort effort, {required bool backward}) {
    final ways = <int, double>{};
    var round = to;
    for (var i = 0; round.isNotEmpty; i++) {
      effort.add(round);
      if (i >= min) {
        for (final MapEntry(key: read, value: count) in round.entries) {
          ways[read] = (ways[read] ?? 0) + count;
        }
      }
      if (i == max || effort.isTooMuch) break;
      final next = body.follow(round, effort, backward: backward);
      round = i < min || _emptyWays == 0
          ? next
          : {
              for (final MapEntry(key: read, value: count) in next.entries)
                if (count - _emptyWays * (round[read] ?? 0) case final rest
                    when rest > 0)
                  read: rest,
            };
    }
    return ways;
  }

  @override
  double get minLength => min == 0 ? 0 : min * body.minLength;

  @override
  Set<int>? get firstUnits => body.firstUnits;

  @override
  Set<int>? get runUnits => switch (body) {
    _Leaf(op: _Unit(:final units)) => units,
    _ => null,
  };

  @override
  double get size {
    final inOne = body.size;
    final rounds = max == null ? 1 : max! - min;
    return min * inOne + rounds * (inOne + 3) + (max == null ? 1 : 0);
  }

  @override
  void emit(List<_Op> out, {required bool backward}) {
    for (var i = 0; i < min; i++) {
      final before = out.length;
      body.emit(out, backward: backward);
      if (out.length == before) break;
    }
    final splits = <int>[];
    final rounds = max == null ? 1 : max! - min;
    for (var i = 0; i < rounds; i++) {
      splits.add(out.length);
      out
        ..add(const _Match())
        ..add(const _Begin());
      body.emit(out, backward: backward);
      out.add(const _Finish());
    }
    if (max == null) out.add(_Jump(splits.single));
    for (final split in splits) {
      out[split] = greedy
          ? _Split(split + 1, out.length)
          : _Split(out.length, split + 1);
    }
  }
}

// Splits a pattern that [RegExp] accepts into its parts.
final class _Parser {
  _Parser(this.source, {required this.caseSensitive});

  final String source;
  final bool caseSensitive;
  int _at = 0;

  // The parts that look around, those inside others first.
  final looks = <({_Node body, bool behind})>[];

  // Whether a part needs [RegExp]: one that must match the text of a group
  // again.
  bool needsPlain = false;

  /// Whether a group changes the flags. [RegExp] misses matches of some.
  bool hasFlags = false;

  String _flags = '';
  bool _isMultiline = false;
  int _groups = 0;
  final _names = <String, int>{};

  // The groups that have read something, whichever way led here.
  var _sure = const <int>{};
  bool _isBehind = false;

  static final _plainGroup = RegExp(r'\(\?:');
  static final _group = RegExp(r'\((?!\?)|\(\?<([^=!>][^>]*)>');
  static final _look = RegExp(r'\(\?(<?)([=!])');
  static final _modified = RegExp(r'\(\?[a-z-]+:');
  static final _controlLetter = RegExp(r'\\(?=c(?![A-Za-z]))');
  static final _reference = RegExp(r'\\(?:k(?:<([^>]*)>)?|([1-9]\d*))');
  static final _edge = RegExp(r'[\^$]|\\[bB]');
  static final _unit = RegExp(
    r'\[(?:\\[^]|[^\]\\])*\]'
    r'|\\(?:c[A-Za-z]|x[0-9A-Fa-f]{2}|u[0-9A-Fa-f]{4}|0[0-7]{0,2}|[^k1-9])'
    r'|[^\\(]',
  );
  static final _quantifier = RegExp(
    r'(?:([*+?])|\{(\d+)(?:(,)(\d*))?\})(\??)',
  );

  Match? _take(RegExp pattern) {
    final match = pattern.matchAsPrefix(source, _at);
    if (match != null) _at = match.end;
    return match;
  }

  bool _sees(String char) => source.startsWith(char, _at);

  _Node choice() {
    final before = _sure;
    final first = _sequence();
    if (!_sees('|')) return first;
    _at++;
    final afterFirst = _sure;
    _sure = before;
    final second = choice();
    _sure = _sure.intersection(afterFirst);
    return _Choice(first, second);
  }

  _Node _sequence() {
    final parts = <_Node>[];
    while (_at < source.length && !_sees('|') && !_sees(')')) {
      final before = _sure;
      final part = _repeated(_part());
      if (part case _Repeat(min: 0)) _sure = before;
      parts.add(part);
    }
    return _Sequence(parts);
  }

  _Node _part() {
    if (_take(_plainGroup) != null) return _inner();
    if (_take(_modified) case final modified?) {
      hasFlags = true;
      final (around, wasMultiline) = (_flags, _isMultiline);
      _flags += modified[0]!;
      final flags = modified[0]!.split('-');
      if (flags.first.contains('m')) _isMultiline = true;
      if (flags.length > 1 && flags.last.contains('m')) _isMultiline = false;
      final inner = _inner();
      _flags = around;
      _isMultiline = wasMultiline;
      return inner;
    }
    if (_take(_group) case final group?) {
      final number = ++_groups;
      if (group[1] case final name?) _names[name] = number;
      final inner = _inner();
      if (inner.minLength > 0) _sure = {..._sure, number};
      return inner;
    }
    if (_take(_look) case final look?) {
      final behind = look[1]!.isNotEmpty;
      final negated = look[2] == '!';
      final (before, wasBehind) = (_sure, _isBehind);
      _isBehind |= behind;
      final body = _inner();
      _isBehind = wasBehind;
      if (behind || negated) _sure = before;
      looks.add((body: body, behind: behind));
      return _LookNode(
        _Look(looks.length - 1, negated: negated),
        body,
        behind: behind,
      );
    }
    if (_take(_edge) case final edge?) {
      return _Leaf(
        _Edge(switch (edge[0]) {
          '^' => _isMultiline ? _EdgeKind.lineEntry : _EdgeKind.entry,
          r'$' => _isMultiline ? _EdgeKind.lineExit : _EdgeKind.exit,
          r'\b' => _EdgeKind.word,
          _ => _EdgeKind.noWord,
        }),
      );
    }
    if (_take(_reference) case final reference?) {
      needsPlain = true;
      final number = _names[reference[1]] ?? int.tryParse(reference[2] ?? '');
      // A look behind comes to its last part first.
      return _Reference(isSure: !_isBehind && _sure.contains(number));
    }
    // Without a letter behind it, this is a backslash and a 'c'.
    if (_take(_controlLetter) != null) {
      return _Leaf(_Unit(r'\\', caseSensitive: caseSensitive));
    }
    if (_take(_unit) case final unit?) {
      return _Leaf(
        _Unit(unit[0]!, caseSensitive: caseSensitive, flags: _flags),
      );
    }
    throw FormatException('Pattern part not supported', source, _at);
  }

  // What is in the group that was just begun.
  _Node _inner() {
    final inner = choice();
    _at++;
    return inner;
  }

  _Node _repeated(_Node part) {
    final match = _take(_quantifier);
    if (match == null) return part;
    final (min, max) = switch (match[1]) {
      '*' => (0, null),
      '+' => (1, null),
      '?' => (0, 1),
      _ => _counts(match),
    };
    return _Repeat(part, min, max, greedy: match[5]!.isEmpty);
  }

  // A count too large to read is more than any text has characters.
  static (int, int?) _counts(Match match) {
    final min = int.tryParse(match[2]!) ?? SafePattern._anyLength;
    if (match[3] == null) return (min, min);
    return (min, int.tryParse(match[4]!));
  }
}
