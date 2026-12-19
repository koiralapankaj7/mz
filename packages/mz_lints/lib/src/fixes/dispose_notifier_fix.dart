// coverage:ignore-file
// Fixes require an analysis server context to test, which is not available
// in unit tests. These are tested through integration tests with the IDE.

/// @docImport 'package:mz_lints/src/rules/dispose_notifier.dart';
library;

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

/// A quick fix producer that adds a `dispose()` method disposing a
/// `ChangeNotifier` field.
///
/// Triggered by [DisposeNotifier] when a used `ChangeNotifier` field belongs
/// to a `State` class that does not yet declare a `dispose()` method.
///
/// Before fix:
///
/// ```dart
/// class _MyState extends State<MyWidget> {
///   final _controller = TextEditingController();
///
///   @override
///   Widget build(BuildContext context) => TextField(controller: _controller);
/// }
/// ```
///
/// After fix:
///
/// ```dart
/// class _MyState extends State<MyWidget> {
///   final _controller = TextEditingController();
///
///   @override
///   Widget build(BuildContext context) => TextField(controller: _controller);
///
///   @override
///   void dispose() {
///     _controller.dispose();
///     super.dispose();
///   }
/// }
/// ```
///
/// See also:
///
/// * [DisposeNotifier], which reports the diagnostic fixed by this producer.
/// * [AddDisposeCall], which inserts into an existing `dispose()` method.
class AddDisposeMethod extends ResolvedCorrectionProducer {
  static const _fixKind = FixKind(
    'mz_lints.fix.addDisposeMethod',
    50,
    'Add dispose() method',
  );

  static const _multiFixKind = FixKind(
    'mz_lints.fix.addDisposeMethod.multi',
    50,
    'Add dispose() method everywhere in file',
  );

  /// Creates an [AddDisposeMethod] fix producer.
  AddDisposeMethod({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.acrossSingleFile;

  @override
  FixKind get fixKind => _fixKind;

  @override
  FixKind get multiFixKind => _multiFixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    // Find the variable declaration
    final node = this.node;
    if (node is! VariableDeclaration) return;

    final fieldName = node.name.lexeme;

    // Find the containing class or mixin
    final classBody =
        node.thisOrAncestorOfType<ClassDeclaration>()?.body ??
        node.thisOrAncestorOfType<MixinDeclaration>()?.body;
    if (classBody is! BlockClassBody) return;

    // Check if dispose method already exists
    final hasDispose = classBody.members.any(
      (m) => m is MethodDeclaration && m.name.lexeme == 'dispose',
    );

    if (hasDispose) return; // Use AddDisposeCall instead

    // Find the last member to insert after
    final lastMember = classBody.members.lastOrNull;
    if (lastMember == null) return;

    await builder.addDartFileEdit(file, (builder) {
      builder.addInsertion(lastMember.end, (builder) {
        builder.writeln();
        builder.writeln();
        builder.writeln('  @override');
        builder.writeln('  void dispose() {');
        builder.writeln('    $fieldName.dispose();');
        builder.writeln('    super.dispose();');
        builder.write('  }');
      });
    });
  }
}

/// A quick fix producer that inserts a `.dispose()` call into an existing
/// `dispose()` method.
///
/// Triggered by [DisposeNotifier] when a used `ChangeNotifier` field is not
/// disposed inside a `State` class that already defines `dispose()`.
///
/// Before fix:
///
/// ```dart
/// @override
/// void dispose() {
///   super.dispose();
/// }
/// ```
///
/// After fix:
///
/// ```dart
/// @override
/// void dispose() {
///   _controller.dispose();
///   super.dispose();
/// }
/// ```
///
/// See also:
///
/// * [DisposeNotifier], which reports the diagnostic fixed by this producer.
/// * [AddDisposeMethod], which generates a new `dispose()` method when none
///   exists.
class AddDisposeCall extends ResolvedCorrectionProducer {
  static const _fixKind = FixKind(
    'mz_lints.fix.addDisposeCall',
    51,
    "Add '{0}.dispose()' to dispose method",
  );

  static const _multiFixKind = FixKind(
    'mz_lints.fix.addDisposeCall.multi',
    51,
    'Add all missing dispose() calls in file',
  );

  String? _fieldName;

  /// Creates an [AddDisposeCall] fix producer.
  AddDisposeCall({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.acrossSingleFile;

  @override
  FixKind get fixKind => _fixKind;

  @override
  FixKind get multiFixKind => _multiFixKind;

  @override
  List<String> get fixArguments => [_fieldName ?? ''];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    // Find the variable declaration
    final node = this.node;
    if (node is! VariableDeclaration) return;

    _fieldName = node.name.lexeme;

    // Find the containing class or mixin
    final classBody =
        node.thisOrAncestorOfType<ClassDeclaration>()?.body ??
        node.thisOrAncestorOfType<MixinDeclaration>()?.body;
    if (classBody is! BlockClassBody) return;

    // Find the dispose method
    MethodDeclaration? disposeMethod;
    for (final member in classBody.members) {
      if (member is MethodDeclaration && member.name.lexeme == 'dispose') {
        disposeMethod = member;
        break;
      }
    }

    if (disposeMethod == null) return; // Use AddDisposeMethod instead

    final body = disposeMethod.body;
    if (body is! BlockFunctionBody) return;

    final block = body.block;
    final disposeOffset = disposeMethod.offset;

    // Find super.dispose() call to insert before it
    ExpressionStatement? superDisposeStatement;
    for (final statement in block.statements) {
      if (statement is ExpressionStatement) {
        final expr = statement.expression;
        if (expr is MethodInvocation &&
            expr.methodName.name == 'dispose' &&
            expr.target is SuperExpression) {
          superDisposeStatement = statement;
          break;
        }
      }
    }

    await builder.addDartFileEdit(file, (builder) {
      if (superDisposeStatement != null) {
        // Insert before super.dispose() - get indent from that line
        final lineStart = _getLineStart(superDisposeStatement.offset);
        final indent = unitResult.content.substring(
          lineStart,
          superDisposeStatement.offset,
        );
        builder.addInsertion(superDisposeStatement.offset, (builder) {
          builder.write('$_fieldName.dispose();');
          builder.writeln();
          builder.write(indent);
        });
      } else if (block.statements.isNotEmpty) {
        // No super.dispose(), insert after last statement
        final lastStatement = block.statements.last;
        final lineStart = _getLineStart(lastStatement.offset);
        final indent = unitResult.content.substring(
          lineStart,
          lastStatement.offset,
        );
        builder.addInsertion(lastStatement.end, (builder) {
          builder.writeln();
          builder.write('$indent$_fieldName.dispose();');
        });
      } else {
        // Empty dispose method (single-line `void dispose() {}` or multi-line).
        final methodIndent = _getLineIndent(disposeOffset);
        final stmtIndent = '$methodIndent  ';
        final content = unitResult.content;
        final between = content.substring(
          block.leftBracket.end,
          block.rightBracket.offset,
        );
        if (!between.contains('\n')) {
          builder.addSimpleReplacement(
            SourceRange(
              block.leftBracket.end,
              block.rightBracket.offset - block.leftBracket.end,
            ),
            '\n$stmtIndent$_fieldName.dispose();\n$methodIndent',
          );
        } else {
          final closeLineStart = _getLineStart(block.rightBracket.offset);
          builder.addInsertion(closeLineStart, (builder) {
            builder.write('$stmtIndent$_fieldName.dispose();');
            builder.writeln();
          });
        }
      }
    });
  }

  // Returns leading whitespace on the line containing offset.
  String _getLineIndent(int offset) {
    final content = unitResult.content;
    final lineStart = _getLineStart(offset);
    var end = lineStart;
    while (end < content.length &&
        (content[end] == ' ' || content[end] == '\t')) {
      end++;
    }
    return content.substring(lineStart, end);
  }

  // Returns the offset of the start of the line containing offset.
  int _getLineStart(int offset) {
    final content = unitResult.content;
    int lineStart = offset;
    while (lineStart > 0 && content[lineStart - 1] != '\n') {
      lineStart--;
    }
    return lineStart;
  }
}
