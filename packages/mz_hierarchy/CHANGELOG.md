## Unreleased

* **Breaking:** `MzHierarchyController.updateLayout` takes the `vsync` of its
  view, and `applyLayoutAnchorShift` is removed: the controller keeps the camera
  in place by itself.
* The chart follows callbacks for bosses, sizes, colors and expanded people that
  answer differently than before. `MzHierarchyLayoutEngine.compute` takes the
  `previous` layout and returns it when every answer is the same.
* What you look at stays in place whenever the layout changes: after a toggle by
  a button of the app, with new data and during a camera animation. When people
  in view leave, the nearest one who stays holds the camera.
* When zoomed out, a tap finds everybody in view, and so does a screen reader, not
  only the first 200 people. Right clicks, pinches and drags no longer open
  somebody.
* Listeners hear once of the end of every camera movement. A wheel pan followed
  by a wheel zoom, and an animation cut short by a zoom at the limit, never ended.
* **CLH-23:** Anchor expand/collapse transitions to the toggled node's viewport
  coordinate so wide charts never teleport off-screen on toggle.
* **CLH-24 & CLH-25:** Mount cards progressively during live pan drags, raise
  snapshot resolution caps to preserve DPR sharpness, and keep dynamic card
  state repainting live.
* **CLH-29 / PERF-4:** Clip and dash secondary/matrix edges strictly within
  `visibleWorldRect` with zoom-adaptive dash density instead of pre-extracting
  global paths.
* **CLH-30:** Support spatial tap hit-testing and fallback node semantics
  below `lodThreshold`.
* **CLH-26:** Yield keyboard shortcuts (`0`, `-`, `=`, arrows, `Space`, `Enter`)
  when an `EditableText` inside a node card holds primary focus.
* **CLH-27 & CLH-28:** Sync layout immediately on controller swap and reset
  gesture state on `detach()`, `attach()`, or disabling pan/zoom mid-drag.
* **CLH-31, CLH-32, CLH-33, API-13, CLH-34:** Allow `fitToScreen` to fit wide
  charts cleanly, track collapsed keys as a deny-list in expand-all mode, avoid
  unnecessary full O(N) relayouts on inline callback rebuilds, validate
  positive `nodeSize` in `MzHierarchyView.indexed`, and preserve remaining view
  attachment when closing one of two views sharing a controller.
* Refactored `MzHierarchyLayoutEngine.compute` into focused internal phases
  (`API-18`) and updated `mz_slivers` constraint to `^0.3.0`.

## 0.1.0

* Initial release of `mz_hierarchy`.
* Pure-Dart O(N) Buchheim-Walker tree layout engine with `topDown`, `leftRight`,
  and enterprise `compact` hybrid spine orientations.
* Multi-root forest support, cycle breaking, orphan promotion, assistant nodes,
  and dashed secondary/matrix reporting edges.
* Custom `RenderObject` virtualized 2D pan/zoom viewport with GPU
  `TransformLayer`-only layout-skip fast path, cached world-space connector
  paths, per-card repaint boundaries, progressive 120 Hz mount pacing across
  LOD transitions, smooth damped wheel/trackpad zoom (`zoomBySmooth`), atomic
  `panAndZoomAt`, and logarithmically interpolated camera animations.
* Bundled consumer AI skill (`skills/mz-hierarchy/SKILL.md`).
* Full keyboard tree navigation, controlled/uncontrolled expand/collapse,
  selection/focus hooks, optional drag-to-reparent intent, and lazy
  `MzSemanticsResolver` accessibility integration.
