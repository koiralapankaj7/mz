import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/fake_backend.dart';
import 'package:mz_collection_example/data/file_entry.dart';

/// A fake lazy file-system API for the lazy tree page.
///
/// Folders `root-0..` each hold [childrenPerFolder] entries; every fourth
/// child is a folder again (to [maxDepth]). Nothing is sent before it is
/// asked for: the root request returns root folders, a request with
/// `extra['nodeId']` returns one page of that folder's children. Folders
/// come with a child hint so they are expandable before loading.
class FolderServer extends FakeBackend {
  FolderServer({
    this.rootCount = 4,
    this.childrenPerFolder = 23,
    this.maxDepth = 3,
    super.latency,
  });

  final int rootCount;
  final int childrenPerFolder;
  final int maxDepth;

  /// When true, children come back without a parent id: the controller
  /// records them under the node they were loaded for.
  bool omitParentIds = false;

  Future<PageResponse<FileEntry>> fetch(PageRequest request) async {
    final nodeId = request.extra?['nodeId'] as String?;
    await roundTrip(
      '${nodeId ?? 'roots'} ${request.token} limit ${request.limit}',
    );
    final children = nodeId == null ? _roots() : _childrenOf(nodeId);
    final from = math.min(
      FakeBackend.offsetOf(request.token) ?? 0,
      children.length,
    );
    final end = math.min(from + request.limit, children.length);
    final page = children.sublist(from, end);
    onEvent?.call(
      '← ${page.length} entries of ${children.length} for ${nodeId ?? 'roots'}',
    );
    return PageResponse(
      items: [
        for (final entry in page)
          if (omitParentIds && nodeId != null) entry.movedTo(null) else entry,
      ],
      nextToken: end < children.length ? PageToken.offset(end) : PageToken.end,
      totalCount: children.length,
      childHints: {
        for (final entry in page)
          if (entry.isFolder) entry.id: true,
      },
    );
  }

  List<FileEntry> _roots() => [
    for (var i = 0; i < rootCount; i++)
      FileEntry(
        id: 'root-$i',
        parentId: null,
        name: 'Volume ${String.fromCharCode(65 + i)}',
        isFolder: true,
      ),
  ];

  List<FileEntry> _childrenOf(String id) {
    final depth = '/'.allMatches(id).length + 1;
    return [
      for (var i = 0; i < childrenPerFolder; i++)
        FileEntry(
          id: '$id/$i',
          parentId: id,
          name: i % 4 == 0 && depth < maxDepth ? 'folder $i' : 'file_$i.dat',
          isFolder: i % 4 == 0 && depth < maxDepth,
          size: (i * 131 + depth * 17) % 2048,
        ),
    ];
  }
}
