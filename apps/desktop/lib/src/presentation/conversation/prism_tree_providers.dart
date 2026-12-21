import 'package:riverpod/riverpod.dart';

import 'package:licoup/src/contracts/prism_tree.dart';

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
    this.loadingMore = false,
    this.loadMoreFailure = '',
  });

  factory PrismTreeViewState.fromPage(PrismTreePage page) {
    final frozen = List<PrismNode>.unmodifiable(page.nodes);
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
    return PrismTreeViewState(
      nodes: frozen,
      rollup: page.rollup,
      coverage: page.coverage,
      revision: page.revision,
      nextCursor: page.nextCursor,
      loadingMore: false,
      loadMoreFailure: '',
    );
  }

  final List<PrismNode> nodes;
  final PrismUsage? rollup;
  final String coverage;
  final String revision;
  final String? nextCursor;
  final bool loadingMore;
  final String loadMoreFailure;

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;

  PrismTreeViewState startLoadingMore() => PrismTreeViewState(
    nodes: nodes,
    rollup: rollup,
    coverage: coverage,
    revision: revision,
    nextCursor: nextCursor,
    loadingMore: true,
    loadMoreFailure: '',
  );

  PrismTreeViewState failLoadingMore(String code) => PrismTreeViewState(
    nodes: nodes,
    rollup: rollup,
    coverage: coverage,
    revision: revision,
    nextCursor: nextCursor,
    loadingMore: false,
    loadMoreFailure: code,
  );

  PrismTreeViewState appendPage(PrismTreePage page) {
    final seen = <String>{for (final node in nodes) node.id};
    final merged = <PrismNode>[...nodes];
    for (final node in page.nodes) {
      if (seen.add(node.id)) merged.add(node);
    }
    final frozen = List<PrismNode>.unmodifiable(merged);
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
    attachPrismPlaintextMetadata(
      frozen,
      detailsById: details,
      records: nextRecords,
    );
    return PrismTreeViewState(
      nodes: frozen,
      rollup: page.rollup,
      coverage: page.coverage,
      revision: page.revision,
      nextCursor: page.nextCursor,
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

  @override
  Future<PrismTreeViewState> build() async {
    final reader = ref.watch(prismTreeReaderProvider);
    final generation = ++_generation;
    final page = await reader(key.conversationId, key.runId);
    if (!ref.mounted || generation != _generation) {
      throw const _StalePrismTreeLoad();
    }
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
