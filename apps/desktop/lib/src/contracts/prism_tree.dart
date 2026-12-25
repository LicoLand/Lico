import 'dart:collection';

import 'package:licoup/src/contracts/prism_approval.dart';

/// Declarative Prism native-activity tree records projected from the
/// `conversation.room.run.status` response (`nativeTree`).
///
/// Nodes are opaque handles supplied by the native core; the desktop never
/// reconstructs lineage or reads agent stores itself. Missing usage fields stay
/// `null` (unknown), never zero.
typedef PrismUsage = ({
  int? input,
  int? output,
  int? cacheRead,
  int? cacheWrite,
});

typedef PrismNode = ({
  String id,
  String? parentId,
  String label,
  String state,
  PrismUsage? usage,
  String coverage,
});

typedef PrismNodeDetail = ({String kind, String input, String? output});

typedef PrismPlaintextRecord = ({int index, String kind, String text});

final Expando<
  ({
    Map<String, PrismNodeDetail> detailsById,
    List<PrismPlaintextRecord> records,
  })
>
_prismPlaintextAttachment = Expando('prismPlaintextAttachment');

PrismNodeDetail? prismNodeDetailFor(List<PrismNode> nodes, String nodeId) =>
    _prismPlaintextAttachment[nodes]?.detailsById[nodeId];

List<PrismPlaintextRecord> prismPlaintextRecordsFor(List<PrismNode> nodes) =>
    _prismPlaintextAttachment[nodes]?.records ?? const <PrismPlaintextRecord>[];

void attachPrismPlaintextMetadata(
  List<PrismNode> target, {
  required Map<String, PrismNodeDetail> detailsById,
  required List<PrismPlaintextRecord> records,
}) {
  if (detailsById.isEmpty && records.isEmpty) return;
  _prismPlaintextAttachment[target] = (
    detailsById: Map<String, PrismNodeDetail>.unmodifiable(detailsById),
    records: List<PrismPlaintextRecord>.unmodifiable(records),
  );
}

final Expando<
  ({
    String? runState,
    String agentId,
    List<PrismApprovalRequest> pendingApprovals,
    List<PrismApprovalDecision> approvalDecisions,
  })
>
_prismRunStatusAttachment = Expando('prismRunStatusAttachment');

List<PrismApprovalRequest> prismPendingApprovalsFor(List<PrismNode> nodes) =>
    _prismRunStatusAttachment[nodes]?.pendingApprovals ??
    const <PrismApprovalRequest>[];

List<PrismApprovalDecision> prismApprovalDecisionsFor(List<PrismNode> nodes) =>
    _prismRunStatusAttachment[nodes]?.approvalDecisions ??
    const <PrismApprovalDecision>[];

String? prismRunStateFor(List<PrismNode> nodes) =>
    _prismRunStatusAttachment[nodes]?.runState;

String prismRunAgentIdFor(List<PrismNode> nodes) =>
    _prismRunStatusAttachment[nodes]?.agentId ?? '';

void attachPrismRunStatusMetadata(
  List<PrismNode> target, {
  String? runState,
  String agentId = '',
  List<PrismApprovalRequest> pendingApprovals = const <PrismApprovalRequest>[],
  List<PrismApprovalDecision> approvalDecisions =
      const <PrismApprovalDecision>[],
}) {
  if (runState == null &&
      agentId.isEmpty &&
      pendingApprovals.isEmpty &&
      approvalDecisions.isEmpty) {
    return;
  }
  _prismRunStatusAttachment[target] = (
    runState: runState,
    agentId: agentId,
    pendingApprovals: List<PrismApprovalRequest>.unmodifiable(pendingApprovals),
    approvalDecisions: List<PrismApprovalDecision>.unmodifiable(
      approvalDecisions,
    ),
  );
}

typedef PrismTreePage = ({
  List<PrismNode> nodes,
  PrismUsage? rollup,
  String coverage,
  String revision,
  String? nextCursor,
});

/// The honest fallback page when the native core cannot supply a tree.
const PrismTreePage prismTreeUnavailable = (
  nodes: <PrismNode>[],
  rollup: null,
  coverage: 'unavailable',
  revision: 'unavailable',
  nextCursor: null,
);

extension PrismTreePageSemantics on PrismTreePage {
  bool get hasMorePages => nextCursor != null && nextCursor!.isNotEmpty;

  List<PrismApprovalRequest> get pendingApprovals =>
      prismPendingApprovalsFor(nodes);

  List<PrismApprovalDecision> get approvalDecisions =>
      prismApprovalDecisionsFor(nodes);

  String? get runState => prismRunStateFor(nodes);

  String get agentId => prismRunAgentIdFor(nodes);
}

/// Parses the `conversation.room.run.status` result with `includeTree: true`.
///
/// Throws [FormatException] when the response does not belong to [runId] or
/// does not carry a well-formed `nativeTree` object.
PrismTreePage parsePrismTreeResponse(String runId, Object? response) {
  final expectedRunId = runId.trim();
  if (response is! Map) {
    throw const FormatException('invalid_prism_tree');
  }
  final responseMap = Map<String, dynamic>.from(response);
  final declaredRunId = (responseMap['runId'] ?? '').toString().trim();
  if (expectedRunId.isEmpty || declaredRunId != expectedRunId) {
    throw const FormatException('invalid_prism_tree');
  }
  final stateRaw = responseMap['state'];
  final runState = stateRaw is String && stateRaw.trim().isNotEmpty
      ? stateRaw.trim()
      : null;
  final agentRaw = responseMap['agentId'];
  final agentId = agentRaw is String ? agentRaw.trim() : '';
  final pendingApprovals = List<PrismApprovalRequest>.unmodifiable([
    if (responseMap['pendingApprovals'] case final List<Object?> approvals)
      for (final approval in approvals)
        ?PrismApprovalRequest.fromJson(approval, runId: expectedRunId),
  ]);
  final approvalDecisions = List<PrismApprovalDecision>.unmodifiable([
    if (responseMap['approvalDecisions'] case final List<Object?> decisions)
      for (final decision in decisions)
        ?PrismApprovalDecision.fromJson(decision),
  ]);
  final tree = responseMap['nativeTree'];
  if (tree == null) {
    // Older hosts ignore `includeTree`; report the honest unavailable page
    // instead of pretending the run has no activity, while still preserving
    // any pendingApprovals / approvalDecisions carried on the status envelope.
    if (runState == null &&
        agentId.isEmpty &&
        pendingApprovals.isEmpty &&
        approvalDecisions.isEmpty) {
      return prismTreeUnavailable;
    }
    final emptyNodes = UnmodifiableListView<PrismNode>(const <PrismNode>[]);
    attachPrismRunStatusMetadata(
      emptyNodes,
      runState: runState,
      agentId: agentId,
      pendingApprovals: pendingApprovals,
      approvalDecisions: approvalDecisions,
    );
    return (
      nodes: emptyNodes,
      rollup: null,
      coverage: 'unavailable',
      revision: 'unavailable',
      nextCursor: null,
    );
  }
  if (tree is! Map) {
    throw const FormatException('invalid_prism_tree');
  }
  final rawNodes = tree['nodes'];
  if (rawNodes is! List) {
    throw const FormatException('invalid_prism_tree');
  }
  final nodes = <PrismNode>[];
  final detailsById = <String, PrismNodeDetail>{};
  for (final raw in rawNodes) {
    if (raw is! Map) {
      throw const FormatException('invalid_prism_tree');
    }
    final id = (raw['id'] ?? '').toString().trim();
    if (id.isEmpty) {
      throw const FormatException('invalid_prism_tree');
    }
    final parentRaw = raw['parentId'];
    final parentId = parentRaw is String && parentRaw.trim().isNotEmpty
        ? parentRaw.trim()
        : null;
    final rawDetail = raw['detail'];
    if (rawDetail is Map) {
      final detailKind = _token(rawDetail['kind'], 'tool');
      final detailInput = (rawDetail['input'] ?? '').toString();
      final outRaw = rawDetail['output'];
      final detailOutput = outRaw is String && outRaw.trim().isNotEmpty
          ? outRaw
          : null;
      if (detailInput.trim().isNotEmpty || detailOutput != null) {
        detailsById[id] = (
          kind: detailKind,
          input: detailInput,
          output: detailOutput,
        );
      }
    }
    nodes.add((
      id: id,
      parentId: parentId,
      label: (raw['label'] ?? '').toString().trim(),
      state: _token(raw['state'], 'unknown'),
      usage: _parseUsage(raw['usage']),
      coverage: _token(raw['coverage'], 'unknown'),
    ));
  }
  final records = <PrismPlaintextRecord>[];
  final rawRecords = tree['records'];
  if (rawRecords is List) {
    for (final item in rawRecords) {
      if (item is! Map) continue;
      final text = (item['text'] ?? '').toString();
      if (text.trim().isEmpty) continue;
      records.add((
        index: _nonNegativeInt(item['index']) ?? records.length,
        kind: _token(item['kind'], 'assistant'),
        text: text,
      ));
    }
  }
  final cursorRaw = tree['nextCursor'];
  final nextCursor = cursorRaw is String && cursorRaw.trim().isNotEmpty
      ? cursorRaw.trim()
      : null;
  final frozenNodes = UnmodifiableListView<PrismNode>(
    List<PrismNode>.of(nodes, growable: false),
  );
  attachPrismPlaintextMetadata(
    frozenNodes,
    detailsById: detailsById,
    records: records,
  );
  attachPrismRunStatusMetadata(
    frozenNodes,
    runState: runState,
    agentId: agentId,
    pendingApprovals: pendingApprovals,
    approvalDecisions: approvalDecisions,
  );
  return (
    nodes: frozenNodes,
    rollup: _parseUsage(tree['rollup']),
    coverage: _token(tree['coverage'], 'unavailable'),
    revision: _token(tree['revision'], 'unavailable'),
    nextCursor: nextCursor,
  );
}

PrismUsage? _parseUsage(Object? raw) {
  if (raw is! Map) {
    return null;
  }
  int? field(String key) => _nonNegativeInt(raw[key]);
  final input = field('input');
  final output = field('output');
  final cacheRead = field('cacheRead');
  final cacheWrite = field('cacheWrite');
  if (input == null &&
      output == null &&
      cacheRead == null &&
      cacheWrite == null) {
    return null;
  }
  return (
    input: input,
    output: output,
    cacheRead: cacheRead,
    cacheWrite: cacheWrite,
  );
}

int? _nonNegativeInt(Object? value) {
  if (value is int) {
    return value >= 0 ? value : null;
  }
  if (value is num && value.isFinite && value >= 0) {
    final rounded = value.roundToDouble();
    return value == rounded ? value.toInt() : null;
  }
  return null;
}

String _token(Object? value, String fallback) {
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty) {
      return trimmed;
    }
  }
  return fallback;
}
