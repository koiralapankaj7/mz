/// A folder or file in a generated tree.
class FileNode {
  /// Creates a node; [folder] nodes can hold children.
  FileNode(this.id, this.label, {this.folder = false});

  /// Stable id, used as the item id.
  final String id;

  /// Display name.
  final String label;

  /// Whether the node holds children.
  final bool folder;

  /// Child nodes in order.
  final List<FileNode> children = [];

  /// Enclosing folder, or null for a root.
  FileNode? parent;

  /// Whether the children are shown.
  bool expanded = false;

  /// Nesting level: 0 for roots.
  int get depth => parent == null ? 0 : parent!.depth + 1;

  /// Appends [child] and makes this its parent.
  void add(FileNode child) {
    child.parent = this;
    children.add(child);
  }

  /// Whether this node is an ancestor of [node].
  bool isAncestorOf(FileNode node) {
    for (var p = node.parent; p != null; p = p.parent) {
      if (identical(p, this)) return true;
    }
    return false;
  }
}

/// Builds and flattens [FileNode] trees.
abstract final class FileTree {
  /// [roots] root folders, each with [folders] subfolders of [files] files.
  /// Labels follow `Folder a`, `Folder a.b` and `File a.b.c`.
  static List<FileNode> generate({
    int roots = 10,
    int folders = 5,
    int files = 20,
  }) => [
    for (var a = 0; a < roots; a++)
      FileNode('d$a', 'Folder $a', folder: true)
        ..children.addAll([
          for (var b = 0; b < folders; b++)
            FileNode('d$a.$b', 'Folder $a.$b', folder: true)
              ..children.addAll([
                for (var c = 0; c < files; c++)
                  FileNode('f$a.$b.$c', 'File $a.$b.$c'),
              ]),
        ]),
  ]..forEach(_linkParents);

  static void _linkParents(FileNode node) {
    for (final child in node.children) {
      child.parent = node;
      _linkParents(child);
    }
  }

  /// The nodes shown for [nodes]: each node, then its visible descendants
  /// when expanded.
  static List<FileNode> visibleUnder(List<FileNode> nodes) => [
    for (final node in nodes) ...[
      node,
      if (node.expanded) ...visibleUnder(node.children),
    ],
  ];
}
