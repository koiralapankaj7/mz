/// @docImport 'package:mz_table/src/clipboard/mz_table_clipboard.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/src/columns/mz_column_menu.dart' show mzPlaceMenu;
import 'package:mz_table/src/context_menu/mz_table_context_menu.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/material/mz_material_table_slots.dart'
    show MzMaterialMenuEntry, MzMaterialMenuPanel;

/// The platform's context menu for a row of a table, as
/// [AdaptiveTextSelectionToolbar.editableText] is a `TextField`'s: Copy
/// (with [MzTableClipboard]; labeled [MzTableLocalizations.copy]), the
/// row's swipe actions ([MzTableContextMenuDetails.rowActions]) and
/// [buttonItems], at the menu's anchor.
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
///           // By the row's key: rows may move under the open menu.
///           open(orderById[details.rowKey]!);
///         },
///       ),
///     ],
///   ),
/// )
/// ```
///
/// [MzTableMaterialContextMenu.popup] is a Material popup menu instead:
/// the ambient [PopupMenuTheme]'s panel, growing as a popup menu does
/// with the table's `contextMenuAnimationStyle`.
///
/// Kept apart from the widgets-only table, in the Material layer
/// (`package:mz_table/material.dart`).
class MzTableMaterialContextMenu extends StatelessWidget {
  /// The menu of [details], with [buttonItems] after Copy.
  const MzTableMaterialContextMenu({
    required this.details,
    this.buttonItems = const [],
    super.key,
  }) : sections = const [],
       _popup = false;

  /// The menu of [details] as a Material popup menu at its anchor: Copy
  /// and the row's swipe actions, then [sections], a divider between each
  /// group. The first enabled entry takes the focus and the arrows move
  /// it; a chosen entry closes the menu, then runs. It grows from its
  /// top-end corner and its entries fade in one after another as
  /// [MzTableContextMenuDetails.animation] runs, as a popup menu's do.
  const MzTableMaterialContextMenu.popup({
    required this.details,
    this.sections = const [],
    super.key,
  }) : buttonItems = const [],
       _popup = true;

  /// Where and for what row the menu opened
  /// ([MzSliverTable.contextMenuBuilder]).
  final MzTableContextMenuDetails details;

  /// The app's items, after Copy.
  final List<ContextMenuButtonItem> buttonItems;

  /// The app's entries of a [MzTableMaterialContextMenu.popup], in groups
  /// after Copy and the row's actions.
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
