import 'package:flutter/foundation.dart';

/// Direct domain object served by the fake server; never wrapped.
@immutable
class Ticket {
  /// Creates a ticket.
  const Ticket({
    required this.id,
    required this.title,
    required this.priority,
    this.folder,
  });

  /// Deterministic ticket for [id] (negative ids are older history).
  factory Ticket.generate(int id, {String? folder}) {
    const topics = [
      'Invoice sync',
      'Shipment delay',
      'Login issue',
      'Report export',
      'Payroll run',
      'Badge reader',
      'VPN access',
      'Printer jam',
    ];
    final topic = topics[id.abs() % topics.length];
    return Ticket(
      id: id,
      title: folder == null ? '$topic #$id' : '$folder / $topic #$id',
      priority: TicketPriority.values[id.abs() % TicketPriority.values.length],
      folder: folder,
    );
  }

  /// Stable identity.
  final int id;

  /// Visible title.
  final String title;

  /// Priority, used by the filtered-request demo.
  final TicketPriority priority;

  /// Folder for the lazy tree demo, if any.
  final String? folder;

  @override
  String toString() => 'Ticket($id)';
}

/// Ticket priority.
enum TicketPriority {
  /// Low priority.
  low,

  /// Normal priority.
  normal,

  /// High priority.
  high,
}
