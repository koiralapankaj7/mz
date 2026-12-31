import 'fuzz_env_stub.dart' if (dart.library.io) 'fuzz_env_io.dart';

/// The seeds a seeded fuzz loop runs.
///
/// A normal run gets [count] seeds from [first], as the loop always had. The
/// full level of collection_view's `tool/gate.py` widens every loop by the
/// same factor through the environment (or `--dart-define` under
/// `flutter test`):
///
/// * `FUZZ_TIMES=<n>`: n times as many seeds;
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
  final times =
      _read('FUZZ_TIMES', const String.fromEnvironment('FUZZ_TIMES')) ?? 1;
  return [for (var i = 0; i < count * times; i++) start + i];
}

int? _read(String name, String defined) =>
    int.tryParse(fuzzEnvironment(name) ?? defined);
