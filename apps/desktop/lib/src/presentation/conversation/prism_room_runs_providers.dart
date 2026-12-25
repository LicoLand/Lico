import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:riverpod/riverpod.dart';

import 'package:licoup/src/contracts/prism_live_run.dart';

abstract interface class PrismRoomRunsPort {
  bool get isLive;

  Future<PrismRoomRunsSnapshot> listRuns(String conversationId);

  Future<PrismRoomWaitResult> waitRoom(
    String conversationId, {
    int? sinceEventSeq,
    int? sinceProgressSeq,
    int timeoutMs = 2500,
  });

  Future<bool> cancelRun(String conversationId, String runId, {String? reason});

  /// Answers one waiting request. Returns why it did not arrive, or nothing.
  Future<String> resolveApproval(
    PrismApprovalRequest request, {
    required bool allow,
  });

  Future<void> notifyDurableEventAdvanced(String conversationId);
}

final class _UnavailablePrismRoomRunsPort implements PrismRoomRunsPort {
  const _UnavailablePrismRoomRunsPort();

  @override
  bool get isLive => false;

  @override
  Future<PrismRoomRunsSnapshot> listRuns(String conversationId) async =>
      PrismRoomRunsSnapshot.empty;

  @override
  Future<PrismRoomWaitResult> waitRoom(
    String conversationId, {
    int? sinceEventSeq,
    int? sinceProgressSeq,
    int timeoutMs = 2500,
  }) async => const PrismRoomWaitResult(
    wakeReason: 'unavailable',
    latestEventSeq: 0,
    latestProgressSeq: 0,
    activeCount: 0,
    stalledRunIds: <String>[],
    runs: <PrismLiveRun>[],
    progressEvents: <PrismProgressEvent>[],
  );

  @override
  Future<bool> cancelRun(
    String conversationId,
    String runId, {
    String? reason,
  }) async => false;

  @override
  Future<String> resolveApproval(
    PrismApprovalRequest request, {
    required bool allow,
  }) async => 'unavailable';

  @override
  Future<void> notifyDurableEventAdvanced(String conversationId) async {}
}

const PrismRoomRunsPort unavailablePrismRoomRunsPort =
    _UnavailablePrismRoomRunsPort();

final prismRoomRunsPortProvider = Provider<PrismRoomRunsPort>(
  (ref) => unavailablePrismRoomRunsPort,
  retry: (_, _) => null,
);

@immutable
final class PrismRoomRunsViewState {
  const PrismRoomRunsViewState({
    required this.conversationId,
    required this.runsById,
    required this.latestEventSeq,
    required this.latestProgressSeq,
    required this.activeCount,
    required this.stalledRunIds,
    this.resolvingApprovals = const {},
    this.approvalFailures = const {},
  });

  factory PrismRoomRunsViewState.empty(String conversationId) =>
      PrismRoomRunsViewState(
        conversationId: conversationId,
        runsById: const <String, PrismLiveRun>{},
        latestEventSeq: 0,
        latestProgressSeq: 0,
        activeCount: 0,
        stalledRunIds: const <String>{},
      );

  final String conversationId;
  final Map<String, PrismLiveRun> runsById;
  final int latestEventSeq;
  final int latestProgressSeq;
  final int activeCount;
  final Set<String> stalledRunIds;

  /// Requests whose answer is on its way, by [PrismApprovalRequest.id].
  final Set<String> resolvingApprovals;

  /// Why the last answer to a request did not arrive.
  final Map<String, String> approvalFailures;

  PrismLiveRun? runFor(String runId) => runsById[runId];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PrismRoomRunsViewState &&
          other.conversationId == conversationId &&
          other.latestEventSeq == latestEventSeq &&
          other.latestProgressSeq == latestProgressSeq &&
          other.activeCount == activeCount &&
          _sameRunsMap(other.runsById, runsById) &&
          _sameStringSet(other.stalledRunIds, stalledRunIds) &&
          _sameStringSet(other.resolvingApprovals, resolvingApprovals) &&
          mapEquals(other.approvalFailures, approvalFailures);

  PrismRoomRunsViewState _with({
    Map<String, PrismLiveRun>? runsById,
    Set<String>? resolvingApprovals,
    Map<String, String>? approvalFailures,
  }) => PrismRoomRunsViewState(
    conversationId: conversationId,
    runsById: runsById ?? this.runsById,
    latestEventSeq: latestEventSeq,
    latestProgressSeq: latestProgressSeq,
    activeCount: activeCount,
    stalledRunIds: stalledRunIds,
    resolvingApprovals: resolvingApprovals ?? this.resolvingApprovals,
    approvalFailures: approvalFailures ?? this.approvalFailures,
  );

  @override
  int get hashCode => Object.hash(
    conversationId,
    latestEventSeq,
    latestProgressSeq,
    activeCount,
    runsById.length,
    stalledRunIds.length,
    resolvingApprovals.length,
    approvalFailures.length,
  );
}

bool _sameRunsMap(
  Map<String, PrismLiveRun> left,
  Map<String, PrismLiveRun> right,
) {
  if (identical(left, right)) return true;
  if (left.length != right.length) return false;
  for (final entry in left.entries) {
    if (right[entry.key] != entry.value) return false;
  }
  return true;
}

bool _sameStringSet(Set<String> left, Set<String> right) =>
    identical(left, right) ||
    (left.length == right.length && left.containsAll(right));

/// Room-scoped live Prism run state backed by reactive `conversation.room.wait`
/// and `32ms` frame-coalesced state publication.
///
/// Workcards watch `prismLiveRunProvider((conversationId: ..., runId: ...))`,
/// which uses Riverpod `select` so progress events on one active specialist
/// never rebuild settled historical messages or sibling workcards.
final prismRoomRunsProvider = NotifierProvider.autoDispose
    .family<PrismRoomRunsNotifier, PrismRoomRunsViewState, String>(
      PrismRoomRunsNotifier.new,
    );

final prismLiveRunProvider = Provider.autoDispose
    .family<PrismLiveRun?, ({String conversationId, String runId})>((ref, key) {
      if (key.conversationId.isEmpty || key.runId.isEmpty) return null;
      return ref.watch(
        prismRoomRunsProvider(
          key.conversationId,
        ).select((value) => value.runsById[key.runId]),
      );
    });

final class PrismRoomRunsNotifier extends Notifier<PrismRoomRunsViewState> {
  PrismRoomRunsNotifier(this.conversationId);

  static const Duration frameCoalesceWindow = Duration(milliseconds: 32);
  static const Duration errorBackoff = Duration(milliseconds: 1000);

  /// Shortest interval between two waits that bring no news. A port that
  /// answers at once instead of holding the wait open would otherwise keep the
  /// supervisor on the microtask queue and starve frames and input.
  static const Duration idleWaitFloor = Duration(milliseconds: 250);

  final String conversationId;
  int _generation = 0;
  Timer? _coalesceTimer;
  PrismRoomRunsViewState? _stagedState;
  int _lastPublishEpochMs = 0;
  bool _durableReloadInFlight = false;
  bool _durableReloadQueued = false;

  /// Callback tokens the host has taken an answer for. A list read just before
  /// that still names them.
  final Set<String> _answeredApprovals = {};

  @override
  PrismRoomRunsViewState build() {
    final port = ref.watch(prismRoomRunsPortProvider);
    final generation = ++_generation;
    _coalesceTimer?.cancel();
    _coalesceTimer = null;
    _stagedState = null;
    ref.onDispose(() {
      _generation++;
      _coalesceTimer?.cancel();
      _coalesceTimer = null;
      _stagedState = null;
    });
    final room = conversationId.trim();
    final initial = PrismRoomRunsViewState.empty(room);
    if (port.isLive && room.isNotEmpty) {
      unawaited(_superviseRoom(port, room, generation));
    }
    return initial;
  }

  Future<bool> cancelRun(String runId, {String? reason}) async {
    final normalized = runId.trim();
    final room = conversationId.trim();
    if (normalized.isEmpty || room.isEmpty) return false;
    final port = ref.read(prismRoomRunsPortProvider);
    final current = _stagedState ?? state;
    final target = current.runsById[normalized];
    if (target != null && !target.cancelRequested) {
      final updated = Map<String, PrismLiveRun>.of(current.runsById);
      updated[normalized] = target.markCancelRequested();
      _publishCoalesced(
        current._with(runsById: Map.unmodifiable(updated)),
        immediate: true,
      );
    }
    try {
      final ok = await port.cancelRun(room, normalized, reason: reason);
      if (ok && ref.mounted) {
        _scheduleDurableReload(port, room);
      }
      return ok;
    } on Object {
      return false;
    }
  }

  /// Delivers the user's answer to one waiting request.
  ///
  /// The request leaves once the host has the answer. When it could not be
  /// delivered the host's own list decides whether it is still waiting.
  Future<void> resolveApproval(
    PrismApprovalRequest request, {
    required bool allow,
  }) async {
    final room = conversationId.trim();
    final current = _stagedState ?? state;
    if (room.isEmpty || current.resolvingApprovals.contains(request.id)) return;
    final port = ref.read(prismRoomRunsPortProvider);
    _publishCoalesced(
      current._with(
        resolvingApprovals: {...current.resolvingApprovals, request.id},
        approvalFailures: {...current.approvalFailures}..remove(request.id),
      ),
      immediate: true,
    );
    String failure;
    try {
      failure = await port.resolveApproval(request, allow: allow);
    } on Object {
      failure = 'native_interaction_resolve_failed';
    }
    if (!ref.mounted) return;
    PrismRoomRunsSnapshot? authoritative;
    if (failure.isEmpty) {
      _answeredApprovals.add(request.callbackToken);
    } else {
      try {
        authoritative = await port.listRuns(room);
      } on Object {
        // The next wait brings the list; until then the failure is shown.
      }
      if (!ref.mounted) return;
    }
    var next = _stagedState ?? state;
    if (authoritative != null) next = _mergeSnapshot(next, authoritative);
    final stillWaiting = next.runsById.values.any(
      (run) => run.pendingApprovals.contains(request),
    );
    _publishCoalesced(
      next._with(
        runsById: Map.unmodifiable({
          for (final MapEntry(:key, :value) in next.runsById.entries)
            key: value.withoutApprovals(_answeredApprovals),
        }),
        resolvingApprovals: {...next.resolvingApprovals}..remove(request.id),
        approvalFailures: failure.isEmpty || !stillWaiting
            ? null
            : {...next.approvalFailures, request.id: failure},
      ),
      immediate: true,
    );
  }

  Future<void> _superviseRoom(
    PrismRoomRunsPort port,
    String room,
    int generation,
  ) async {
    var cursorEventSeq = 0;
    var cursorProgressSeq = 0;
    var initializedBaseline = false;

    while (ref.mounted && _generation == generation) {
      try {
        if (!initializedBaseline) {
          final snapshot = await port.listRuns(room);
          if (!ref.mounted || _generation != generation) return;
          cursorEventSeq = snapshot.latestEventSeq;
          cursorProgressSeq = snapshot.latestProgressSeq;
          initializedBaseline = true;
          _publishCoalesced(_mergeSnapshot(state, snapshot), immediate: true);
        }

        final waited = Stopwatch()..start();
        final waitResult = await port.waitRoom(
          room,
          sinceEventSeq: cursorEventSeq,
          sinceProgressSeq: cursorProgressSeq,
          timeoutMs: 2500,
        );
        if (!ref.mounted || _generation != generation) return;
        if (waitResult.wakeReason == 'unavailable') return;

        final durableAdvanced = waitResult.latestEventSeq > cursorEventSeq;
        final advanced =
            durableAdvanced || waitResult.latestProgressSeq > cursorProgressSeq;
        if (waitResult.latestEventSeq > cursorEventSeq) {
          cursorEventSeq = waitResult.latestEventSeq;
        }
        if (waitResult.latestProgressSeq > cursorProgressSeq) {
          cursorProgressSeq = waitResult.latestProgressSeq;
        }

        final base = _stagedState ?? state;
        final nextState = _mergeWaitResult(base, waitResult);
        if (nextState != base) {
          _publishCoalesced(
            nextState,
            immediate:
                durableAdvanced ||
                waitResult.wakeReason == 'settled' ||
                waitResult.wakeReason == 'approval_pending',
          );
        }
        if (durableAdvanced || waitResult.wakeReason == 'settled') {
          _scheduleDurableReload(port, room);
        }
        if (!advanced && waited.elapsed < idleWaitFloor) {
          await Future<void>.delayed(idleWaitFloor - waited.elapsed);
        }
      } on Object {
        if (!ref.mounted || _generation != generation) return;
        await Future<void>.delayed(errorBackoff);
      }
    }
  }

  PrismRoomRunsViewState _mergeSnapshot(
    PrismRoomRunsViewState previous,
    PrismRoomRunsSnapshot snapshot,
  ) {
    final map = <String, PrismLiveRun>{
      for (final run in snapshot.runs)
        run.runId: _carryDecisions(
          previous.runsById[run.runId],
          run.withoutApprovals(_answeredApprovals),
        ),
    };
    final stalled = <String>{
      for (final run in snapshot.runs)
        if (run.stalled) run.runId,
    };
    return PrismRoomRunsViewState(
      conversationId: previous.conversationId,
      runsById: Map<String, PrismLiveRun>.unmodifiable(map),
      latestEventSeq: snapshot.latestEventSeq,
      latestProgressSeq: snapshot.latestProgressSeq,
      activeCount: snapshot.activeCount,
      stalledRunIds: Set<String>.unmodifiable(stalled),
      resolvingApprovals: previous.resolvingApprovals,
      approvalFailures: previous.approvalFailures,
    );
  }

  PrismRoomRunsViewState _mergeWaitResult(
    PrismRoomRunsViewState previous,
    PrismRoomWaitResult result,
  ) {
    final map = Map<String, PrismLiveRun>.of(previous.runsById);
    if (result.runs.isNotEmpty) {
      final seenIds = <String>{
        for (final run in result.runs)
          if (run.runId.isNotEmpty) run.runId,
      };
      map.removeWhere((id, run) => run.isActive && !seenIds.contains(id));
      for (final run in result.runs) {
        if (run.runId.isEmpty) continue;
        final prior = map[run.runId];
        final current = _carryDecisions(
          prior,
          run.withoutApprovals(_answeredApprovals),
        );
        final merged = prior != null && prior.cancelRequested && run.isActive
            ? current.markCancelRequested()
            : current;
        if (prior != null &&
            prior.state == merged.state &&
            prior.progressEventsCount == merged.progressEventsCount &&
            prior.lastProgressKind == merged.lastProgressKind &&
            prior.lastProgressSummary == merged.lastProgressSummary &&
            prior.stalled == merged.stalled &&
            listEquals(prior.pendingApprovals, merged.pendingApprovals) &&
            listEquals(prior.approvalDecisions, merged.approvalDecisions) &&
            prior.cancelRequested == merged.cancelRequested) {
          map[run.runId] = prior;
        } else {
          map[run.runId] = merged;
        }
      }
    }
    for (final event in result.progressEvents) {
      if (event.runId.isEmpty) continue;
      if (event.conversationId.isNotEmpty &&
          previous.conversationId.isNotEmpty &&
          event.conversationId != previous.conversationId) {
        continue;
      }
      final existing = map[event.runId];
      if (existing != null) {
        map[event.runId] = existing.applyProgress(event);
      } else {
        map[event.runId] = PrismLiveRun(
          runId: event.runId,
          agentId: event.agentId,
          state: event.state.isEmpty ? 'running' : event.state,
          model: event.model ?? '',
          createdAtUnixMs: event.timestampUnixMs,
          updatedAtUnixMs: event.timestampUnixMs,
          lastActivityAtUnixMs: event.timestampUnixMs,
          progressEventsCount: 1,
          lastProgressKind: event.kind,
          lastProgressSummary: event.summary,
        );
      }
    }
    final activeCount = map.values.where((r) => r.isActive).length;
    return PrismRoomRunsViewState(
      conversationId: previous.conversationId,
      runsById: Map<String, PrismLiveRun>.unmodifiable(map),
      latestEventSeq: result.latestEventSeq > previous.latestEventSeq
          ? result.latestEventSeq
          : previous.latestEventSeq,
      latestProgressSeq: result.latestProgressSeq > previous.latestProgressSeq
          ? result.latestProgressSeq
          : previous.latestProgressSeq,
      activeCount: result.runs.isNotEmpty ? result.activeCount : activeCount,
      stalledRunIds: Set<String>.unmodifiable(result.stalledRunIds.toSet()),
      resolvingApprovals: previous.resolvingApprovals,
      approvalFailures: previous.approvalFailures,
    );
  }

  /// Reconciles `pendingApprovals` and `approvalDecisions` observed on the
  /// secondary `conversation.room.run.status` (`readPrismTree`) path so
  /// approvals and Assistant proxy decisions are never discarded when a tree
  /// fetch arrives ahead of or after `runs.list` / `room.wait`.
  void reconcileRunStatus({
    required String runId,
    String agentId = '',
    String? runState,
    List<PrismApprovalRequest> pendingApprovals = const [],
    List<PrismApprovalDecision> approvalDecisions = const [],
  }) {
    final normalizedRunId = runId.trim();
    if (normalizedRunId.isEmpty) return;
    if (pendingApprovals.isEmpty &&
        approvalDecisions.isEmpty &&
        (runState == null || runState.isEmpty)) {
      return;
    }
    final current = _stagedState ?? state;
    final existing = current.runsById[normalizedRunId];
    final filteredApprovals = List<PrismApprovalRequest>.unmodifiable(
      pendingApprovals.where(
        (item) => !_answeredApprovals.contains(item.callbackToken),
      ),
    );
    final mergedDecisions =
        existing == null || existing.approvalDecisions.isEmpty
        ? List<PrismApprovalDecision>.unmodifiable(approvalDecisions)
        : List<PrismApprovalDecision>.unmodifiable([
            ...existing.approvalDecisions,
            for (final decision in approvalDecisions)
              if (!existing.approvalDecisions.contains(decision)) decision,
          ]);
    final PrismLiveRun updated;
    if (existing != null) {
      final nextApprovals = filteredApprovals.isNotEmpty
          ? filteredApprovals
          : existing.pendingApprovals;
      final nextState = filteredApprovals.isNotEmpty
          ? 'waiting-approval'
          : (runState != null && runState.isNotEmpty
                ? runState
                : existing.state);
      updated = PrismLiveRun(
        runId: existing.runId,
        seatId: existing.seatId,
        agentId: existing.agentId.isNotEmpty ? existing.agentId : agentId,
        state: nextState,
        posture: existing.posture,
        mode: existing.mode,
        model: existing.model,
        reasoningEffort: existing.reasoningEffort,
        createdAtUnixMs: existing.createdAtUnixMs,
        updatedAtUnixMs: existing.updatedAtUnixMs,
        lastActivityAtUnixMs: existing.lastActivityAtUnixMs,
        idleMs: existing.idleMs,
        progressEventsCount: existing.progressEventsCount,
        lastProgressKind: existing.lastProgressKind,
        lastProgressSummary: existing.lastProgressSummary,
        stalled: existing.stalled,
        pendingApprovals: nextApprovals,
        approvalDecisions: mergedDecisions,
        cancelRequested: existing.cancelRequested,
      );
      if (updated == existing) return;
    } else {
      updated = PrismLiveRun(
        runId: normalizedRunId,
        agentId: agentId,
        state: filteredApprovals.isNotEmpty
            ? 'waiting-approval'
            : (runState != null && runState.isNotEmpty ? runState : 'running'),
        pendingApprovals: filteredApprovals,
        approvalDecisions: mergedDecisions,
      );
    }
    final nextMap = Map<String, PrismLiveRun>.of(current.runsById);
    nextMap[normalizedRunId] = updated;
    _publishCoalesced(
      PrismRoomRunsViewState(
        conversationId: current.conversationId,
        runsById: Map<String, PrismLiveRun>.unmodifiable(nextMap),
        latestEventSeq: current.latestEventSeq,
        latestProgressSeq: current.latestProgressSeq,
        activeCount: nextMap.values.where((r) => r.isActive).length,
        stalledRunIds: current.stalledRunIds,
        resolvingApprovals: current.resolvingApprovals,
        approvalFailures: current.approvalFailures,
      ),
      immediate: true,
    );
  }

  /// Keeps what earlier events said about [run] when the host lists it without
  /// them.
  static PrismLiveRun _carryDecisions(PrismLiveRun? prior, PrismLiveRun run) =>
      prior == null ||
          prior.approvalDecisions.isEmpty ||
          run.approvalDecisions.isNotEmpty
      ? run
      : run.withDecisions(prior.approvalDecisions);

  void _publishCoalesced(
    PrismRoomRunsViewState next, {
    bool immediate = false,
  }) {
    _stagedState = next;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final elapsed = nowMs - _lastPublishEpochMs;
    if (immediate || elapsed >= frameCoalesceWindow.inMilliseconds) {
      _coalesceTimer?.cancel();
      _coalesceTimer = null;
      _flushStaged();
      return;
    }
    if (_coalesceTimer != null) return;
    final delayMs = (frameCoalesceWindow.inMilliseconds - elapsed).clamp(
      1,
      frameCoalesceWindow.inMilliseconds,
    );
    _coalesceTimer = Timer(Duration(milliseconds: delayMs), () {
      _coalesceTimer = null;
      _flushStaged();
    });
  }

  void _flushStaged() {
    if (!ref.mounted) return;
    final next = _stagedState;
    _stagedState = null;
    if (next == null || next == state) return;
    _lastPublishEpochMs = DateTime.now().millisecondsSinceEpoch;
    state = next;
  }

  void _scheduleDurableReload(PrismRoomRunsPort port, String room) {
    if (_durableReloadInFlight) {
      _durableReloadQueued = true;
      return;
    }
    _durableReloadInFlight = true;
    unawaited(() async {
      try {
        do {
          _durableReloadQueued = false;
          await port.notifyDurableEventAdvanced(room);
        } while (_durableReloadQueued && ref.mounted);
      } on Object {
        // Reload failures are owned by ClientConversationController.
      } finally {
        _durableReloadInFlight = false;
      }
    }());
  }
}
