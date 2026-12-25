import 'dart:collection';

import 'package:riverpod/riverpod.dart';

import 'package:licoup/src/contracts/prism_approval.dart';
import 'package:licoup/src/contracts/prism_tree.dart';
import 'package:licoup/src/presentation/conversation/prism_room_runs_providers.dart';

typedef PrismTreeKey = ({String conversationId, String runId});

typedef PrismTreeReader =
    Future<PrismTreePage> Function(
      String conversationId,
      String runId, {
      String? cursor,
    });

Future<PrismTreePage> _readUnavailablePrismTree(
  String conversationId,
  String runId, {
  String? cursor,
}) async => prismTreeUnavailable;

/// Composition binds this reader to `ClientConversationController.readPrismTree`.
/// Without a binding the tree resolves to the honest unavailable page.
final prismTreeReaderProvider = Provider<PrismTreeReader>(
  (ref) => _readUnavailablePrismTree,
  retry: (_, _) => null,
);

final class PrismTreeViewState {
  const PrismTreeViewState({
    required this.nodes,
    required this.rollup,
    required this.coverage,
    required this.revision,
    required this.nextCursor,
    this.runState,
    this.pendingApprovals = const <PrismApprovalRequest>[],
    this.approvalDecisions = const <PrismApprovalDecision>[],
    this.loadingMore = false,
    this.loadMoreFailure = '',
  });

  factory PrismTreeViewState.fromPage(PrismTreePage page) {
    final frozen = UnmodifiableListView<PrismNode>(
      List<PrismNode>.of(page.nodes, growable: false),
    );
    final details = <String, PrismNodeDetail>{};
    for (final node in page.nodes) {
      final detail = prismNodeDetailFor(page.nodes, node.id);
      if (detail != null) {
        details[node.id] = detail;
      }
    }
    attachPrismPlaintextMetadata(
      frozen,
      detailsById: details,
      records: prismPlaintextRecordsFor(page.nodes),
    );
    attachPrismRunStatusMetadata(
      frozen,
      runState: page.runState,
      agentId: page.agentId,
      pendingApprovals: page.pendingApprovals,
      approvalDecisions: page.approvalDecisions,
    );
    return PrismTreeViewState(
      nodes: frozen,
      rollup: page.rollup,
      coverage: page.coverage,
      revision: page.revision,
      nextCursor: page.nextCursor,
      runState: page.runState,
      pendingApprovals: page.pendingApprovals,
      approvalDecisions: page.approvalDecisions,
      loadingMore: false,
      loadMoreFailure: '',
    );
  }

  final List<PrismNode> nodes;
  final PrismUsage? rollup;
  final String coverage;
  final String revision;
  final String? nextCursor;
  final String? runState;
  final List<PrismApprovalRequest> pendingApprovals;
  final List<PrismApprovalDecision> approvalDecisions;
  final bool loadingMore;
  final String loadMoreFailure;

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;

  PrismTreeViewState startLoadingMore() => PrismTreeViewState(
    nodes: nodes,
    rollup: rollup,
    coverage: coverage,
    revision: revision,
    nextCursor: nextCursor,
    runState: runState,
    pendingApprovals: pendingApprovals,
    approvalDecisions: approvalDecisions,
    loadingMore: true,
    loadMoreFailure: '',
  );

  PrismTreeViewState failLoadingMore(String code) => PrismTreeViewState(
    nodes: nodes,
    rollup: rollup,
    coverage: coverage,
    revision: revision,
    nextCursor: nextCursor,
    runState: runState,
    pendingApprovals: pendingApprovals,
    approvalDecisions: approvalDecisions,
    loadingMore: false,
    loadMoreFailure: code,
  );

  PrismTreeViewState appendPage(PrismTreePage page) {
    final seen = <String>{for (final node in nodes) node.id};
    final merged = <PrismNode>[...nodes];
    for (final node in page.nodes) {
      if (seen.add(node.id)) merged.add(node);
    }
    final frozen = UnmodifiableListView<PrismNode>(
      List<PrismNode>.of(merged, growable: false),
    );
    final details = <String, PrismNodeDetail>{};
    for (final node in nodes) {
      final detail = prismNodeDetailFor(nodes, node.id);
      if (detail != null) {
        details[node.id] = detail;
      }
    }
    for (final node in page.nodes) {
      final detail = prismNodeDetailFor(page.nodes, node.id);
      if (detail != null) {
        details[node.id] = detail;
      }
    }
    final existingRecords = prismPlaintextRecordsFor(nodes);
    final nextRecords = existingRecords.isNotEmpty
        ? existingRecords
        : prismPlaintextRecordsFor(page.nodes);
    final nextApprovals = page.pendingApprovals.isNotEmpty
        ? page.pendingApprovals
        : pendingApprovals;
    final nextDecisions = List<PrismApprovalDecision>.unmodifiable([
      ...approvalDecisions,
      for (final decision in page.approvalDecisions)
        if (!approvalDecisions.contains(decision)) decision,
    ]);
    final nextRunState = page.runState ?? runState;
    attachPrismPlaintextMetadata(
      frozen,
      detailsById: details,
      records: nextRecords,
    );
    attachPrismRunStatusMetadata(
      frozen,
      runState: nextRunState,
      agentId: page.agentId.isNotEmpty
          ? page.agentId
          : prismRunAgentIdFor(nodes),
      pendingApprovals: nextApprovals,
      approvalDecisions: nextDecisions,
    );
    return PrismTreeViewState(
      nodes: frozen,
      rollup: page.rollup,
      coverage: page.coverage,
      revision: page.revision,
      nextCursor: page.nextCursor,
      runState: nextRunState,
      pendingApprovals: nextApprovals,
      approvalDecisions: nextDecisions,
      loadingMore: false,
      loadMoreFailure: '',
    );
  }
}

/// Family keyed by room and run so each workcard owns an isolated activity
/// tree. It loads when first watched and only invalidates on a terminal
/// transition or an explicit refresh, so collapsing the card keeps the tree.
final prismTreeProvider =
    AsyncNotifierProvider.family<
      PrismTreeNotifier,
      PrismTreeViewState,
      PrismTreeKey
    >(PrismTreeNotifier.new, retry: (_, _) => null);

final class PrismTreeNotifier extends AsyncNotifier<PrismTreeViewState> {
  PrismTreeNotifier(this.key);

  final PrismTreeKey key;
  int _generation = 0;

  void _reconcilePageStatus(PrismTreePage page) {
    if (key.conversationId.trim().isEmpty ||
        (page.pendingApprovals.isEmpty && page.approvalDecisions.isEmpty)) {
      return;
    }
    ref
        .read(prismRoomRunsProvider(key.conversationId).notifier)
        .reconcileRunStatus(
          runId: key.runId,
          agentId: page.agentId,
          runState: page.runState,
          pendingApprovals: page.pendingApprovals,
          approvalDecisions: page.approvalDecisions,
        );
  }

  @override
  Future<PrismTreeViewState> build() async {
    final reader = ref.watch(prismTreeReaderProvider);
    final generation = ++_generation;
    final page = await reader(key.conversationId, key.runId);
    if (!ref.mounted || generation != _generation) {
      throw const _StalePrismTreeLoad();
    }
    _reconcilePageStatus(page);
    return PrismTreeViewState.fromPage(page);
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || current.loadingMore || !current.hasMore) return;
    final cursor = current.nextCursor!;
    final generation = _generation;
    state = AsyncData(current.startLoadingMore());
    try {
      final reader = ref.read(prismTreeReaderProvider);
      final page = await reader(key.conversationId, key.runId, cursor: cursor);
      if (!ref.mounted || generation != _generation) return;
      _reconcilePageStatus(page);
      final latest = state.value;
      if (latest == null) return;
      if (page.revision != latest.revision &&
          page.revision != 'unavailable' &&
          latest.revision != 'unavailable') {
        ref.invalidateSelf();
        return;
      }
      state = AsyncData(latest.appendPage(page));
    } on Object catch (error) {
      if (!ref.mounted || generation != _generation) return;
      final code = prismFailureCode(error);
      if (code == 'prism_cursor_stale') {
        ref.invalidateSelf();
        return;
      }
      final latest = state.value;
      if (latest == null) return;
      state = AsyncData(latest.failLoadingMore(code));
    }
  }
}

final class _StalePrismTreeLoad implements Exception {
  const _StalePrismTreeLoad();
}

String prismFailureCode(Object error) {
  if (error is FormatException) return 'invalid_prism_tree';
  final raw = error.toString().trim();
  if (RegExp(r'^[a-z][a-z0-9_.-]{1,80}$').hasMatch(raw)) return raw;
  return 'prism_tree_failed';
}
