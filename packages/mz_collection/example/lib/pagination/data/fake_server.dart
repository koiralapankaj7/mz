import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mz_collection/pagination.dart';
import 'package:mz_collection_example/pagination/data/ticket.dart';

/// Live knobs of the fake server; every page shows them in its control panel.
class ServerSettings extends ChangeNotifier {
  /// Creates settings with optional starting values.
  ServerSettings({
    int latencyMs = 500,
    int totalItems = 50,
    int olderItems = 30,
    bool useCursors = false,
  }) : _latencyMs = latencyMs,
       _totalItems = totalItems,
       _olderItems = olderItems,
       _useCursors = useCursors;

  int _latencyMs;
  int _totalItems;
  int _olderItems;
  bool _useCursors;
  bool _failNext = false;
  double _failureRate = 0;
  bool _emptyPages = false;

  /// Simulated network latency.
  int get latencyMs => _latencyMs;
  set latencyMs(int value) => _set(() => _latencyMs = value);

  /// Items available at the trailing edge.
  int get totalItems => _totalItems;
  set totalItems(int value) => _set(() => _totalItems = value);

  /// Older items available at the leading edge.
  int get olderItems => _olderItems;
  set olderItems(int value) => _set(() => _olderItems = value);

  /// Whether a first request (EmptyToken) answers with cursor tokens.
  bool get useCursors => _useCursors;
  set useCursors(bool value) => _set(() => _useCursors = value);

  /// Fail exactly the next request.
  bool get failNext => _failNext;
  set failNext(bool value) => _set(() => _failNext = value);

  /// Probability (0..1) that any request fails.
  double get failureRate => _failureRate;
  set failureRate(double value) => _set(() => _failureRate = value);

  /// Answer every request with an empty page (no items, end of data).
  bool get emptyPages => _emptyPages;
  set emptyPages(bool value) => _set(() => _emptyPages = value);

  bool _disposed = false;

  void _set(void Function() change) {
    change();
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Consumes a one-shot or random failure.
  bool takeFailure(Random random) {
    if (_failNext) {
      failNext = false;
      return true;
    }
    return _failureRate > 0 && random.nextDouble() < _failureRate;
  }
}

/// Error thrown by the fake transport.
class FakeServerException implements Exception {
  /// Creates the exception.
  const FakeServerException(this.requestNumber);

  /// Which request failed.
  final int requestNumber;

  @override
  String toString() => 'HTTP 503 Service Unavailable (request #$requestNumber)';
}

/// In-memory ticket API with latency, failures and empty pages.
///
/// Understands every built-in token: [EmptyToken] starts at zero,
/// [OffsetToken] and [CursorToken] continue, [EndToken] is rejected.
/// [PaginationEdge.leading] / [PaginationEdge.top] return older (negative)
/// ids; [PaginationEdge.none] returns the children of `extra['folder']`.
class FakeTicketServer extends ChangeNotifier {
  /// Creates a server driven by [settings].
  FakeTicketServer(this.settings, {int seed = 7}) : _random = Random(seed);

  /// Live knobs.
  final ServerSettings settings;
  final Random _random;
  int _requests = 0;
  int _inFlight = 0;
  bool _disposed = false;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Requests received so far.
  int get requestCount => _requests;

  /// Requests currently waiting on latency.
  int get inFlight => _inFlight;

  /// Encodes an opaque cursor for [offset].
  static CursorToken cursorFor(int offset) =>
      CursorToken(base64Url.encode(utf8.encode('after:$offset')));

  /// Decodes a cursor produced by [cursorFor].
  static int offsetOfCursor(CursorToken token) =>
      int.parse(utf8.decode(base64Url.decode(token.cursor)).split(':').last);

  /// Offset encoded by [token].
  static int offsetOf(PageToken token) => switch (token) {
    OffsetToken(:final offset) => offset,
    final CursorToken cursor => offsetOfCursor(cursor),
    EmptyToken() => 0,
    EndToken() => throw ArgumentError('EndToken has nothing to load'),
    _ => throw ArgumentError('Unsupported token $token'),
  };

  /// Loads a page, optionally restricted by [where]; [latency] overrides the
  /// configured latency for this request.
  Future<PageResponse<Ticket>> load(
    PaginationRequest request, {
    bool Function(Ticket ticket)? where,
    Duration? latency,
  }) async {
    final number = ++_requests;
    _inFlight++;
    _changed();
    try {
      await Future<void>.delayed(
        latency ?? Duration(milliseconds: settings.latencyMs),
      );
      if (settings.takeFailure(_random)) throw FakeServerException(number);
      if (settings.emptyPages) return const PageResponse.empty();
      final folder = request.extra?['folder'] as String?;
      if (request.edge == PaginationEdge.none && folder != null) {
        return _page(
          request,
          total: 12,
          make: (i) => Ticket.generate(i, folder: folder),
        );
      }
      if (request.edge == PaginationEdge.leading ||
          request.edge == PaginationEdge.top) {
        return _olderPage(request);
      }
      return _page(
        request,
        total: settings.totalItems,
        make: Ticket.generate,
        where: where,
      );
    } finally {
      _inFlight--;
      _changed();
    }
  }

  PageResponse<Ticket> _page(
    PaginationRequest request, {
    required int total,
    required Ticket Function(int index) make,
    bool Function(Ticket ticket)? where,
  }) {
    final all = [
      for (var i = 0; i < total; i++) make(i),
    ].where(where ?? (_) => true).toList();
    final offset = offsetOf(request.token);
    final end = min(offset + request.limit, all.length);
    final cursor =
        request.token is CursorToken ||
        (request.token is EmptyToken && settings.useCursors);
    return PageResponse(
      items: all.sublist(min(offset, all.length), end),
      nextToken: end >= all.length
          ? const EndToken()
          : cursor
          ? cursorFor(end)
          : OffsetToken(end, total: all.length),
      totalCount: all.length,
      childHints: {
        for (final ticket in all.sublist(min(offset, all.length), end))
          '${ticket.id}': ticket.id.isEven,
      },
    );
  }

  PageResponse<Ticket> _olderPage(PaginationRequest request) {
    final loaded = offsetOf(request.token);
    final count = min(request.limit, settings.olderItems - loaded);
    final items = [
      for (var i = loaded + count; i > loaded; i--) Ticket.generate(-i),
    ];
    final next = loaded + count;
    return PageResponse(
      items: items,
      nextToken: next >= settings.olderItems
          ? const EndToken()
          : OffsetToken(next, total: settings.olderItems),
      totalCount: settings.olderItems,
    );
  }
}
