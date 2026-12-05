import 'package:flutter/material.dart';
import 'package:mz_sliver_example/shell/gallery_catalog.dart';
import 'package:mz_sliver_example/shell/gallery_nav.dart';
import 'package:mz_sliver_example/shell/gallery_page_spec.dart';
import 'package:mz_sliver_example/shell/gallery_settings.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';
import 'package:mz_sliver_example/shell/gallery_toolbar.dart';

/// The mz_sliver feature gallery: every page of [galleryPages] behind a
/// searchable navigation list, with global theme, direction, text scale and
/// sample-size options.
class GalleryApp extends StatefulWidget {
  /// Creates the app. Pass [settings] to control the options (tests use
  /// small sample sizes) and [initialPageId] to open a page directly.
  const GalleryApp({super.key, this.settings, this.initialPageId});

  /// Options; created internally when null.
  final GallerySettings? settings;

  /// The page shown first; the first catalog page when null.
  final String? initialPageId;

  @override
  State<GalleryApp> createState() => _GalleryAppState();
}

class _GalleryAppState extends State<GalleryApp> {
  GallerySettings? _owned;

  GallerySettings get _settings =>
      widget.settings ?? (_owned ??= GallerySettings());

  @override
  void dispose() {
    _owned?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GalleryScope(
    settings: _settings,
    child: ListenableBuilder(
      listenable: _settings,
      builder: (context, _) => MaterialApp(
        title: 'mz_sliver gallery',
        debugShowCheckedModeBanner: false,
        themeMode: _settings.themeMode,
        theme: buildGalleryTheme(Brightness.light, _settings.seedColor),
        darkTheme: buildGalleryTheme(Brightness.dark, _settings.seedColor),
        builder: (context, child) => Directionality(
          textDirection: _settings.direction,
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(_settings.textScale)),
            child: child!,
          ),
        ),
        home: GalleryHome(initialPageId: widget.initialPageId),
      ),
    ),
  );
}

/// Navigation plus the open page: side by side when wide, a list that
/// pushes pages when narrow.
class GalleryHome extends StatefulWidget {
  /// Creates the home screen.
  const GalleryHome({super.key, this.initialPageId});

  /// The page shown first.
  final String? initialPageId;

  @override
  State<GalleryHome> createState() => _GalleryHomeState();
}

class _GalleryHomeState extends State<GalleryHome> {
  late GalleryPageSpec _selected = _initialPage();

  GalleryPageSpec _initialPage() {
    final requested =
        widget.initialPageId ??
        Uri.base.queryParameters['page'] ??
        Uri.base.fragment.replaceFirst(RegExp('^/+'), '');
    if (requested.isNotEmpty) {
      for (final page in galleryPages) {
        if (page.id == requested) return page;
      }
    }
    return galleryPages.first;
  }

  void _open(BuildContext context, GalleryPageSpec page, {required bool wide}) {
    if (wide) {
      setState(() => _selected = page);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: Text(page.title),
            actions: const [GalleryToolbar()],
          ),
          body: KeyedSubtree(
            key: ValueKey('page:${page.id}'),
            child: page.builder(context),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 900;
      final nav = GalleryNav(
        pages: galleryPages,
        selectedId: wide ? _selected.id : null,
        onSelect: (page) => _open(context, page, wide: wide),
      );
      return Scaffold(
        appBar: AppBar(
          title: Text(wide ? 'mz_sliver · ${_selected.title}' : 'mz_sliver'),
          actions: const [GalleryToolbar()],
        ),
        body: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 300, child: FocusTraversalGroup(child: nav)),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: FocusTraversalGroup(
                      child: KeyedSubtree(
                        key: ValueKey('page:${_selected.id}'),
                        child: _selected.builder(context),
                      ),
                    ),
                  ),
                ],
              )
            : nav,
      );
    },
  );
}
