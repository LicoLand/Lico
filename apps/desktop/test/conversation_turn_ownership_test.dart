import 'package:licoup/src/contracts/agent_conversation_attachment.dart';
import 'package:licoup/src/contracts/generated/conversation_protocol.g.dart';

import 'fixtures/client_controller/support/client_controller_scenario_dependencies.dart';
import 'fixtures/client_controller/support/fake_agent_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _TurnPort port;
  late ClientController controller;
  late Map<String, dynamic> capabilities;
  setUp(() {
    port = _TurnPort();
    capabilities = {
      'conversationDriver': 'implemented',
      'conversationProtocol': 'synthetic-native-protocol',
      'conversationReadiness': 'ready',
    };
    controller = ClientController(agentService: port)
      ..scannedTargets = [
        TargetCandidate(
          target: 'codex',
          label: 'Codex',
          kind: 'cli',
          status: 'detected',
          configured: true,
          confidence: 1,
          binaryPath: '/synthetic/bin/codex',
          adapterStatus: 'implemented',
          adapterCapabilities: capabilities,
        ),
      ]
      ..selectedConversationAgentId = 'codex'
      ..conversationSessionsByAgent = {
        'codex': [
          for (final id in ['A', 'B']) _session(id),
        ],
      }
      ..selectedConversationSessionId = 'A';
    addTearDown(controller.dispose);
  });

  test('draft follow-up streams into the resulting session', () async {
    controller.startNewConversationSession();
    final first = controller.sendConversationMessage('first');
    await controller.sendConversationMessage('follow-up');
    await first;
    await Future<void>.delayed(Duration.zero);
    expect(port.runtimeMessageCalls, 2);
    expect(port.lastRuntimeMessageRequest['sessionId'], 'native-codex-1');
    expect(
      controller.conversationComposerScopeKey,
      'session:codex:native-codex-1',
    );
    expect(
      controller.committedConversationTurnsByAgent['codex']!.first.messages.map(
        (m) => m.text,
      ),
      containsAll(['first', 'follow-up']),
    );
    expect(
      controller.conversationStateHolder
          .messagesFor(controller.conversationComposerScopeKey)
          .map((m) => m.text),
      contains('follow-up'),
    );
  });

  test('a second new draft and its own follow-up do not resume A', () async {
    controller.startNewConversationSession();
    final first = controller.sendConversationMessage('A');
    controller.startNewConversationSession();
    await controller.sendConversationMessage('B');
    await controller.sendConversationMessage('B again');
    await first;
    await Future<void>.delayed(Duration.zero);
    expect(port.runtimeMessageRequests.map((r) => r['sessionId'] ?? ''), [
      '',
      '',
      'native-codex-2',
    ]);
    expect(controller.selectedConversationSessionId, 'native-codex-2');
  });

  test('A finishes in its history without taking selection from B', () async {
    final first = controller.sendConversationMessage('new A message');
    controller.selectConversationSession('B');
    await first;
    expect(controller.selectedConversationSessionId, 'B');
    final saved = controller.committedConversationTurnsByAgent['codex']!.single;
    expect(saved.nativeSessionId, 'A');
    expect(
      saved.messages.map((m) => m.text),
      containsAll(['old A', 'new A message']),
    );
  });

  test(
    'acceptance fires once before completion and once per admitted follow-up',
    () async {
      port.runtimeMessageGate = Completer<void>();
      var accepted = 0;
      final first = controller.sendConversationMessage(
        'start',
        onAccepted: () => accepted++,
      );
      await Future<void>.delayed(Duration.zero);
      expect(accepted, 1);
      for (var i = 0; i < controller.conversationTurnQueue.capacity; i++) {
        expect(
          await controller.sendConversationMessage(
            'follow $i',
            onAccepted: () => accepted++,
          ),
          isTrue,
        );
      }
      expect(
        await controller.sendConversationMessage(
          'too many',
          onAccepted: () => accepted++,
        ),
        isFalse,
      );
      expect(accepted, 1 + controller.conversationTurnQueue.capacity);
      await controller.cancelActiveConversationTurn();
      port.runtimeMessageGate!.complete();
      await first;
      expect(accepted, 1 + controller.conversationTurnQueue.capacity);
    },
  );

  test(
    'unaccepted submissions leave the text and callback untouched',
    () async {
      controller.updateConversationComposerDraft('keep');
      port.runtimeMessageResultQueue = [
        {
          'ok': false,
          'error': {'code': 'permission_denied'},
        },
      ];
      expect(
        await controller.sendConversationMessage(
          'keep',
          onAccepted: () => fail('rejected'),
        ),
        isFalse,
      );
      expect(controller.conversationComposerDraft, 'keep');
    },
  );

  for (final targetEdited in [true, false]) {
    test(
      'new session keeps unsubmitted text and picker state, existing destination: $targetEdited',
      () async {
        controller.startNewConversationSession();
        final source = controller.conversationComposerScopeKey;
        final signals = controller.conversationPresentationSignals;
        final gate = Completer<void>();
        port.runtimeMessageGate = gate;
        final first = controller.sendConversationMessage('initial');
        await Future<void>.delayed(Duration.zero);
        controller.updateConversationComposerDraft('still writing');
        controller.replaceConversationComposerAttachments(const [
          ConversationAttachment(
            id: 'image',
            name: 'image.png',
            mediaType: 'image/png',
            path: '/synthetic/image.png',
          ),
        ], statusCode: conversationAttachmentStatusLimit);
        if (targetEdited) {
          signals.replaceComposerDraft('session:codex:native-codex-1', 'later');
        }
        gate.complete();
        expect(await first, isTrue);
        expect(
          controller.conversationComposerDraft,
          targetEdited ? 'later' : 'still writing',
        );
        expect(
          signals.composerDraftFor(source),
          targetEdited ? 'still writing' : '',
        );
        final owner = targetEdited
            ? source
            : controller.conversationComposerScopeKey;
        expect(signals.composerAttachmentsFor(owner).single.id, 'image');
        expect(
          signals.composerAttachmentStatusFor(owner),
          conversationAttachmentStatusLimit,
        );
      },
    );
  }

  test(
    'switch to group cannot divert a local result into group history',
    () async {
      final first = controller.sendConversationMessage('local');
      controller.groupNativeSessions.select('group');
      controller.groupNativeSessions.identities = {
        (agentId: 'codex', nativeSessionId: 'A'),
      };
      await first;
      expect(controller.groupNativeSessions.sessionsByAgent, isEmpty);
      expect(
        controller.committedConversationTurnsByAgent['codex']!.single.messages
            .map((m) => m.text),
        contains('local'),
      );
    },
  );

  for (final cancelled in [true, false]) {
    test(
      'B remains editable after ${cancelled ? 'cancelling' : 'failing'} A',
      () async {
        port.runtimeMessageResultQueue = [
          {
            'ok': false,
            'error': {'code': 'failed'},
          },
        ];
        final first = controller.sendConversationMessage('A');
        controller.startNewConversationSession();
        controller.updateConversationComposerDraft('B');
        await controller.sendConversationMessage('B');
        controller.updateConversationComposerDraft('later');
        if (cancelled) await controller.cancelActiveConversationTurn();
        await first;
        expect(port.runtimeMessageCalls, 1);
        expect(controller.conversationComposerDraft, 'B\nlater');
      },
    );
  }

  for (final outcome in ['success', 'failure', 'cancel']) {
    test('late unavailable steer after $outcome', () async {
      capabilities['conversationCapabilityMatrix'] = {'interruptSteer': true};
      final gate = Completer<void>();
      port.runtimeMessageGate = gate;
      if (outcome == 'failure') {
        port.runtimeMessageResultQueue = [
          {
            'ok': false,
            'error': {'code': 'failed'},
          },
        ];
      }
      final first = controller.sendConversationMessage('first');
      await Future<void>.delayed(Duration.zero);
      var accepted = 0;
      final follow = controller.sendConversationMessage(
        'follow',
        onAccepted: () => accepted++,
      );
      await Future<void>.delayed(Duration.zero);
      expect(port.steering, isTrue);
      if (outcome == 'cancel') await controller.cancelActiveConversationTurn();
      gate.complete();
      await first;
      port.steer.complete();
      expect(await follow, outcome == 'success');
      await Future<void>.delayed(Duration.zero);
      expect(port.runtimeMessageCalls, outcome == 'success' ? 2 : 1);
      expect(accepted, outcome == 'success' ? 1 : 0);
      expect(controller.queuedConversationTurnCount, 0);
    });
  }

  for (final outcome in [
    'success',
    'failure',
    'incomplete',
    'conflict',
    'mismatch',
    'transport',
  ]) {
    test('disposed send drains without publishing: $outcome', () async {
      port.controlSend = true;
      var accepted = 0;
      final sending = controller.sendConversationMessage(
        'first',
        onAccepted: () => accepted++,
      );
      await port.attached.future;
      await controller.sendConversationMessage('pending');
      controller.dispose();
      final status = controller.statusMessage;
      final error = controller.lastError;
      port.events.add({'event': 'agent.turn.accepted', 'sessionId': 'A'});
      if (outcome == 'transport') {
        port.events.addError(const LicoClientRpcException('transport_failed'));
      } else if (outcome != 'incomplete') {
        if (outcome == 'conflict') {
          port.events.add({'event': 'done', 'ok': false, 'sessionId': 'A'});
        }
        port.events.add({
          'event': 'done',
          'ok': outcome != 'failure',
          'sessionId': outcome == 'mismatch' ? 'B' : 'A',
        });
      }
      await port.events.close();
      expect(await sending, outcome == 'success');
      expect(accepted, 0);
      expect(controller.statusMessage, status);
      expect(controller.lastError, error);
      expect(controller.committedConversationTurnsByAgent, isEmpty);
      expect(controller.queuedConversationTurnCount, 0);
      expect(port.runtimeMessageCalls, 1);
    });
  }

  for (final switchView in [true, false]) {
    test(
      'late active lookup cannot override ${switchView ? 'a switch' : 'a new send'}',
      () async {
        port.lookup = Completer<void>();
        final lookup = controller.reattachActiveConversationTurn('codex', 'A');
        Future<bool>? sending;
        if (switchView) {
          controller.selectConversationSession('B');
        } else {
          sending = controller.sendConversationMessage('new');
        }
        port.lookup!.complete();
        unawaited(port.events.close());
        expect(await lookup, isFalse);
        expect(port.attached.isCompleted, isFalse);
        await sending;
      },
    );
  }

  for (final outcome in [
    'success',
    'failed',
    'detached',
    'other session',
    'cancelled',
    'unknown',
  ]) {
    test('reattached queue after $outcome', () async {
      final watching = controller.reattachActiveConversationTurn('codex', 'A');
      await port.attached.future;
      await controller.sendConversationMessage('queued');
      expect(controller.queuedConversationTurnCount, 1);
      if (outcome == 'cancelled') {
        await controller.cancelActiveConversationTurn();
      }
      if (outcome != 'detached') {
        port.events.add({
          'event': 'done',
          if (outcome != 'unknown') 'ok': outcome != 'failed',
          'sessionId': outcome == 'other session' ? 'B' : 'A',
        });
      }
      await port.events.close();
      await watching;
      await Future<void>.delayed(Duration.zero);
      expect(port.runtimeMessageCalls, outcome == 'success' ? 1 : 0);
      expect(controller.queuedConversationTurnCount, 0);
      if (outcome == 'success') {
        expect(port.lastRuntimeMessageRequest['sessionId'], 'A');
        expect(port.lastRuntimeMessageRequest['text'], 'queued');
      }
    });
  }
}

AgentConversationSession _session(String id) => AgentConversationSession(
  id: id,
  nativeSessionId: id,
  agentId: 'codex',
  title: id,
  createdAt: '',
  updatedAt: '',
  messages: [
    AgentConversationMessage(
      id: id,
      role: 'user',
      text: 'old $id',
      createdAt: '',
    ),
  ],
);

class _TurnPort extends FakeAgentService {
  bool controlSend = false;
  final steer = Completer<void>();
  bool steering = false;
  Completer<void>? lookup;
  final attached = Completer<void>();
  final events = StreamController<Map<String, dynamic>>();

  @override
  Future<Map<String, dynamic>> handleFakeConversationCommand(
    ConversationProtocolMethod method,
    Map<String, dynamic> request,
  ) async {
    if (method == ConversationProtocolMethod.agentConversationSteer) {
      steering = true;
      await steer.future;
      return {
        'ok': false,
        'error': {'code': 'native_turn_not_active'},
      };
    }
    if (method != ConversationProtocolMethod.agentConversationActive) {
      return super.handleFakeConversationCommand(method, request);
    }
    await lookup?.future;
    return {
      'ok': true,
      'turns': [
        {
          'turnHandle': 'handle',
          'conversationId': 'conversation',
          'sessionId': 'A',
        },
      ],
    };
  }

  @override
  Stream<Map<String, dynamic>> streamFakeConversation(
    ConversationProtocolMethod method,
    Map<String, dynamic> request,
  ) {
    if (controlSend &&
        method == ConversationProtocolMethod.agentConversationSend) {
      runtimeMessageCalls++;
      attached.complete();
      return events.stream;
    }
    if (method != ConversationProtocolMethod.agentConversationAttach) {
      return super.streamFakeConversation(method, request);
    }
    attached.complete();
    return events.stream;
  }
}
