import 'package:flutter/foundation.dart';
import 'package:mz_sliver_example/data/people.dart';

/// One message in a generated feed.
@immutable
class FeedMessage {
  /// Creates message number [number].
  const FeedMessage(this.number);

  /// Sequence number; also the identity.
  final int number;

  /// Item id.
  String get id => 'm$number';

  /// The sender.
  Person get author => People.at(number % 997);

  /// Body text: `Message n.` followed by zero to three sentences, so
  /// measured rows vary in height.
  String get text =>
      'Message $number. ${People.sentences(number, number % 4)}'.trim();
}

/// A growable message feed with numbers in arrival order.
class Feed {
  /// Starts with [count] messages, numbered from 0.
  Feed(int count) : messages = [for (var i = 0; i < count; i++) i] {
    _next = count;
  }

  /// Message numbers in display order.
  final List<int> messages;
  late int _next;

  /// Bumped on every change; use as `dataVersion`.
  int version = 0;

  /// The message at display [index].
  FeedMessage operator [](int index) => FeedMessage(messages[index]);

  /// Number of messages.
  int get length => messages.length;

  /// Inserts [count] new messages at the top.
  void prepend(int count) {
    messages.insertAll(0, [for (var i = 0; i < count; i++) _next++]);
    version++;
  }

  /// Appends [count] new messages at the bottom.
  void append(int count) {
    messages.addAll([for (var i = 0; i < count; i++) _next++]);
    version++;
  }

  /// Removes up to [count] messages from the top.
  void removeTop(int count) {
    messages.removeRange(0, count.clamp(0, messages.length));
    version++;
  }
}
