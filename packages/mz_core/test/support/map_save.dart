import 'package:mz_core/mz_core.dart';

final _ledgers = Expando<OptimisticLedger<Object?, Object?>>();

/// The one ledger of the values in [store].
OptimisticLedger<Object?, Object?> ledgerOf(Map<Object?, Object?> store) =>
    _ledgers[store] ??= OptimisticLedger<Object?, Object?>();

/// Saves the value of one key of a map.
abstract class MapSave<T> extends OptimisticEvent<T, Object?, Object?> {
  /// Saves [value] for [key] of [store].
  MapSave(this.store, this.key, this.value, {super.token});

  /// What is on screen.
  final Map<Object?, Object?> store;

  /// The key that is written.
  final Object? key;

  /// The value to save.
  final Object? value;

  @override
  OptimisticLedger<Object?, Object?> get ledger => ledgerOf(store);

  @override
  Map<Object?, Object?> get values => {key: value};

  @override
  Object? read(Object? key) => store[key];

  @override
  void show(Map<Object?, Object?> values) =>
      values.forEach((key, value) => store[key] = value);
}
