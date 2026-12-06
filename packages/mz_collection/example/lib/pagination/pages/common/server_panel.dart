import 'package:flutter/material.dart';
import 'package:mz_collection_example/pagination/data/fake_server.dart';
import 'package:mz_collection_example/pagination/shell/controls.dart';

/// Control-panel section for the fake server's latency/error/empty toggles.
class ServerPanel extends StatelessWidget {
  /// Creates the panel for [server].
  const ServerPanel({
    required this.server,
    this.showCursors = false,
    super.key,
  });

  /// The page's server.
  final FakeTicketServer server;

  /// Whether to show the cursor-token switch.
  final bool showCursors;

  @override
  Widget build(BuildContext context) {
    final settings = server.settings;
    return ListenableBuilder(
      listenable: Listenable.merge([settings, server]),
      builder: (context, _) => ControlSection(
        title: 'Fake server',
        children: [
          LabeledSlider(
            label: 'Latency',
            value: settings.latencyMs.toDouble(),
            min: 0,
            max: 3000,
            divisions: 30,
            format: (v) => '${v.round()} ms',
            onChanged: (v) => settings.latencyMs = v.round(),
          ),
          LabeledSlider(
            label: 'Random failure rate',
            value: settings.failureRate,
            min: 0,
            max: 1,
            divisions: 10,
            format: (v) => '${(v * 100).round()} %',
            onChanged: (v) => settings.failureRate = v,
          ),
          LabeledSwitch(
            label: 'Fail the next request',
            value: settings.failNext,
            onChanged: (v) => settings.failNext = v,
          ),
          LabeledSwitch(
            label: 'Return empty pages',
            value: settings.emptyPages,
            onChanged: (v) => settings.emptyPages = v,
          ),
          if (showCursors)
            LabeledSwitch(
              label: 'Answer with cursor tokens',
              value: settings.useCursors,
              onChanged: (v) => settings.useCursors = v,
            ),
          LabeledSlider(
            label: 'Items on the server',
            value: settings.totalItems.toDouble(),
            min: 0,
            max: 200,
            // Continuous: pages start at counts like 43 that a 10-step grid
            // would draw (and announce) at 40.
            onChanged: (v) => settings.totalItems = v.round(),
          ),
          Text(
            'Requests: ${server.requestCount}   in flight: ${server.inFlight}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
