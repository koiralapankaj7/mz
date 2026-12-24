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
final class SafePattern {
  SafePattern._(
    this._memory,
    this._main,
    this._starts,
    this._looks, {
    required this.matchesEmpty,
  });

  /// Compiles [source].
  ///
  /// Throws a [FormatException] when [source] is not a valid pattern, when it
  /// refers back to the text of a group (`(a+)\1`), which cannot be followed
  /// in all ways at once, and when it unfolds to more than [maxSize] steps.
  factory SafePattern.compile(String source, {bool caseSensitive = true}) {
    RegExp(source, caseSensitive: caseSensitive); // Throws if it is not valid.
    final parser = _Parser(source, caseSensitive: caseSensitive);
    final root = parser.choice();
    final size = parser.looks.fold(
      root.size,
      (sum, look) => sum + look.body.size,
    );
    if (size > maxSize) {
      throw FormatException(
        'A pattern can have $maxSize steps. A repeat counts as often as its '
        'part is written out: use lower counts, as {1,50} for {1,5000}, or one '
        'without an end, as {1,}',
        source,
      );
    }
    final memory = _Memory();
    _Machine machine(_Node root, {required bool backward}) {
      final program = <_Op>[];
      root.emit(program, backward: backward);
      program.add(const _Match());
      return _Machine(program, memory);
    }

    return SafePattern._(
      memory,
      machine(root, backward: false),
      machine(root, backward: true),
      [
        for (final (:body, :behind) in parser.looks)
          (machine: machine(body, backward: !behind), behind: behind),
      ],
      matchesEmpty: root.minLength == 0,
    );
  }

  /// The most steps a pattern may unfold to.
  ///
  /// What is remembered for a character are up to as many places. With room for
  /// fewer than 100 characters, most of a text would go through the whole
  /// pattern again at each one.
  static const int maxSize = _Memory.size ~/ 100;

  /// Whether a match can be empty, in the right place.
  final bool matchesEmpty;

  final _Memory _memory;
  final _Machine _main;

  // [_main] for a text read backward, which meets each place where a match
  // starts.
  final _Machine _starts;

  // The parts that look around, those inside others first. One that looks
  // ahead reads the text backward, and so meets each place where it holds.
  final List<({_Machine machine, bool behind})> _looks;

  /// Whether this matches anywhere in [text], an empty match included.
  bool hasMatch(String text) {
    final sights = _sightsIn(text);
    var state = _main.enter(_Before.start, _Search.first);
    for (var at = 0; ; at++) {
      final unit = at < text.length ? text.codeUnitAt(at) : _end;
      final step = _main.step(state, unit, sights?[at]);
      if (step.matched) return true;
      if (at == text.length) return false;
      state = step.next!;
    }
  }

  /// The matches in [text] from left to right, as [RegExp.allMatches] finds
  /// them.
  Iterable<({int start, int end})> allMatches(String text) sync* {
    final sights = _sightsIn(text);
    final starts = List.filled(text.length + 1, false);
    _pass(
      _starts,
      text,
      sights,
      backward: true,
      (at, {required matched}) => starts[at] = matched,
    );
    for (var at = 0; at <= text.length; at++) {
      if (!starts[at]) continue;
      final end = _endOfMatchAt(text, at, sights);
      yield (start: at, end: end);
      if (end > at) at = end - 1;
    }
  }

  // The end of the match that starts at [start].
  int _endOfMatchAt(String text, int start, List<_Sight>? sights) {
    var end = -1;
    _State? state = _main.enter(_beforeIn(text, start), _Search.here);
    for (var at = start; state != null; at++) {
      final unit = at < text.length ? text.codeUnitAt(at) : _end;
      final step = _main.step(state, unit, sights?[at]);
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
    final sights = List.filled(text.length + 1, _memory.noSight);
    for (final (:machine, :behind) in _looks) {
      _pass(
        machine,
        text,
        sights,
        backward: !behind,
        (at, {required matched}) =>
            sights[at] = _memory.sight(sights[at], holds: matched),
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

// What the texts read so far have taught about a pattern: where each character
// led from the places a search was at. Texts choose what there is to remember,
// so it is forgotten when it gets too much.
final class _Memory {
  // How much is remembered, counted in places in the pattern: about 16 MB.
  static const int size = 1 << 20;

  int _held = 0;
  final _states = HashMap<_State, _State>(
    equals: (a, b) => a.isLike(b),
    hashCode: (state) => state.places,
  );

  // The one with no part that looks around, from which all others come.
  _Sight noSight = _Sight(0, const []);

  // Never given twice: a match that goes on after all is forgotten still has
  // sights from before.
  int _nextId = 1;

  void _hold(int places) {
    if ((_held += places) <= size) return;
    _held = 0;
    _states.clear();
    noSight = _Sight(_nextId++, const []);
  }

  // The state like [state] that is remembered.
  _State known(_State state) {
    if (_states[state] case final known?) return known;
    _hold(state.ways.length + _State.letters);
    return _states[state] = state;
  }

  // A step takes about as much room as four places.
  void holdStep() => _hold(4);

  // [sight] with one more part, which [holds] or not.
  _Sight sight(_Sight sight, {required bool holds}) => holds
      ? sight._nextHolds ??= _add([...sight.holds, true])
      : sight._nextFails ??= _add([...sight.holds, false]);

  _Sight _add(List<bool> holds) {
    _hold(holds.length);
    return _Sight(_nextId++, holds);
  }
}

// Follows all ways through a program at once.
final class _Machine {
  _Machine(this._program, this._memory);

  final List<_Op> _program;
  final _Memory _memory;

  _State enter(_Before before, _Search search) =>
      _memory.known(_State(this, const [0], before, search));

  _Step step(_State state, int unit, _Sight? sight) =>
      sight == null && unit >= 0 && unit < _State.letters
      ? state.byLetter[unit] ??= _compute(state, unit, sight)
      : state.byOther[unit + 1 + 0x10001 * (sight?.id ?? 0)] ??= _compute(
          state,
          unit,
          sight,
        );

  // Follows every way of [state] over [unit], the preferred ways first.
  _Step _compute(_State state, int unit, _Sight? sight) {
    _memory.holdStep();
    final next = <int>{};
    final matched = _follow(state, unit, sight, next);
    if (unit == _end) return _Step(null, matched: matched);
    if (state.search != _Search.here) next.add(0);
    return _Step(
      next.isEmpty
          ? null
          : _memory.known(
              _State(this, [...next], _Before.of(unit), state.search),
            ),
      matched: matched,
    );
  }

  // Adds the places after [unit] to [next]; returns whether a match ends
  // before [unit]. Ways less preferred than that match are dropped, unless
  // every match counts.
  bool _follow(_State state, int unit, _Sight? sight, Set<int> next) {
    var matched = false;
    // Each entry is a place and, as many times the length of the program, how
    // many of the innermost repeats around it began right here, without a
    // character since.
    final length = _program.length;
    final seen = HashSet<int>();
    final open = <int>[];
    for (final way in state.ways) {
      open.add(way);
      while (open.isNotEmpty) {
        final entry = open.removeLast();
        if (!seen.add(entry)) continue;
        final at = entry % length;
        switch (_program[at]) {
          case _Match():
            if (state.search != _Search.every) return true;
            matched = true;
          case final _Unit part:
            if (unit != _end && !next.contains(at + 1) && part.matches(unit)) {
              next.add(at + 1);
            }
          case _Split(:final first, :final second):
            open
              ..add(entry - at + second)
              ..add(entry - at + first);
          case _Jump(:final to):
            open.add(entry - at + to);
          case _Begin():
            open.add(entry + 1 + length);
          case _Finish():
            // An optional round that matched nothing does not count.
            if (entry == at) open.add(at + 1);
          case _Edge(:final kind):
            if (_holds(kind, state.before, unit)) open.add(entry + 1);
          case _Look(:final index, :final negated):
            if (sight!.holds[index] != negated) open.add(entry + 1);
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
  _State(this._machine, this.ways, this.before, this.search);

  final _Machine _machine;
  final List<int> ways;
  final _Before before;
  final _Search search;

  // Where each character leads. Most texts are of these letters, which are
  // found faster by their place in a list.
  static const letters = 128;
  late final byLetter = List<_Step?>.filled(letters, null);

  // Where the others lead, and all when there are parts that look around: by
  // the character and the sight it was read with.
  late final byOther = HashMap<int, _Step>();

  late final int places = Object.hashAll(ways);

  bool isLike(_State other) {
    if (other._machine != _machine ||
        other.before != before ||
        other.search != search ||
        other.ways.length != ways.length) {
      return false;
    }
    for (var i = 0; i < ways.length; i++) {
      if (other.ways[i] != ways[i]) return false;
    }
    return true;
  }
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

  late final _test = RegExp(
    '$flags^$source\$${')' * '('.allMatches(flags).length}',
    caseSensitive: caseSensitive,
  );

  // A counted repeat asks the same part once for each of its rounds.
  int? _asked;
  late bool _answer;

  bool matches(int unit) {
    if (unit == _asked) return _answer;
    _asked = unit;
    return _answer = _test.hasMatch(String.fromCharCode(unit));
  }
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

sealed class _Node {
  const _Node();

  // The fewest characters a match has.
  double get minLength;

  // How many steps this unfolds to.
  double get size;

  // Adds the steps to [out], for a text read from its end with [backward].
  void emit(List<_Op> out, {required bool backward});
}

final class _Leaf extends _Node {
  const _Leaf(this.op);

  final _Op op;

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

final class _Sequence extends _Node {
  _Sequence(this.parts);

  final List<_Node> parts;

  @override
  double get minLength => parts.fold(0, (sum, part) => sum + part.minLength);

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

  @override
  double get minLength => _times(min, body.minLength);

  @override
  double get size {
    final inOne = body.size;
    final rounds = max == null ? 1 : max! - min;
    return _times(min, inOne) +
        _times(rounds, inOne + 3) +
        (max == null ? 1 : 0);
  }

  // Nothing at all is nothing, also of a part of infinite size.
  static double _times(int count, double size) => count == 0 ? 0 : count * size;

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

  String _flags = '';
  bool _isMultiline = false;

  static final _group = RegExp(r'\((?!\?)|\(\?(?::|<[^=!>][^>]*>)');
  static final _look = RegExp(r'\(\?(<?)([=!])');
  static final _modified = RegExp(r'\(\?[a-z-]+:');
  static final _controlLetter = RegExp(r'\\(?=c(?![A-Za-z]))');
  static final _reference = RegExp(r'\\(?:k(?:<[^>]*>)?|[1-9]\d*)');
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
    final first = _sequence();
    if (!_sees('|')) return first;
    _at++;
    return _Choice(first, choice());
  }

  _Node _sequence() {
    final parts = <_Node>[];
    while (_at < source.length && !_sees('|') && !_sees(')')) {
      parts.add(_repeated(_part()));
    }
    return _Sequence(parts);
  }

  _Node _part() {
    if (_take(_group) != null) return _inner();
    if (_take(_modified) case final modified?) {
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
    if (_take(_look) case final look?) {
      looks.add((body: _inner(), behind: look[1]!.isNotEmpty));
      return _Leaf(_Look(looks.length - 1, negated: look[2] == '!'));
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
    final at = _at;
    if (_take(_reference) case final reference?) {
      throw FormatException(
        '${reference[0]} refers back to the text of a group, which is not '
        'supported. Write out what may stand there',
        source,
        at,
      );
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
    final min = int.tryParse(match[2]!) ?? 0x7fffffff;
    if (match[3] == null) return (min, min);
    return (min, int.tryParse(match[4]!));
  }
}
