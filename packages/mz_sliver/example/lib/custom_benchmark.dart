import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:mz_sliver_example/benchmark/custom_heap.dart';
import 'package:mz_sliver_example/benchmark/custom_rendering.dart';

@JS('mzRunSliverFrames')
external set _renderRun(JSFunction function);
@JS('mzDisposeSliverRendering')
external set _renderDispose(JSFunction function);
@JS('mzRunLifecycleSoak')
external set _heapRun(JSFunction function);
@JS('mzReadLifecycleProbes')
external set _heapRead(JSFunction function);
@JS('mzRetainLifecycleControls')
external set _heapRetain(JSFunction function);
@JS('mzReleaseLifecycleControls')
external set _heapRelease(JSFunction function);
@JS('mzDisposeSliverHeap')
external set _heapDispose(JSFunction function);
@JS('performance.mark')
external void _mark(JSString name);

/// Separate release host; no instrumentation enters the normal playground.
Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final host = GlobalKey<_HostState>();
  runApp(_Host(key: host));
  await binding.endOfFrame;
  final requested = Uri.base.queryParameters['sliverProfile'] ?? 'rich-list';
  final profile = SliverBenchmarkProfile.values.firstWhere(
    (profile) => profile.label == requested,
    orElse: () => throw ArgumentError.value(requested, 'sliverProfile'),
  );
  SliverRenderingFixture? rendering;
  SliverRenderingFixture renderingOwner() =>
      rendering ??= SliverRenderingFixture(
        present: (child) => host.currentState!.present(child),
        frame: () => binding.endOfFrame,
        profile: profile,
        observe: Uri.base.queryParameters['sliverObserve'] != 'false',
        mark: (name) => _mark(name.toJS),
      );
  SliverHeapFixture? heap;
  SliverHeapFixture heapOwner() => heap ??= SliverHeapFixture(
    present: (child) => host.currentState!.present(child),
    frame: () => binding.endOfFrame,
  );
  _renderRun =
      ((JSNumber count) => renderingOwner()
              .run(count.toDartInt)
              .then((result) => jsonEncode(result).toJS)
              .toJS)
          .toJS;
  _renderDispose =
      (() => renderingOwner()
              .dispose()
              .then((result) => jsonEncode(result).toJS)
              .toJS)
          .toJS;
  _heapRun =
      ((JSNumber count) => heapOwner()
              .run(count.toDartInt)
              .then((result) => jsonEncode(result).toJS)
              .toJS)
          .toJS;
  _heapRead = (() => jsonEncode(heapOwner().readProbes()).toJS).toJS;
  _heapRetain = ((JSNumber count) {
    final retained = heapOwner().retainControls(count.toDartInt);
    return (retained['retained_control_bytes']! as int).toJS;
  }).toJS;
  _heapRelease = (() => heapOwner().releaseControls()).toJS;
  _heapDispose =
      (() => heapOwner()
              .dispose()
              .then((result) => jsonEncode(result).toJS)
              .toJS)
          .toJS;
}

class _Host extends StatefulWidget {
  const _Host({super.key});
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  Widget _child = const SizedBox.shrink();
  Future<void> present(Widget child) async {
    setState(() => _child = child);
    await WidgetsBinding.instance.endOfFrame;
  }

  @override
  Widget build(BuildContext context) => _child;
}
