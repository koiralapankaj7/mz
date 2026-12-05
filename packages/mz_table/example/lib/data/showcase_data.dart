// Sample data for the design pages: punch list items, checklists with
// tags and forecasting budget lines, shaped like the screens in the
// "Responsive Design" Figma file.

import 'dart:math' as math;

/// A punch list item status, with the dot colour the design uses.
enum PunchStatus {
  open('Open'),
  passed('Passed'),
  failed('Failed');

  const PunchStatus(this.label);
  final String label;
}

class PunchItem {
  PunchItem({
    required this.id,
    required this.number,
    required this.description,
    required this.status,
    required this.trade,
    required this.created,
    required this.due,
    required this.location,
    required this.uploadedBy,
  });

  final int id;
  final String number;
  final String description;
  final PunchStatus status;
  final String trade;
  final DateTime created;
  final DateTime due;
  final String location;
  final String uploadedBy;

  static List<PunchItem> generate(int count) {
    final random = math.Random(7);
    T pick<T>(List<T> list) => list[random.nextInt(list.length)];
    return [
      for (var i = 0; i < count; i++)
        () {
          final created = DateTime(
            2023,
            3 + random.nextInt(6),
            1 + random.nextInt(28),
          );
          return PunchItem(
            id: i,
            number: 'IT${(i + 1).toString().padLeft(3, '0')}',
            description: pick(_descriptions),
            status: pick(PunchStatus.values),
            trade: pick(_trades),
            created: created,
            due: created.add(Duration(days: random.nextInt(30))),
            location: [
              'BUILDING ${1 + random.nextInt(4)}',
              'LEVEL ${1 + random.nextInt(3)}',
              if (random.nextBool())
                'ROOM ${String.fromCharCode(65 + random.nextInt(4))}',
            ].join(' • '),
            uploadedBy: pick(people),
          );
        }(),
    ];
  }
}

class ChecklistItem {
  ChecklistItem({
    required this.id,
    required this.template,
    required this.onTime,
    required this.createdBy,
    required this.partner,
    required this.created,
    required this.submitted,
    required this.tags,
  });

  final int id;
  final String template;
  final bool onTime;
  final String createdBy;
  final String partner;
  final DateTime created;
  final DateTime submitted;
  final List<String> tags;

  static List<ChecklistItem> generate(int count) {
    final random = math.Random(11);
    T pick<T>(List<T> list) => list[random.nextInt(list.length)];
    return [
      for (var i = 0; i < count; i++)
        () {
          final created = DateTime(
            2023,
            1 + random.nextInt(8),
            1 + random.nextInt(28),
          );
          final tags = [...tagNames]..shuffle(random);
          return ChecklistItem(
            id: i,
            template: pick(_templates),
            onTime: random.nextBool(),
            createdBy: pick(people),
            partner: pick(_partners),
            created: created,
            submitted: created.add(Duration(days: random.nextInt(60))),
            tags: tags.take(1 + random.nextInt(tagNames.length)).toList(),
          );
        }(),
    ];
  }
}

/// One budget line of a cost code (Labour, Material, ...) in the
/// forecasting grid.
class ForecastLine {
  ForecastLine({
    required this.id,
    required this.costCode,
    required this.category,
    required this.originalBudget,
    required this.spent,
    required this.commitments,
    required this.pendingCommitments,
    required this.postedInternal,
    required this.postedExternal,
    required this.currentBudget,
    required this.pendingInternal,
    required this.pendingExternal,
    required this.inputRate,
    required this.outputRate,
    required this.productivity,
    required this.yieldValue,
    required this.costToComplete,
  });

  final int id;

  /// "31100 • Concrete Forming".
  final String costCode;
  final String category;
  final double originalBudget;
  final double spent;
  final double commitments;
  final double pendingCommitments;
  final double postedInternal;
  final double postedExternal;
  final double currentBudget;
  final double pendingInternal;
  final double pendingExternal;
  double inputRate;
  double outputRate;
  double productivity;
  double yieldValue;
  double costToComplete;

  static List<ForecastLine> generate() {
    final random = math.Random(3);
    double money(int max) => (random.nextInt(max ~/ 50) * 50).toDouble();
    var id = 0;
    return [
      for (final code in _costCodes)
        for (final category in code.$2)
          ForecastLine(
            id: id++,
            costCode: code.$1,
            category: category,
            originalBudget: money(500000),
            spent: money(50000),
            commitments: money(30000),
            pendingCommitments: money(100000),
            postedInternal: money(15000),
            postedExternal: money(25000),
            currentBudget: money(500000),
            pendingInternal: money(200000),
            pendingExternal: money(200000),
            inputRate: 120,
            outputRate: 25.26,
            productivity: 4.75,
            yieldValue: 0.215,
            costToComplete: money(500000),
          ),
    ];
  }
}

const people = [
  'Steven Thomas-Smith',
  'Roger Lubin',
  'Giana Press',
  'Haylie Lipshutz',
  'Martin Septimus',
  'Carter Lubin',
  'Jordyn George',
];

const tagNames = [
  'Health & Safety',
  'Concrete',
  'Equipment',
  'Site Access',
  'Quality Control',
  'Housekeeping',
  'Electrical',
  'Excavation',
  'Material Storage',
  'PPE',
  'Closeout',
  'Pre-Concrete Pour Structural Reinforcement and Formwork Inspection',
];

const _descriptions = [
  'Detailed Electrical Wiring and Panel Layout Diagram',
  'Fire Extinguisher Locations',
  'Painting Around Windows',
  'Replace Damaged Ceiling Tiles in Corridor and Lobby Areas',
  'Seal Gaps Around Plumbing Penetrations',
];

const _trades = ['Electrical', 'Fire Protection', 'Paint', 'Plumbing', 'HVAC'];

const _templates = [
  'Grounds Upkeep',
  'Vehicle Inspection',
  'Equipment Maintenance',
  'Daily Safety Walk',
];

const _partners = [
  'Deep River Consulting',
  'NuVision Pvt. Ltd.',
  'Apex Builders',
];

const _costCodes = [
  (
    '31100 • Concrete Forming',
    ['Units (LF)', 'Labour', 'Material', 'Equipment'],
  ),
  ('26050 • Medium Voltage Cables', ['Material', 'Subcontract']),
  ('26051 • High Voltage Cables', ['Material', 'Subcontract']),
  ('23200 • Concrete Pouring', ['Labour', 'Material', 'Equipment']),
  ('12400 • Remediation', ['Labour', 'Subcontract', 'Equipment']),
];
