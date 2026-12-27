## 0.2.0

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
* `fitToScreen` shows all of a chart that needs less than `minScale`, also when it
  flies there from closer by. It stopped at `minScale`.
* Listeners hear once of the end of every camera movement. A wheel pan followed
  by a wheel zoom, and an animation cut short by a zoom at the limit, never ended.
* **Breaking:** the package needs Dart 3.13 and Flutter 3.47, as `mz_slivers`
  does. Run `flutter pub get` after the update.
* **Breaking:** `updateViewportMetrics` takes the `vsync` of its view, as
  `updateLayout` does.
* **Breaking:** `nodeSize` and `cacheExtent` must be finite, and `nodeSize` more
  than zero. The error names the value.
* Two charts can share a controller: each keeps its own size, cards and camera
  movements, and goes on when the other one leaves.
* Cards show at once while you drag, pinch or turn the wheel, also when the
  gesture rests, and they are as sharp as the screen. A card whose content changes
  is painted anew.
* Extra lines between people are drawn only where they are in view. Dashes too
  fine to see are drawn as the line they look like, and no longer hang the app
  when zoomed far out.
* When a text field inside a card has the focus, `0`, `-`, `=`, the arrows, Space
  and Enter go to the field.
* Opening or closing a branch in a wide chart no longer moves it out of view.
* `fitToScreen` also fits charts that are much wider than the view. In
  "expand all" people who arrive later are open too.
* Another controller, and pan or zoom switched off in the middle of a drag, count
  at once.
* The widget inspector shows the settings and the state of a chart.
* Requires `mz_slivers` 0.3.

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
