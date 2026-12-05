# Logging scheduler coverage

Run `dart test test/logging` for native coverage and
`dart test --platform chrome test/logging` for browser coverage.

Six deterministic lifecycle cases explicitly target the VM because fake_async
advances the native Timer-based scheduler. They retain exact virtual timer
ordering and timer-count assertions. The synchronous MZLogger replacement timer
case works on both platforms and remains unrestricted.

logger_live_scheduler_test.dart uses the real platform scheduler and covers:

| Native virtual case | Live counterpart |
| --- | --- |
| Batch yield and disposal | Microtask checkpoint between batches; cancelled queued work |
| Disabled timeout cleanup | Actual timeout after accepted delivery and disable |
| Capacity at expiry | Explicit owned expiry while the command queue is full |
| Multiple expired groups | FIFO cleanup and capacity checks across three groups |
| Disposal before expiry delivery | Queued entry and deferred cleanup cancelled together |
| Replacement before old cleanup | New group survives the deferred old completion |

Protected expiry probes control the boundary without relying on relative timer
and MessageChannel priority. One live case separately exercises actual timer
expiry. Native virtual tests retain deterministic simultaneous-timer races.
Readiness uses both suites; a browser pass alone omits those six native cases.
The live yield test demonstrates a checkpoint between batches, not fairness
against every browser task source, rendering cadence or 120 FPS.

Do not use fake_async.elapse to drive posted MessageChannel work. Add a live
counterpart whenever a new timer-only processor fixture is introduced. Keep
capacity, identity, error and disposal assertions equally strict on both paths.
