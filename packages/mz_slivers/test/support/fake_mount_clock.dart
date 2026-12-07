import 'package:mz_slivers/mz_slivers.dart';

/// A fake clock for [debugMzSliverMountClock]: mount pacing reads it
/// instead of the wall clock, so tests pace mounts the same way however
/// busy the machine is. Time moves only when a row calls [spend].
abstract final class FakeMountClock {
  static int _micros = 0;

  /// Installs the fake clock at zero.
  static void install() {
    _micros = 0;
    debugMzSliverMountClock = () => _micros;
  }

  /// Restores the wall clock.
  static void uninstall() => debugMzSliverMountClock = null;

  /// Simulates [micros] of work, as a row that is slow to build.
  static void spend(int micros) => _micros += micros;
}
