# Pagination library tests

`page_errors_test.dart`, `page_store_test.dart` and `paginator_test.dart` are the
original pure-Dart paginator suites from stash `8adcc8b`
(`test/src/mz_paginator/`), changed only in imports and request construction.
The other files cover the changes listed in `../../SOURCE.md`. The original Flutter
scope/trigger/dispatch/scenario tests live in
the root `test/pagination/` (collection_view).

Run `dart test` and `dart test --platform chrome`. Browser performance and
retained-heap acceptance remain separate gates.
