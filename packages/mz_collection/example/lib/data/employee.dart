import 'package:flutter/foundation.dart';

/// Immutable domain object shown by most gallery pages.
///
/// The collection stores these directly: no wrapper, identity is [id].
@immutable
class Employee {
  const Employee({
    required this.id,
    required this.name,
    required this.department,
    required this.role,
    required this.salary,
    required this.joined,
    this.rating,
    this.tags = const [],
    this.city,
    this.active = true,
  });

  final String id;
  final String name;
  final String department;
  final String role;
  final int salary;
  final DateTime joined;

  /// 1..5, or null when not reviewed yet (used by the nulls-last demo).
  final int? rating;
  final List<String> tags;
  final String? city;
  final bool active;

  Employee copyWith({
    String? name,
    String? department,
    String? role,
    int? salary,
    DateTime? joined,
    int? rating,
    List<String>? tags,
    String? city,
    bool? active,
  }) {
    return Employee(
      id: id,
      name: name ?? this.name,
      department: department ?? this.department,
      role: role ?? this.role,
      salary: salary ?? this.salary,
      joined: joined ?? this.joined,
      rating: rating ?? this.rating,
      tags: tags ?? this.tags,
      city: city ?? this.city,
      active: active ?? this.active,
    );
  }

  /// A copy with a new [id]: only for demonstrating identity errors.
  Employee withId(String id) => Employee(
    id: id,
    name: name,
    department: department,
    role: role,
    salary: salary,
    joined: joined,
    rating: rating,
    tags: tags,
    city: city,
    active: active,
  );

  /// One-line summary used by tiles and the event log.
  String get summary =>
      '$name · $department · $role · \$$salary'
      '${rating == null ? '' : ' · ★$rating'}';

  @override
  String toString() => 'Employee($id, $name)';
}
