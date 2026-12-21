import 'package:licoup/src/contracts/target_candidate.dart';

/// Renderer-local value for one Acativa assignment capsule.
final class DailyConversationAgentAssignment {
  const DailyConversationAgentAssignment({
    this.id = '',
    this.agentId = '',
    this.modelName = '',
    this.reasoningEffort = '',
    this.permissionMode = '',
    this.fast = false,
    this.label = '',
    this.sourceId = '',
  });

  final String id;
  final String agentId;
  final String modelName;
  final String reasoningEffort;
  final String permissionMode;
  final bool fast;

  /// User-chosen capsule name; empty falls back to the composed
  /// `Agent · Model · Effort` label. Renderer-local: the CLI binding schema
  /// has no label key, so the value lives in the assignment state only.
  final String label;

  /// The Agent's runtime install source this assignment binds to
  /// (`desktop-app`, `cli`, …). Empty: the highest-priority healthy source.
  final String sourceId;

  bool get configured => agentId.trim().isNotEmpty;

  DailyConversationAgentAssignment copyWith({
    String? id,
    String? agentId,
    String? modelName,
    String? reasoningEffort,
    String? permissionMode,
    bool? fast,
    String? label,
    String? sourceId,
  }) => DailyConversationAgentAssignment(
    id: id ?? this.id,
    agentId: agentId ?? this.agentId,
    modelName: modelName ?? this.modelName,
    reasoningEffort: reasoningEffort ?? this.reasoningEffort,
    permissionMode: permissionMode ?? this.permissionMode,
    fast: fast ?? this.fast,
    label: label ?? this.label,
    sourceId: sourceId ?? this.sourceId,
  );
}

final class AgentOrchestrationModelGroup {
  const AgentOrchestrationModelGroup({
    required this.providerId,
    required this.providerLabel,
    required this.models,
  });

  final String providerId;
  final String providerLabel;
  final List<String> models;
}

List<TargetCandidate> agentOrchestrationCommanderTargets(
  Iterable<TargetCandidate> targets,
) {
  final result =
      targets
          .where(
            (target) => target.isConversationAgent && target.canRelayRuntime,
          )
          .toList(growable: false)
        ..sort((left, right) {
          final byLabel = left.label.toLowerCase().compareTo(
            right.label.toLowerCase(),
          );
          return byLabel != 0
              ? byLabel
              : left.target.toLowerCase().compareTo(right.target.toLowerCase());
        });
  return List.unmodifiable(result);
}

/// One renderer snapshot of the native catalog. Native order and display names
/// are retained; model lookup does not walk the catalog for every visible row.
final class AgentOrchestrationModelCatalog {
  AgentOrchestrationModelCatalog(TargetCandidate target) {
    final entries = scannedCatalogModels(
      target.modelCatalog,
    ).toList(growable: false);
    _hasCatalogEntries = entries.isNotEmpty;
    final entriesByModel = <String, List<Map<String, dynamic>>>{};
    for (final entry in entries) {
      for (final name in _modelNames(entry)) {
        entriesByModel.putIfAbsent(name, () => []).add(entry);
      }
    }
    models = List.unmodifiable(entriesByModel.keys);
    final grouped =
        <String, ({String id, String label, List<String> models})>{};
    for (final model in models) {
      final matching = entriesByModel[model] ?? const [];
      final first = matching.firstOrNull;
      final last = matching.lastOrNull;
      final displayName = _firstString(first, const [
        'displayName',
        'display_name',
        'label',
        'name',
        'id',
      ]);
      _labels[model] = displayName.isEmpty ? model : displayName;
      _searchLabels[model] = _labels[model]!.toLowerCase();
      final efforts = _dedupe(matching.expand(_reasoningEfforts));
      _efforts[model] = efforts;
      final preferred = matching
          .map(
            (entry) => _firstString(entry, const [
              'defaultReasoningEffort',
              'default_reasoning_effort',
            ]),
          )
          .where(efforts.contains)
          .firstOrNull;
      if (preferred != null) _defaults[model] = preferred;
      final id = _firstString(last, const [
        'providerId',
        'providerID',
        'provider_id',
      ]);
      final label = _firstString(last, const [
        'provider',
        'providerName',
        'provider_name',
        'providerLabel',
        'provider_label',
      ]);
      final visibleLabel = label.isEmpty ? id : label;
      final key = (id.isNotEmpty ? id : visibleLabel).toLowerCase();
      grouped
          .putIfAbsent(
            key,
            () => (id: id, label: visibleLabel, models: <String>[]),
          )
          .models
          .add(model);
    }
    groups = List.unmodifiable([
      for (final group in grouped.values)
        AgentOrchestrationModelGroup(
          providerId: group.id,
          providerLabel: group.label,
          models: List.unmodifiable(group.models),
        ),
    ]);
    allEfforts = _dedupe(
      entries.isEmpty
          ? _reasoningEfforts(target.adapterCapabilities)
          : entries.expand(_reasoningEfforts),
    );
  }

  late final List<String> models;
  late final List<AgentOrchestrationModelGroup> groups;
  late final List<String> allEfforts;
  late final bool _hasCatalogEntries;
  final _labels = <String, String>{};
  final _searchLabels = <String, String>{};
  final _efforts = <String, List<String>>{};
  final _defaults = <String, String>{};

  bool contains(String model) => _labels.containsKey(model);
  String displayName(String model) => _labels[model.trim()] ?? model.trim();
  List<String> reasoningEfforts(String model) =>
      _hasCatalogEntries ? _efforts[model.trim()] ?? const [] : allEfforts;
  String defaultReasoningEffort(String model) => _defaults[model.trim()] ?? '';

  List<AgentOrchestrationModelGroup> matchingGroups(String normalizedQuery) {
    if (normalizedQuery.isEmpty) return groups;
    final result = <AgentOrchestrationModelGroup>[];
    for (final group in groups) {
      final matches = [
        for (final model in group.models)
          if (model.toLowerCase().contains(normalizedQuery) ||
              _searchLabels[model]!.contains(normalizedQuery))
            model,
      ];
      if (matches.isNotEmpty) {
        result.add(
          AgentOrchestrationModelGroup(
            providerId: group.providerId,
            providerLabel: group.providerLabel,
            models: List.unmodifiable(matches),
          ),
        );
      }
    }
    return List.unmodifiable(result);
  }
}

/// Scoped to an open assignment picker. Catalog replacement invalidates the
/// projection; pointer movement, scrolling and unrelated target metadata do not.
/// Entries are keyed by (target, source): one Agent's sources carry their own
/// catalogs, so switching sources never shows a stale cross-source list.
final class AgentOrchestrationModelCatalogCache {
  final _entries =
      <
        String,
        ({
          Map<String, dynamic> catalog,
          Map<String, dynamic> capabilities,
          AgentOrchestrationModelCatalog projection,
        })
      >{};

  static String _key(String target, String sourceId) =>
      '$target\u{0}${sourceId.trim()}';

  AgentOrchestrationModelCatalog forTarget(
    TargetCandidate target, {
    String sourceId = '',
  }) {
    final key = _key(target.target, sourceId);
    final cached = _entries[key];
    if (cached != null &&
        identical(cached.catalog, target.modelCatalog) &&
        identical(cached.capabilities, target.adapterCapabilities)) {
      return cached.projection;
    }
    final projection = AgentOrchestrationModelCatalog(target);
    _entries[key] = (
      catalog: target.modelCatalog,
      capabilities: target.adapterCapabilities,
      projection: projection,
    );
    return projection;
  }
}

List<String> agentOrchestrationCommanderModels(TargetCandidate target) =>
    AgentOrchestrationModelCatalog(target).models;

List<AgentOrchestrationModelGroup> agentOrchestrationCommanderModelGroups(
  TargetCandidate target,
) => AgentOrchestrationModelCatalog(target).groups;

String agentOrchestrationModelDisplayName(
  TargetCandidate target,
  String modelName,
) => AgentOrchestrationModelCatalog(target).displayName(modelName);

/// Scores and capability tags are native planning data, not picker copy.
String agentOrchestrationModelPickerLabel(
  TargetCandidate target,
  String modelName,
) => agentOrchestrationModelDisplayName(target, modelName);

List<String> agentOrchestrationReasoningEffortsFor(TargetCandidate target) =>
    AgentOrchestrationModelCatalog(target).allEfforts;

List<String> agentOrchestrationReasoningEffortsForModel(
  TargetCandidate target,
  String modelName,
) => AgentOrchestrationModelCatalog(target).reasoningEfforts(modelName);

String agentOrchestrationDefaultReasoningEffortForModel(
  TargetCandidate target,
  String modelName,
) => AgentOrchestrationModelCatalog(target).defaultReasoningEffort(modelName);

/// Global Pretty Print authority for persisted backend `(model, reasoningEffort)`
/// pairs across Prism workcards, Assistant/Agent speaker headers, and composer
/// readouts. Always prefers the scanned backend `TargetCandidate.modelCatalog`
/// display name; when the catalog is not yet hydrated or stores a raw wire slug
/// (e.g. `gpt-6.3-astra`, `swe-2-flash-high`), deterministically formats the
/// persisted wire slug and decomposes any embedded effort suffix.
({String modelLabel, String effortLabel}) prettyPrintPersistedModelAndEffort({
  TargetCandidate? target,
  required String rawModel,
  required String rawEffort,
  required String Function(String value, String fallback) formatEffort,
}) {
  final trimmedModel = rawModel.trim();
  var trimmedEffort = rawEffort.trim();
  if (trimmedModel.isEmpty && trimmedEffort.isEmpty) {
    return (modelLabel: '', effortLabel: '');
  }

  var catalogLabel = '';
  if (trimmedModel.isNotEmpty && target != null) {
    catalogLabel = agentOrchestrationModelDisplayName(target, trimmedModel);
  }

  var workingModel = trimmedModel;
  // When rawEffort was not separately recorded and the wire model slug embeds a
  // trailing effort tier (e.g. `swe-2-flash-high`, `swe-2.1-high`), decompose it
  // unless the scanned catalog already mapped a rich human display name.
  final catalogMappedHumanName =
      catalogLabel.isNotEmpty && catalogLabel != trimmedModel;
  if (!catalogMappedHumanName &&
      trimmedEffort.isEmpty &&
      workingModel.contains('-')) {
    final suffixMatch = RegExp(
      r'^(.+)-(xhigh|extra-high|high|medium|low|minimal)$',
      caseSensitive: false,
    ).firstMatch(workingModel);
    if (suffixMatch != null) {
      workingModel = suffixMatch.group(1)!;
      trimmedEffort = suffixMatch.group(2)!.replaceAll('-', '_');
    }
  }

  final modelLabel = catalogMappedHumanName
      ? catalogLabel
      : _prettyPrintModelSlug(workingModel);

  var effortLabel = '';
  if (trimmedEffort.isNotEmpty) {
    final formatted = formatEffort(trimmedEffort, trimmedEffort);
    // Do not duplicate effort if the pretty-printed model name already ends
    // with `(High)` / `(Medium)` / `(XHigh)` (such as `Gemini Carbon (High)`).
    final lowerModel = modelLabel.toLowerCase();
    final lowerEffort = formatted.toLowerCase();
    final lowerRawEffort = trimmedEffort.toLowerCase();
    final alreadyEmbedded =
        lowerModel.contains('($lowerEffort)') ||
        lowerModel.contains('($lowerRawEffort)');
    if (!alreadyEmbedded) {
      effortLabel = formatted;
    }
  }

  return (modelLabel: modelLabel, effortLabel: effortLabel);
}

String _prettyPrintModelSlug(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  // Already human-formatted (contains spaces or uppercase letters other than raw prefix).
  if (trimmed.contains(' ') || RegExp(r'[A-Z]').hasMatch(trimmed)) {
    return trimmed;
  }
  final lower = trimmed.toLowerCase();
  if (lower.startsWith('gpt-')) {
    final rest = trimmed
        .substring(4)
        .split('-')
        .where((s) => s.isNotEmpty)
        .toList();
    if (rest.isEmpty) return 'GPT';
    final first = rest.first;
    final firstIsVersion = RegExp(r'^\d').hasMatch(first);
    final head = firstIsVersion ? 'GPT-$first' : 'GPT ${_titleWord(first)}';
    final tail = rest.skip(1).map(_titleWord).join(' ');
    return tail.isEmpty ? head : '$head $tail';
  }
  if (lower.startsWith('swe-')) {
    final rest = trimmed
        .substring(4)
        .split('-')
        .where((s) => s.isNotEmpty)
        .toList();
    if (rest.isEmpty) return 'SWE';
    final first = rest.first;
    final firstIsVersion = RegExp(r'^\d').hasMatch(first);
    final head = firstIsVersion ? 'SWE-$first' : 'SWE ${_titleWord(first)}';
    final tail = rest.skip(1).map(_titleWord).join(' ');
    return tail.isEmpty ? head : '$head $tail';
  }
  final parts = trimmed.split('-').where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return trimmed;
  return parts.map(_titleWord).join(' ');
}

String _titleWord(String token) {
  final lower = token.toLowerCase();
  return switch (lower) {
    'gpt' => 'GPT',
    'swe' => 'SWE',
    'ai' => 'AI',
    'cli' => 'CLI',
    'xhigh' => 'XHigh',
    _ when RegExp(r'^\d+(\.\d+)*[a-z]?$').hasMatch(lower) => lower,
    _ => '${token[0].toUpperCase()}${token.substring(1)}',
  };
}

List<String> _modelNames(Object? value) {
  if (value is String) return value.trim().isEmpty ? const [] : [value.trim()];
  if (value is Iterable) return _dedupe(value.expand(_modelNames));
  if (value is! Map) return const [];
  final map = Map<String, dynamic>.from(value);
  return _dedupe([
    for (final key in const [
      'models',
      'supportedModels',
      'supported_models',
      'availableModels',
      'available_models',
      'modelOptions',
      'model_options',
      'modelProfiles',
      'model_profiles',
      'id',
      'name',
      'model',
      'modelId',
      'model_id',
    ])
      ..._modelNames(map[key]),
  ]);
}

List<String> _reasoningEfforts(Map<String, dynamic> map) => _dedupe([
  for (final key in const [
    'reasoningEfforts',
    'reasoning_efforts',
    'supportedReasoningEfforts',
    'supported_reasoning_efforts',
    'reasoningOptions',
    'reasoning_options',
  ])
    ..._modelNames(map[key]),
]);

String _firstString(Map<String, dynamic>? map, List<String> keys) {
  if (map == null) return '';
  for (final key in keys) {
    final value = map[key]?.toString().trim() ?? '';
    if (value.isNotEmpty) return value;
  }
  return '';
}

List<String> _dedupe(Iterable<String> values) => List.unmodifiable({
  for (final value in values)
    if (value.trim().isNotEmpty) value.trim(),
});
