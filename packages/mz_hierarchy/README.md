# mz_hierarchy

A lightweight, 120 FPS virtualized 2D org chart and hierarchy renderer for
Flutter. Built strictly on `package:flutter/widgets.dart` with zero Material or
Cupertino coupling — the application owns its domain objects `T` directly.

## Features

- **Direct domain objects `T`:** Pass `List<T>` or zero-copy indexed accessors
  (`MzHierarchyView.indexed`) with `keyOf`, `parentKeyOf`, and `nodeBuilder`.
- **Pure-Dart $O(N)$ layout engine:** Iterative Buchheim-Walker algorithm with
  `topDown`, `leftRight`, and hybrid `compact` enterprise spine modes,
  multi-root forests, cycle breaking, orphan promotion, staff/assistant cards,
  and dashed secondary/matrix edges.
- **True 120 FPS layout-phase virtualization:** Custom `RenderObject` viewport
  skips `performLayout` completely while panning/zooming inside the cached
  region, caches world-space connector paths, wraps cards in `RepaintBoundary`,
  and progressively paces large mount bursts across LOD transitions with zero
  `setState`.
- **Silky camera physics:** Atomic `panAndZoomAt` pinch gestures, 120 Hz damped
  wheel/trackpad zoom (`zoomBySmooth`), and logarithmically interpolated
  `zoomTo` / `fitToScreen` / `centerOn` / `resetView` animations.
- **Single-pass Canvas connectors & LOD:** Paints `orthogonal`, `rounded`, and
  `bezier` edges directly behind child cards and switches to fast canvas
  rectangles below `lodThreshold`.
- **Keyboard & Accessibility:** Arrow-key tree navigation, `Enter`/`Space`
  activate/expand, `+`/`-`/`0` zoom/fit shortcuts, RTL mirroring, and lazy
  `MzSemanticsResolver` QA/a11y integration.

## Quick Start

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

class Employee {
  const Employee({required this.id, required this.name, this.managerId});
  final String id;
  final String name;
  final String? managerId;
}

Widget buildOrgChart(List<Employee> employees) {
  return MzHierarchyView<Employee>(
    items: employees,
    keyOf: (e) => e.id,
    parentKeyOf: (e) => e.managerId,
    orientation: MzHierarchyOrientation.compact,
    nodeBuilder: (context, employee, info) => DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        border: Border.all(
          color: info.isSelected
              ? const Color(0xFF2563EB)
              : const Color(0xFFCBD5E1),
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Center(child: Text(employee.name)),
    ),
  );
}
```
