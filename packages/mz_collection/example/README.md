# mz_collection feature gallery

An interactive Flutter app with one page per `mz_collection` feature, so
each can be tried and tested on its own before collection_view uses it.
The package stays pure Dart; only this example depends on Flutter, and it
renders with plain widgets (`ListView`, `ListTile`), no other workspace
package.

```sh
cd packages/mz_collection/example
flutter pub get
flutter run -d chrome
```

Flutter 3.41.7 or later. Every page has a short description and things to
try, a control panel, a status line, the data view and a live event log
(actions, controller / projection notifications, fake-server requests,
results and errors). Search the navigation by feature or API name; the app
bar switches light / dark, left-to-right / right-to-left and text sizes from
1x to 2x.

The Pagination section also holds the pagination engine's pages
(`package:mz_collection/pagination.dart`, formerly the `mz_pagination`
gallery): each has a live demo, a control panel (with the fake server's
latency, failure, empty-page and cursor toggles) and a live log.

[FEATURES.md](FEATURES.md) maps every public API to its page and lists the
library bugs the gallery surfaced.

Layout:

- `lib/shell/`: app, navigation, page scaffold, event log, controls and
  shared row widgets.
- `lib/pages/<area>/`: one page per feature.
- `lib/pagination/`: the pagination engine pages (`pages/<area>/`), their
  fake ticket server and fetch lifecycle (`data/`) and their layout,
  controls and log (`shell/`).
- `bin/paginate.dart`: pure Dart pagination walkthrough
  (`dart run bin/paginate.dart`).
- `lib/data/`: sample employees and files, and fake servers with latency,
  failure toggles, offset or cursor tokens, both-edge paging, per-group and
  per-folder paging.

`flutter test` opens every page and runs one action on it, and checks
navigation, the theme toggle, the narrow (drawer) layout and a few data
changes. `test/pagination/` opens every pagination engine page in light and
dark at wide and narrow sizes, and in right-to-left at 2x text from phone to
desktop widths, and runs focused checks of the feed, generations, ownership
and trigger pages. Unit tests do not measure frame cadence; use the Large
collections page in a release build for that.
