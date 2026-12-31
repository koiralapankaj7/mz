import 'package:flutter/material.dart';
import 'package:mz_collection_example/shell/feature_catalog.dart';
import 'package:mz_collection_example/shell/gallery_home.dart';

/// The feature gallery: one page per mz_collection feature.
class GalleryApp extends StatefulWidget {
  const GalleryApp({this.initialPage, super.key});

  /// Id of the page shown first (defaults to the first catalog entry).
  final String? initialPage;

  @override
  State<GalleryApp> createState() => _GalleryAppState();
}

class _GalleryAppState extends State<GalleryApp> {
  ThemeMode _mode = ThemeMode.light;
  TextDirection _direction = TextDirection.ltr;
  var _textScale = 1.0;

  ThemeData _theme(Brightness brightness) => ThemeData(
    colorSchemeSeed: Colors.indigo,
    brightness: brightness,
    visualDensity: VisualDensity.compact,
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'mz_collection gallery',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: _mode,
      builder: (context, child) => Directionality(
        textDirection: _direction,
        child: MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(_textScale)),
          child: child!,
        ),
      ),
      home: GalleryHome(
        catalog: featureCatalog,
        initialPage: widget.initialPage,
        isDark: _mode == ThemeMode.dark,
        onToggleTheme: () => setState(
          () => _mode = _mode == ThemeMode.dark
              ? ThemeMode.light
              : ThemeMode.dark,
        ),
        direction: _direction,
        onToggleDirection: () => setState(
          () => _direction = _direction == TextDirection.ltr
              ? TextDirection.rtl
              : TextDirection.ltr,
        ),
        textScale: _textScale,
        onTextScale: (value) => setState(() => _textScale = value),
      ),
    );
  }
}
