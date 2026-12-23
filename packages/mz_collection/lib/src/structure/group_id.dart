import 'package:meta/meta.dart';

// The id of a group: one `option:key` part per grouping level, outermost
// first, joined by `/`. The option ids keep two groupings with the same keys
// apart; escaping keeps a key that holds a separator in one part.

/// The id of the group [key] of the grouping option [optionId], under the
/// group with id [parentId] (null at the top level).
@internal
String groupIdOf(String? parentId, String optionId, String key) {
  final part = '${_escape(optionId).replaceAll(':', '%3A')}:${_escape(key)}';
  return parentId == null ? part : '$parentId/$part';
}

/// Whether [id] is written as [groupIdOf] writes ids.
@internal
bool isGroupId(String id) => id.split('/').every((part) => part.contains(':'));

/// The group key of the last level of the group [id].
@internal
String groupKeyOf(String id) =>
    _keyOfPart(id.substring(id.lastIndexOf('/') + 1));

/// The group keys of the group [id], outermost first.
@internal
List<String> groupKeysOf(String id) => [...id.split('/').map(_keyOfPart)];

/// The option ids of the group [id], outermost first.
@internal
List<String> groupOptionsOf(String id) => [
  for (final part in id.split('/'))
    _unescape(part.substring(0, part.indexOf(':'))),
];

/// The ids of the groups of the grouping [optionIds] (outermost first) that
/// had the id [id] before ids carried a version: their keys, joined by `/` as
/// they are, so every way to part it into keys.
@internal
Iterable<String> groupIdsOfUnversioned(
  String id,
  List<String> optionIds,
) sync* {
  Iterable<String> below(String? parent, String keys, int level) sync* {
    yield groupIdOf(parent, optionIds[level], keys);
    if (level + 1 == optionIds.length) return;
    for (var at = keys.indexOf('/'); at >= 0; at = keys.indexOf('/', at + 1)) {
      yield* below(
        groupIdOf(parent, optionIds[level], keys.substring(0, at)),
        keys.substring(at + 1),
        level + 1,
      );
    }
  }

  yield* below(null, id, 0);
}

String _keyOfPart(String part) =>
    _unescape(part.substring(part.indexOf(':') + 1));

String _escape(String text) => text.contains('%') || text.contains('/')
    ? text.replaceAll('%', '%25').replaceAll('/', '%2F')
    : text;

String _unescape(String text) => text.contains('%')
    ? text.replaceAll('%3A', ':').replaceAll('%2F', '/').replaceAll('%25', '%')
    : text;
