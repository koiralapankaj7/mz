// coverage:ignore-file
// Fixes require an analysis server context to test, which is not available
// in unit tests. These are tested through integration tests with the IDE.

/// @docImport 'package:mz_lints/src/rules/duplicate_listener.dart';
library;

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

/// A quick fix producer that removes a duplicate `addListener` or
/// `addStatusListener` call.
///
/// Triggered by [DuplicateListener] when the same listener callback is
/// registered multiple times without an intervening removal.
///
/// Before fix:
///
/// ```dart
/// @override
/// void initState() {
///   super.initState();
///   _controller.addListener(_onChanged);
///   _controller.addListener(_onChanged); // duplicate - will be removed
/// }
/// ```
///
/// After fix:
///
/// ```dart
/// @override
/// void initState() {
///   super.initState();
///   _controller.addListener(_onChanged);
/// }
/// ```
///
/// See also:
///
/// * [DuplicateListener], which reports the diagnostic fixed by this producer.
/// * [AddRemoveBeforeAdd], which inserts a removal before re-adding.
class RemoveDuplicateListener extends ResolvedCorrectionProducer {
  static const _fixKind = FixKind(
    'mz_lints.fix.removeDuplicateListener',
    50,
    'Remove duplicate addListener call',
  );

  static const _multiFixKind = FixKind(
    'mz_lints.fix.removeDuplicateListener.multi',
    50,
    'Remove all duplicate addListener calls in file',
  );

  /// Creates a [RemoveDuplicateListener] fix producer.
  RemoveDuplicateListener({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.acrossSingleFile;

  @override
  FixKind get fixKind => _fixKind;

  @override
  FixKind get multiFixKind => _multiFixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    // The node should be the MethodInvocation (addListener call)
    final node = this.node;
    if (node is! MethodInvocation) return;

    final methodName = node.methodName.name;
    if (methodName != 'addListener' && methodName != 'addStatusListener') {
      return;
    }

    // Handle cascade section inside a multi-section cascade without deleting
    // the entire statement.
    final AstNode targetNode;
    if (node.isCascaded &&
        node.parent is CascadeExpression &&
        (node.parent! as CascadeExpression).cascadeSections.length > 1) {
      targetNode = node;
    } else {
      final statement = node.thisOrAncestorOfType<ExpressionStatement>();
      if (statement == null) return;
      targetNode = statement;
    }

    // Delete only this single line (preserving the newline separating adjacent
    // statements).
    final content = unitResult.content;
    var startOffset = targetNode.offset;
    var endOffset = targetNode.end;

    while (startOffset > 0 &&
        (content[startOffset - 1] == ' ' || content[startOffset - 1] == '\t')) {
      startOffset--;
    }

    final atLineStart = startOffset == 0 || content[startOffset - 1] == '\n';
    if (atLineStart) {
      if (endOffset < content.length && content[endOffset] == '\r') {
        endOffset++;
      }
      if (endOffset < content.length && content[endOffset] == '\n') {
        endOffset++;
      } else if (startOffset > 0 && content[startOffset - 1] == '\n') {
        startOffset--;
        if (startOffset > 0 && content[startOffset - 1] == '\r') {
          startOffset--;
        }
      }
    }

    await builder.addDartFileEdit(file, (builder) {
      builder.addDeletion(SourceRange(startOffset, endOffset - startOffset));
    });
  }
}

/// A quick fix producer that inserts a `removeListener` or
/// `removeStatusListener` call before a duplicate `addListener` call.
///
/// Triggered on any [DuplicateListener] diagnostic to insert a removal
/// statement immediately before the duplicate registration, rewriting
/// `widget.` receiver references to `oldWidget.` when present (such as in
/// `didUpdateWidget`).
///
/// Before fix:
///
/// ```dart
/// @override
/// void didUpdateWidget(MyWidget oldWidget) {
///   super.didUpdateWidget(oldWidget);
///   widget.controller.addListener(_onChanged);
/// }
/// ```
///
/// After fix:
///
/// ```dart
/// @override
/// void didUpdateWidget(MyWidget oldWidget) {
///   super.didUpdateWidget(oldWidget);
///   oldWidget.controller.removeListener(_onChanged);
///   widget.controller.addListener(_onChanged);
/// }
/// ```
///
/// See also:
///
/// * [DuplicateListener], which reports the diagnostic fixed by this producer.
/// * [RemoveDuplicateListener], which deletes redundant `addListener` calls.
class AddRemoveBeforeAdd extends ResolvedCorrectionProducer {
  static const _fixKind = FixKind(
    'mz_lints.fix.addRemoveBeforeAdd',
    49,
    "Add 'removeListener' call before addListener",
  );

  static const _multiFixKind = FixKind(
    'mz_lints.fix.addRemoveBeforeAdd.multi',
    49,
    "Add all missing 'removeListener' calls before addListener in file",
  );

  /// Creates an [AddRemoveBeforeAdd] fix producer.
  AddRemoveBeforeAdd({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.acrossSingleFile;

  @override
  FixKind get fixKind => _fixKind;

  @override
  FixKind get multiFixKind => _multiFixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    // The node should be the MethodInvocation (addListener call)
    final node = this.node;
    if (node is! MethodInvocation) return;

    final methodName = node.methodName.name;
    if (methodName != 'addListener' && methodName != 'addStatusListener') {
      return;
    }

    // Get the target and callback
    final target = node.realTarget;
    final args = node.argumentList.arguments;
    if (args.isEmpty) return;

    final callback = args.first;
    String? callbackName;
    if (callback is SimpleIdentifier) {
      callbackName = callback.name;
    } else if (callback is PrefixedIdentifier) {
      callbackName = callback.identifier.name;
    } else if (callback is PropertyAccess) {
      callbackName = callback.propertyName.name;
    }
    if (callbackName == null) return;

    // Build the target string for removeListener
    final targetStr = _buildTargetString(target);
    if (targetStr == null) return;

    // For didUpdateWidget, try to replace 'widget.' with 'oldWidget.'
    String removeTargetStr = targetStr;
    if (targetStr.startsWith('widget.')) {
      removeTargetStr = targetStr.replaceFirst('widget.', 'oldWidget.');
    }

    // Determine the remove method name
    final removeMethod = methodName == 'addStatusListener'
        ? 'removeStatusListener'
        : 'removeListener';

    // Find the containing statement
    final statement = node.thisOrAncestorOfType<ExpressionStatement>();
    if (statement == null) return;

    // Get the indent from the current line
    final lineStart = _getLineStart(statement.offset);
    final indent = unitResult.content.substring(lineStart, statement.offset);

    await builder.addDartFileEdit(file, (builder) {
      builder.addInsertion(statement.offset, (builder) {
        builder.write('$removeTargetStr.$removeMethod($callbackName);');
        builder.writeln();
        builder.write(indent);
      });
    });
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

  String? _buildTargetString(Expression? target) {
    if (target == null) return null;
    if (target is SimpleIdentifier) {
      return target.name;
    }
    if (target is PrefixedIdentifier) {
      return '${target.prefix.name}.${target.identifier.name}';
    }
    if (target is PropertyAccess) {
      final prefix = _buildTargetString(target.target);
      if (prefix == null) return target.propertyName.name;
      return '$prefix.${target.propertyName.name}';
    }
    return null;
  }
}
