// The bundled skills (skills/mz-table-tables/,
// skills/mz-table-customization/, and skills/mz-table-timeline/) teach
// mz_table with progressive disclosure:
// - each SKILL.md's single Dart block matches its test/support/ example
//   byte for byte;
// - all three examples execute and render cleanly;
// - every Markdown file is lint-clean with valid relative links, zero
//   "legacy" prose, and zero broken Mz* symbol references;
// - 100% of exported top-level symbols across mz_table.dart, material.dart,
//   extension.dart, timeline.dart, and timeline_material.dart are documented;
// - every fenced Dart snippet across all SKILL.md and references/*.md files
//   passes strict `dart analyze --fatal-infos --fatal-warnings`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import 'support/feature_table.dart';
import 'support/skill_customization_example.dart' as custom_example;
import 'support/skill_example.dart' as example;
import 'support/skill_timeline_example.dart' as timeline_example;

const _tablesSkill = 'skills/mz-table-tables/SKILL.md';
const _customSkill = 'skills/mz-table-customization/SKILL.md';
const _timelineSkill = 'skills/mz-table-timeline/SKILL.md';

const _expectedSkills = {
  'mz-table-customization': [
    'SKILL.md',
    'references/custom-editors-and-slots.md',
    'references/custom-painters-and-rows.md',
  ],
  'mz-table-tables': [
    'SKILL.md',
    'references/api-cheatsheet.md',
    'references/columns-and-pinning.md',
    'references/features-and-interaction.md',
    'references/scrolling-performance-theming.md',
  ],
  'mz-table-timeline': ['SKILL.md'],
};

/// All Markdown files under `skills/`, sorted by relative POSIX path.
List<File> _skillMarkdownFiles() {
  final files =
      Directory('skills')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.md'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  return files;
}

/// Fenced Dart code blocks (` ```dart\n...``` `) inside [markdown].
List<String> _dartBlocks(String markdown) => [
  for (final m in RegExp(
    r'```dart\n(.*?)```',
    dotAll: true,
  ).allMatches(markdown))
    m[1]!,
];

/// Exported top-level symbols from `lib/mz_table.dart`, `lib/material.dart`,
/// `lib/extension.dart`, `lib/timeline.dart`, and `lib/timeline_material.dart`
/// via explicit `export '...' show ...;` directives.
Set<String> _exportedBarrelSymbols() {
  final symbols = <String>{};
  for (final barrel in [
    'lib/mz_table.dart',
    'lib/material.dart',
    'lib/extension.dart',
    'lib/timeline.dart',
    'lib/timeline_material.dart',
  ]) {
    final text = File(barrel).readAsStringSync();
    for (final m in RegExp(
      r"export\s+'[^']+'\s+show\s+([^;]+);",
      dotAll: true,
    ).allMatches(text)) {
      for (final raw in m[1]!.split(',')) {
        final name = raw.trim();
        if (name.isNotEmpty) symbols.add(name);
      }
    }
  }
  return symbols;
}

/// Locates the Dart SDK executable matching the current Flutter test runner.
String _dartExecutable() {
  final exe = File(Platform.resolvedExecutable).resolveSymbolicLinksSync();
  var dir = File(exe).parent;
  for (var i = 0; i < 8; i++) {
    final candidate = File(
      '${dir.path}/cache/dart-sdk/bin/dart${Platform.isWindows ? '.exe' : ''}',
    );
    if (candidate.existsSync()) return candidate.path;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return 'dart';
}

/// The centre of the one semantics node [finder] finds, in logical
/// pixels of [tester]'s view.
Offset _center(WidgetTester tester, FinderBase<SemanticsNode> finder) {
  final node = finder.evaluate().single;
  var rect = node.rect;
  for (SemanticsNode? n = node; n != null; n = n.parent) {
    if (n.transform case final transform?) {
      rect = MatrixUtils.transformRect(transform, rect);
    }
  }
  // The transforms end in physical pixels.
  return rect.center / tester.view.devicePixelRatio;
}

void main() {
  test('bundled skill directory layout and frontmatter match contract', () {
    final dirs =
        Directory('skills')
            .listSync()
            .whereType<Directory>()
            .map((d) => d.path.replaceAll(r'\', '/').split('/').last)
            .toList()
          ..sort();
    expect(dirs, _expectedSkills.keys.toList()..sort());

    for (final MapEntry(key: skillName, value: expectedFiles)
        in _expectedSkills.entries) {
      final actualFiles =
          Directory('skills/$skillName')
              .listSync(recursive: true)
              .whereType<File>()
              .map(
                (f) => f.path
                    .replaceAll(r'\', '/')
                    .substring('skills/$skillName/'.length),
              )
              .toList()
            ..sort();
      expect(actualFiles, expectedFiles);

      final skillMd = File('skills/$skillName/SKILL.md').readAsStringSync();
      final frontmatter = RegExp(
        r'^---\n(.*?)\n---\n',
        dotAll: true,
      ).firstMatch(skillMd);
      expect(frontmatter, isNotNull, reason: '$skillName missing frontmatter');
      final fm = frontmatter![1]!;
      expect(
        RegExp(
          '^name:\\s*${RegExp.escape(skillName)}\\s*\$',
          multiLine: true,
        ).hasMatch(fm),
        isTrue,
        reason: '$skillName frontmatter name mismatch',
      );
      expect(
        RegExp(r'^description:\s*\S', multiLine: true).hasMatch(fm),
        isTrue,
        reason: '$skillName frontmatter missing description',
      );
    }
  });

  test('each SKILL.md example matches its test/support file byte for byte', () {
    final tablesBlocks = _dartBlocks(File(_tablesSkill).readAsStringSync());
    expect(tablesBlocks, hasLength(1));
    expect(
      tablesBlocks.single,
      File('test/support/skill_example.dart').readAsStringSync(),
    );

    final customBlocks = _dartBlocks(File(_customSkill).readAsStringSync());
    expect(customBlocks, hasLength(1));
    expect(
      customBlocks.single,
      File('test/support/skill_customization_example.dart').readAsStringSync(),
    );

    final timelineBlocks = _dartBlocks(File(_timelineSkill).readAsStringSync());
    expect(timelineBlocks, hasLength(1));
    expect(
      timelineBlocks.single,
      File('test/support/skill_timeline_example.dart').readAsStringSync(),
    );
  });

  test('all skill examples execute cleanly', () {
    example.main();
    custom_example.main();
    timeline_example.main();
  });

  testWidgets('mz-table-tables example renders, sorts, selects, and groups', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      MzSortChange? sorted;
      MzSelectedRows? selected;
      await tester.pumpWidget(
        MaterialApp(
          builder: MzMaterialTableTheme.builder,
          home: Scaffold(
            body: example.peopleTable(
              sort: const [],
              onSort: (request) => sorted = request,
              selected: MzSelectedRows.none,
              onSelected: (change) =>
                  selected = change.applyTo(MzSelectedRows.none),
            ),
          ),
        ),
      );
      expect(find.semantics.byLabel('Carol'), findsOne);
      await tapHeader(tester, 'age');
      await tester.pump(kDoubleTapTimeout);
      expect(sorted?.keys.single.columnId, 'age');
      await tester.tapAt(_center(tester, find.semantics.byLabel('Alice')));
      await tester.pump(kDoubleTapTimeout);
      expect(selected?.keys, {2});

      await tester.pumpWidget(
        MaterialApp(
          builder: MzMaterialTableTheme.builder,
          home: Scaffold(
            body: MzTable(
              delegate: example.groupedByTeam(),
              columns: [
                MzColumn(
                  id: 'name',
                  title: 'Name',
                  text: (row) => switch (example.teamRows[row]) {
                    final example.Person p => p.name,
                    final team => '$team',
                  },
                ),
              ],
              grouping: const MzTableGrouping(),
            ),
          ),
        ),
      );
      expect(find.semantics.byLabel('Bob'), findsOne);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('mz-table-customization example paints, edits, and tears down', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final events = <MzCellEditEvent>[];
    final controller = MzTableController();
    addTearDown(controller.dispose);
    try {
      await tester.pumpWidget(
        MaterialApp(
          builder: MzMaterialTableTheme.builder,
          home: Scaffold(
            body: custom_example.customMetricsTable(
              controller: controller,
              onEdit: events.add,
            ),
          ),
        ),
      );
      expect(find.semantics.byLabel('Latency'), findsOne);
      expect(find.semantics.byLabel('4 / 5'), findsOne);

      // Double-tap the score cell to mount ScoreStepperEditor and commit.
      final scoreCenter = _center(tester, find.semantics.byLabel('4 / 5'));
      await tester.tapAt(scoreCenter);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(scoreCenter);
      await tester.pump();
      expect(find.byType(custom_example.ScoreStepperEditor), findsOneWidget);

      await tester.tap(find.text('4 / 5'));
      await tester.pump();
      expect(events.whereType<MzCellEditEnd>().single.value, 5);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('mz-table-timeline example renders bars on one controller', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: timeline_example.taskTimeline(onChanged: (_) {}),
        ),
      );
      final header = tester.element(find.byType(MzTimelineHeader));
      expect(
        MzSliverTable.maybeControllerOf(header),
        same(MzTimeline.of(header)),
        reason: "the timeline's controller is the table's own",
      );
      expect(find.semantics.byLabel(RegExp('^Design')), findsOne);

      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 3, 31),
      );
      addTearDown(timeline.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: timeline_example.drivenTimeline(timeline),
        ),
      );
      expect(timeline.hasColumn, isTrue);
      expect(timeline.hasClients, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  test(
    'all skill Markdown files pass lint, link, prose, and Mz* symbol checks',
    () {
      final declared = <String>{..._exportedBarrelSymbols()};
      final pkgConfig = jsonDecode(
        File('.dart_tool/package_config.json').readAsStringSync(),
      ) as Map<String, Object?>;
      final pkgBase = Directory('.dart_tool').absolute.uri;
      final sliverRoots = [
        for (final p
            in (pkgConfig['packages']! as List).cast<Map<String, Object?>>())
          if (p['name'] == 'mz_slivers')
            pkgBase
                .resolve('${p['rootUri']}/')
                .resolve('${p['packageUri']}')
                .toFilePath(),
      ];
      for (final root in ['lib', ...sliverRoots]) {
        for (final entity in Directory(root).listSync(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('.dart')) continue;
          final src = entity.readAsStringSync();
          for (final m in RegExp(
            r'(?:class|enum|typedef|mixin|extension type)\s+(Mz\w+)',
          ).allMatches(src)) {
            declared.add(m[1]!);
          }
        }
      }

      final mdFiles = _skillMarkdownFiles();
      expect(mdFiles, hasLength(9));

      for (final file in mdFiles) {
        final content = file.readAsStringSync();
        final path = file.path.replaceAll(r'\', '/');

        // Zero "legacy" prose anywhere in skills.
        expect(
          content.toLowerCase(),
          isNot(contains('legacy')),
          reason: '$path contains forbidden word "legacy"',
        );

        // Zero MD012 (multiple consecutive blank lines) & trailing spaces.
        expect(
          content,
          isNot(contains('\n\n\n')),
          reason: '$path has multiple consecutive blank lines (MD012)',
        );
        expect(
          content.endsWith('\n'),
          isTrue,
          reason: '$path must end with a single newline',
        );
        expect(
          content.endsWith('\n\n'),
          isFalse,
          reason: '$path must not end with trailing blank lines',
        );

        final lines = content.split('\n');
        var inFence = false;
        var prevHeadingLevel = 0;
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          expect(
            line.endsWith(' ') || line.endsWith('\t'),
            isFalse,
            reason: '$path:${i + 1} has trailing whitespace',
          );
          if (line.startsWith('```')) {
            if (!inFence) {
              expect(
                line.length,
                greaterThan(3),
                reason: '$path:${i + 1} fenced block missing language tag',
              );
              inFence = true;
            } else {
              expect(
                line,
                '```',
                reason: '$path:${i + 1} closing fence must be bare ```',
              );
              inFence = false;
            }
            continue;
          }
          if (inFence) continue;

          // Heading hierarchy check (never skip more than 1 level).
          final heading = RegExp(r'^(#{1,6})\s+\S').firstMatch(line);
          if (heading != null) {
            final level = heading[1]!.length;
            if (prevHeadingLevel == 0) {
              expect(
                level,
                1,
                reason: '$path:${i + 1} first heading must be H1',
              );
            } else {
              expect(
                level,
                lessThanOrEqualTo(prevHeadingLevel + 1),
                reason:
                    '$path:${i + 1} skips heading level '
                    '(H$prevHeadingLevel -> H$level)',
              );
            }
            prevHeadingLevel = level;
          }
        }
        expect(
          inFence,
          isFalse,
          reason: '$path has unclosed fenced code block',
        );

        // Relative links must point to existing files.
        final parentDir = file.parent.path.replaceAll(r'\', '/');
        for (final m in RegExp(
          r'\[[^\]]+\]\(([^)#]+)(?:#[^)]*)?\)',
        ).allMatches(content)) {
          final target = m[1]!;
          if (target.startsWith('http://') || target.startsWith('https://')) {
            continue;
          }
          expect(
            File('$parentDir/$target').existsSync(),
            isTrue,
            reason: '$path has broken relative link: $target',
          );
        }

        // Every Mz* identifier mentioned must be a real declared type/symbol.
        final named = {
          for (final m in RegExp(r'\bMz[A-Z]\w*').allMatches(content)) m[0]!,
        };
        expect(
          named.difference(declared),
          isEmpty,
          reason: '$path mentions unknown Mz* symbols',
        );
      }
    },
  );

  test('100% of exported public API symbols are documented in skills/', () {
    final exported = _exportedBarrelSymbols();
    expect(exported, isNotEmpty);

    final allSkillText = [
      for (final f in _skillMarkdownFiles()) f.readAsStringSync(),
    ].join('\n');

    final missing = [
      for (final symbol in exported)
        if (!RegExp('\\b${RegExp.escape(symbol)}\\b').hasMatch(allSkillText))
          symbol,
    ]..sort();
    expect(
      missing,
      isEmpty,
      reason: 'Exported symbols missing from skills/ (${missing.length})',
    );
  });

  test('every Dart snippet across all skills passes strict dart analyze', () {
    final tempDir = Directory.systemTemp.createTempSync(
      'mz_table_skill_snippets_',
    );
    try {
      // Reuse the package's resolved package_config.json offline by rewriting
      // relative rootUris against packages/mz_table/.dart_tool/.
      final pkgToolDir = Directory('.dart_tool').resolveSymbolicLinksSync();
      final pkgConfigFile = File('$pkgToolDir/package_config.json');
      final configJson =
          jsonDecode(pkgConfigFile.readAsStringSync()) as Map<String, Object?>;
      final baseUri = Uri.directory('$pkgToolDir/');
      final rawPackages = configJson['packages']! as List<Object?>;
      final rewrittenPackages = <Map<String, Object?>>[];
      for (final entry in rawPackages) {
        final pkg = Map<String, Object?>.of(entry! as Map<String, Object?>);
        final rootUri = pkg['rootUri']! as String;
        pkg['rootUri'] = baseUri.resolve(rootUri).toString();
        rewrittenPackages.add(pkg);
      }
      rewrittenPackages.add({
        'name': 'mz_table_skill_snippets',
        'rootUri': Uri.directory('${tempDir.path}/').toString(),
        'packageUri': 'lib/',
        'languageVersion': '3.13',
      });
      configJson['packages'] = rewrittenPackages;

      Directory('${tempDir.path}/.dart_tool').createSync();
      File('${tempDir.path}/.dart_tool/package_config.json')
          .writeAsStringSync(jsonEncode(configJson));
      File('${tempDir.path}/pubspec.yaml').writeAsStringSync('''
name: mz_table_skill_snippets
publish_to: none
environment:
  sdk: '>=3.13.0 <4.0.0'
dependencies:
  flutter:
    sdk: flutter
  mz_table: any
''');
      File('${tempDir.path}/analysis_options.yaml')
          .writeAsStringSync(File('analysis_options.yaml').readAsStringSync());

      final testDir = Directory('${tempDir.path}/test')..createSync();
      var snippetCount = 0;
      for (final file in _skillMarkdownFiles()) {
        final rel = file.path
            .replaceAll(r'\', '/')
            .replaceAll('/', '_')
            .replaceAll('-', '_')
            .replaceAll('.md', '')
            .toLowerCase();
        final blocks = _dartBlocks(file.readAsStringSync());
        for (var i = 0; i < blocks.length; i++) {
          snippetCount++;
          File('${testDir.path}/${rel}_$i.dart').writeAsStringSync(blocks[i]);
        }
      }
      expect(snippetCount, greaterThanOrEqualTo(10));

      final result = Process.runSync(_dartExecutable(), [
        '--suppress-analytics',
        'analyze',
        '--fatal-infos',
        '--fatal-warnings',
        '--format=machine',
        testDir.path,
      ], workingDirectory: tempDir.path);
      final found = [
        for (final line in const LineSplitter().convert('${result.stdout}'))
          if (line.contains('|')) line,
      ];
      // Flutter 3.50 deprecates its Material library for a package that apps on
      // the older versions this package supports do not depend on.
      const moved = "'package:flutter/material.dart' is deprecated";
      expect(
        found.where((line) => !line.contains(moved)),
        isEmpty,
        reason:
            'Strict analysis failed on skill snippets ($snippetCount total)',
      );
      expect(
        result.exitCode == 0 || found.isNotEmpty,
        isTrue,
        reason: '${result.stdout}\n${result.stderr}',
      );
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  });
}
