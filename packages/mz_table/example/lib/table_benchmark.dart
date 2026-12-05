import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:mz_table_example/benchmark/table_heap.dart';

@JS('mzRunLifecycleSoak')
external set _heapRun(JSFunction function);
@JS('mzReadLifecycleProbes')
external set _heapRead(JSFunction function);
@JS('mzRetainLifecycleControls')
external set _heapRetain(JSFunction function);
@JS('mzReleaseLifecycleControls')
external set _heapRelease(JSFunction function);
@JS('mzDisposeTableHeap')
external set _heapDispose(JSFunction function);

/// Separate release web host for calibrated `mz_table` Chrome heap soaks;
/// no instrumentation enters the normal gallery (`main.dart`).
Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final host = GlobalKey<_HostState>();
  runApp(_Host(key: host));
  await binding.endOfFrame;
  TableHeapFixture? heap;
  TableHeapFixture heapOwner() => heap ??= TableHeapFixture(
    present: (child) => host.currentState!.present(child),
    frame: () => binding.endOfFrame,
  );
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
