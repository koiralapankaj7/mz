import 'package:flutter/foundation.dart';

/// A file or folder for the item-tree pages: [parentId] is null for roots.
@immutable
class FileEntry {
  const FileEntry({
    required this.id,
    required this.parentId,
    required this.name,
    required this.isFolder,
    this.size = 0,
  });

  final String id;
  final String? parentId;
  final String name;
  final bool isFolder;
  final int size;

  FileEntry copyWith({String? name, int? size}) => FileEntry(
    id: id,
    parentId: parentId,
    name: name ?? this.name,
    isFolder: isFolder,
    size: size ?? this.size,
  );

  /// The same entry moved under [parentId] (null makes it a root).
  FileEntry movedTo(String? parentId) => FileEntry(
    id: id,
    parentId: parentId,
    name: name,
    isFolder: isFolder,
    size: size,
  );

  @override
  String toString() => 'FileEntry($id, $name)';
}
