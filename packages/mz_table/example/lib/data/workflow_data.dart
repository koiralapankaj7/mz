// Sample data for the second set of real-world screen pages: the IT'S LOG
// advanced log, documents, requisition PO lines, timesheet approval, crew
// hours and a meeting agenda, shaped like the screens in the Figma
// files.

import 'dart:math' as math;

import 'package:mz_table_example/data/showcase_data.dart';

// ---- IT'S LOG -------------------------------------------------------------

/// A log entry status, with the pill colour the design uses.
enum LogStatus {
  approved('Approved'),
  submitted('Submitted'),
  rejected('Rejected'),
  draft('Draft'),
  closed('Closed');

  const LogStatus(this.label);
  final String label;
}

/// One row of the "Example Advanced Log": mutable, so row editing can write
/// in place ([copy] / [assign] give undo its snapshots).
class LogEntry {
  LogEntry({
    required this.id,
    required this.number,
    required this.description,
    required this.status,
    required this.type,
    required this.created,
    required this.required,
    required this.value,
    required this.amount,
    required this.from,
    required this.public,
    required this.attachments,
  });

  final int id;
  final String number;
  String description;
  LogStatus status;
  String type;
  DateTime created;
  DateTime? required;
  double value;
  double amount;

  /// One or more people; two make a taller row.
  List<String> from;
  bool public;
  int attachments;

  static const types = ['Change', 'Inspection', 'Issue', 'Request', 'Notice'];

  LogEntry copy() => LogEntry(
    id: id,
    number: number,
    description: description,
    status: status,
    type: type,
    created: created,
    required: required,
    value: value,
    amount: amount,
    from: [...from],
    public: public,
    attachments: attachments,
  );

  void assign(LogEntry other) {
    description = other.description;
    status = other.status;
    type = other.type;
    created = other.created;
    required = other.required;
    value = other.value;
    amount = other.amount;
    from = [...other.from];
    public = other.public;
    attachments = other.attachments;
  }

  static List<LogEntry> generate(int count) {
    final random = math.Random(21);
    T pick<T>(List<T> list) => list[random.nextInt(list.length)];
    return [
      for (var i = 0; i < count; i++)
        () {
          final created = DateTime(
            2024,
            1 + random.nextInt(9),
            1 + random.nextInt(28),
          );
          return LogEntry(
            id: i,
            number: 'EX${(i + 1).toString().padLeft(6, '0')}',
            description: pick(_logDescriptions),
            status: pick(LogStatus.values),
            type: pick(types),
            created: created,
            required: random.nextInt(4) == 0
                ? null
                : created.add(Duration(days: 7 + random.nextInt(40))),
            value: random.nextInt(200) * 50.0,
            amount: random.nextInt(4000) * 25.0,
            // Every seventh entry has two people (a taller row).
            from: [pick(people), if (i % 7 == 3) pick(people)],
            public: random.nextBool(),
            attachments: random.nextInt(4),
          );
        }(),
    ];
  }
}

const _logDescriptions = [
  'Revise footing detail at grid C4',
  'Confirm curtain wall anchor spacing',
  'Missing fire caulking at level 3 shafts',
  'Owner request: relocate reception desk',
  'Water ingress at east stair landing',
  'Substitute light fixture type L7',
];

// ---- Documents ------------------------------------------------------------

/// What a document row is: a folder or a file type with its icon.
enum DocKind { folder, pdf, docx, xlsx, png, csv, other }

/// A folder or file of the Documents screen.
class DocNode {
  DocNode({
    required this.id,
    required this.name,
    required this.kind,
    this.children = const [],
    this.bytes = 0,
    this.created,
    this.modified,
    this.createdBy = '',
    this.canEdit = true,
    this.canRemove = true,
  });

  /// The sample drive: a few nested folders with mixed files.
  factory DocNode.sample() {
    final random = math.Random(5);
    var id = 0;
    DateTime? date({bool maybe = false}) => maybe && random.nextInt(3) == 0
        ? null
        : DateTime(2024, 1 + random.nextInt(9), 1 + random.nextInt(28));
    DocNode file(String name, DocKind kind) => DocNode(
      id: id++,
      name: name,
      kind: kind,
      bytes: 2000 + random.nextInt(900000000),
      created: date(),
      modified: date(maybe: true),
      createdBy: people[random.nextInt(people.length)],
      canEdit: random.nextInt(4) != 0,
      canRemove: random.nextInt(3) != 0,
    );
    DocNode folder(String name, List<DocNode> children) => DocNode(
      id: id++,
      name: name,
      kind: DocKind.folder,
      children: children,
      created: date(),
      createdBy: people[random.nextInt(people.length)],
      canRemove: random.nextBool(),
    );
    return folder('Home', [
      folder('Safety Training', [
        folder('Workplace Safety', [
          file('Fall Protection Plan.pdf', DocKind.pdf),
          file('Toolbox Talk Sign-in.xlsx', DocKind.xlsx),
          file('PPE Poster.png', DocKind.png),
        ]),
        folder('First Aid', []),
        file('Orientation Checklist.docx', DocKind.docx),
        file('Training Records.csv', DocKind.csv),
      ]),
      folder('Drawings', [
        for (var i = 1; i <= 8; i++)
          file('A-10$i Floor Plan Level $i.pdf', DocKind.pdf),
      ]),
      folder('Contracts', [
        file('Prime Contract.pdf', DocKind.pdf),
        file('Subcontract - Electrical.docx', DocKind.docx),
        file('Schedule of Values.xlsx', DocKind.xlsx),
      ]),
      folder('Archive', []),
      file('Project Directory.xlsx', DocKind.xlsx),
      file('Site Photo 001.png', DocKind.png),
      file('Site Photo 002.png', DocKind.png),
      file('Meeting Notes.docx', DocKind.docx),
      file('Daily Report Export.csv', DocKind.csv),
      file('Permit.p7m', DocKind.other),
    ]);
  }

  final int id;
  final String name;
  final DocKind kind;
  final List<DocNode> children;
  final int bytes;
  final DateTime? created;
  final DateTime? modified;
  final String createdBy;

  /// Per-row permissions: the design greys the edit / remove icons.
  final bool canEdit;
  final bool canRemove;

  bool get isFolder => kind == DocKind.folder;

  /// "8 Files" for folders, "5.7 GB" for files.
  String get sizeLabel {
    if (isFolder) {
      final n = children.length;
      return '$n ${n == 1 ? 'File' : 'Files'}';
    }
    const units = ['B', 'KB', 'MB', 'GB'];
    var size = bytes.toDouble();
    var unit = 0;
    while (size >= 1024 && unit < units.length - 1) {
      size /= 1024;
      unit++;
    }
    return '${size.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
  }

  /// Folders sort by their file count, files by bytes after every folder.
  num get sizeValue => isFolder ? children.length : 1e12 + bytes;
}

// ---- Requisitions ---------------------------------------------------------

/// A purchase order being finalized: requisition lines move between them
/// ([ReqLine.order] names a line's PO).
class PurchaseOrder {
  PurchaseOrder({required this.id, required this.number, required this.vendor});

  final int id;
  final String number;
  final String vendor;
  bool blanketLinked = false;
}

/// A requisition detail line.
class ReqLine {
  ReqLine({
    required this.order,
    required this.id,
    required this.itemClass,
    required this.itemCode,
    required this.name,
    required this.type,
    required this.location,
    required this.wm,
    required this.quantity,
    required this.price,
  });

  /// The id of the purchase order the line is in; a move changes it.
  int order;

  final int id;
  final String itemClass;
  final String itemCode;
  final String name;
  final String type;
  final String location;
  final String wm;
  final double quantity;
  final double price;

  double get amount => quantity * price;

  /// The purchase orders, in order, and their lines.
  static ({List<PurchaseOrder> orders, List<ReqLine> lines}) generate() {
    final random = math.Random(9);
    var lineId = 0;
    List<ReqLine> lines(int order, int count) => [
      for (var i = 0; i < count; i++)
        () {
          final item = _reqItems[random.nextInt(_reqItems.length)];
          return ReqLine(
            order: order,
            id: lineId++,
            itemClass: item.$1,
            itemCode: 'IC-${1000 + random.nextInt(9000)}',
            name: item.$2,
            type: item.$3,
            location: 'BUILDING ${1 + random.nextInt(3)}',
            wm: item.$4,
            quantity: (1 + random.nextInt(40)).toDouble(),
            price: (random.nextInt(4000) + 50) / 4,
          );
        }(),
    ];
    return (
      orders: [
        PurchaseOrder(
          id: 0,
          number: '#PO 46231256',
          vendor: 'Apex Builders Supply',
        ),
        PurchaseOrder(
          id: 1,
          number: '#PO 46231257',
          vendor: 'NuVision Electrical',
        ),
        PurchaseOrder(
          id: 2,
          number: '#PO 46231258',
          vendor: 'Deep River Concrete',
        ),
        PurchaseOrder(
          id: 3,
          number: '#PO 46231259',
          vendor: 'Northern Steel Ltd.',
        ),
      ],
      lines: [...lines(0, 4), ...lines(1, 3), ...lines(3, 2)],
    );
  }
}

const _reqItems = [
  ('Material', 'Rebar #5 Grade 60', 'Stock', 'TON'),
  ('Material', 'Ready-mix 32 MPa', 'Direct', 'M3'),
  ('Equipment', 'Scissor lift rental', 'Rental', 'DAY'),
  ('Material', 'Copper wire 12 AWG', 'Stock', 'M'),
  ('Service', 'Crane operator', 'Labour', 'HR'),
  ('Material', 'Drywall 5/8" Type X', 'Stock', 'EA'),
];

// ---- Timesheet approval ---------------------------------------------------

/// An employee's timesheet status in the approval list.
enum SheetStatus {
  pending('Pending'),
  submitted('Submitted'),
  approved('Approved'),
  nonSelf('Non-Self');

  const SheetStatus(this.label);
  final String label;
}

/// One employee's two weeks of hours.
class TimesheetRow {
  TimesheetRow({
    required this.id,
    required this.name,
    required this.company,
    required this.status,
    required this.hours,
  });

  final int id;
  final String name;
  final String company;
  SheetStatus status;

  /// Hours per day, [days] long.
  final List<double> hours;

  double get total => hours.fold(0, (a, b) => a + b);

  /// Which actions this row allows (the design greys the others).
  bool get canSubmit => status == SheetStatus.pending;
  bool get canApprove => status == SheetStatus.submitted;
  bool get canReject =>
      status == SheetStatus.submitted || status == SheetStatus.approved;

  /// The pay period: Monday, August 17 2026, for 14 days.
  static final start = DateTime(2026, 8, 17);
  static const days = 14;

  static List<TimesheetRow> generate(int count) {
    final random = math.Random(13);
    const companies = ['Summit Construction', 'Apex Builders', 'NuVision'];
    return [
      for (var i = 0; i < count; i++)
        TimesheetRow(
          id: i,
          name: _crewNames[i % _crewNames.length],
          company: companies[random.nextInt(companies.length)],
          status: SheetStatus.values[random.nextInt(4)],
          hours: [
            for (var d = 0; d < days; d++)
              // Weekends are mostly off.
              if (d % 7 >= 5 && random.nextInt(4) != 0)
                0
              else
                [0.0, 4.0, 7.5, 8.0, 8.0, 9.5, 10.0][random.nextInt(7)],
          ],
        ),
    ];
  }
}

const _crewNames = [
  'Steven Thomas-Smith',
  'Roger Lubin',
  'Giana Press',
  'Haylie Lipshutz',
  'Martin Septimus',
  'Carter Lubin',
  'Jordyn George',
  'Alena Bergson',
  'Kaiya Curtis',
  'Desirae Dokidis',
  'Marcus Vaccaro',
  'Ruben Workman',
];

// ---- Crew hours -----------------------------------------------------------

/// An activity column of the crew hours grid: name, code and category on
/// three header lines, and its unit quantity in the totals row.
class CrewActivity {
  const CrewActivity(this.name, this.code, this.category, this.units);

  final String name;
  final String code;
  final String category;
  final String units;
}

/// A row of the crew hours grid: a crew member with hours per hours type
/// and activity, or a piece of equipment (Use / Idle) under a member.
class CrewRow {
  CrewRow({
    required this.id,
    required this.name,
    required this.types,
    required this.hours,
    this.equipment = false,
    this.inactive = false,
    this.inOut = '',
    this.parent,
    this.line,
  });

  final Object id;
  final String name;

  /// The sub-lines: Normal / Overtime / Other, or Use / Idle.
  final List<String> types;

  /// Hours per activity index, one value per [types] line.
  final List<List<double>> hours;
  final bool equipment;
  final bool inactive;
  final String inOut;

  /// For one-line child rows: the multi-line row it came from and which
  /// of its lines it shows.
  final CrewRow? parent;
  final int? line;

  double totalOfLine(int line) =>
      hours.fold(0, (sum, activity) => sum + activity[line]);

  double get total =>
      hours.fold(0, (sum, activity) => sum + activity.fold(0, (a, b) => a + b));

  /// One row per sub-line, the name only on the first (the design's
  /// continuation rows).
  List<CrewRow> split() => [
    for (var l = 0; l < types.length; l++)
      CrewRow(
        id: '$id/$l',
        name: l == 0 ? name : '',
        types: [types[l]],
        hours: [
          for (final activity in hours) [activity[l]],
        ],
        equipment: equipment,
        inactive: inactive,
        inOut: l == 0 ? inOut : '',
        parent: this,
        line: l,
      ),
  ];

  static const activities = [
    CrewActivity('Formwork', 'PYMJ-002 • 01740', 'Labor', '80.0 CY'),
    CrewActivity('Pour Slab', 'PYMJ-002 • 03300', 'Labor', '42.0 CY'),
    CrewActivity('Rebar', 'PYMJ-002 • 03200', 'Labor', '13.0 HR'),
    CrewActivity('Backfill', 'PYMJ-004 • 31230', 'Labor', '0'),
    CrewActivity('Cleanup', 'PYMJ-001 • 01740', 'Labor', '6.0 HR'),
    CrewActivity('Layout', 'PYMJ-001 • 01710', 'Survey', '0'),
  ];

  static List<CrewRow> generate() {
    final random = math.Random(17);
    double h(int chance) => random.nextInt(chance) == 0
        ? 0
        : [1.0, 2.0, 2.5, 4.0, 6.0][random.nextInt(5)];
    final rows = <CrewRow>[];
    for (var i = 0; i < 8; i++) {
      rows.add(
        CrewRow(
          id: 'm$i',
          name: _crewNames[i],
          inactive: i == 5,
          inOut: '7:00 AM – 3:30 PM',
          types: const ['Normal', 'Overtime', 'Other'],
          hours: [
            for (var a = 0; a < activities.length; a++) [h(2), h(5), h(9)],
          ],
        ),
      );
      if (i.isEven) {
        rows.add(
          CrewRow(
            id: 'e$i',
            name: i == 0 ? 'CAT Backhoe 420' : 'Plate Compactor',
            equipment: true,
            types: const ['Use', 'Idle'],
            hours: [
              for (var a = 0; a < activities.length; a++) [h(3), h(6)],
            ],
          ),
        );
      }
    }
    return rows;
  }
}

// ---- Meeting agenda -------------------------------------------------------

/// An agenda topic ([AgendaItem.topic] names an item's topic).
class AgendaTopic {
  AgendaTopic({required this.id, required this.name});

  final int id;
  final String name;
}

/// An agenda item status, with the dot colour the design uses.
enum AgendaStatus {
  open('Open'),
  closed('Closed'),
  onHold('On Hold');

  const AgendaStatus(this.label);
  final String label;
}

class AgendaItem {
  AgendaItem({
    required this.topic,
    required this.id,
    required this.title,
    required this.status,
    required this.due,
    required this.responsible,
    required this.company,
    required this.actionItems,
    required this.linkedRecords,
    this.minutes = false,
  });

  /// A random item of [topic].
  factory AgendaItem.random(math.Random random, {required int topic}) =>
      AgendaItem(
        topic: topic,
        // Every third item has minutes (no draw, so the sequence is as before).
        minutes: _nextId % 3 == 0,
        id: _nextId++,
        title: _agendaTitles[random.nextInt(_agendaTitles.length)],
        status: AgendaStatus.values[random.nextInt(3)],
        due: random.nextInt(3) == 0
            ? null
            : DateTime(2024, 6 + random.nextInt(3), 1 + random.nextInt(28)),
        responsible: people[random.nextInt(people.length)],
        company: const [
          'Summit',
          'Apex Builders',
          'NuVision',
        ][random.nextInt(3)],
        actionItems: random.nextInt(4),
        linkedRecords: random.nextInt(3),
      );

  /// The id of the topic the item is under; a move changes it.
  int topic;

  final int id;
  final String title;
  final AgendaStatus status;
  final DateTime? due;
  final String responsible;
  final String company;
  final int actionItems;
  final int linkedRecords;

  /// Whether the item has minutes recorded.
  final bool minutes;

  /// "1.03": topic number and position, renumbered as items move.
  String numberIn(int topic, int index) =>
      '${topic + 1}.${(index + 1).toString().padLeft(2, '0')}';

  static int _nextId = 0;

  /// The topics, in order, and their items.
  static ({List<AgendaTopic> topics, List<AgendaItem> items}) generate() {
    final random = math.Random(31);
    final topics = <AgendaTopic>[];
    final items = <AgendaItem>[];
    for (final (name, count) in [
      ('Safety', 3),
      ('Schedule', 4),
      ('Design Changes', 2),
      ('Procurement', 0),
      ('Quality', 2),
    ]) {
      final topic = AgendaTopic(id: topics.length, name: name);
      topics.add(topic);
      for (var i = 0; i < count; i++) {
        items.add(AgendaItem.random(random, topic: topic.id));
      }
    }
    return (topics: topics, items: items);
  }
}

const _agendaTitles = [
  'Review crane lift plan for Level 5',
  'Update three-week lookahead',
  'RFI 042 response on stair finishes',
  'Long-lead switchgear delivery',
  'Concrete cylinder test results',
  'Hoarding permit renewal',
];
