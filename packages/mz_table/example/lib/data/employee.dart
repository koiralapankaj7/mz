import 'dart:math' as math;

/// Seniority of an [Employee]; the choice column's options.
enum Level {
  junior('Junior'),
  mid('Mid'),
  senior('Senior'),
  lead('Lead'),
  principal('Principal');

  const Level(this.label);

  /// Display text.
  final String label;
}

/// A mutable sample row: the gallery edits these objects in place.
class Employee {
  Employee({
    required this.id,
    required this.name,
    required this.email,
    required this.department,
    required this.role,
    required this.level,
    required this.city,
    required this.country,
    required this.startDate,
    required this.salary,
    required this.bonus,
    required this.rating,
    required this.utilization,
    required this.projects,
    required this.active,
    required this.remote,
    required this.bio,
    required this.note,
    this.managerId,
  });

  final int id;
  String name;
  String email;
  String department;
  String role;
  Level level;
  String city;
  String country;
  DateTime startDate;
  double salary;
  double bonus;
  int rating;
  double utilization;
  int projects;
  bool active;
  bool remote;
  String bio;
  String note;
  int? managerId;

  /// Years since [startDate], relative to the sample's fixed "today".
  int get tenure => EmployeeData.today.difference(startDate).inDays ~/ 365;

  /// A detached copy (undo snapshots, new rows).
  Employee copy() => Employee(
    id: id,
    name: name,
    email: email,
    department: department,
    role: role,
    level: level,
    city: city,
    country: country,
    startDate: startDate,
    salary: salary,
    bonus: bonus,
    rating: rating,
    utilization: utilization,
    projects: projects,
    active: active,
    remote: remote,
    bio: bio,
    note: note,
    managerId: managerId,
  );

  /// Copies every editable field of [other] into this employee.
  void assign(Employee other) {
    name = other.name;
    email = other.email;
    department = other.department;
    role = other.role;
    level = other.level;
    city = other.city;
    country = other.country;
    startDate = other.startDate;
    salary = other.salary;
    bonus = other.bonus;
    rating = other.rating;
    utilization = other.utilization;
    projects = other.projects;
    active = other.active;
    remote = other.remote;
    bio = other.bio;
    note = other.note;
    managerId = other.managerId;
  }

  @override
  String toString() => 'Employee($id, $name)';
}

/// Deterministic sample data: the same seed always yields the same rows.
abstract final class EmployeeData {
  /// The sample's "today", so tenure and dates never drift.
  static final DateTime today = DateTime(2026, 10);

  static const departments = [
    'Engineering',
    'Sales',
    'Marketing',
    'Finance',
    'Support',
    'Operations',
    'Legal',
  ];

  static const roles = {
    'Engineering': ['Developer', 'QA analyst', 'Architect', 'SRE'],
    'Sales': ['Account executive', 'Sales engineer', 'SDR'],
    'Marketing': ['Content lead', 'Designer', 'Growth analyst'],
    'Finance': ['Accountant', 'Controller', 'Analyst'],
    'Support': ['Agent', 'Support engineer', 'Team coach'],
    'Operations': ['Coordinator', 'Planner', 'Buyer'],
    'Legal': ['Counsel', 'Paralegal'],
  };

  static const places = [
    ('Toronto', 'Canada'),
    ('Vancouver', 'Canada'),
    ('Montréal', 'Canada'),
    ('Seattle', 'USA'),
    ('Austin', 'USA'),
    ('New York', 'USA'),
    ('London', 'UK'),
    ('Berlin', 'Germany'),
    ('Kathmandu', 'Nepal'),
    ('Bengaluru', 'India'),
    ('Sydney', 'Australia'),
    ('São Paulo', 'Brazil'),
  ];

  static const _first = [
    'Ada',
    'Grace',
    'Alan',
    'Linus',
    'Margaret',
    'Dennis',
    'Barbara',
    'Ken',
    'Radia',
    'Tim',
    'Frances',
    'Edsger',
    'Hedy',
    'Donald',
    'Katherine',
    'Niklaus',
    'Sophie',
    'Guido',
    'Anita',
    'Bjarne',
    'Pankaj',
    'Priya',
    'Mateo',
    'Yuki',
    'Amara',
    'Lars',
    'Chen',
    'Fatima',
  ];

  static const _last = [
    'Lovelace',
    'Hopper',
    'Turing',
    'Torvalds',
    'Hamilton',
    'Ritchie',
    'Liskov',
    'Thompson',
    'Perlman',
    'Berners-Lee',
    'Allen',
    'Dijkstra',
    'Lamarr',
    'Knuth',
    'Johnson',
    'Wirth',
    'Wilson',
    'van Rossum',
    'Borg',
    'Stroustrup',
    'Koirala',
    'Sharma',
    'García',
    'Tanaka',
    'Okafor',
    'Nilsson',
    'Wei',
    'Haddad',
  ];

  static const _mentor =
      'Mentors new hires and runs the weekly guild meeting for the '
      'whole department, including the quarterly planning offsite.';
  static const _migration =
      'Moved from the Support team last year after leading the migration '
      'of every customer workspace to the new platform without downtime.';
  static const _designSystem =
      'Maintains the internal design system and its documentation site, '
      'plus the accessibility checklist every launch goes through.';

  static const List<String> _bios = [
    'Owns the release train.',
    _mentor,
    'Prefers async updates.',
    _migration,
    'On parental leave until spring.',
    'Speaks four languages.',
    _designSystem,
  ];

  static const _notes = [
    'Promotion review in Q4',
    'Needs laptop refresh',
    'Visa renewal pending',
    'Prefers morning meetings',
  ];

  /// [count] employees from [seed]. Every eighth employee manages the
  /// next seven (a two-level org chart for tree pages).
  static List<Employee> generate(int count, {int seed = 7}) {
    final random = math.Random(seed);
    T pick<T>(List<T> list) => list[random.nextInt(list.length)];
    final employees = <Employee>[];
    for (var i = 0; i < count; i++) {
      final first = pick(_first);
      final last = pick(_last);
      final department = pick(departments);
      final (city, country) = pick(places);
      final level = pick(Level.values);
      final base = 52000 + level.index * 18000;
      employees.add(
        Employee(
          id: i + 1,
          name: '$first $last',
          email:
              '${first.toLowerCase()}.${last.toLowerCase().replaceAll(' ', '')}'
              '${i + 1}@example.com',
          department: department,
          role: pick(roles[department]!),
          level: level,
          city: city,
          country: country,
          startDate: today.subtract(Duration(days: 30 + random.nextInt(4000))),
          salary: (base + random.nextInt(30000)).toDouble(),
          bonus: random.nextInt(21).toDouble(),
          rating: 1 + random.nextInt(5),
          utilization: random.nextDouble(),
          projects: random.nextInt(9),
          active: random.nextInt(10) > 0,
          remote: random.nextBool(),
          bio: pick(_bios),
          note: random.nextInt(6) == 0 ? pick(_notes) : '',
          managerId: i % 8 == 0 ? null : (i ~/ 8) * 8 + 1,
        ),
      );
    }
    return employees;
  }

  /// A blank employee for "add row" actions, numbered after [nextId].
  static Employee blank(int nextId) => Employee(
    id: nextId,
    name: 'New hire $nextId',
    email: 'new.hire$nextId@example.com',
    department: departments.first,
    role: roles[departments.first]!.first,
    level: Level.junior,
    city: places.first.$1,
    country: places.first.$2,
    startDate: today,
    salary: 52000,
    bonus: 0,
    rating: 3,
    utilization: 0,
    projects: 0,
    active: true,
    remote: false,
    bio: '',
    note: '',
  );
}
