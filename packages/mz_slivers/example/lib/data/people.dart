import 'package:flutter/foundation.dart';
import 'package:mz_sliver_example/data/sample_words.dart';

/// Lifecycle state of a [Person] record.
enum PersonStatus {
  /// Working normally.
  active('Active'),

  /// Invited, not signed in yet.
  invited('Invited'),

  /// Temporarily blocked.
  suspended('Suspended'),

  /// Kept for history only.
  archived('Archived');

  const PersonStatus(this.label);

  /// Display text.
  final String label;
}

/// One generated contact. Every field derives from [id], so any record of
/// any sample size is available without storing it.
@immutable
class Person {
  /// Creates a record; prefer [People.at].
  const Person({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.company,
    required this.role,
    required this.region,
    required this.country,
    required this.city,
    required this.amount,
    required this.status,
    required this.score,
    required this.bio,
  });

  /// Stable identity.
  final int id;

  /// Given name.
  final String firstName;

  /// Family name.
  final String lastName;

  /// Employer.
  final String company;

  /// Job title.
  final String role;

  /// Region of [country].
  final String region;

  /// Country of [city].
  final String country;

  /// Home city.
  final String city;

  /// Open balance, in dollars.
  final double amount;

  /// Account state.
  final PersonStatus status;

  /// A 0-100 rating.
  final int score;

  /// Zero to three sentences, so measured rows vary in height.
  final String bio;

  /// Full display name.
  String get name => '$firstName $lastName';

  /// Two-letter monogram.
  String get initials => '${firstName[0]}${lastName[0]}';

  /// [amount] formatted with two decimals.
  String get amountLabel => '\$${amount.toStringAsFixed(2)}';
}

/// Deterministic generator for [Person] records.
abstract final class People {
  static final List<(String, String, String)> _places = [
    for (final region in SampleWords.regions.entries)
      for (final country in region.value.entries)
        for (final city in country.value) (region.key, country.key, city),
  ];

  /// Number of distinct (region, country, city) places.
  static int get placeCount => _places.length;

  /// The record with [id]. Pure: equal ids give equal records.
  static Person at(int id) {
    final place = _places[mix(id, 5) % _places.length];
    return Person(
      id: id,
      firstName: pick(SampleWords.firstNames, id, 1),
      lastName: pick(SampleWords.lastNames, id, 2),
      company: pick(SampleWords.companies, id, 3),
      role: pick(SampleWords.roles, id, 4),
      region: place.$1,
      country: place.$2,
      city: place.$3,
      amount: (mix(id, 6) % 2000000) / 100,
      status: PersonStatus.values[mix(id, 7) % PersonStatus.values.length],
      score: mix(id, 8) % 101,
      bio: sentences(id, mix(id, 9) % 4),
    );
  }

  /// [count] sentences of filler text seeded by [seed].
  static String sentences(int seed, int count) {
    final buffer = StringBuffer();
    for (var s = 0; s < count; s++) {
      final words = 6 + mix(seed, 20 + s) % 10;
      for (var w = 0; w < words; w++) {
        final word = pick(SampleWords.lorem, seed * 31 + s * 7 + w, 40);
        buffer
          ..write(
            w == 0 ? '${word[0].toUpperCase()}${word.substring(1)}' : word,
          )
          ..write(w == words - 1 ? '. ' : ' ');
      }
    }
    return buffer.toString().trim();
  }

  /// Element of [values] chosen by [id] and [salt].
  static T pick<T>(List<T> values, int id, int salt) =>
      values[mix(id, salt) % values.length];

  /// A small integer hash of [id] and [salt], identical on the VM and web
  /// (every product stays below 2^53).
  static int mix(int id, int salt) {
    var h = (id + salt * 0x9E37) & 0xFFFFFFF;
    h = (h ^ (h >> 13)) * 0x5BD1 & 0xFFFFFFF;
    h = (h ^ (h >> 11)) * 0x2C1B & 0xFFFFFFF;
    return h ^ (h >> 15);
  }
}
