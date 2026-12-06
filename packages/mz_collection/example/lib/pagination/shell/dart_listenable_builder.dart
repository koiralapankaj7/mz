import 'package:flutter/widgets.dart';
import 'package:listen/listen.dart' as dart;

/// Rebuilds when any of the pure-Dart [sources] notify.
///
/// The pagination library's PageStore, Paginator and PaginationState are
/// `package:listen` listenables (no Flutter dependency), so they cannot be
/// passed to Flutter's ListenableBuilder directly. This widget subscribes
/// while mounted and never owns the sources.
class DartListenableBuilder extends StatefulWidget {
  /// Creates the builder.
  const DartListenableBuilder({
    required this.sources,
    required this.builder,
    super.key,
  });

  /// Caller-owned sources.
  final List<dart.Listenable> sources;

  /// Builds the subtree.
  final WidgetBuilder builder;

  @override
  State<DartListenableBuilder> createState() => _DartListenableBuilderState();
}

class _DartListenableBuilderState extends State<DartListenableBuilder> {
  late List<dart.Listenable> _sources;

  void _changed() {
    if (mounted) setState(() {});
  }

  void _attach() {
    _sources = List.of(widget.sources);
    for (final source in _sources) {
      source.addListener(_changed);
    }
  }

  void _detach() {
    for (final source in _sources) {
      source.removeListener(_changed);
    }
  }

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(DartListenableBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    _detach();
    _attach();
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
