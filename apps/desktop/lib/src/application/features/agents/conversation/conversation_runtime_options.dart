import 'package:licoup/src/contracts/target_candidate.dart';

List<String> conversationReasoningEffortsForModel(
  TargetCandidate target,
  String modelName,
) {
  if (target.target == 'antigravity') return const [];
  final rawModel = modelName.trim();
  final normalizedModel =
      TargetCandidate.parseFusionModelId(rawModel)?.lead ?? rawModel;
  final efforts = <String>[];
  for (final model in _catalogEntries(target, normalizedModel)) {
    for (final key in const [
      'reasoningEfforts',
      'supportedReasoningEfforts',
      'thinkingLevels',
      'thinkingTypes',
      'efforts',
    ]) {
      final value = model[key];
      if (value is Iterable) {
        for (final item in value) {
          final name = item is Map
              ? (item['name'] ?? item['value'] ?? item['id'] ?? '')
                    .toString()
                    .trim()
              : item.toString().trim();
          if (name.isNotEmpty && !efforts.contains(name)) efforts.add(name);
        }
      }
    }
  }
  return List.unmodifiable(efforts);
}

String conversationDefaultReasoningEffortForModel(
  TargetCandidate target,
  String modelName,
) {
  if (modelName.trim().isEmpty) return '';
  final efforts = conversationReasoningEffortsForModel(target, modelName);
  if (efforts.isEmpty) return '';
  final rawModel = modelName.trim();
  final normalizedModel =
      TargetCandidate.parseFusionModelId(rawModel)?.lead ?? rawModel;
  for (final model in _catalogEntries(target, normalizedModel)) {
    final selected =
        (model['defaultReasoningEffort'] ??
                model['default_reasoning_effort'] ??
                '')
            .toString()
            .trim();
    if (efforts.contains(selected)) return selected;
  }
  return '';
}

Iterable<Map<String, dynamic>> _catalogEntries(
  TargetCandidate target,
  String modelName,
) => scannedCatalogModels(target.modelCatalog).where(
  (model) =>
      modelName.isEmpty ||
      const [
        'name',
        'model',
        'modelName',
        'id',
        'modelId',
      ].any((key) => model[key]?.toString().trim() == modelName),
);
