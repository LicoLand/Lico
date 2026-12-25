import 'package:flutter/foundation.dart';

import 'package:licoup/src/contracts/prism_approval.dart';

export 'package:licoup/src/contracts/prism_approval.dart';

/// Live state of one Prism dynamic-room specialist run projected from
/// `conversation.room.runs.list` and `conversation.room.wait`.
@immutable
final class PrismLiveRun {
  const PrismLiveRun({
    required this.runId,
    required this.agentId,
    required this.state,
    this.seatId = '',
    this.posture = 'workcard',
    this.mode = 'await',
    this.model = '',
    this.reasoningEffort = '',
    this.createdAtUnixMs = 0,
    this.updatedAtUnixMs = 0,
    this.lastActivityAtUnixMs = 0,
    this.idleMs = 0,
    this.progressEventsCount = 0,
    this.lastProgressKind = '',
    this.lastProgressSummary = '',
    this.stalled = false,
    this.pendingApprovals = const [],
    this.approvalDecisions = const [],
    this.cancelRequested = false,
  });

  factory PrismLiveRun.fromJson(Map<String, dynamic> raw) {
    final contract = raw['contract'];
    final contractMap = contract is Map
        ? Map<String, dynamic>.from(contract)
        : const <String, dynamic>{};
    final runId = _str(raw['runId']);
    return PrismLiveRun(
      runId: runId,
      seatId: _str(raw['seatId']),
      agentId: _str(raw['agentId']),
      state: _str(raw['state'], fallback: 'running'),
      posture: _str(raw['posture'], fallback: 'workcard'),
      mode: _str(raw['mode'], fallback: 'await'),
      model: _firstNonEmpty(_str(raw['model']), _str(contractMap['model'])),
      reasoningEffort: _firstNonEmpty(
        _str(raw['reasoningEffort']),
        _str(contractMap['reasoningEffort']),
      ),
      createdAtUnixMs: _int(raw['createdAtUnixMs']),
      updatedAtUnixMs: _int(raw['updatedAtUnixMs']),
      lastActivityAtUnixMs: _int(raw['lastActivityAtUnixMs']),
      idleMs: _int(raw['idleMs']),
      progressEventsCount: _int(raw['progressEventsCount']),
      lastProgressKind: _str(raw['lastProgressKind']),
      lastProgressSummary: _str(raw['lastProgressSummary']),
      stalled: raw['stalled'] == true,
      pendingApprovals: List.unmodifiable([
        if (raw['pendingApprovals'] case final List<Object?> approvals)
          for (final approval in approvals)
            ?PrismApprovalRequest.fromJson(approval, runId: runId),
      ]),
      approvalDecisions: List.unmodifiable([
        if (raw['approvalDecisions'] case final List<Object?> decisions)
          for (final decision in decisions)
            ?PrismApprovalDecision.fromJson(decision),
      ]),
      cancelRequested: raw['cancelRequested'] == true,
    );
  }

  final String runId;
  final String seatId;
  final String agentId;
  final String state;
  final String posture;
  final String mode;
  final String model;
  final String reasoningEffort;
  final int createdAtUnixMs;
  final int updatedAtUnixMs;
  final int lastActivityAtUnixMs;
  final int idleMs;
  final int progressEventsCount;
  final String lastProgressKind;
  final String lastProgressSummary;
  final bool stalled;
  final List<PrismApprovalRequest> pendingApprovals;

  /// How this run's requests were settled, oldest first.
  final List<PrismApprovalDecision> approvalDecisions;
  final bool cancelRequested;

  bool get isTerminal => switch (state.trim().toLowerCase()) {
    'completed' ||
    'failed' ||
    'escalated' ||
    'cancelled' ||
    'interrupted' => true,
    _ => false,
  };

  bool get isActive => !isTerminal;

  bool get isWaitingApproval =>
      state.trim().toLowerCase() == 'waiting-approval' ||
      pendingApprovals.isNotEmpty;

  bool get isVerifying => state.trim().toLowerCase() == 'verifying';

  bool get isQueued => state.trim().toLowerCase() == 'queued';

  bool get canCancel => isActive && !cancelRequested;

  PrismLiveRun applyProgress(PrismProgressEvent event) {
    final nextCancel =
        cancelRequested ||
        event.kind == 'cancel_requested' ||
        event.state == 'cancelled';
    return PrismLiveRun(
      runId: runId,
      seatId: seatId,
      agentId: agentId.isNotEmpty ? agentId : event.agentId,
      state: event.state.isNotEmpty ? event.state : state,
      posture: posture,
      mode: mode,
      model: model.isNotEmpty ? model : (event.model ?? ''),
      reasoningEffort: reasoningEffort,
      createdAtUnixMs: createdAtUnixMs > 0
          ? createdAtUnixMs
          : event.timestampUnixMs,
      updatedAtUnixMs: event.timestampUnixMs > 0
          ? event.timestampUnixMs
          : updatedAtUnixMs,
      lastActivityAtUnixMs: event.timestampUnixMs > 0
          ? event.timestampUnixMs
          : lastActivityAtUnixMs,
      idleMs: 0,
      progressEventsCount: progressEventsCount + 1,
      lastProgressKind: event.kind,
      lastProgressSummary: event.summary,
      stalled: false,
      pendingApprovals: pendingApprovals,
      approvalDecisions: switch (event.decision) {
        final decision? when !approvalDecisions.contains(decision) =>
          List.unmodifiable([...approvalDecisions, decision]),
        _ => approvalDecisions,
      },
      cancelRequested: nextCancel,
    );
  }

  PrismLiveRun markCancelRequested() => _with(cancelRequested: true);

  /// This run without the requests in [answered], which the host has already
  /// taken an answer for.
  PrismLiveRun withoutApprovals(Set<String> answered) {
    if (!pendingApprovals.any(
      (item) => answered.contains(item.callbackToken),
    )) {
      return this;
    }
    final waiting = List<PrismApprovalRequest>.unmodifiable(
      pendingApprovals.where((item) => !answered.contains(item.callbackToken)),
    );
    return _with(
      pendingApprovals: waiting,
      state: waiting.isEmpty ? 'running' : state,
    );
  }

  PrismLiveRun withDecisions(List<PrismApprovalDecision> decisions) =>
      _with(approvalDecisions: decisions);

  PrismLiveRun _with({
    List<PrismApprovalDecision>? approvalDecisions,
    bool? cancelRequested,
    String? state,
    List<PrismApprovalRequest>? pendingApprovals,
  }) => PrismLiveRun(
    runId: runId,
    seatId: seatId,
    agentId: agentId,
    state: state ?? this.state,
    posture: posture,
    mode: mode,
    model: model,
    reasoningEffort: reasoningEffort,
    createdAtUnixMs: createdAtUnixMs,
    updatedAtUnixMs: updatedAtUnixMs,
    lastActivityAtUnixMs: lastActivityAtUnixMs,
    idleMs: idleMs,
    progressEventsCount: progressEventsCount,
    lastProgressKind: lastProgressKind,
    lastProgressSummary: lastProgressSummary,
    stalled: stalled,
    pendingApprovals: pendingApprovals ?? this.pendingApprovals,
    approvalDecisions: approvalDecisions ?? this.approvalDecisions,
    cancelRequested: cancelRequested ?? this.cancelRequested,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PrismLiveRun &&
          other.runId == runId &&
          other.seatId == seatId &&
          other.agentId == agentId &&
          other.state == state &&
          other.posture == posture &&
          other.mode == mode &&
          other.model == model &&
          other.reasoningEffort == reasoningEffort &&
          other.createdAtUnixMs == createdAtUnixMs &&
          other.updatedAtUnixMs == updatedAtUnixMs &&
          other.lastActivityAtUnixMs == lastActivityAtUnixMs &&
          other.progressEventsCount == progressEventsCount &&
          other.lastProgressKind == lastProgressKind &&
          other.lastProgressSummary == lastProgressSummary &&
          other.stalled == stalled &&
          listEquals(other.pendingApprovals, pendingApprovals) &&
          listEquals(other.approvalDecisions, approvalDecisions) &&
          other.cancelRequested == cancelRequested;

  @override
  int get hashCode => Object.hashAll([
    runId,
    seatId,
    agentId,
    state,
    posture,
    mode,
    model,
    reasoningEffort,
    createdAtUnixMs,
    updatedAtUnixMs,
    lastActivityAtUnixMs,
    progressEventsCount,
    lastProgressKind,
    lastProgressSummary,
    stalled,
    Object.hashAll(pendingApprovals),
    Object.hashAll(approvalDecisions),
    cancelRequested,
  ]);
}

@immutable
final class PrismProgressEvent {
  const PrismProgressEvent({
    required this.progressSeq,
    required this.conversationId,
    required this.runId,
    required this.agentId,
    required this.kind,
    required this.state,
    required this.summary,
    required this.timestampUnixMs,
    this.model,
    this.decision,
  });

  factory PrismProgressEvent.fromJson(Map<String, dynamic> raw) =>
      PrismProgressEvent(
        decision:
            PrismApprovalDecision.fromJson(raw['decision']) ??
            // A host from before decisions were described still says when
            // automatic permission settled a request.
            (_str(raw['kind']) == 'approval_auto_granted'
                ? PrismApprovalDecision(
                    outcome: PrismApprovalOutcome.allowed,
                    authority: PrismApprovalAuthority.permissionMode,
                    summary: _str(raw['summary']),
                    decidedAtUnixMs: _int(raw['timestampUnixMs']),
                  )
                : null),
        progressSeq: _int(raw['progressSeq']),
        conversationId: _str(raw['conversationId']),
        runId: _str(raw['runId']),
        agentId: _str(raw['agentId']),
        model: raw['model'] is String ? _str(raw['model']) : null,
        kind: _str(raw['kind']),
        state: _str(raw['state']),
        summary: _str(raw['summary']),
        timestampUnixMs: _int(raw['timestampUnixMs']),
      );

  final int progressSeq;
  final String conversationId;
  final String runId;
  final String agentId;
  final String? model;
  final String kind;
  final String state;
  final String summary;
  final int timestampUnixMs;

  /// How a permission request was settled, on the event that settled it.
  final PrismApprovalDecision? decision;
}

@immutable
final class PrismRoomRunsSnapshot {
  const PrismRoomRunsSnapshot({
    required this.conversationId,
    required this.latestEventSeq,
    required this.latestProgressSeq,
    required this.activeCount,
    required this.runs,
  });

  factory PrismRoomRunsSnapshot.fromResponse(
    String conversationId,
    Object? raw,
  ) {
    final map = raw is Map
        ? Map<String, dynamic>.from(raw)
        : const <String, dynamic>{};
    final list = map['runs'];
    final parsed = <PrismLiveRun>[
      if (list is List)
        for (final entry in list)
          if (entry is Map)
            PrismLiveRun.fromJson(Map<String, dynamic>.from(entry)),
    ]..removeWhere((run) => run.runId.isEmpty);
    return PrismRoomRunsSnapshot(
      conversationId: _firstNonEmpty(
        _str(map['conversationId']),
        conversationId,
      ),
      latestEventSeq: _int(map['latestEventSeq']),
      latestProgressSeq: _int(map['latestProgressSeq']),
      activeCount: map['activeCount'] is num
          ? _int(map['activeCount'])
          : parsed.where((r) => r.isActive).length,
      runs: List<PrismLiveRun>.unmodifiable(parsed),
    );
  }

  final String conversationId;
  final int latestEventSeq;
  final int latestProgressSeq;
  final int activeCount;
  final List<PrismLiveRun> runs;

  static const empty = PrismRoomRunsSnapshot(
    conversationId: '',
    latestEventSeq: 0,
    latestProgressSeq: 0,
    activeCount: 0,
    runs: <PrismLiveRun>[],
  );
}

@immutable
final class PrismRoomWaitResult {
  const PrismRoomWaitResult({
    required this.wakeReason,
    required this.latestEventSeq,
    required this.latestProgressSeq,
    required this.activeCount,
    required this.stalledRunIds,
    required this.runs,
    required this.progressEvents,
  });

  factory PrismRoomWaitResult.fromResponse(Object? raw) {
    final map = raw is Map
        ? Map<String, dynamic>.from(raw)
        : const <String, dynamic>{};
    final runsList = map['runs'];
    final eventsList = map['progressEvents'];
    final stalledList = map['stalledRunIds'];
    return PrismRoomWaitResult(
      wakeReason: _str(map['wakeReason'], fallback: 'timeout'),
      latestEventSeq: _int(map['latestEventSeq']),
      latestProgressSeq: _int(map['latestProgressSeq']),
      activeCount: _int(map['activeCount']),
      stalledRunIds: List<String>.unmodifiable([
        if (stalledList is List)
          for (final item in stalledList)
            if (_str(item).isNotEmpty) _str(item),
      ]),
      runs: List<PrismLiveRun>.unmodifiable([
        if (runsList is List)
          for (final item in runsList)
            if (item is Map)
              PrismLiveRun.fromJson(Map<String, dynamic>.from(item)),
      ]),
      progressEvents: List<PrismProgressEvent>.unmodifiable([
        if (eventsList is List)
          for (final item in eventsList)
            if (item is Map)
              PrismProgressEvent.fromJson(Map<String, dynamic>.from(item)),
      ]),
    );
  }

  final String wakeReason;
  final int latestEventSeq;
  final int latestProgressSeq;
  final int activeCount;
  final List<String> stalledRunIds;
  final List<PrismLiveRun> runs;
  final List<PrismProgressEvent> progressEvents;
}

String _str(Object? value, {String fallback = ''}) {
  if (value is String) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? fallback : trimmed;
  }
  return fallback;
}

int _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? 0;
  return 0;
}

String _firstNonEmpty(String primary, String secondary) =>
    primary.isNotEmpty ? primary : secondary;
