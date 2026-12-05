import 'dart:typed_data';

import 'package:mz_table_example/data/file_saver_stub.dart'
    if (dart.library.js_interop) 'package:mz_table_example/data/file_saver_web.dart'
    as platform;

/// Saves exported tables as files: a browser download on the web, nothing
/// elsewhere (the export page then shows the content instead).
abstract final class FileSaver {
  /// Whether [save] can hand files to the user on this platform.
  static bool get canSave => platform.canSave;

  /// Offers [bytes] as a download named [name] of [mimeType].
  static void save(String name, Uint8List bytes, String mimeType) =>
      platform.save(name, bytes, mimeType);
}
