import 'dart:typed_data';

/// No downloads outside the browser.
bool get canSave => false;

/// Does nothing outside the browser.
void save(String name, Uint8List bytes, String mimeType) {}
