/// @docImport 'package:mz_table/src/clipboard/mz_table_clipboard.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/src/columns/mz_column_menu.dart' show mzPlaceMenu;
import 'package:mz_table/src/context_menu/mz_table_context_menu.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/material/mz_material_table_slots.dart'
    show MzMaterialMenuEntry, MzMaterialMenuPanel;

/// A Material context menu for rows of an [MzTable] or [MzSliverTable].
///
/// The default constructor builds an [AdaptiveTextSelectionToolbar] anchored
/// at [MzTableContextMenuDetails.anchor], prepending a localized Copy action
/// (when [MzTableClipboard] is enabled) and any
/// [MzTableContextMenuDetails.rowActions] before [buttonItems]. On iOS and
/// macOS, disabled items (those with a `null` `onPressed` callback) are dimmed
/// to 38% opacity. Renders [SizedBox.shrink] when no items are present.
///
/// [MzTableMaterialContextMenu.popup] renders a Material popup menu panel
/// styled from the ambient [PopupMenuTheme] instead, grouping Copy and row
/// actions as the first section followed by [sections] separated by dividers,
/// and animating with [MzTableContextMenuDetails.animation]
/// ([MzSliverTable.contextMenuAnimationStyle]).
///
/// ```dart
/// MzTable.builder(
///   rowCount: orders.length,
///   rowKey: (i) => orders[i].id,
///   columns: columns,
///   clipboard: const MzTableClipboard(),
///   contextMenuBuilder: (context, details) => MzTableMaterialContextMenu(
///     details: details,
///     buttonItems: [
///       ContextMenuButtonItem(
///         label: 'Open',
///         onPressed: () {
///           details.hide();
///           open(orderById[details.rowKey]!);
///         },
///       ),
///     ],
///   ),
/// )
/// ```
///
/// Exported from `package:mz_table/material.dart` to keep core table widgets
/// free of Material dependencies.
///
/// See also:
///
///  * [MzTableContextMenuDetails], the anchor, row metadata, and built-in
///    actions supplied to [MzSliverTable.contextMenuBuilder].
///  * [AdaptiveTextSelectionToolbar], the adaptive toolbar used by the default
///    constructor.
class MzTableMaterialContextMenu extends StatelessWidget {
  /// Creates an [MzTableMaterialContextMenu] rendered as an
  /// [AdaptiveTextSelectionToolbar] for [details], appending [buttonItems]
  /// after Copy and any row swipe actions.
  const MzTableMaterialContextMenu({
    required this.details,
    this.buttonItems = const [],
    super.key,
  }) : sections = const [],
       _popup = false;

  /// Creates an [MzTableMaterialContextMenu] rendered as a Material popup menu
  /// panel anchored at [MzTableContextMenuDetails.anchor].
  ///
  /// Places Copy and [MzTableContextMenuDetails.rowActions] in the first
  /// section followed by non-empty groups from [sections], separated by
  /// dividers. Focuses the first enabled entry automatically, supports arrow
  /// navigation, calls [MzTableContextMenuDetails.hide] before running the
  /// chosen item's callback, and animates using
  /// [MzTableContextMenuDetails.animation]. Requires [MaterialLocalizations]
  /// in scope.
  const MzTableMaterialContextMenu.popup({
    required this.details,
    this.sections = const [],
    super.key,
  }) : buttonItems = const [],
       _popup = true;

  /// The anchor, row index, row key, built-in actions, and animation provided
  /// by [MzSliverTable.contextMenuBuilder].
  final MzTableContextMenuDetails details;

  /// The additional menu buttons shown after Copy and row swipe actions when
  /// using the default constructor.
  final List<ContextMenuButtonItem> buttonItems;

  /// The grouped menu entries shown after Copy and row swipe actions when
  /// using [MzTableMaterialContextMenu.popup].
  ///
  /// Empty inner lists are omitted; non-empty groups are separated by
  /// dividers.
  final List<List<ContextMenuButtonItem>> sections;

  final bool _popup;

  List<ContextMenuButtonItem> _baseItems(
    BuildContext context, {
    bool hide = false,
  }) => [
    if (details.copy case final copy?)
      ContextMenuButtonItem(
        type: ContextMenuButtonType.copy,
        label: MzTableLocalizations.of(context).copy,
        onPressed: hide
            ? () {
                details.hide();
                copy();
              }
            : copy,
      ),
    for (final a in details.rowActions)
      ContextMenuButtonItem(
        label: a.label,
        onPressed: () {
          if (hide) details.hide();
          a.onPressed(details.index);
        },
      ),
  ];

  Widget _buildPopup(BuildContext context) {
    assert(
      debugCheckHasMaterialLocalizations(context),
      'MzTableMaterialContextMenu.popup needs MaterialLocalizations',
    );
    MzMaterialMenuEntry entry(ContextMenuButtonItem item) => (
      label:
          item.label ??
          (item.type == ContextMenuButtonType.custom
              ? item.type.name
              : AdaptiveTextSelectionToolbar.getButtonLabel(context, item)),
      enabled: item.onPressed != null,
      onChosen: () {
        details.hide();
        item.onPressed?.call();
      },
    );
    final shown = [
      for (final section in [_baseItems(context), ...sections])
        if (section.isNotEmpty) [for (final item in section) entry(item)],
    ];
    // No entries: no panel.
    if (shown.isEmpty) return const SizedBox.shrink();
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    return mzPlaceMenu(
      overlay.globalToLocal(details.anchor),
      MzMaterialMenuPanel(
        animation: details.animation,
        // As showMenu names its menu.
        label: switch (defaultTargetPlatform) {
          TargetPlatform.iOS || TargetPlatform.macOS => null,
          _ => MaterialLocalizations.of(context).popupMenuLabel,
        },
        sections: shown,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_popup) return _buildPopup(context);
    final items = [..._baseItems(context, hide: true), ...buttonItems];
    if (items.isEmpty) return const SizedBox.shrink();
    final buttons = AdaptiveTextSelectionToolbar.getAdaptiveButtons(
      context,
      items,
    ).toList();
    final needsDim = switch (Theme.of(context).platform) {
      TargetPlatform.macOS || TargetPlatform.iOS => true,
      _ => false,
    };
    return AdaptiveTextSelectionToolbar(
      anchors: TextSelectionToolbarAnchors(primaryAnchor: details.anchor),
      children: [
        for (var i = 0; i < buttons.length; i++)
          if (needsDim && items[i].onPressed == null)
            Opacity(opacity: 0.38, child: buttons[i])
          else
            buttons[i],
      ],
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('details', details))
      ..add(
        IterableProperty(
          'buttonItems',
          buttonItems,
          defaultValue: const <ContextMenuButtonItem>[],
        ),
      )
      ..add(
        IterableProperty(
          'sections',
          sections,
          defaultValue: const <List<ContextMenuButtonItem>>[],
        ),
      )
      ..add(FlagProperty('popup', value: _popup, ifTrue: 'popup'));
  }
}
