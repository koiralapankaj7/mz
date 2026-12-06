import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef Entry = ({String id, int value});

void main() {
  test(
    'bulk node admission keeps first identity values and extraction sequence',
    () {
      final calls = <String>[];
      final node = Node<Entry>(
        id: 'root',
        keyOf: (item) {
          calls.add(item.id);
          return item.id;
        },
      );
      var notifications = 0;
      node.addChangeListener(() => notifications++);
      const first = (id: 'a', value: 1);
      const b = (id: 'b', value: 2);
      expect(node.addAll([first, b, (id: 'a', value: 9)]), 2);
      expect(calls, ['a', 'b', 'a']);
      expect(identical(node['a'], first), isTrue);
      expect(node.keys, ['a', 'b']);
      expect(node.toList(), [first, b]);
      expect(notifications, 1);
      final version = node.version;
      expect(node.addAll([(id: 'b', value: 8)]), 0);
      expect(node.version, version);
      expect(notifications, 1);
      expect(node.add((id: 'c', value: 3), notify: false), isTrue);
      expect(node.version, version + 1);
      expect(node.keys, ['a', 'b', 'c']);
      expect(notifications, 1);
      node.close();
    },
  );

  test(
    'nullable domain values still occupy identity and retain first admission',
    () {
      final node = Node<String?>(id: 'root', keyOf: (item) => item ?? 'null');
      expect(node.add(null), isTrue);
      expect(node.add(null), isFalse);
      expect(node.addAll([null, 'a', null]), 1);
      expect(node.toList(), [null, 'a']);
      expect(node.keys, ['null', 'a']);
      expect(node.containsKey('null'), isTrue);
      node.close();
    },
  );

  test(
    'standalone bulk failure keeps existing admitted prefix without notifying',
    () {
      var notifications = 0;
      final node = Node<String>(
        id: 'root',
        keyOf: (item) {
          if (item == 'bad') throw StateError('key failed');
          return item;
        },
      );
      node.addChangeListener(() => notifications++);
      expect(() => node.addAll(['a', 'bad', 'c']), throwsStateError);
      expect(node.toList(), ['a']);
      expect(node.keys, ['a']);
      expect(notifications, 0);
      expect(node.version, 1);
      node.close();
    },
  );

  test(
    'reentrant admission keeps nested identity without overwrite',
    () {
      var armed = true;
      late Node<Entry> node;
      const nested = (id: 'same', value: 2);
      node = Node<Entry>(
        id: 'root',
        keyOf: (item) {
          if (armed) {
            armed = false;
            node.add(nested);
          }
          return item.id;
        },
      );
      expect(node.add((id: 'same', value: 1)), isFalse);
      expect(identical(node['same'], nested), isTrue);
      expect(node.version, 1);
      expect(node.length, 1);
      node.close();
    },
  );

  test(
    'terminal closure inside identity extraction cannot resurrect node state',
    () {
      late Node<String> node;
      node = Node<String>(
        id: 'root',
        keyOf: (item) {
          node.close();
          return item;
        },
      );
      expect(() => node.add('a'), throwsStateError);
      expect(node.isDisposed, isTrue);
      expect(node.isEmpty, isTrue);
      expect(node.keys, isEmpty);
      expect(node.hasListeners, isFalse);
    },
  );
}
