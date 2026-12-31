---
name: mz-hierarchy
description: >-
  Use when building, optimizing, styling, testing, or debugging virtualized 2D
  org charts and hierarchy trees with package:mz_hierarchy: pure-widgets
  MzHierarchyView<T> / MzHierarchyView.indexed (zero Material/Cupertino
  coupling, direct domain objects T with keyOf & parentKeyOf), pure-Dart O(N)
  Buchheim-Walker MzHierarchyLayoutEngine (topDown, leftRight, compact 1/2-col
  spine, RTL, multi-root forests, cycle breaking, assistants, dashed matrix
  edges, variable nodeSizeBuilder), 120 FPS MzHierarchyController (panBy,
  zoomAt, panAndZoomAt, zoomBySmooth, logarithmic zoomTo/fitToScreen/centerOn/
  resetView), cached canvas connectors & low-zoom LOD, progressive mount
  pacing, drag-to-reparent, keyboard tree navigation, and lazy
  MzHierarchySemantics / MzHierarchyExpandToggle QA semantics.
---

# `mz_hierarchy` — Virtualized 2D Org Charts & Hierarchies

Import `package:mz_hierarchy/mz_hierarchy.dart` (pure `flutter/widgets.dart` —
zero Material or Cupertino imports). Callers pass domain objects `T` directly
without `Node`/`Edge` wrappers.

## Core API

- **`MzHierarchyView<T>` / `MzHierarchyView<T>.indexed`**:
  - Required: `items` (or `itemCount` + `itemAt`), `keyOf`, `parentKeyOf`,
    `nodeBuilder(context, item, MzHierarchyNodeInfo info)`.
  - Orientations: `MzHierarchyOrientation.topDown`, `.leftRight`, `.compact`
    (hybrid enterprise spine stacking leaf groups ≥ `compactThreshold` in
    `compactColumns` `1` or `2`).
  - Org-chart extras: `isAssistant`, `secondaryParentKeysOf` (dashed matrix
    edges), `nodeSize` / `nodeSizeBuilder`, `textDirection` (RTL),
    `expandedKeys` + `onToggleExpand` (or uncontrolled `initialExpandDepth`),
    `selectedKeys`, `focusedKey`, `onNodeTap`, `onReparent` / `canReparent`.
  - Performance: `cacheExtent`, `lodThreshold` (default `0.30`; `0` disables
    LOD), `lodColorBuilder`.
- **`MzHierarchyController`** (dispose when created manually):
  - Camera mutations: `panBy`, `zoomAt`, `panAndZoomAt` (atomic pinch),
    `zoomBySmooth` (120 Hz damped wheel/trackpad zoom), and logarithmically
    interpolated `zoomTo`, `fitToScreen`, `centerOn`, `resetView`.
  - Compound rapid toolbar/keyboard zoom steps via
    `controller.zoomTo(controller.targetZoomScale * 1.25)`.
  - Coordinates & metrics: `worldToViewport`, `viewportToWorld`, `contentBounds`,
    `nodeRectOf`, `mountedNodeCount`, `isLodActive`.
- **Styling & Semantics**:
  - `MzHierarchyStyle` (`edgeStyle: orthogonal | rounded | bezier`, stroke
    widths, corner radii, LOD colors, drop-target ring, `backgroundColor` with
    sentinel-safe `copyWith`).
  - `MzHierarchySemantics` + `MzHierarchySemanticsResolver` (reusing
    `MzSemanticsResolver` from `mz_slivers`) targeting
    `MzHierarchyViewportTarget`, `MzHierarchyNodeTarget`, and
    `MzHierarchyToggleTarget` (via `MzHierarchyExpandToggle`).

## Minimal Example

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

class Person {
  const Person({required this.id, required this.name, this.managerId});
  final String id;
  final String name;
  final String? managerId;
}

Widget buildOrgChart(
  List<Person> people,
  MzHierarchyController controller,
) => MzHierarchyView<Person>(
  items: people,
  controller: controller,
  keyOf: (p) => p.id,
  parentKeyOf: (p) => p.managerId,
  orientation: MzHierarchyOrientation.compact,
  nodeBuilder: (context, person, info) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xFFFFFFFF),
      border: Border.all(
        color: info.isSelected
            ? const Color(0xFF2563EB)
            : const Color(0xFFCBD5E1),
      ),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Center(child: Text(person.name)),
  ),
);
```
