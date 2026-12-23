/// @docImport 'package:mz_lints/src/rules/controller_listen_in_callback.dart';
library;

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

/// A quick fix producer that adds `listen: false` to inherited controller
/// lookup calls inside callbacks.
///
/// Triggered by [ControllerListenInCallback] when a lookup with a `bool listen`
/// parameter (such as `ControllerProvider.of`, `CVController.of`,
/// `CollectionView.of`, or `Controller.ofType`) is called from a callback
/// without `listen: false`.
///
/// Before fix:
///
/// ```dart
/// onPressed: () {
///   final ctrl = ControllerProvider.of<MyController>(context);
/// }
/// ```
///
/// After fix:
///
/// ```dart
/// onPressed: () {
///   final ctrl = ControllerProvider.of<MyController>(context, listen: false);
/// }
/// ```
///
/// See also:
///
/// * [ControllerListenInCallback], which reports the diagnostic fixed by this
///   producer.
class AddListenFalse extends ResolvedCorrectionProducer {
  static const _fixKind = FixKind(
    'mz_lints.fix.addListenFalse',
    50, // priority
    "Add 'listen: false'",
  );

  static const _multiFixKind = FixKind(
    'mz_lints.fix.addListenFalse.multi',
    50,
    "Add 'listen: false' to all Controller lookups in callbacks",
  );

  /// Creates an [AddListenFalse] fix producer.
  AddListenFalse({required super.context});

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
    final MethodInvocation invocation;
    if (node is MethodInvocation) {
      invocation = node;
    } else if (node is SimpleIdentifier && node.parent is MethodInvocation) {
      invocation = node.parent! as MethodInvocation;
    } else {
      return;
    }

    final args = invocation.argumentList;
    final rightParen = args.rightParenthesis;

    NamedExpression? existingListenArg;
    for (final arg in args.arguments) {
      if (arg is NamedExpression && arg.name.label.name == 'listen') {
        existingListenArg = arg;
        break;
      }
    }

    await builder.addDartFileEdit(file, (builder) {
      if (existingListenArg != null) {
        final expr = existingListenArg.expression;
        builder.addSimpleReplacement(
          SourceRange(expr.offset, expr.length),
          'false',
        );
      } else if (args.arguments.isEmpty) {
        builder.addSimpleInsertion(rightParen.offset, 'listen: false');
      } else {
        final lastArg = args.arguments.last;
        builder.addSimpleInsertion(lastArg.end, ', listen: false');
      }
    });
  }
}
