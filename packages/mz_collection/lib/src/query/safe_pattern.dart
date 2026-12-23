// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Regular expressions that cannot freeze the isolate.
library;

import 'dart:collection';

/// Matches what the equal [RegExp] matches, without backtracking.
///
/// [RegExp] tries one way through a pattern after another, so an ordinary
/// looking pattern such as `^(a|aa)+$` can take minutes on a short text, and
/// nothing can stop it. This follows all ways at once instead: [hasMatch]
/// reads every character once.
///
/// The parts of the pattern that match a single character are still tested by
/// [RegExp], so classes, escapes and letter case mean exactly the same.
final class SafePattern {
  SafePattern._(
    this._program, {
    required this.choices,
    required this.matchesEmpty,
    required bool caseSensitive,
  }) : _tests = [
         for (final op in _program)
           if (op is _Unit)
             RegExp('^(?:${op.source})\$', caseSensitive: caseSensitive)
           else
             null,
       ];

  /// Compiles [source], or returns `null` when it looks around or refers back,
  /// which only a backtracking [RegExp] can match.
  ///
  /// Throws a [FormatException] when [source] is not a valid pattern, or when
  /// its counted repeats unfold to more than [maxSize] steps.
  static SafePattern? compile(String source, {bool caseSensitive = true}) {
    RegExp(source, caseSensitive: caseSensitive);
    final parser = _Parser(source);
    final root = parser.choice();
    if (root == null) return null;
    final program = <_Op>[];
    root.emit(program, source);
    program.add(const _Match());
    return SafePattern._(
      program,
      choices: root.choices,
      matchesEmpty: root.matchesEmpty,
      caseSensitive: caseSensitive,
    );
  }

  /// The most steps a pattern may unfold to.
  static const int maxSize = 10000;

  /// How many alternatives and open repeats a match goes through at most.
  ///
  /// [RegExp] may try every combination of them. With at most one it reads a
  /// text of n characters no more than n times from each place, and is faster
  /// than this.
  final num choices;

  /// Whether a match can be empty, in the right place.
  final bool matchesEmpty;

  final List<_Op> _program;
  final List<RegExp?> _tests;
  final _states = HashMap<String, _State>();

  /// Whether this matches anywhere in [text], an empty match included.
  bool hasMatch(String text) => _hasMatchFrom(text, 0);

  /// The matches in [text] from left to right, as [RegExp.allMatches] finds
  /// them.
  Iterable<({int start, int end})> allMatches(String text) sync* {
    var from = 0;
    while (from <= text.length && _hasMatchFrom(text, from)) {
      var start = from;
      var end = _endOfMatchAt(text, start);
      while (end < 0) {
        end = _endOfMatchAt(text, ++start);
      }
      yield (start: start, end: end);
      from = end > start ? end : end + 1;
    }
  }

  bool _hasMatchFrom(String text, int from) {
    var state = _entry(text, from, anywhere: true);
    for (var at = from; ; at++) {
      final step = _step(state, at < text.length ? text.codeUnitAt(at) : _end);
      if (step.matched) return true;
      if (at == text.length) return false;
      state = step.next!;
    }
  }

  // The end of the match that starts at [start], or -1.
  int _endOfMatchAt(String text, int start) {
    var end = -1;
    _State? state = _entry(text, start, anywhere: false);
    for (var at = start; state != null; at++) {
      final step = _step(state, at < text.length ? text.codeUnitAt(at) : _end);
      if (step.matched) end = at;
      state = step.next;
    }
    return end;
  }

  _State _entry(String text, int at, {required bool anywhere}) => _state(
    const [0],
    at == 0 ? _Before.start : _before(text.codeUnitAt(at - 1)),
    anywhere: anywhere,
  );

  static const int _end = -1;

  static _Before _before(int unit) =>
      _isWord(unit) ? _Before.word : _Before.other;

  static bool _isWord(int unit) =>
      (unit >= 0x30 && unit <= 0x39) ||
      (unit >= 0x41 && unit <= 0x5a) ||
      (unit >= 0x61 && unit <= 0x7a) ||
      unit == 0x5f;

  _State _state(List<int> ways, _Before before, {required bool anywhere}) =>
      _states.putIfAbsent(
        '${before.index}$anywhere${ways.join(',')}',
        () => _State(ways, before, anywhere: anywhere),
      );

  _Step _step(_State state, int unit) =>
      state.steps[unit] ??= _compute(state, unit);

  // Follows every way of [state] over [unit], the preferred ways first.
  _Step _compute(_State state, int unit) {
    // Texts choose the states; a long search must not collect them forever.
    if (_states.length > maxSize) _states.clear();
    final next = <int>{};
    final matched = _follow(state, unit, next);
    if (unit == _end) return _Step(null, matched: matched);
    if (state.anywhere) next.add(0);
    return _Step(
      next.isEmpty
          ? null
          : _state([...next], _before(unit), anywhere: state.anywhere),
      matched: matched,
    );
  }

  // Adds the places after [unit] to [next]; returns whether a match ends
  // before [unit]. Ways less preferred than that match are dropped.
  bool _follow(_State state, int unit, Set<int> next) {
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
            return true;
          case _Unit():
            if (unit != _end &&
                !next.contains(at + 1) &&
                _tests[at]!.hasMatch(String.fromCharCode(unit))) {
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
        }
      }
    }
    return false;
  }

  static bool _holds(String kind, _Before before, int unit) {
    final atWordEdge = (before == _Before.word) != _isWord(unit);
    return switch (kind) {
      '^' => before == _Before.start,
      r'$' => unit == _end,
      r'\b' => atWordEdge,
      _ => !atWordEdge,
    };
  }
}

// What stands before a place in the text.
enum _Before { start, word, other }

// The places a search can be at, the preferred first.
final class _State {
  _State(this.ways, this.before, {required this.anywhere});

  final List<int> ways;
  final _Before before;

  // Whether a match may also start later.
  final bool anywhere;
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
  const _Unit(this.source);

  final String source;
}

final class _Edge extends _Op {
  const _Edge(this.kind);

  final String kind;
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

  num get choices;

  bool get matchesEmpty;

  void emit(List<_Op> out, String source);
}

final class _Leaf extends _Node {
  const _Leaf(this.op);

  final _Op op;

  @override
  num get choices => 0;

  @override
  bool get matchesEmpty => op is! _Unit;

  @override
  void emit(List<_Op> out, String source) {
    if (out.length >= SafePattern.maxSize) {
      throw FormatException('Pattern repeats too often', source);
    }
    out.add(op);
  }
}

final class _Sequence extends _Node {
  const _Sequence(this.parts);

  final List<_Node> parts;

  @override
  num get choices => parts.fold(0, (sum, part) => sum + part.choices);

  @override
  bool get matchesEmpty => parts.every((part) => part.matchesEmpty);

  @override
  void emit(List<_Op> out, String source) {
    for (final part in parts) {
      part.emit(out, source);
    }
  }
}

final class _Choice extends _Node {
  const _Choice(this.first, this.second);

  final _Node first;
  final _Node second;

  @override
  num get choices => 1 + first.choices + second.choices;

  @override
  bool get matchesEmpty => first.matchesEmpty || second.matchesEmpty;

  @override
  void emit(List<_Op> out, String source) {
    final split = out.length;
    const _Leaf(_Match()).emit(out, source);
    first.emit(out, source);
    final jump = out.length;
    const _Leaf(_Match()).emit(out, source);
    out[split] = _Split(split + 1, out.length);
    second.emit(out, source);
    out[jump] = _Jump(out.length);
  }
}

final class _Repeat extends _Node {
  const _Repeat(this.body, this.min, this.max, {required this.greedy});

  final _Node body;
  final int min;
  final int? max;
  final bool greedy;

  @override
  num get choices =>
      (min == max ? 0 : 1) +
      (body.choices == 0 ? 0 : body.choices * (max ?? double.infinity));

  @override
  bool get matchesEmpty => min == 0 || body.matchesEmpty;

  @override
  void emit(List<_Op> out, String source) {
    for (var i = 0; i < min; i++) {
      final before = out.length;
      body.emit(out, source);
      if (out.length == before) break;
    }
    final splits = <int>[];
    final rounds = max == null ? 1 : max! - min;
    for (var i = 0; i < rounds; i++) {
      splits.add(out.length);
      const _Leaf(_Match()).emit(out, source);
      const _Leaf(_Begin()).emit(out, source);
      body.emit(out, source);
      const _Leaf(_Finish()).emit(out, source);
    }
    if (max == null) _Leaf(_Jump(splits.single)).emit(out, source);
    for (final split in splits) {
      out[split] = greedy
          ? _Split(split + 1, out.length)
          : _Split(out.length, split + 1);
    }
  }
}

// Splits a pattern that [RegExp] accepts into its parts; every method returns
// null for a part that needs backtracking.
final class _Parser {
  _Parser(this.source);

  final String source;
  int _at = 0;

  static final _group = RegExp(r'\((?!\?)|\(\?:|\(\?<[^=!>][^>]*>');
  static final _edge = RegExp(r'[\^$]|\\[bB]');
  static final _unit = RegExp(
    r'\[(?:\\[^]|[^\]\\])*\]'
    r'|\\(?:c[A-Za-z]|x[0-9A-Fa-f]{2}|u[0-9A-Fa-f]{4}|0[0-7]{0,2}|[^ck1-9])'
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

  _Node? choice() {
    final first = _sequence();
    if (first == null || !_sees('|')) return first;
    _at++;
    final second = choice();
    return second == null ? null : _Choice(first, second);
  }

  _Node? _sequence() {
    final parts = <_Node>[];
    while (_at < source.length && !_sees('|') && !_sees(')')) {
      final part = _part();
      if (part == null) return null;
      parts.add(_repeated(part));
    }
    return _Sequence(parts);
  }

  _Node? _part() {
    if (_take(_group) != null) {
      final inner = choice();
      _at++;
      return inner;
    }
    if (_take(_edge) case final edge?) return _Leaf(_Edge(edge[0]!));
    final unit = _take(_unit);
    return unit == null ? null : _Leaf(_Unit(unit[0]!));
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

  // A count beyond the size limit is refused all the same when it unfolds.
  static (int, int?) _counts(Match match) {
    int read(String digits) => int.tryParse(digits) ?? SafePattern.maxSize + 1;
    final min = read(match[2]!);
    if (match[3] == null) return (min, min);
    return (min, match[4]!.isEmpty ? null : read(match[4]!));
  }
}
