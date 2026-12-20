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
  final tree = responseMap['nativeTree'];
  if (tree == null) {
    // Older hosts ignore `includeTree`; report the honest unavailable page
    // instead of pretending the run has no activity.
    return prismTreeUnavailable;
  }
  if (tree is! Map) {
    throw const FormatException('invalid_prism_tree');
  }
  final rawNodes = tree['nodes'];
  if (rawNodes is! List) {
    throw const FormatException('invalid_prism_tree');
  }
  final nodes = <PrismNode>[];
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
    nodes.add((
      id: id,
      parentId: parentId,
      label: (raw['label'] ?? '').toString().trim(),
      state: _token(raw['state'], 'unknown'),
      usage: _parseUsage(raw['usage']),
      coverage: _token(raw['coverage'], 'unknown'),
    ));
  }
  final cursorRaw = tree['nextCursor'];
  final nextCursor = cursorRaw is String && cursorRaw.trim().isNotEmpty
      ? cursorRaw.trim()
      : null;
  return (
    nodes: List<PrismNode>.unmodifiable(nodes),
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
