import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/src/application/features/agents/conversation/conversation_state_holder.dart';
import 'package:licoup/src/application/features/agents/conversation/conversation_turn_process_state.dart';
import 'package:licoup/src/application/features/agents/conversation/persistent_turn_process_observer.dart';
import 'package:licoup/src/contracts/agent_dispatch_lane.dart';
import 'package:licoup/src/contracts/generated/conversation_protocol.g.dart';

void main() {
  ConversationTurnProcessState state() => ConversationTurnProcessState(
    turnId: 'live-dispatch:entry',
    userText: 'hi',
    createdAt: '2026-08-19T00:00:00Z',
  );

  test(
    'empty-text failure still advances the process card and is terminal',
    () {
      final s = state();
      final terminal = applyPersistentTurnProcessEvent(
        state: s,
        event: const AgentDispatchEvent(
          kind: 'dispatch.turn.failed',
          payload: {
            'ok': false,
            'lifecyclePrefix': ['submitted', 'accepted'],
            'terminalTransition': {
              'kind': 'failed',
              'code': 'codex_turn_not_completed',
              'stage': 'turn/completed',
              'turnStatus': 'failed/Unauthorized',
            },
          },
        ),
        agentId: 'codex',
        participantLabel: 'Codex',
      );
      expect(terminal, isTrue);
      expect(s.stage, ConversationTurnProcessStage.failed);
      expect(s.observedStages, ['submitted', 'accepted']);
      expect(s.replyText, isEmpty);
      final live = s.projectedMessages(includeUser: false);
      expect(live.first.cardType, 'lifecycle');
      expect(live.first.cardTitle, 'lifecycle.failed');
      expect(
        live.any(
          (message) =>
              message.cardType == 'diagnostic' &&
              message.text.contains('codex_turn_not_completed') &&
              message.text.contains('failed/Unauthorized'),
        ),
        isTrue,
      );
    },
  );

  test('observer loss does not synthesize a native terminal state', () {
    final s = state();
    s.advanceStage('accepted');
    expect(s.stage, ConversationTurnProcessStage.accepted);
    expect(persistentTurnAllowsNextActor(s), isFalse);
    final failure = persistentTurnDiagnosticFailure(
      '{"code":"codex_usage_limit_exceeded","stage":"turn/completed",'
      '"component":"native_cli","retryable":false,'
      '"recovery":"select_available_model_or_wait_for_quota_reset"}',
    );
    expect(failure?.code, 'codex_usage_limit_exceeded');
    expect(failure?.stage, 'turn/completed');
    expect(failure?.component, 'native_cli');
    expect(failure?.retryable, isFalse);
    expect(failure?.recovery, 'select_available_model_or_wait_for_quota_reset');
  });

  test('processing events appear before any assistant text', () {
    final s = state();
    expect(
      applyPersistentTurnProcessEvent(
        state: s,
        event: const AgentDispatchEvent(
          kind: 'agent.turn.accepted',
          payload: {
            'lifecyclePrefix': ['submitted', 'accepted'],
          },
        ),
        agentId: 'codex',
        participantLabel: 'Codex',
      ),
      isFalse,
    );
    expect(
      applyPersistentTurnProcessEvent(
        state: s,
        event: const AgentDispatchEvent(
          kind: 'agent.turn.processing',
          payload: {
            'evidenceKind': 'reasoning',
            'lifecyclePrefix': ['submitted', 'accepted', 'processing'],
          },
        ),
        agentId: 'codex',
        participantLabel: 'Codex',
      ),
      isFalse,
    );
    expect(s.stage, ConversationTurnProcessStage.processing);
    expect(s.observedStages, ['submitted', 'accepted', 'processing']);
    expect(s.projectedMessages(includeUser: false), isNotEmpty);
  });

  test('event kinds, ok flags, and reply presence do not own lifecycle', () {
    final s = state();
    for (final event in const [
      AgentDispatchEvent(kind: 'agent.turn.processing'),
      AgentDispatchEvent(
        kind: 'agent.message.chunk',
        payload: {'text': 'synthetic reply'},
      ),
      AgentDispatchEvent(
        kind: 'dispatch.turn.failed',
        payload: {'ok': false, 'code': 'non_canonical_failure'},
      ),
      AgentDispatchEvent(
        kind: 'dispatch.turn.completed',
        payload: {'ok': true},
      ),
    ]) {
      expect(
        applyPersistentTurnProcessEvent(
          state: s,
          event: event,
          agentId: 'codex',
          participantLabel: 'Codex',
        ),
        isFalse,
      );
    }
    expect(s.stage, ConversationTurnProcessStage.submitted);
    expect(s.replyText, 'synthetic reply');
  });

  test(
    'explicit completed terminal renders completed without kind inference',
    () {
      final s = state();
      final terminal = applyPersistentTurnProcessEvent(
        state: s,
        event: const AgentDispatchEvent(
          kind: 'vendor.opaque',
          payload: {
            'lifecyclePrefix': [
              'submitted',
              'accepted',
              'processing',
              'responding',
            ],
            'terminalTransition': {'kind': 'lifecycle', 'stage': 'completed'},
          },
        ),
        agentId: 'codex',
        participantLabel: 'Codex',
      );
      expect(terminal, isTrue);
      expect(s.stage, ConversationTurnProcessStage.completed);
      expect(s.observedStages, [
        'submitted',
        'accepted',
        'processing',
        'responding',
        'completed',
      ]);
    },
  );

  test(
    'ConversationStateHolder keeps user bubble when turn fails after user delta',
    () {
      final holder = ConversationStateHolder();
      addTearDown(holder.dispose);
      const scopeKey = 'session:antigravity:s1';
      const turnHandle = 'turn:user-bubble-test';
      expect(
        holder.applyDelta(
          const ConversationDeltaEvent({
            'event': 'conversation.user.message',
            'sessionId': 's1',
            'turnId': '',
            'turnHandle': turnHandle,
            'payload': {
              'text': 'Hello Antigravity',
              'lifecyclePrefix': ['submitted'],
            },
          }),
          scopeKey: scopeKey,
          participantAgentId: 'antigravity',
          participantLabel: 'Antigravity',
        ),
        isTrue,
      );
      expect(
        holder.applyDelta(
          const ConversationDeltaEvent({
            'event': 'agent.turn.accepted',
            'sessionId': '',
            'turnId': '',
            'turnHandle': turnHandle,
            'payload': {
              'status': 'accepted',
              'lifecyclePrefix': ['submitted', 'accepted'],
            },
          }),
          scopeKey: scopeKey,
          participantAgentId: 'antigravity',
          participantLabel: 'Antigravity',
        ),
        isTrue,
      );
      expect(
        holder.applyDelta(
          const ConversationDeltaEvent({
            'event': 'dispatch.turn.failed',
            'sessionId': 's1',
            'turnId': 'agy-1',
            'turnHandle': turnHandle,
            'payload': {
              'ok': false,
              'terminalTransition': {
                'kind': 'failed',
                'code': 'antigravity_cli_turn_failed',
                'stage': 'turn/execute',
                'recovery': 'review_terminal_result',
              },
              'error': {
                'code': 'antigravity_cli_turn_failed',
                'message':
                    'This conversation cannot be resumed by Antigravity CLI (Desktop-only or missing CLI trajectory).',
              },
            },
          }),
          scopeKey: scopeKey,
          participantAgentId: 'antigravity',
          participantLabel: 'Antigravity',
        ),
        isTrue,
      );

      final messages = holder.messagesFor(scopeKey);
      expect(
        messages.any(
          (msg) => msg.role == 'user' && msg.text == 'Hello Antigravity',
        ),
        isTrue,
      );
      final diagnostic = messages.firstWhere(
        (msg) => msg.cardType == 'diagnostic',
      );
      final parsed = persistentTurnDiagnosticFailure(diagnostic.text);
      expect(parsed?.code, 'antigravity_cli_turn_failed');
      expect(parsed?.message, contains('Desktop-only'));
    },
  );

  test(
    'ConversationStateHolder deduplicates trailing conversation.user.message with same turnHandle and preserves assistant reply',
    () {
      final holder = ConversationStateHolder();
      addTearDown(holder.dispose);
      const scopeKey = 'session:antigravity:s2';
      const turnHandle = 'turn:trailing-dedup-test';
      for (final raw in [
        {
          'event': 'conversation.user.message',
          'sessionId': 's2',
          'turnId': '',
          'turnHandle': turnHandle,
          'payload': {
            'text': 'Reply with OK only',
            'lifecyclePrefix': ['submitted'],
          },
        },
        {
          'event': 'agent.turn.accepted',
          'sessionId': '',
          'turnId': '',
          'turnHandle': turnHandle,
          'payload': {
            'status': 'accepted',
            'lifecyclePrefix': ['submitted', 'accepted'],
          },
        },
        {
          'event': 'agent.turn.processing',
          'sessionId': 's2',
          'turnId': 'agy-2',
          'turnHandle': turnHandle,
          'payload': {
            'status': 'processing',
            'lifecyclePrefix': ['submitted', 'accepted', 'processing'],
          },
        },
        {
          'event': 'agent.message.chunk',
          'sessionId': 's2',
          'turnId': 'agy-2',
          'turnHandle': turnHandle,
          'payload': {
            'text': 'OK',
            'lifecyclePrefix': [
              'submitted',
              'accepted',
              'processing',
              'responding',
            ],
          },
        },
        {
          'event': 'agent.message.completed',
          'sessionId': 's2',
          'turnId': 'agy-2',
          'turnHandle': turnHandle,
          'payload': {
            'text': 'OK',
            'lifecyclePrefix': [
              'submitted',
              'accepted',
              'processing',
              'responding',
            ],
          },
        },
        {
          'event': 'conversation.user.message',
          'sessionId': 's2',
          'turnId': 'agy-2',
          'turnHandle': turnHandle,
          'payload': {
            'text': 'Reply with OK only',
            'role': 'user',
            'lifecyclePrefix': ['submitted'],
          },
        },
      ]) {
        expect(
          holder.applyDelta(
            ConversationDeltaEvent(raw),
            scopeKey: scopeKey,
            participantAgentId: 'antigravity',
            participantLabel: 'Antigravity',
          ),
          isTrue,
        );
      }

      final messages = holder.messagesFor(scopeKey);
      final userMessages = messages.where((msg) => msg.role == 'user').toList();
      final assistantMessages = messages
          .where((msg) => msg.role == 'assistant')
          .toList();
      expect(userMessages, hasLength(1));
      expect(userMessages.single.text, 'Reply with OK only');
      expect(assistantMessages, hasLength(1));
      expect(assistantMessages.single.text, 'OK');
    },
  );
}
