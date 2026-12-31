import 'dart:math' as math;

import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/file_entry.dart';

/// Deterministic sample data so every run (and every test) sees the same
/// rows.
abstract final class SampleData {
  static const departments = [
    'Engineering',
    'Design',
    'Sales',
    'Support',
    'Finance',
  ];

  static const roles = ['Lead', 'Senior', 'Mid', 'Junior', 'Intern'];

  static const List<String?> cities = [
    'Toronto',
    'Calgary',
    'Vancouver',
    'Halifax',
    null,
  ];

  static const tags = ['remote', 'mentor', 'on-call', 'new', 'part-time'];

  static const _first = [
    'Ava', 'Ben', 'Chloe', 'Dev', 'Elena', 'Farid', 'Grace', 'Hiro', //
    'Isla', 'Jonah', 'Kira', 'Liam', 'Maya', 'Noah', 'Omar', 'Priya',
    'Quinn', 'Rosa', 'Sami', 'Tara', 'Uma', 'Victor', 'Wen', 'Yusuf',
  ];

  static const _last = [
    'Adams', 'Bauer', 'Chen', 'Diaz', 'Evans', 'Fischer', 'Garcia', //
    'Hughes', 'Ito', 'Jensen', 'Khan', 'Lopez', 'Moreau', 'Novak',
    'Okafor', 'Patel', 'Rossi', 'Silva', 'Tanaka', 'Walsh',
  ];

  /// The employee with [index], identical for every call.
  static Employee employee(int index) {
    final random = math.Random(index * 7919 + 13);
    final department = departments[random.nextInt(departments.length)];
    final tagCount = random.nextInt(3);
    return Employee(
      id: 'e${index.toString().padLeft(4, '0')}',
      name:
          '${_first[random.nextInt(_first.length)]} '
          '${_last[random.nextInt(_last.length)]}',
      department: department,
      role: roles[random.nextInt(roles.length)],
      salary: 40000 + random.nextInt(120) * 1000,
      joined: DateTime(2015 + random.nextInt(11), 1 + random.nextInt(12)),
      rating: random.nextInt(6) == 0 ? null : 1 + random.nextInt(5),
      tags: {
        for (var i = 0; i < tagCount; i++) tags[random.nextInt(tags.length)],
      }.toList(),
      city: cities[random.nextInt(cities.length)],
      active: random.nextInt(8) != 0,
    );
  }

  /// [count] employees starting at [start].
  static List<Employee> employees(int count, {int start = 0}) =>
      List.generate(count, (i) => employee(start + i));

  /// A small folder tree: three roots, nested folders and files.
  static List<FileEntry> files() {
    final entries = <FileEntry>[];
    var next = 0;
    String id() => 'f${next++}';
    void folder(String? parent, String name, int depth) {
      final self = FileEntry(
        id: id(),
        parentId: parent,
        name: name,
        isFolder: true,
      );
      entries.add(self);
      if (depth < 2) {
        for (var i = 0; i < 2; i++) {
          folder(self.id, '$name-${String.fromCharCode(97 + i)}', depth + 1);
        }
      }
      for (var i = 0; i < 3; i++) {
        entries.add(
          FileEntry(
            id: id(),
            parentId: self.id,
            name: '${name.toLowerCase()}_$i.txt',
            isFolder: false,
            size: (name.length * 37 + i * 113) % 900 + 10,
          ),
        );
      }
    }

    for (final root in ['Docs', 'Src', 'Assets']) {
      folder(null, root, 0);
    }
    return entries;
  }
}
