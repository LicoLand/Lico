import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/application/controller/client_controller.dart';
import 'package:licoup/src/backend/features/agents/services/agent_conversation_service.dart';
import 'package:licoup/src/contracts/agent_conversation_tab_activity.dart';
import 'package:licoup/src/contracts/generated/conversation_protocol.g.dart';
import 'package:licoup/src/projections/conversation/conversation_projection_producer.dart';

import 'fixtures/client_controller/support/fake_agent_service.dart';
import 'support/fake_conversation_transport.dart';

const _alpha = 'conversation:alpha';
const _beta = 'conversation:beta';

/// One group turn of Codex that parks a request. Every attach replays the turn
/// from its start, as the native host does.
final class _Host {
  bool failDecision = false;
  final List<StreamController<Map<String, dynamic>>> streams = [];

  late final transport = FakeConversationTransport(
    command: (method, params) async => switch (method) {
      ConversationProtocolMethod.clientConversationExecute => {
        'ok': true,
        'result': switch (params['action']) {
          'conversation.list' => [_summary(_alpha), _summary(_beta)],
          'conversation.get' => _conversation(
            params['conversationId'].toString(),
          ),
          'conversation.events.page' => {
            'events': const <Object>[],
            'totalCount': 0,
          },
          _ => const <String, dynamic>{},
        },
      },
      ConversationProtocolMethod.agentConversationActive => {
        'ok': true,
        'turns': [
          if (params['conversationId'] == _alpha)
            {
              'turnHandle': 'turn-codex',
              'conversationId': _alpha,
              'membershipId': 'membership:codex',
              'agentId': 'codex',
            },
        ],
      },
      _ when failDecision => const {
        'ok': false,
        'error': {'code': 'transport_failed'},
      },
      _ => const {'ok': true, 'resolved': true},
    },
    events: (method, params) {
      final stream = StreamController<Map<String, dynamic>>();
      streams.add(stream);
      stream.add({
        'event': 'agent.approval.needed',
        'cursor': 1,
        'turnHandle': 'turn-codex',
        'conversationId': _alpha,
        'membershipId': 'membership:codex',
        'sessionId': 'session-codex',
        'turnId': 'native-turn',
        'payload': {
          'agentId': 'codex',
          'adapterCallbackTokenRef': _tokenRef,
          'pendingOperationId': 'operation-1',
          'displaySummary': 'Run npm test',
        },
      });
      return stream.stream;
    },
  );
}

final _tokenRef = ['callback', 'fixture'].join('-');

Map<String, dynamic> _summary(String id) => {
  'id': id,
  'title': id,
  'isGroup': true,
  'revision': 1,
  'updatedAtUnixMs': 10,
  'membershipCount': 1,
};

Map<String, dynamic> _conversation(String id) => {
  ..._summary(id),
  'createdAtUnixMs': 1,
  'memberships': [
    {
      'id': 'membership:codex',
      'conversationId': id,
      'principal': {
        'id': 'agent:codex',
        'kind': 'agent',
        'displayName': 'Codex',
        'agentId': 'codex',
        'createdAtUnixMs': 1,
      },
      'access': 'member',
      'status': 'active',
      'joinedAtUnixMs': 1,
    },
  ],
};

Future<void> _until(bool Function() condition) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('the projection did not settle');
}

void main() {
  late _Host host;
  late ClientController controller;
  late ConversationProjectionProducer producer;

  List<String> visible() => [
    for (final item in producer.tabActivity.current.pendingApprovals)
      item.pendingOperationId,
  ];

  setUp(() async {
    host = _Host();
    controller = ClientController(
      agentService: FakeAgentService(),
      conversationNativePort: host.transport.native,
      conversationService: AgentConversationService(
        native: host.transport.native,
      ),
    );
    addTearDown(controller.dispose);
    await controller.clientConversationController.initialize();
    producer = ConversationProjectionProducer(controller);
    addTearDown(producer.close);
    await controller.clientConversationController.selectConversation(_alpha);
    await _until(() => visible().isNotEmpty);
  });

  test('a group member request waits in the group, not on the agent', () {
    expect(visible(), ['operation-1']);
    expect(
      controller.conversationTabActivityFor('codex'),
      AgentConversationTabActivity.none,
    );
  });

  test('the request leaves with its group and returns with it', () async {
    await controller.clientConversationController.selectConversation(_beta);
    await _until(() => visible().isEmpty);
    await controller.clientConversationController.selectConversation(_alpha);
    await _until(() => visible().isNotEmpty);
    expect(visible(), ['operation-1']);
  });

  test('an answered request does not come back when it is replayed', () async {
    await controller.resolveNativeApproval('operation-1', allow: true);
    final sent = host.transport.requests.singleWhere(
      (request) =>
          request.method == ConversationProtocolMethod.agentConversationSteer,
    );
    expect(sent.params['agent'], 'codex');
    expect(sent.params['sessionId'], 'session-codex');
    expect(sent.params['turnId'], 'native-turn');
    expect(sent.params['interactionResponse'], {'allow': true});
    await _until(() => visible().isEmpty);

    final attached = host.streams.length;
    await controller.clientConversationController.selectConversation(_beta);
    await _until(
      () => host.transport.requests.any(
        (request) =>
            request.method ==
                ConversationProtocolMethod.agentConversationActive &&
            request.params['conversationId'] == _beta,
      ),
    );
    await controller.clientConversationController.selectConversation(_alpha);
    await _until(() => host.streams.length > attached);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(visible(), isEmpty);
  });

  test('a failed delivery keeps the request and says so', () async {
    host.failDecision = true;
    final answered = controller.resolveNativeApproval(
      'operation-1',
      allow: true,
    );
    await _until(
      () => producer.tabActivity.current.pendingApprovals.single.resolving,
    );
    await answered;
    await _until(
      () => producer.tabActivity.current.approvalErrorCode.isNotEmpty,
    );
    final request = producer.tabActivity.current.pendingApprovals.single;
    expect(request.resolving, isFalse);
    expect(request.pendingOperationId, 'operation-1');
  });

  test('switching away withdraws a stale delivery failure too', () async {
    controller.nativeApprovalErrorCode = 'transport_failed';
    await controller.clientConversationController.selectConversation(_beta);
    await _until(() => visible().isEmpty);
    expect(controller.nativeApprovalErrorCode, isEmpty);
  });
}
