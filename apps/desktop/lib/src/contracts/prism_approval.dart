import 'package:flutter/foundation.dart';

/// A one-time permission a specialist asked for and is waiting on.
@immutable
final class PrismApprovalRequest {
  const PrismApprovalRequest({
    required this.runId,
    required this.agentId,
    required this.sessionId,
    required this.turnId,
    required this.callbackToken,
    this.approvalId = '',
    this.summary = '',
    this.requestedTools = const [],
  });

  /// Reads one `pendingApprovals` entry, or null when it cannot be answered.
  static PrismApprovalRequest? fromJson(Object? raw, {required String runId}) {
    if (raw is! Map) return null;
    final payload = raw['payload'];
    if (payload is! Map) return null;
    final request = PrismApprovalRequest(
      runId: runId,
      agentId: _text(payload['agentId']),
      sessionId: _text(raw['sessionId'] ?? payload['sessionId']),
      turnId: _text(raw['turnId'] ?? payload['turnId']),
      callbackToken: _text(payload['adapterCallbackTokenRef']),
      approvalId: _text(payload['approvalId']),
      summary: _text(payload['displaySummary']),
      requestedTools: _texts(payload['requestedTools']),
    );
    return request.agentId.isEmpty ||
            request.sessionId.isEmpty ||
            request.turnId.isEmpty ||
            request.callbackToken.isEmpty
        ? null
        : request;
  }

  final String runId;
  final String agentId;
  final String sessionId;
  final String turnId;

  /// What answers this one request. It is a credential: never shown, stored or
  /// logged.
  final String callbackToken;

  /// The host's name for the request. Hosts up to 0.6.1 give none.
  final String approvalId;
  final String summary;
  final List<String> requestedTools;

  /// Names the request without giving [callbackToken] away.
  String get id =>
      '$runId:${approvalId.isEmpty ? callbackToken.hashCode : approvalId}';

  @override
  bool operator ==(Object other) =>
      other is PrismApprovalRequest &&
      other.runId == runId &&
      other.callbackToken == callbackToken;

  @override
  int get hashCode => Object.hash(runId, callbackToken);

  @override
  String toString() => 'PrismApprovalRequest($id)';
}

enum PrismApprovalOutcome { allowed, denied, withdrawn }

/// On whose word a request was settled.
enum PrismApprovalAuthority {
  owner,

  /// The room's Assistant, within what the host lets it settle.
  assistant,

  /// Nobody was asked: the task was sent out with automatic permission.
  permissionMode,
}

/// How one permission request was settled, and why.
@immutable
final class PrismApprovalDecision {
  const PrismApprovalDecision({
    required this.outcome,
    required this.authority,
    this.approvalId = '',
    this.summary = '',
    this.requestedTools = const [],
    this.lowRisk = false,
    this.reason = '',
    this.feasibility = '',
    this.permissionMode = '',
    this.requestedAtUnixMs = 0,
    this.decidedAtUnixMs = 0,
  });

  static PrismApprovalDecision? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final outcome = PrismApprovalOutcome.values.asNameMap()[raw['outcome']];
    final authority = switch (raw['by']) {
      'owner' => PrismApprovalAuthority.owner,
      'assistant' => PrismApprovalAuthority.assistant,
      'permission-mode' => PrismApprovalAuthority.permissionMode,
      _ => null,
    };
    if (outcome == null || authority == null) return null;
    return PrismApprovalDecision(
      outcome: outcome,
      authority: authority,
      approvalId: _text(raw['approvalId']),
      summary: _text(raw['summary']),
      requestedTools: _texts(raw['requestedTools']),
      lowRisk: raw['risk'] == 'low',
      reason: _text(raw['reason']),
      feasibility: _text(raw['feasibility']),
      permissionMode: _text(raw['permissionMode']),
      requestedAtUnixMs: _millis(raw['requestedAtUnixMs']),
      decidedAtUnixMs: _millis(raw['decidedAtUnixMs']),
    );
  }

  final PrismApprovalOutcome outcome;
  final PrismApprovalAuthority authority;
  final String approvalId;
  final String summary;
  final List<String> requestedTools;

  /// The host's own reading of what was asked for, not the decider's opinion.
  final bool lowRisk;

  /// Why, and how it can be done safely, in the decider's words.
  final String reason;
  final String feasibility;
  final String permissionMode;
  final int requestedAtUnixMs;
  final int decidedAtUnixMs;

  /// Whether it was settled without the user.
  bool get delegated => authority != PrismApprovalAuthority.owner;

  @override
  bool operator ==(Object other) =>
      other is PrismApprovalDecision &&
      other.outcome == outcome &&
      other.authority == authority &&
      other.approvalId == approvalId &&
      other.summary == summary &&
      other.reason == reason &&
      other.feasibility == feasibility &&
      other.decidedAtUnixMs == decidedAtUnixMs;

  @override
  int get hashCode => Object.hash(
    outcome,
    authority,
    approvalId,
    summary,
    reason,
    feasibility,
    decidedAtUnixMs,
  );
}

String _text(Object? value) => value is String ? value.trim() : '';

List<String> _texts(Object? value) => List.unmodifiable([
  if (value is List)
    for (final item in value)
      if (_text(item).isNotEmpty) _text(item),
]);

int _millis(Object? value) => value is num ? value.toInt() : 0;
