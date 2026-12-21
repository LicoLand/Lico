import 'dart:async';
import 'dart:convert';

import 'package:licoup/src/contracts/agent_command_runner.dart';
import 'package:licoup/src/contracts/agent_usage_models.dart';

export 'package:licoup/src/contracts/agent_usage_models.dart';

const Duration defaultAgentUsageReportTimeout = Duration(seconds: 15);
const Duration defaultAgentUsageScanTimeout = Duration(seconds: 60);
const Duration defaultModelRegistryReadTimeout = Duration(seconds: 15);
const Duration defaultModelRegistryRefreshTimeout = Duration(seconds: 60);

/// Every native usage command is awaited for a bounded time so a cold scan
/// over a large history cannot leave the statistics panel waiting forever.
/// The deadline only stops waiting: the native process keeps running and
/// still persists its retained report, which the next load picks up.
class AgentUsageService {
  const AgentUsageService({
    this.reportTimeout = defaultAgentUsageReportTimeout,
    this.scanTimeout = defaultAgentUsageScanTimeout,
    this.registryReadTimeout = defaultModelRegistryReadTimeout,
    this.registryRefreshTimeout = defaultModelRegistryRefreshTimeout,
  });

  final Duration reportTimeout;
  final Duration scanTimeout;
  final Duration registryReadTimeout;
  final Duration registryRefreshTimeout;

  // The runner owns the native session and data root. A caller's deadline
  // must not evict work that the same runner can still join.
  static final _flights = Expando<Map<String, Future<Map<String, dynamic>>>>();

  Future<Map<String, dynamic>> _joinCommand(
    AgentCommandRunner runner,
    List<String> args,
  ) {
    final flights = _flights[runner] ??= {};
    final key = jsonEncode(args);
    return flights.putIfAbsent(
      key,
      () => runner.runCli(args).whenComplete(() {
        flights.remove(key);
      }),
    );
  }

  Future<AgentModelRegistryResult> readModelRegistry({
    required AgentCommandRunner agentService,
  }) async => AgentModelRegistryResult.fromJson(
    await _bounded(
      agentService.runCli(['statistics', 'models', 'read']),
      registryReadTimeout,
      'model-registry read',
    ),
  );

  Future<AgentModelRegistryResult> refreshModelRegistry({
    required AgentCommandRunner agentService,
  }) async => AgentModelRegistryResult.fromJson(
    await _bounded(
      _joinCommand(agentService, ['statistics', 'models', 'refresh']),
      registryRefreshTimeout,
      'model-registry refresh',
    ),
  );

  Future<AgentUsageReport> scan({
    required AgentCommandRunner agentService,
    String agentId = '',
    bool forceRefresh = false,
    int historyDays = 90,
  }) async {
    final args = ['statistics', 'token', 'usage', 'scan'];
    if (agentId.trim().isNotEmpty) {
      args.addAll(['--agent', agentId.trim()]);
    }
    if (forceRefresh) {
      args.add('--force-refresh');
    }
    final normalizedHistoryDays = historyDays.clamp(1, 90).toInt();
    args.addAll(['--history-days', normalizedHistoryDays.toString()]);
    args.addAll([
      '--timezone-offset-minutes',
      DateTime.now().timeZoneOffset.inMinutes.toString(),
    ]);
    args.addAll([
      '--timezone-transitions-json',
      jsonEncode(_localTimezoneTransitions(normalizedHistoryDays)),
    ]);
    final output = await _bounded(
      _joinCommand(agentService, args),
      scanTimeout,
      'agent-usage scan',
    );
    return AgentUsageReport.fromJson(output);
  }

  Future<List<AgentUsageReport>> reports({
    required AgentCommandRunner agentService,
    String agentId = '',
    int limit = 10,
  }) async {
    final args = [
      'statistics',
      'token',
      'usage',
      'report',
      '--limit',
      limit.toString(),
    ];
    if (agentId.trim().isNotEmpty) {
      args.addAll(['--agent', agentId.trim()]);
    }
    final output = await _bounded(
      agentService.runCli(args),
      reportTimeout,
      'agent-usage report',
    );
    if (output['schemaVersion'] != AgentUsageReport.currentSchemaVersion ||
        output['mode'] != AgentUsageReport.currentMode ||
        output['tokenSourceMode'] != AgentUsageReport.currentTokenSourceMode) {
      throw const FormatException('Unsupported agent usage reports envelope.');
    }
    _validateWorkflowProjection(output);
    final reports = output['reports'];
    if (reports is! List) {
      throw const FormatException('Invalid agent usage reports payload.');
    }
    return reports
        .map((report) {
          if (report is! Map<String, dynamic>) {
            throw const FormatException('Invalid agent usage report entry.');
          }
          return AgentUsageReport.fromJson(report);
        })
        .toList(growable: false);
  }
}

Future<T> _bounded<T>(Future<T> pending, Duration limit, String command) {
  if (limit <= Duration.zero) return pending;
  return pending.timeout(
    limit,
    onTimeout: () => throw TimeoutException('$command timed out', limit),
  );
}

/// Retained-report responses carry the current Graph usage projection beside
/// the report list. Unknown generations fail at this service boundary.
void _validateWorkflowProjection(Map<String, dynamic> output) {
  if (!output.containsKey('workflow')) return;
  final payload = <String, dynamic>{
    'schemaVersion': AgentUsageReport.currentSchemaVersion,
    'mode': AgentUsageReport.currentMode,
    'tokenSourceMode': AgentUsageReport.currentTokenSourceMode,
    'generatedAt': '',
    'summary': const <String, dynamic>{},
    'agents': const <Map<String, dynamic>>[],
    'workflow': output['workflow'],
  };
  AgentUsageReport.fromJson(payload);
}

List<Map<String, int>> _localTimezoneTransitions(int historyDays) {
  final now = DateTime.now().toUtc();
  final start = now.subtract(Duration(days: historyDays + 7));
  final end = now.add(const Duration(days: 2));
  var cursor = start;
  var currentOffset = cursor.toLocal().timeZoneOffset.inMinutes;
  final transitions = <Map<String, int>>[
    {'atEpochSeconds': 0, 'offsetMinutes': currentOffset},
  ];
  while (cursor.isBefore(end)) {
    final candidate = cursor.add(const Duration(hours: 6));
    final next = candidate.isAfter(end) ? end : candidate;
    final nextOffset = next.toLocal().timeZoneOffset.inMinutes;
    if (nextOffset != currentOffset) {
      var low = cursor.millisecondsSinceEpoch ~/ 1000;
      var high = next.millisecondsSinceEpoch ~/ 1000;
      while (high - low > 1) {
        final middle = low + ((high - low) ~/ 2);
        final offset = DateTime.fromMillisecondsSinceEpoch(
          middle * 1000,
          isUtc: true,
        ).toLocal().timeZoneOffset.inMinutes;
        if (offset == currentOffset) {
          low = middle;
        } else {
          high = middle;
        }
      }
      currentOffset = DateTime.fromMillisecondsSinceEpoch(
        high * 1000,
        isUtc: true,
      ).toLocal().timeZoneOffset.inMinutes;
      transitions.add({'atEpochSeconds': high, 'offsetMinutes': currentOffset});
    }
    cursor = next;
  }
  return transitions;
}
