import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';

/// Parsed ignore comment directives for a Dart [CompilationUnit].
///
/// Supports standard Dart ignore comment formats (both line comments `//` and
/// block comments `/* ... */`):
///
/// * `// ignore_for_file: rule1, rule2` (or `/* ignore_for_file: ... */`) to
///   ignore rules for the entire file.
/// * `// ignore: rule1, rule2` (or `/* ignore: ... */`) to ignore rules on the
///   same or immediately following line.
class IgnoreInfo {
  // Rules ignored for the entire file.
  final Set<String> _ignoredForFile;

  // Map of 1-based line numbers to sets of ignored rules on that line.
  final Map<int, Set<String>> _ignoredOnLine;

  IgnoreInfo._({
    required Set<String> ignoredForFile,
    required Map<int, Set<String>> ignoredOnLine,
  }) : _ignoredForFile = ignoredForFile,
       _ignoredOnLine = ignoredOnLine;

  /// Creates an [IgnoreInfo] by scanning all comments in [unit].
  factory IgnoreInfo.fromUnit(CompilationUnit unit) {
    final ignoredForFile = <String>{};
    final ignoredOnLine = <int, Set<String>>{};
    final lineInfo = unit.lineInfo;

    var currentToken = unit.beginToken;
    int? previousTokenLine;

    while (true) {
      final isEof = currentToken.isEof;
      final currentTokenLine = isEof
          ? null
          : lineInfo.getLocation(currentToken.offset).lineNumber;
      _processCommentsForToken(
        currentToken.precedingComments,
        unit,
        previousTokenLine,
        currentTokenLine,
        ignoredForFile,
        ignoredOnLine,
      );
      if (isEof || currentToken == currentToken.next) break;
      previousTokenLine = lineInfo.getLocation(currentToken.end - 1).lineNumber;
      currentToken = currentToken.next!;
    }

    return IgnoreInfo._(
      ignoredForFile: ignoredForFile,
      ignoredOnLine: ignoredOnLine,
    );
  }

  // Processes all comments attached to a token.
  static void _processCommentsForToken(
    Token? comment,
    CompilationUnit unit,
    int? previousTokenLine,
    int? currentTokenLine,
    Set<String> ignoredForFile,
    Map<int, Set<String>> ignoredOnLine,
  ) {
    var currentComment = comment;
    while (currentComment != null) {
      final commentText = currentComment.lexeme;
      final line = unit.lineInfo.getLocation(currentComment.offset).lineNumber;
      final hasCodeOnSameLine =
          (previousTokenLine != null && previousTokenLine == line) ||
          (currentTokenLine != null && currentTokenLine == line);
      _parseComment(
        commentText,
        line,
        hasCodeOnSameLine: hasCodeOnSameLine,
        ignoredForFile: ignoredForFile,
        ignoredOnLine: ignoredOnLine,
      );
      currentComment = currentComment.next;
    }
  }

  // Parses a single comment for ignore directives.
  static void _parseComment(
    String commentText,
    int commentLine, {
    required bool hasCodeOnSameLine,
    required Set<String> ignoredForFile,
    required Map<int, Set<String>> ignoredOnLine,
  }) {
    // Remove comment markers
    var text = commentText.trim();
    if (text.startsWith('//')) {
      text = text.substring(2).trim();
    } else if (text.startsWith('/*')) {
      text = text.substring(2);
      if (text.endsWith('*/')) {
        text = text.substring(0, text.length - 2);
      }
      text = text.trim();
    }

    final lower = text.toLowerCase();
    // Check for ignore_for_file
    if (lower.startsWith('ignore_for_file:')) {
      final rules = text.substring('ignore_for_file:'.length);
      _parseRules(rules, ignoredForFile);
    }
    // Check for ignore (applies to same line when trailing/inline with code,
    // otherwise immediately following line).
    else if (lower.startsWith('ignore:')) {
      final rules = text.substring('ignore:'.length);
      final targetLine = hasCodeOnSameLine ? commentLine : commentLine + 1;
      final lineRules = ignoredOnLine.putIfAbsent(targetLine, () => {});
      _parseRules(rules, lineRules);
    }
  }

  static final RegExp _ruleNamePattern = RegExp(r'^[a-zA-Z0-9_./=]+');

  // Parses comma-separated rule names from a string, ignoring trailing
  // explanations and normalizing names to lowercase.
  static void _parseRules(String rulesText, Set<String> rules) {
    final commentIdx = rulesText.indexOf('//');
    final stripped = commentIdx >= 0
        ? rulesText.substring(0, commentIdx)
        : rulesText;
    final ruleNames = stripped.split(',');
    for (final rule in ruleNames) {
      final trimmed = rule.trim();
      if (trimmed.isEmpty) continue;
      final match = _ruleNamePattern.firstMatch(trimmed);
      if (match != null) {
        rules.add(match.group(0)!.toLowerCase());
      }
    }
  }

  /// Returns whether [ruleName] is ignored for the entire file.
  bool isIgnoredForFile(String ruleName) {
    final normalized = ruleName.toLowerCase();
    return _ignoredForFile.contains(normalized) ||
        _ignoredForFile.contains('mz_lints/$normalized');
  }

  /// Returns whether [ruleName] is ignored at one-based [line].
  ///
  /// Checks both file-level and line-level ignore directives.
  bool isIgnoredAtLine(String ruleName, int line) {
    final normalized = ruleName.toLowerCase();
    if (_ignoredForFile.contains(normalized) ||
        _ignoredForFile.contains('mz_lints/$normalized')) {
      return true;
    }
    final lineIgnores = _ignoredOnLine[line];
    if (lineIgnores != null &&
        (lineIgnores.contains(normalized) ||
            lineIgnores.contains('mz_lints/$normalized'))) {
      return true;
    }
    return false;
  }

  /// Returns whether [ruleName] is ignored at the source line of [node] in
  /// [unit].
  bool isIgnoredAtNode(String ruleName, AstNode node, CompilationUnit unit) {
    final line = unit.lineInfo.getLocation(node.offset).lineNumber;
    return isIgnoredAtLine(ruleName, line);
  }
}
