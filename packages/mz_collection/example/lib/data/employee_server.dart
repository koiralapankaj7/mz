import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection_example/data/employee.dart';
import 'package:mz_collection_example/data/fake_backend.dart';

/// A fake paged employee API.
///
/// - Trailing pages start at [anchor] and move forward; leading pages end at
///   [anchor] and move backward, so both edges can grow.
/// - Remote filters (`department`, `active`), the search term and sort
///   criteria in the [PageRequest] are applied server side.
/// - A request with `extra['nodeId']` pages one department (per-group
///   paging); the first group page starts after [initialPerGroup] rows that
///   the initial page already delivered.
class EmployeeServer extends FakeBackend {
  EmployeeServer({
    required this.rows,
    this.anchor = 0,
    this.cursorTokens = false,
    this.initialPerGroup,
    super.latency,
  });

  final List<Employee> rows;
  int anchor;
  bool cursorTokens;

  /// When set, the initial page returns this many rows per department plus
  /// a child hint for every department.
  final int? initialPerGroup;

  /// Rows the server reports as consumed per page (legacy metadata); null
  /// reports the page length.
  int? consumedPerPage;

  Future<PageResponse<Employee>> fetch(PageRequest request) async {
    final nodeId = request.extra?['nodeId'] as String?;
    await roundTrip(
      '${nodeId == null ? request.edge.id : 'group $nodeId'} '
      '${request.token} limit ${request.limit}',
    );
    final data = _query(request);
    if (nodeId != null) {
      final [department] = CollectionController.groupKeysOf(nodeId);
      return _groupPage(request, data, department);
    }
    if (initialPerGroup case final perGroup? when request.token.isEmpty) {
      return _initialGroups(data, perGroup);
    }
    final start = FakeBackend.offsetOf(request.token);
    if (request.edge == PaginationEdge.leading) {
      final end = math.min(start ?? anchor, data.length);
      final from = math.max(0, end - request.limit);
      return _page(data.sublist(from, end), next: from > 0 ? from : null);
    }
    final from = math.min(start ?? anchor, data.length);
    final end = math.min(from + request.limit, data.length);
    return _page(
      data.sublist(from, end),
      next: end < data.length ? end : null,
      total: data.length,
    );
  }

  PageResponse<Employee> _page(
    List<Employee> items, {
    required int? next,
    int? total,
    Map<String, bool>? hints,
  }) {
    onEvent?.call(
      '← ${items.length} rows, next ${next ?? 'end'}'
      '${hints == null ? '' : ', hints ${hints.keys.join(', ')}'}',
    );
    return PageResponse(
      items: items,
      nextToken: next == null
          ? PageToken.end
          : FakeBackend.tokenFor(next, cursor: cursorTokens),
      totalCount: total,
      childHints: hints,
      consumedCount: consumedPerPage ?? items.length,
    );
  }

  PageResponse<Employee> _initialGroups(List<Employee> data, int perGroup) {
    final byGroup = <String, List<Employee>>{};
    for (final row in data) {
      (byGroup[row.department] ??= []).add(row);
    }
    return _page(
      [for (final rows in byGroup.values) ...rows.take(perGroup)],
      next: null,
      hints: {
        for (final MapEntry(:key, :value) in byGroup.entries)
          'department:$key': value.length > perGroup,
      },
    );
  }

  PageResponse<Employee> _groupPage(
    PageRequest request,
    List<Employee> data,
    String nodeId,
  ) {
    final department = nodeId.split('/').last;
    final group = [
      for (final row in data)
        if (row.department == department) row,
    ];
    final from = math.min(
      FakeBackend.offsetOf(request.token) ?? initialPerGroup ?? 0,
      group.length,
    );
    final end = math.min(from + request.limit, group.length);
    return _page(
      group.sublist(from, end),
      next: end < group.length ? end : null,
    );
  }

  List<Employee> _query(PageRequest request) {
    Iterable<Employee> result = rows;
    for (final criteria in request.filters ?? const <FilterCriteria>[]) {
      final values = criteria.values.toSet();
      result = switch (criteria.id) {
        'department' => result.where((e) => values.contains(e.department)),
        'active' => result.where((e) => values.contains(e.active)),
        'role' => result.where((e) => values.contains(e.role)),
        _ => result,
      };
    }
    if (request.search case final term? when term.isNotEmpty) {
      final lower = term.toLowerCase();
      result = result.where((e) => e.name.toLowerCase().contains(lower));
    }
    final list = result.toList();
    final sorts = [
      for (final sort in request.sort ?? const <SortCriteria>[])
        if (sort.isActive) sort,
    ];
    if (sorts.isNotEmpty) {
      list.sort((a, b) {
        for (final sort in sorts) {
          final result = switch (sort.id) {
            'name' => a.name.compareTo(b.name),
            'salary' => a.salary.compareTo(b.salary),
            'joined' => a.joined.compareTo(b.joined),
            _ => 0,
          };
          if (result != 0) {
            return sort.order == SortOrder.descending ? -result : result;
          }
        }
        return 0;
      });
    }
    return list;
  }
}
