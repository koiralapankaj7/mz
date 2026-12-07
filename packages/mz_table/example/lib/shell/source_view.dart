import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table_example/shell/gallery_entry.dart';
import 'package:mz_table_example/shell/source_code.dart';
import 'package:syntax_highlight/syntax_highlight.dart';

/// Shows the code behind [entry]'s page: the page with its option panel
/// folded away, the full page, then every example file it uses (data,
/// columns, shared widgets), read from the app's bundled source so it is
/// always the code that runs.
Future<void> showSourceView(BuildContext context, GalleryEntry entry) =>
    showDialog<void>(
      context: context,
      builder: (context) => _SourceDialog(entry: entry),
    );

/// One tab of the code view.
typedef _SourceTab = ({String label, String path, String code});

/// The bundled text at [path], decoded here: `loadString` decodes a large
/// file in another isolate.
Future<String> _load(String path) async =>
    utf8.decode((await rootBundle.load(path)).buffer.asUint8List());

/// Loads the page and the example files it imports, following imports
/// through data and helper files (not the gallery shell).
Future<List<_SourceTab>> _loadTabs(GalleryEntry entry) async {
  final page = await _load(entry.source);
  final tabs = <_SourceTab>[
    (label: 'Table code', path: entry.source, code: foldControls(page)),
    (label: 'Full file', path: entry.source, code: page),
  ];
  final bundled = (await AssetManifest.loadFromAssetBundle(rootBundle))
      .listAssets()
      .toSet();
  final seen = {entry.source};
  final queue = [...localImports(page)];
  while (queue.isNotEmpty) {
    final path = queue.removeAt(0);
    if (!bundled.contains(path) || !seen.add(path)) continue;
    final code = await _load(path);
    tabs.add((label: path.split('/').last, path: path, code: code));
    queue.addAll(localImports(code));
  }
  return tabs;
}

class _SourceDialog extends StatefulWidget {
  const _SourceDialog({required this.entry});

  final GalleryEntry entry;

  @override
  State<_SourceDialog> createState() => _SourceDialogState();
}

class _SourceDialogState extends State<_SourceDialog> {
  late final Future<List<_SourceTab>> _tabs = _loadTabs(widget.entry);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      clipBehavior: Clip.antiAlias,
      child: FutureBuilder(
        future: _tabs,
        builder: (context, snapshot) {
          final tabs = snapshot.data;
          final header = Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 8, 0),
            child: Row(
              children: [
                const Icon(Icons.code),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${widget.entry.title}: source',
                    style: theme.textTheme.titleLarge,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  key: const ValueKey('source-close'),
                  tooltip: 'Close',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          );
          if (tabs == null) {
            return Column(
              children: [
                header,
                Expanded(
                  child: Center(
                    child: snapshot.hasError
                        ? Text('Could not load the source: ${snapshot.error}')
                        : const CircularProgressIndicator(),
                  ),
                ),
              ],
            );
          }
          return DefaultTabController(
            length: tabs.length,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    for (final tab in tabs)
                      Tab(
                        key: ValueKey('source-tab-${tab.label}'),
                        text: tab.label,
                      ),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      for (final tab in tabs)
                        _CodePane(
                          key: ValueKey('${tab.label}/${tab.path}'),
                          tab: tab,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Highlighting for the code view: the Dart grammar and the VS Code
/// light and dark themes, loaded once on first use.
abstract final class _Highlight {
  static Future<void>? _grammar;
  static final _themes = <Brightness, Future<Highlighter>>{};

  static Future<Highlighter> of(Brightness brightness) =>
      _themes[brightness] ??= () async {
        await (_grammar ??= Highlighter.initialize(['dart']));
        return Highlighter(
          language: 'dart',
          theme: await HighlighterTheme.loadForBrightness(brightness),
        );
      }();
}

/// One file: line numbers beside selectable, highlighted code, with its
/// path and a copy button above.
class _CodePane extends StatefulWidget {
  const _CodePane({required this.tab, super.key});

  final _SourceTab tab;

  @override
  State<_CodePane> createState() => _CodePaneState();
}

class _CodePaneState extends State<_CodePane> {
  static const _style = TextStyle(
    fontFamily: 'GalleryMono',
    fontSize: 13,
    height: 1.5,
  );

  final _vertical = ScrollController();
  final _horizontal = ScrollController();
  Brightness? _brightness;
  TextSpan? _span;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (brightness == _brightness) return;
    _brightness = brightness;
    _Highlight.of(brightness).then((highlighter) {
      if (!mounted || _brightness != brightness) return;
      setState(() => _span = highlighter.highlight(widget.tab.code));
    }).ignore();
  }

  @override
  void dispose() {
    _vertical.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = widget.tab.code;
    final lines = '\n'.allMatches(code).length + 1;
    final numbers = [for (var i = 1; i <= lines; i++) '$i'].join('\n');
    final muted = theme.colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${widget.tab.path} · $lines lines',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton.icon(
                key: const ValueKey('source-copy'),
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('Copy'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: code));
                  if (!context.mounted) return;
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    SnackBar(content: Text('Copied ${widget.tab.label}')),
                  );
                },
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ColoredBox(
            color: theme.colorScheme.surfaceContainerLowest,
            child: Scrollbar(
              controller: _vertical,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _vertical,
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: 12,
                        end: 16,
                      ),
                      child: ExcludeSemantics(
                        child: Text(
                          numbers,
                          textAlign: TextAlign.end,
                          style: _style.copyWith(color: muted),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Scrollbar(
                        controller: _horizontal,
                        child: SingleChildScrollView(
                          controller: _horizontal,
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsetsDirectional.only(end: 24),
                          // Source reads left to right in either direction.
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: SelectableText.rich(
                              TextSpan(
                                style: _style.copyWith(
                                  color: theme.colorScheme.onSurface,
                                ),
                                children: [_span ?? TextSpan(text: code)],
                              ),
                              key: const ValueKey('source-code'),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
