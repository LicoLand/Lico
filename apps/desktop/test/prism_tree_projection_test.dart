import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';

void main() {
  final strings = LicoStrings.forLocale(const Locale('en'));

  test('pending and settled workcards keep one stable run identity', () {
    final summon = _event(
      id: 'event:summon',
      sequence: 1,
      eventKind: 'availability',
      metadata: {
        'kind': 'dynamic-room.summon',
        'agentId': 'codex',
        'displayName': 'Builder',
        'membershipId': 'codex',
        'model': 'example',
        'posture': 'workcard',
        'summonId': 'run-1',
        'runId': 'run-1',
      },
      text: 'Review the diff',
    );

    final pendingSession = canonicalGroupConversationSession(
      _roomConversation(),
      [summon],
      strings,
    );
    expect(
      pendingSession.messages
          .where((message) => message.cardType == 'availability')
          .single
          .text,
      'Assistant summoned Builder to work',
    );
    final pendingCard = pendingSession.messages.singleWhere(
      (message) => message.cardType == 'dynamic-room.workcard',
    );
    expect(pendingCard.id, 'dynamic-room-workcard:run-1');
    expect(pendingCard.stableIdentity, 'dynamic-room-workcard:run-1');
    expect(pendingCard.prismRunId, 'run-1');
    expect(pendingCard.workcard?.status, RoomWorkStatus.running);
    expect(pendingCard.text, isEmpty);

    final settled = _event(
      id: 'event:turn',
      sequence: 2,
      eventKind: 'message',
      metadata: {
        'kind': 'dynamic-room.specialist-turn',
        'agentId': 'codex',
        'displayName': 'Builder',
        'membershipId': 'codex',
        'model': 'example',
        'posture': 'workcard',
        'summonId': 'run-1',
        'ok': true,
      },
      text: 'Done',
      author: 'codex',
      correlationId: 'run-1',
    );

    final settledSession = canonicalGroupConversationSession(
      _roomConversation(),
      [summon, settled],
      strings,
    );
    final settledCards = settledSession.messages
        .where((message) => message.cardType == 'dynamic-room.workcard')
        .toList();
    expect(settledCards, hasLength(1));
    final settledCard = settledCards.single;
    expect(settledCard.id, pendingCard.id);
    expect(settledCard.stableIdentity, pendingCard.stableIdentity);
    expect(settledCard.prismRunId, 'run-1');
    expect(settledCard.workcard?.status, RoomWorkStatus.completed);
    expect(settledCard.text, contains('Done'));

    // A truncated window may start at the settled turn; its summon id still
    // resolves to the stable run identity.
    final windowOnly = canonicalGroupConversationSession(_roomConversation(), [
      settled,
    ], strings);
    final resolved = windowOnly.messages.singleWhere(
      (message) => message.cardType == 'dynamic-room.workcard',
    );
    expect(resolved.id, 'dynamic-room-workcard:run-1');
    expect(resolved.prismRunId, 'run-1');
  });

  test('backstage stays invisible and speech behavior is unchanged', () {
    final backstageSummon = _event(
      id: 'event:scout',
      sequence: 1,
      eventKind: 'availability',
      metadata: {
        'kind': 'dynamic-room.summon',
        'agentId': 'codex',
        'displayName': 'Builder',
        'membershipId': 'codex',
        'model': 'example',
        'posture': 'backstage',
        'summonId': 'run-scout',
        'runId': 'run-scout',
      },
      text: 'scout prompt',
    );
    final backstageTurn = _event(
      id: 'event:scout-turn',
      sequence: 2,
      eventKind: 'availability',
      metadata: {
        'kind': 'dynamic-room.specialist-turn',
        'agentId': 'codex',
        'displayName': 'Builder',
        'membershipId': 'codex',
        'model': 'example',
        'posture': 'backstage',
        'summonId': 'run-scout',
        'runId': 'run-scout',
        'ok': true,
      },
      text: 'private evidence',
      author: 'codex',
      correlationId: 'run-scout',
    );
    final backstageSession = canonicalGroupConversationSession(
      _roomConversation(),
      [backstageSummon, backstageTurn],
      strings,
    );
    expect(backstageSession.messages, isEmpty);

    final speechSummon = _event(
      id: 'event:speech',
      sequence: 1,
      eventKind: 'availability',
      metadata: {
        'kind': 'dynamic-room.summon',
        'agentId': 'codex',
        'displayName': 'Builder',
        'membershipId': 'codex',
        'model': 'example',
        'posture': 'speech',
        'summonId': 'run-speech',
        'runId': 'run-speech',
      },
    );
    final speechTurn = _event(
      id: 'event:speech-turn',
      sequence: 2,
      eventKind: 'message',
      metadata: {
        'kind': 'dynamic-room.specialist-turn',
        'agentId': 'codex',
        'displayName': 'Builder',
        'membershipId': 'codex',
        'model': 'example',
        'posture': 'speech',
        'summonId': 'run-speech',
        'runId': 'run-speech',
        'ok': true,
      },
      text: 'Choose the first option.',
      author: 'codex',
      correlationId: 'run-speech',
    );
    final speechSession = canonicalGroupConversationSession(
      _roomConversation(),
      [speechSummon, speechTurn],
      strings,
    );
    final speechNotice = speechSession.messages.singleWhere(
      (message) => message.cardType == 'availability',
    );
    expect(speechNotice.text, 'Assistant summoned Builder to speak');
    final reply = speechSession.messages.singleWhere(
      (message) => message.role == 'assistant',
    );
    expect(reply.text, 'Choose the first option.');
    expect(reply.prismRunId, isNull);
    expect(
      speechSession.messages.where(
        (message) => message.cardType == 'dynamic-room.workcard',
      ),
      isEmpty,
    );
  });
}

ClientConversation _roomConversation() => ClientConversation.fromJson({
  'id': 'room',
  'title': 'Design',
  'archived': false,
  'isGroup': true,
  'revision': 1,
  'createdAtUnixMs': 1,
  'updatedAtUnixMs': 10,
  'eventCount': 2,
  'assistantMembershipId': 'claude-code',
  'memberships': [
    _membership(
      id: 'owner',
      principalId: 'human:local',
      kind: 'human',
      label: 'Owner',
      access: 'owner',
    ),
    _membership(
      id: 'claude-code',
      principalId: 'agent:claude-code',
      kind: 'agent',
      label: 'Assistant',
      agentId: 'claude-code',
    ),
    _membership(
      id: 'codex',
      principalId: 'agent:codex',
      kind: 'agent',
      label: 'Builder',
      agentId: 'codex',
    ),
  ],
});

Map<String, dynamic> _membership({
  required String id,
  required String principalId,
  required String kind,
  required String label,
  String agentId = '',
  String access = 'member',
}) => {
  'id': id,
  'conversationId': 'room',
  'principal': {
    'id': principalId,
    'kind': kind,
    'displayName': label,
    if (agentId.isNotEmpty) 'agentId': agentId,
    'createdAtUnixMs': 1,
  },
  'access': access,
  'status': 'active',
  'joinedAtUnixMs': 1,
};

ClientConversationEvent _event({
  required String id,
  required int sequence,
  required String eventKind,
  required Map<String, dynamic> metadata,
  String text = '',
  String author = 'claude-code',
  String correlationId = '',
}) => ClientConversationEvent.fromJson({
  'id': id,
  'conversationId': 'room',
  'sequence': sequence,
  'authorMembershipId': author,
  'kind': eventKind,
  'correlationId': correlationId,
  'createdAtUnixMs': sequence * 1000,
  'finalized': true,
  'parts': [
    {
      'id': 'part:$id:metadata',
      'eventId': id,
      'ordinal': 0,
      'kind': 'metadata',
      'content': jsonEncode(metadata),
    },
    if (text.isNotEmpty)
      {
        'id': 'part:$id:text',
        'eventId': id,
        'ordinal': 1,
        'kind': 'text',
        'content': text,
      },
  ],
});
