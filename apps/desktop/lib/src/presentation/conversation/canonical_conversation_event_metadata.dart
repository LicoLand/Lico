import 'dart:convert';

import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/contracts/generated/conversation.g.dart';

/// Presentation decoding for typed Canonical Conversation event metadata.
class CanonicalGroupEventMetadataParser {
  const CanonicalGroupEventMetadataParser._();

  static const Set<String> _lifecycleStages = {
    'submitted',
    'accepted',
    'processing',
    'responding',
    'completed',
    'failed',
    'cancelled',
  };

  static Map<String, dynamic>? eventMetadata(
    ClientConversationEvent event, {
    Set<String>? kinds,
  }) {
    for (final part in event.parts) {
      if (part.kind != ConversationEventPartKind.metadata ||
          part.content.trim().isEmpty) {
        continue;
      }
      final decoded = _decodeObject(part.content);
      if (decoded != null &&
          (kinds == null || kinds.contains(decoded['kind']))) {
        return decoded;
      }
    }
    return null;
  }

  static String? lifecycleStage(ClientConversationEventPart part) {
    if (part.kind != ConversationEventPartKind.metadata) return null;
    final decoded = _decodeObject(part.content);
    if (decoded == null) return null;
    final stage = decoded['lifecycle']?.toString().trim() ?? '';
    return _lifecycleStages.contains(stage) ? stage : null;
  }

  static Map<String, dynamic>? _decodeObject(String content) {
    try {
      final decoded = jsonDecode(content);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } on Object {
      return null;
    }
  }
}

final class DynamicRoomHistory {
  DynamicRoomHistory(List<ClientConversationEvent> events) {
    final open = <(String, String), String>{};
    for (final event in events) {
      if (event.kind == ConversationEventKind.message) {
        _authors.add(event.authorMembershipId);
      } else if (event.kind != ConversationEventKind.availability) {
        continue;
      }
      final metadata = CanonicalGroupEventMetadataParser.eventMetadata(
        event,
        kinds: const {summon, turn, promoted},
      );
      if (metadata == null) continue;
      _metadata[event.id] = Map.unmodifiable(metadata);
      if (metadata['kind'] == promoted) continue;
      final agent = metadata['agentId'];
      if (agent is! String || agent.isEmpty) continue;
      _participants.add(agent);
      final id = metadata['summonId'] ?? event.correlationId;
      if (id is! String || id.isEmpty) continue;
      if (metadata['kind'] == summon) {
        final runId = metadata['runId'];
        if (runId is String && runId.trim().isNotEmpty) {
          _runIdsBySummon[id] = runId.trim();
          if (event.correlationId.isNotEmpty) {
            _runIdsBySummon[event.correlationId] = runId.trim();
          }
        }
      }
      final member = metadata['membershipId'];
      if (member is String &&
          (metadata['posture'] == 'backstage' ||
              metadata['posture'] == 'workcard')) {
        _nonBubbleTurns.add((member, id));
        if (event.correlationId.isNotEmpty) {
          _nonBubbleTurns.add((member, event.correlationId));
        }
      }
      if (metadata['kind'] == summon) {
        open[(agent, id)] = event.id;
      } else {
        open.remove((agent, id));
      }
    }
    _openEventIds.addAll(open.values);
    _active.addAll(open.keys.map((key) => key.$1));
    for (final eventId in _openEventIds) {
      final metadata = _metadata[eventId]!;
      final member = metadata['membershipId'];
      if (member is String &&
          member.isNotEmpty &&
          metadata['posture'] != 'speech') {
        _nonBubbleMembers.add(member);
      }
    }
  }

  static const summon = 'dynamic-room.summon';
  static const turn = 'dynamic-room.specialist-turn';
  static const promoted = 'dynamic-room.sandbox.promoted';

  final _metadata = <String, Map<String, dynamic>>{};
  final _runIdsBySummon = <String, String>{};
  final _authors = <String>{};
  final _participants = <String>{};
  final _active = <String>{};
  final _openEventIds = <String>{};
  final _nonBubbleMembers = <String>{};
  final _nonBubbleTurns = <(String, String)>{};

  Map<String, dynamic>? metadataFor(String eventId) => _metadata[eventId];

  /// Resolves the stable Prism run identity for workcard metadata.
  ///
  /// The run id projected on the pending summon wins; a settled event that
  /// only carries its summon id reuses the identity learned from the summon.
  String? prismRunIdFor(Map<String, dynamic> metadata) {
    final runId = metadata['runId'];
    if (runId is String && runId.trim().isNotEmpty) return runId.trim();
    final summonId = metadata['summonId'];
    if (summonId is String && summonId.trim().isNotEmpty) {
      final normalized = summonId.trim();
      return _runIdsBySummon[normalized] ?? normalized;
    }
    return null;
  }

  bool isOpen(String eventId) => _openEventIds.contains(eventId);
  bool isActive(String agent) => _active.contains(agent);

  bool hidesLiveBubble(String membershipId, String turnHandle) =>
      _nonBubbleMembers.contains(membershipId) ||
      _nonBubbleTurns.contains((membershipId, turnHandle));

  // The roster's recency queue also contains idle agents that never spoke.
  bool participated(ClientConversationMembership member) =>
      _participants.contains(member.principal.agentId) ||
      _authors.contains(member.id);
}
