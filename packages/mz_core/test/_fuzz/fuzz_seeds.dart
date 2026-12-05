import 'fuzz_env_stub.dart' if (dart.library.io) 'fuzz_env_io.dart';

/// The seeds a seeded fuzz loop runs.
///
/// A normal run gets [count] seeds from [first], as the loop always had.
/// The fuzz runner (`tool/fuzz/run.py`) widens every loop through the
/// environment (or `--dart-define` under `flutter test`):
///
/// * `FUZZ_SEEDS=<n>`: n seeds per loop, never fewer than [count] (some
///   loops check the work they did over all their seeds);
/// * `FUZZ_SEED_START=<s>`: the first seed;
/// * `FUZZ_SEED=<s>`: only seed s, to reproduce one failure.
List<int> fuzzSeeds(int count, {int first = 0}) {
  final only = _read('FUZZ_SEED', const String.fromEnvironment('FUZZ_SEED'));
  if (only != null) return [only];
  final start =
      _read(
        'FUZZ_SEED_START',
        const String.fromEnvironment('FUZZ_SEED_START'),
      ) ??
      first;
  final wanted = _read(
    'FUZZ_SEEDS',
    const String.fromEnvironment('FUZZ_SEEDS'),
  );
  final n = wanted == null || wanted < count ? count : wanted;
  return [for (var i = 0; i < n; i++) start + i];
}

int? _read(String name, String defined) =>
    int.tryParse(fuzzEnvironment(name) ?? defined);
