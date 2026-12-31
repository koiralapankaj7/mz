import 'package:flutter/material.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/sample_data.dart';
import 'package:mz_collection_example/shell/controls.dart';
import 'package:mz_collection_example/shell/feature_scaffold.dart';
import 'package:mz_collection_example/shell/feature_state.dart';
import 'package:mz_collection_example/shell/widgets/projection_list.dart';

/// Substring search (SearchFilter), typo-tolerant search
/// (FuzzySearchFilter) and the fuzzy matching functions.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> with FeatureState<SearchPage> {
  final _filter = FilterManager<Employee>();
  late final _controller = CollectionController<Employee>(
    keyOf: (e) => e.id,
    filter: _filter,
  )..addAll(SampleData.employees(80));
  late final _projection = CollectionProjection<Employee>(
    controller: _controller,
  );
  final _a = TextEditingController(text: 'Engneering');
  final _b = TextEditingController(text: 'Engineering');
  var _fuzzy = false;
  var _matchEmpty = false;
  var _maxDistance = 2;
  double? _minSimilarity;
  FuzzyMatchStrategy _strategy = FuzzyMatchStrategy.contains;
  var _caseSensitive = false;
  var _query = '';

  Iterable<String?> _values(Employee e) => [e.name, e.department, e.city];

  @override
  void initState() {
    super.initState();
    _install();
    watch(_projection);
    watch(_controller, () => 'matches ${_controller.length}');
  }

  /// Puts the configured search filter into the manager (replacing the
  /// previous one); options are final, so a change means a new filter.
  void _install() {
    for (final id in ['search', 'fuzzy_search']) {
      _filter.remove(id)?.close();
    }
    _filter.add(
      _fuzzy
          ? FuzzySearchFilter<Employee>(
              valuesRetriever: _values,
              maxDistance: _maxDistance,
              minSimilarity: _minSimilarity,
              strategy: _strategy,
              caseSensitive: _caseSensitive,
              query: _query,
            )
          : SearchFilter<Employee>(
              valuesRetriever: _values,
              matchEmptyValues: _matchEmpty,
              query: _query,
            ),
    );
  }

  void _reconfigure(String label, void Function() change) => run(label, () {
    change();
    _install();
  });

  void _setQuery(String query) {
    _query = query;
    final filter = _filter.filters.single;
    log.action('query = "$query"');
    switch (filter) {
      case final FuzzySearchFilter<Employee> fuzzy:
        fuzzy.query = query;
      case final SearchFilter<Employee> search:
        search.query = query;
    }
  }

  @override
  void dispose() {
    _projection.close();
    _controller.dispose();
    _filter.close();
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  TextSpan _highlight(String text, ThemeData theme) {
    if (_query.isEmpty) return TextSpan(text: text);
    final match = findBestSubstringMatch(
      text,
      _query,
      maxDistance: _fuzzy ? _maxDistance : 0,
      // SearchFilter is always case-insensitive.
      caseSensitive: _fuzzy && _caseSensitive,
    );
    if (match == null) return TextSpan(text: text);
    return TextSpan(
      children: [
        TextSpan(text: text.substring(0, match.start)),
        TextSpan(
          text: text.substring(match.start, match.end),
          style: TextStyle(
            backgroundColor: theme.colorScheme.tertiaryContainer,
            fontWeight: FontWeight.bold,
          ),
        ),
        TextSpan(text: text.substring(match.end)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final candidates = [...SampleData.departments, 'Toronto', 'Vancouver'];
    return FeatureScaffold(
      title: 'Search and fuzzy search',
      summary:
          'SearchFilter matches a case-insensitive substring of any value '
          'from valuesRetriever. FuzzySearchFilter tolerates typos '
          '(Levenshtein distance, at most half the query length) with four '
          'strategies.',
      tryThis:
          'Type "engneer": no substring match; turn on fuzzy: it matches.\n'
          'Change maxDistance to 0 and strategy to startsWith.\n'
          'Use the utilities to compare two strings.',
      log: log,
      controls: [
        ControlField(label: 'search query', onChanged: _setQuery, width: 220),
        ToggleChip(
          'fuzzy',
          value: _fuzzy,
          onChanged: (v) => _reconfigure('fuzzy = $v', () => _fuzzy = v),
        ),
        if (!_fuzzy)
          ToggleChip(
            'matchEmptyValues',
            value: _matchEmpty,
            onChanged: (v) =>
                _reconfigure('matchEmptyValues = $v', () => _matchEmpty = v),
          ),
        if (_fuzzy) ...[
          LabeledDropdown<int>(
            label: 'maxDistance',
            value: _maxDistance,
            values: const [0, 1, 2, 3],
            onChanged: (v) =>
                _reconfigure('maxDistance = $v', () => _maxDistance = v),
          ),
          LabeledDropdown<double?>(
            label: 'minSimilarity',
            value: _minSimilarity,
            values: const [null, 0.6, 0.8],
            describe: (v) => v == null ? 'off' : '$v',
            onChanged: (v) =>
                _reconfigure('minSimilarity = $v', () => _minSimilarity = v),
          ),
          LabeledDropdown<FuzzyMatchStrategy>(
            label: 'strategy',
            value: _strategy,
            values: FuzzyMatchStrategy.values,
            describe: (s) => s.name,
            onChanged: (v) =>
                _reconfigure('strategy = ${v.name}', () => _strategy = v),
          ),
          ToggleChip(
            'caseSensitive',
            value: _caseSensitive,
            onChanged: (v) =>
                _reconfigure('caseSensitive = $v', () => _caseSensitive = v),
          ),
        ],
        ControlGroup('Matching utilities', [
          ControlField(label: 'a', controller: _a, width: 130),
          ControlField(label: 'b', controller: _b, width: 130),
          ActionButton(
            'distances',
            () => run(
              'levenshtein / damerau / similarity',
              () =>
                  'levenshtein ${levenshteinDistance(_a.text, _b.text)}, '
                  'damerau ${damerauLevenshteinDistance(_a.text, _b.text)}, '
                  'similarity '
                  '${similarity(_a.text, _b.text).toStringAsFixed(2)}',
            ),
          ),
          ActionButton(
            'findBestMatch(a)',
            () => run(
              'findBestMatch(a, departments + cities)',
              () => findBestMatch(_a.text, candidates, maxDistance: 3),
            ),
          ),
          ActionButton(
            'findAllMatches(a)',
            () => run(
              'findAllMatches(a, departments + cities)',
              () => findAllMatches(_a.text, candidates, maxDistance: 4),
            ),
          ),
          ActionButton(
            'substring matches of a in b',
            () => run(
              'findAllSubstringMatches(b, a)',
              () => findAllSubstringMatches(_b.text, _a.text),
            ),
          ),
          ActionButton(
            'SearchFilter.matches',
            () => run(
              'SearchFilter.matches([b], a)',
              () => SearchFilter.matches([_b.text], _a.text),
            ),
          ),
        ]),
      ],
      status: StatusLine({
        'filter': _filter.filters.single.runtimeType,
        'query': '"$_query"',
        'matches': _controller.length,
      }),
      body: ProjectionList<Employee>(
        projection: _projection,
        emptyText: 'No match',
        itemBuilder: (context, employee, index) => ListTile(
          dense: true,
          title: Text.rich(_highlight(employee.name, theme)),
          subtitle: Text.rich(
            TextSpan(
              children: [
                _highlight(employee.department, theme),
                const TextSpan(text: ' · '),
                _highlight(employee.city ?? '(no city)', theme),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
