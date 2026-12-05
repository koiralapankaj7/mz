/// Reading the gallery's own source for the code view: which example files
/// a page uses and the page with its option panel folded away.
library;

/// The example files [source] imports, as asset paths (`lib/...`), leaving
/// out the gallery shell (page layout, controls, event log), which is not
/// part of building a table. Any example package counts (mz_timeline's
/// pages are in this gallery); the code view shows those its app bundles.
List<String> localImports(String source) => [
  for (final match in RegExp(
    r'''^(?:import|export)\s+['"]package:\w+_example/([^'"]+)['"]''',
    multiLine: true,
  ).allMatches(source))
    if (!match.group(1)!.startsWith('shell/')) 'lib/${match.group(1)}',
];

/// [source] with the `controls:` list of its `GalleryPage(...)` replaced
/// by a placeholder: the switches and sliders that drive the demo, which
/// are not part of building the table. Returns [source] unchanged when it
/// has no such list.
String foldControls(String source) {
  final page = source.indexOf('GalleryPage(');
  if (page < 0) return source;
  final open = page + 'GalleryPage'.length;
  final code = _codeMask(source);
  // Find `controls:` directly inside GalleryPage( ... ).
  var depth = 0;
  int? start;
  for (var i = open; i < source.length; i++) {
    if (!code[i]) continue;
    final c = source[i];
    if (c == '(' || c == '[' || c == '{') {
      depth++;
    } else if (c == ')' || c == ']' || c == '}') {
      depth--;
      if (depth == 0) return source;
    } else if (depth == 1 && source.startsWith('controls:', i)) {
      final before = i == 0 ? ' ' : source[i - 1];
      if (!RegExp(r'[\w$]').hasMatch(before)) {
        start = i;
        break;
      }
    }
  }
  if (start == null) return source;
  // The argument ends at the next comma or closing bracket at depth 1.
  var end = start;
  depth = 1;
  for (var i = start; i < source.length; i++) {
    if (!code[i]) continue;
    final c = source[i];
    if (c == '(' || c == '[' || c == '{') {
      depth++;
    } else if (c == ')' || c == ']' || c == '}') {
      depth--;
      if (depth == 0) {
        end = i;
        break;
      }
    } else if (c == ',' && depth == 1) {
      end = i + 1;
      break;
    }
  }
  final comma = source[end - 1] == ',' ? ',' : '';
  return '${source.substring(0, start)}'
      "controls: const [/* the demo's options: see Full file */]$comma"
      '${source.substring(end)}';
}

/// For every character of [s], whether it is code (not inside a
/// string literal or a comment). Interpolations inside strings count as
/// code, so nested quotes in `${...}` do not end the string early.
List<bool> _codeMask(String s) {
  final mask = List<bool>.filled(s.length, true);
  // Stack of open contexts: a string (its quote and rawness) or an
  // interpolation (brace depth inside it).
  final stack = <_Ctx>[];
  var i = 0;
  while (i < s.length) {
    final top = stack.isEmpty ? null : stack.last;
    if (top is _Str) {
      mask[i] = false;
      if (!top.raw && s[i] == r'\') {
        if (i + 1 < s.length) mask[i + 1] = false;
        i += 2;
        continue;
      }
      if (s.startsWith(top.quote, i)) {
        for (var k = 0; k < top.quote.length; k++) {
          mask[i + k] = false;
        }
        i += top.quote.length;
        stack.removeLast();
        continue;
      }
      if (!top.raw && s.startsWith(r'${', i)) {
        mask[i + 1] = false;
        stack.add(_Interp());
        i += 2;
        continue;
      }
      i++;
      continue;
    }
    // Code (top level or inside an interpolation).
    if (s.startsWith('//', i)) {
      while (i < s.length && s[i] != '\n') {
        mask[i++] = false;
      }
      continue;
    }
    if (s.startsWith('/*', i)) {
      final close = s.indexOf('*/', i + 2);
      final stop = close < 0 ? s.length : close + 2;
      while (i < stop) {
        mask[i++] = false;
      }
      continue;
    }
    final raw = s[i] == 'r' && i + 1 < s.length && "'\"".contains(s[i + 1]);
    final q = raw ? i + 1 : i;
    if (q < s.length && (s[q] == "'" || s[q] == '"')) {
      final triple = s.startsWith(s[q] * 3, q);
      final quote = triple ? s[q] * 3 : s[q];
      for (var k = i; k < q + quote.length; k++) {
        mask[k] = false;
      }
      stack.add(_Str(quote, raw: raw));
      i = q + quote.length;
      continue;
    }
    if (top is _Interp) {
      if (s[i] == '{') {
        top.depth++;
      } else if (s[i] == '}') {
        if (top.depth == 0) {
          mask[i] = false;
          stack.removeLast();
          i++;
          continue;
        }
        top.depth--;
      }
      // Interpolated code is inside a string as far as the page's
      // brackets are concerned.
      mask[i] = false;
    }
    i++;
  }
  return mask;
}

sealed class _Ctx {}

final class _Str extends _Ctx {
  _Str(this.quote, {required this.raw});
  final String quote;
  final bool raw;
}

final class _Interp extends _Ctx {
  int depth = 0;
}
