// The app frame most widget tests pump around their slivers.

// ignore_for_file: public_member_api_docs

import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:material_ui/material_ui.dart';

/// [slivers] in a [CustomScrollView] inside a [MaterialApp].
///
/// With a [width] or a [height], the scroll view sits in a box of that size
/// at [alignment] (the top-left corner by default), so positions in the
/// test are the box's; otherwise it fills the test view. [scaffold] puts
/// it in a [Scaffold] body (a [Material] for ink and the reorder proxy).
/// The scroll view's own settings pass through.
Widget testHost(
  List<Widget> slivers, {
  ScrollController? controller,
  Axis axis = Axis.vertical,
  bool reverse = false,
  double? cacheExtent,
  Key? center,
  double anchor = 0,
  bool shrinkWrap = false,
  double? width,
  double? height,
  AlignmentGeometry alignment = Alignment.topLeft,
  bool scaffold = false,
  ThemeData? theme,
}) {
  Widget body = CustomScrollView(
    controller: controller,
    scrollDirection: axis,
    reverse: reverse,
    scrollCacheExtent: cacheExtent == null
        ? null
        : rendering.ScrollCacheExtent.pixels(cacheExtent),
    center: center,
    anchor: anchor,
    shrinkWrap: shrinkWrap,
    slivers: slivers,
  );
  if (width != null || height != null) {
    body = Align(
      alignment: alignment,
      child: SizedBox(width: width, height: height, child: body),
    );
  }
  if (scaffold) body = Scaffold(body: body);
  return MaterialApp(theme: theme, home: body);
}
