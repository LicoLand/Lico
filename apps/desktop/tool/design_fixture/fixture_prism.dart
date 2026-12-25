import 'dart:async';
import 'dart:convert';

import 'fixture_data.dart';

/// Dev-only Prism room (`--dart-define=FIXTURE_PRISM=true`): one specialist
/// waits for the user's permission and another has a request settled by the
/// Assistant a moment later, so both can be reviewed as they happen.
const fixturePrismEnabled = bool.fromEnvironment('FIXTURE_PRISM');

final fixturePrismRoom = FixturePrismRoom();

final class FixturePrismRoom {
  static const _asking = 'fixture-run-codex';
  static const _delegated = 'fixture-run-opencode';

  final int _started = DateTime.now().millisecondsSinceEpoch;
  int _sequence = 1;
  Completer<void> _changed = Completer();
  final List<Map<String, dynamic>> _decisions = [];
  final Set<String> _cancelled = {};
  bool _waiting = true;
  bool _scheduled = false;

  /// The two tasks as the room's history shows them.
  static List<Map<String, dynamic>> history(int after) => [
    for (final (index, run, agent, name) in [
      (1, _asking, 'codex', 'Codex'),
      (2, _delegated, 'opencode', 'OpenCode'),
    ])
      {
        'id': 'ev-prism-$index',
        'conversationId': fixtureGroupId,
        'sequence': after + index,
        'authorMembershipId': agentMembershipId('lico-agent'),
        'kind': 'availability',
        'correlationId': run,
        'createdAtUnixMs': DateTime.now().millisecondsSinceEpoch,
        'finalized': true,
        'parts': [
          {
            'id': 'ev-prism-$index-p1',
            'eventId': 'ev-prism-$index',
            'ordinal': 0,
            'kind': 'metadata',
            'content': jsonEncode({
              'kind': 'dynamic-room.summon',
              'summonId': run,
              'runId': run,
              'agentId': agent,
              'membershipId': agentMembershipId(agent),
              'displayName': name,
              'posture': 'workcard',
            }),
            'createdAtUnixMs': DateTime.now().millisecondsSinceEpoch,
          },
        ],
      },
  ];

  Map<String, dynamic> _run(String id, String agent) {
    final waiting = id == _asking && _waiting && !_cancelled.contains(id);
    return {
      'runId': id,
      'seatId': agentMembershipId(agent),
      'agentId': agent,
      'state': _cancelled.contains(id)
          ? 'cancelled'
          : waiting
          ? 'waiting-approval'
          : 'running',
      'posture': 'workcard',
      'mode': 'async',
      'createdAtUnixMs': _started,
      'updatedAtUnixMs': DateTime.now().millisecondsSinceEpoch,
      'progressEventsCount': _sequence,
      'lastProgressKind': waiting ? 'approval_pending' : 'tool: read',
      'lastProgressSummary': waiting ? 'Run the desktop tests' : 'tool: read',
      if (waiting)
        'pendingApprovals': [
          {
            'event': 'agent.approval.needed',
            'sessionId': 'fixture-session-codex',
            'turnId': 'fixture-turn-codex',
            'payload': {
              'agentId': agent,
              'adapterCallbackTokenRef': 'fixture-codex-callback',
              'approvalId': 'fixture-codex-approval',
              'displaySummary': '运行 npm run client:test 确认改动没有影响其他页面',
              'requestedTools': ['run_command'],
            },
          },
        ],
      if (id == _delegated) 'approvalDecisions': _decisions,
    };
  }

  Map<String, dynamic> list() => {
    'ok': true,
    'conversationId': fixtureGroupId,
    'latestEventSeq': 0,
    'latestProgressSeq': _sequence,
    'activeCount': 2 - _cancelled.length,
    'runs': [_run(_asking, 'codex'), _run(_delegated, 'opencode')],
  };

  Future<Map<String, dynamic>> wait(Map<String, dynamic> params) async {
    if (!_scheduled) {
      _scheduled = true;
      Timer(const Duration(seconds: 6), _settleByAssistant);
    }
    final since = (params['sinceProgressSeq'] as num?)?.toInt() ?? 0;
    if (since >= _sequence) {
      await Future.any([
        _changed.future,
        Future<void>.delayed(
          Duration(
            milliseconds: (params['timeoutMs'] as num?)?.toInt() ?? 2500,
          ),
        ),
      ]);
    }
    return {
      ...list(),
      'wakeReason': since < _sequence ? 'progress' : 'timeout',
      'stalledRunIds': const <String>[],
      'progressEvents': const <Object>[],
    };
  }

  void _settleByAssistant() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _decisions.add({
      'approvalId': 'fixture-opencode-approval',
      'outcome': 'allowed',
      'by': 'assistant',
      'risk': 'low',
      'summary': '读取 assets/appearance-presets 里的两份主题配置',
      'requestedTools': ['read'],
      'reason': '要核对两份主题的颜色是否一致，必须先看到原文件。',
      'feasibility': '只读两份 JSON，几秒内完成；结果不对可以随时让它重看，不会留下改动。',
      'requestedAtUnixMs': now - 2100,
      'decidedAtUnixMs': now,
    });
    _advance();
  }

  Map<String, dynamic> steer() {
    _waiting = false;
    _advance();
    return const {'ok': true};
  }

  Map<String, dynamic> cancel(Map<String, dynamic> params) {
    _cancelled.add('${params['runId']}');
    _advance();
    return {'ok': true, 'runId': params['runId'], 'cancelled': true};
  }

  void _advance() {
    _sequence += 1;
    _changed.complete();
    _changed = Completer();
  }
}
