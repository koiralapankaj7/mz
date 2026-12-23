/// @docImport 'package:mz_lints/src/rules/duplicate_listener.dart';
library;

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

import 'package:mz_lints/src/utils/target_name.dart';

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
/// statement immediately before the duplicate registration. Inside
/// `didUpdateWidget`, `widget.` receiver references are rewritten to the
/// method's actual formal parameter name (e.g. `oldWidget.` or `old.`); inside
/// other methods such as `initState`, `widget.` is preserved.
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
    final node = this.node;
    if (node is! MethodInvocation) return;

    final methodName = node.methodName.name;
    if (methodName != 'addListener' && methodName != 'addStatusListener') {
      return;
    }

    final target = node.realTarget;
    final args = node.argumentList.arguments;
    if (args.isEmpty) return;

    final callback = args.first;
    String? callbackName;
    if (callback is SimpleIdentifier) {
      callbackName = callback.name;
    } else if (callback is PrefixedIdentifier) {
      callbackName = '${callback.prefix.name}.${callback.identifier.name}';
    } else if (callback is PropertyAccess) {
      callbackName = getTargetName(callback);
    }
    if (callbackName == null) return;

    final targetStr = getTargetName(target);
    if (targetStr == null) return;

    // Only rewrite `widget.` -> `<didUpdateWidgetParam>.` inside
    // `didUpdateWidget` (never inside `initState` or other methods).
    final enclosingMethod = node.thisOrAncestorOfType<MethodDeclaration>();
    var removeTargetStr = targetStr;
    if (enclosingMethod != null &&
        enclosingMethod.name.lexeme == 'didUpdateWidget' &&
        targetStr.startsWith('widget.')) {
      final oldParam =
          enclosingMethod.parameters?.parameters.firstOrNull?.name?.lexeme;
      if (oldParam != null && oldParam.isNotEmpty) {
        removeTargetStr = targetStr.replaceFirst('widget.', '$oldParam.');
      }
    }

    final unwrappedTarget = unwrapTarget(target);
    final targetType = unwrappedTarget?.staticType;
    final access =
        targetType != null &&
            targetType.nullabilitySuffix == NullabilitySuffix.question
        ? '?.'
        : '.';

    final removeMethod = methodName == 'addStatusListener'
        ? 'removeStatusListener'
        : 'removeListener';

    final statement = node.thisOrAncestorOfType<ExpressionStatement>();
    if (statement == null) return;

    final lineStart = _getLineStart(statement.offset);
    final indent = unitResult.content.substring(lineStart, statement.offset);

    await builder.addDartFileEdit(file, (builder) {
      builder.addInsertion(statement.offset, (builder) {
        builder.write('$removeTargetStr$access$removeMethod($callbackName);');
        builder.writeln();
        builder.write(indent);
      });
    });
  }

  int _getLineStart(int offset) {
    final content = unitResult.content;
    var lineStart = offset;
    while (lineStart > 0 && content[lineStart - 1] != '\n') {
      lineStart--;
    }
    return lineStart;
  }
}
