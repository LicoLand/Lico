import 'dart:collection';
import 'dart:convert';

import 'package:licoup/src/contracts/plugin_window_host_models.dart';

const String pluginPageResourceSchema = 'licoup.ui.page-resource.v1';
const String pluginPageInvalidPayload = 'plugin_page_payload_invalid';

const int _maxSections = 32;
const int _maxItems = 256;
const int _maxColumns = 16;
const int _maxRows = 256;
const int _maxActions = 16;
const int _maxOptions = 64;
const int _maxIdLength = 128;
const int _maxTitleLength = 160;
const int _maxTextLength = 1024;

final RegExp _pluginIdPattern = RegExp(r'^[a-z0-9]+(?:[._-][a-z0-9]+)*$');
final RegExp _identifierPattern = RegExp(
  r'^[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}$',
);

const Set<String> _forbiddenScriptKeys = {
  'script',
  'scripts',
  'code',
  'html',
  'js',
  'javascript',
  'eval',
  'onclick',
  'on_click',
  'handler',
  'function',
  'wasm',
  'iframe',
  'srcdoc',
};

Never _invalid([String? detail]) =>
    throw FormatException(pluginPageInvalidPayload, detail);

void _rejectForbiddenKeys(Object? value) {
  if (value is Map) {
    for (final entry in value.entries) {
      final key = entry.key.toString().trim().toLowerCase();
      if (_forbiddenScriptKeys.contains(key)) {
        _invalid(key);
      }
      _rejectForbiddenKeys(entry.value);
    }
  } else if (value is List) {
    for (final item in value) {
      _rejectForbiddenKeys(item);
    }
  }
}

Map<String, dynamic> _reqMap(Object? value) {
  if (value is Map) {
    return value.map((key, val) => MapEntry(key.toString(), val));
  }
  return _invalid();
}

Map<String, dynamic>? _optMap(Object? value) =>
    value == null ? null : _reqMap(value);

List<Map<String, dynamic>> _reqMaps(
  Map<String, dynamic> json,
  String key, {
  required int maxLength,
}) {
  final value = json[key];
  if (value is! List || value.length > maxLength) _invalid(key);
  return value.map(_reqMap).toList(growable: false);
}

List<Map<String, dynamic>> _optMaps(
  Map<String, dynamic> json,
  String key, {
  required int maxLength,
}) {
  final value = json[key];
  if (value == null) return const [];
  if (value is! List || value.length > maxLength) _invalid(key);
  return value.map(_reqMap).toList(growable: false);
}

String _reqId(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String &&
      value.isNotEmpty &&
      value.length <= _maxIdLength &&
      _identifierPattern.hasMatch(value)) {
    return value;
  }
  return _invalid(key);
}

String _reqText(
  Map<String, dynamic> json,
  String key, {
  int maxLength = _maxTextLength,
}) {
  final value = json[key];
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty && trimmed.length <= maxLength) {
      return trimmed;
    }
  }
  return _invalid(key);
}

String? _optText(
  Map<String, dynamic> json,
  String key, {
  int maxLength = _maxTextLength,
}) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) _invalid(key);
  final trimmed = value.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.length > maxLength) _invalid(key);
  return trimmed;
}

int _reqNonNegInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is int && value >= 0) return value;
  if (value is num && value >= 0 && value == value.toInt()) {
    return value.toInt();
  }
  return _invalid(key);
}

int _optNonNegInt(Map<String, dynamic> json, String key, [int fallback = 0]) {
  final value = json[key];
  if (value == null) return fallback;
  if (value is int && value >= 0) return value;
  if (value is num && value >= 0 && value == value.toInt()) {
    return value.toInt();
  }
  return _invalid(key);
}

bool _optBool(Map<String, dynamic> json, String key, [bool fallback = false]) {
  final value = json[key];
  if (value == null) return fallback;
  if (value is bool) return value;
  return _invalid(key);
}

enum PluginPageTone {
  neutral('neutral'),
  info('info'),
  success('success'),
  warning('warning'),
  error('error');

  const PluginPageTone(this.wireName);

  final String wireName;

  static PluginPageTone fromWire(Object? value) {
    if (value == null) return PluginPageTone.neutral;
    for (final tone in values) {
      if (tone.wireName == value) return tone;
    }
    return _invalid('tone');
  }
}

enum PluginPageProgressStatus {
  pending('pending'),
  running('running'),
  succeeded('succeeded'),
  failed('failed');

  const PluginPageProgressStatus(this.wireName);

  final String wireName;

  static PluginPageProgressStatus fromWire(Object? value) {
    for (final status in values) {
      if (status.wireName == value) return status;
    }
    return _invalid('status');
  }
}

enum PluginPageSettingKind {
  boolean('boolean'),
  text('text'),
  number('number'),
  select('select');

  const PluginPageSettingKind(this.wireName);

  final String wireName;

  static PluginPageSettingKind fromWire(Object? value) {
    for (final kind in values) {
      if (kind.wireName == value) return kind;
    }
    return _invalid('kind');
  }
}

final class PluginPageAction {
  const PluginPageAction({
    required this.id,
    required this.label,
    this.emphasized = false,
    this.tone = PluginPageTone.neutral,
    this.disabled = false,
  });

  factory PluginPageAction.fromJson(Map<String, dynamic> json) =>
      PluginPageAction(
        id: _reqId(json, 'id'),
        label: _reqText(json, 'label', maxLength: _maxTitleLength),
        emphasized: _optBool(json, 'emphasized'),
        tone: PluginPageTone.fromWire(json['tone']),
        disabled: _optBool(json, 'disabled'),
      );

  final String id;
  final String label;
  final bool emphasized;
  final PluginPageTone tone;
  final bool disabled;
}

final class PluginPageBanner {
  PluginPageBanner({
    required this.tone,
    required this.title,
    this.detail,
    Iterable<PluginPageAction> actions = const [],
  }) : actions = List<PluginPageAction>.unmodifiable(actions);

  factory PluginPageBanner.fromJson(Map<String, dynamic> json) =>
      PluginPageBanner(
        tone: PluginPageTone.fromWire(json['tone']),
        title: _reqText(json, 'title', maxLength: _maxTitleLength),
        detail: _optText(json, 'detail'),
        actions: _optMaps(
          json,
          'actions',
          maxLength: _maxActions,
        ).map(PluginPageAction.fromJson),
      );

  final PluginPageTone tone;
  final String title;
  final String? detail;
  final List<PluginPageAction> actions;
}

sealed class PluginPageSection {
  const PluginPageSection({required this.id, this.title});

  final String id;
  final String? title;

  factory PluginPageSection.fromJson(Map<String, dynamic> json) {
    final kind = json['kind'];
    return switch (kind) {
      'summary' => PluginPageSummarySection.fromJson(json),
      'table' => PluginPageTableSection.fromJson(json),
      'progress' => PluginPageProgressSection.fromJson(json),
      'settings' => PluginPageSettingsSection.fromJson(json),
      'actions' => PluginPageActionsSection.fromJson(json),
      _ => _invalid('section.kind'),
    };
  }
}

final class PluginPageSummaryItem {
  const PluginPageSummaryItem({
    required this.label,
    required this.value,
    this.tone = PluginPageTone.neutral,
    this.monospace = false,
  });

  factory PluginPageSummaryItem.fromJson(Map<String, dynamic> json) =>
      PluginPageSummaryItem(
        label: _reqText(json, 'label', maxLength: _maxTitleLength),
        value: _reqText(json, 'value'),
        tone: PluginPageTone.fromWire(json['tone']),
        monospace: _optBool(json, 'monospace'),
      );

  final String label;
  final String value;
  final PluginPageTone tone;
  final bool monospace;
}

final class PluginPageSummarySection extends PluginPageSection {
  PluginPageSummarySection({
    required super.id,
    super.title,
    required Iterable<PluginPageSummaryItem> items,
  }) : items = List<PluginPageSummaryItem>.unmodifiable(items);

  factory PluginPageSummarySection.fromJson(Map<String, dynamic> json) =>
      PluginPageSummarySection(
        id: _reqId(json, 'id'),
        title: _optText(json, 'title', maxLength: _maxTitleLength),
        items: _reqMaps(
          json,
          'items',
          maxLength: _maxItems,
        ).map(PluginPageSummaryItem.fromJson),
      );

  final List<PluginPageSummaryItem> items;
}

final class PluginPageTableColumn {
  const PluginPageTableColumn({required this.id, required this.label});

  factory PluginPageTableColumn.fromJson(Map<String, dynamic> json) =>
      PluginPageTableColumn(
        id: _reqId(json, 'id'),
        label: _reqText(json, 'label', maxLength: _maxTitleLength),
      );

  final String id;
  final String label;
}

final class PluginPageTableRow {
  PluginPageTableRow({
    required this.id,
    required Map<String, String> cells,
    this.badge,
    this.badgeTone = PluginPageTone.neutral,
    Iterable<PluginPageAction> actions = const [],
  }) : cells = UnmodifiableMapView(Map<String, String>.of(cells)),
       actions = List<PluginPageAction>.unmodifiable(actions);

  factory PluginPageTableRow.fromJson(Map<String, dynamic> json) {
    final rawCells = _reqMap(json['cells']);
    if (rawCells.length > _maxColumns) _invalid('cells');
    final cells = <String, String>{};
    for (final entry in rawCells.entries) {
      final value = entry.value;
      if (value is! String || value.length > _maxTextLength) {
        _invalid('cells.${entry.key}');
      }
      cells[entry.key] = value;
    }
    return PluginPageTableRow(
      id: _reqId(json, 'id'),
      cells: cells,
      badge: _optText(json, 'badge', maxLength: _maxTitleLength),
      badgeTone: PluginPageTone.fromWire(json['badgeTone']),
      actions: _optMaps(
        json,
        'actions',
        maxLength: _maxActions,
      ).map(PluginPageAction.fromJson),
    );
  }

  final String id;
  final Map<String, String> cells;
  final String? badge;
  final PluginPageTone badgeTone;
  final List<PluginPageAction> actions;
}

final class PluginPageTableSection extends PluginPageSection {
  PluginPageTableSection({
    required super.id,
    super.title,
    required Iterable<PluginPageTableColumn> columns,
    required Iterable<PluginPageTableRow> rows,
    this.emptyMessage,
  }) : columns = List<PluginPageTableColumn>.unmodifiable(columns),
       rows = List<PluginPageTableRow>.unmodifiable(rows);

  factory PluginPageTableSection.fromJson(Map<String, dynamic> json) =>
      PluginPageTableSection(
        id: _reqId(json, 'id'),
        title: _optText(json, 'title', maxLength: _maxTitleLength),
        columns: _reqMaps(
          json,
          'columns',
          maxLength: _maxColumns,
        ).map(PluginPageTableColumn.fromJson),
        rows: _reqMaps(
          json,
          'rows',
          maxLength: _maxRows,
        ).map(PluginPageTableRow.fromJson),
        emptyMessage: _optText(json, 'emptyMessage'),
      );

  final List<PluginPageTableColumn> columns;
  final List<PluginPageTableRow> rows;
  final String? emptyMessage;
}

final class PluginPageProgressStep {
  const PluginPageProgressStep({
    required this.id,
    required this.label,
    required this.status,
    this.detail,
  });

  factory PluginPageProgressStep.fromJson(Map<String, dynamic> json) =>
      PluginPageProgressStep(
        id: _reqId(json, 'id'),
        label: _reqText(json, 'label', maxLength: _maxTitleLength),
        status: PluginPageProgressStatus.fromWire(json['status']),
        detail: _optText(json, 'detail'),
      );

  final String id;
  final String label;
  final PluginPageProgressStatus status;
  final String? detail;
}

final class PluginPageProgressSection extends PluginPageSection {
  PluginPageProgressSection({
    required super.id,
    super.title,
    this.progress,
    required Iterable<PluginPageProgressStep> steps,
  }) : steps = List<PluginPageProgressStep>.unmodifiable(steps);

  factory PluginPageProgressSection.fromJson(Map<String, dynamic> json) {
    final rawProgress = json['progress'];
    double? progress;
    if (rawProgress != null) {
      if (rawProgress is! num ||
          rawProgress.isNaN ||
          rawProgress < 0 ||
          rawProgress > 1) {
        _invalid('progress');
      }
      progress = rawProgress.toDouble();
    }
    return PluginPageProgressSection(
      id: _reqId(json, 'id'),
      title: _optText(json, 'title', maxLength: _maxTitleLength),
      progress: progress,
      steps: _reqMaps(
        json,
        'steps',
        maxLength: _maxItems,
      ).map(PluginPageProgressStep.fromJson),
    );
  }

  final double? progress;
  final List<PluginPageProgressStep> steps;
}

final class PluginPageSelectOption {
  const PluginPageSelectOption({required this.value, required this.label});

  factory PluginPageSelectOption.fromJson(Map<String, dynamic> json) =>
      PluginPageSelectOption(
        value: _reqText(json, 'value', maxLength: _maxIdLength),
        label: _reqText(json, 'label', maxLength: _maxTitleLength),
      );

  final String value;
  final String label;
}

final class PluginPageSettingField {
  PluginPageSettingField({
    required this.id,
    required this.label,
    required this.kind,
    required this.value,
    this.description,
    this.actionId,
    Iterable<PluginPageSelectOption> options = const [],
  }) : options = List<PluginPageSelectOption>.unmodifiable(options);

  factory PluginPageSettingField.fromJson(Map<String, dynamic> json) {
    final kind = PluginPageSettingKind.fromWire(json['kind']);
    final value = json['value'];
    switch (kind) {
      case PluginPageSettingKind.boolean:
        if (value is! bool) _invalid('value');
      case PluginPageSettingKind.text:
        if (value is! String || value.length > _maxTextLength) {
          _invalid('value');
        }
      case PluginPageSettingKind.number:
        if (value is! num || value.isNaN) _invalid('value');
      case PluginPageSettingKind.select:
        if (value is! String || value.isEmpty || value.length > _maxIdLength) {
          _invalid('value');
        }
    }
    final options = _optMaps(
      json,
      'options',
      maxLength: _maxOptions,
    ).map(PluginPageSelectOption.fromJson).toList(growable: false);
    if (kind == PluginPageSettingKind.select && options.isEmpty) {
      _invalid('options');
    }
    if (value == null) _invalid('value');
    return PluginPageSettingField(
      id: _reqId(json, 'id'),
      label: _reqText(json, 'label', maxLength: _maxTitleLength),
      kind: kind,
      value: value as Object,
      description: _optText(json, 'description'),
      actionId: json['actionId'] == null ? null : _reqId(json, 'actionId'),
      options: options,
    );
  }

  final String id;
  final String label;
  final PluginPageSettingKind kind;
  final Object value;
  final String? description;
  final String? actionId;
  final List<PluginPageSelectOption> options;
}

final class PluginPageSettingsSection extends PluginPageSection {
  PluginPageSettingsSection({
    required super.id,
    super.title,
    required Iterable<PluginPageSettingField> fields,
    this.submitActionId,
    this.submitLabel,
  }) : fields = List<PluginPageSettingField>.unmodifiable(fields);

  factory PluginPageSettingsSection.fromJson(Map<String, dynamic> json) =>
      PluginPageSettingsSection(
        id: _reqId(json, 'id'),
        title: _optText(json, 'title', maxLength: _maxTitleLength),
        fields: _reqMaps(
          json,
          'fields',
          maxLength: _maxItems,
        ).map(PluginPageSettingField.fromJson),
        submitActionId: json['submitActionId'] == null
            ? null
            : _reqId(json, 'submitActionId'),
        submitLabel: _optText(json, 'submitLabel', maxLength: _maxTitleLength),
      );

  final List<PluginPageSettingField> fields;
  final String? submitActionId;
  final String? submitLabel;
}

final class PluginPageActionsSection extends PluginPageSection {
  PluginPageActionsSection({
    required super.id,
    super.title,
    required Iterable<PluginPageAction> actions,
  }) : actions = List<PluginPageAction>.unmodifiable(actions);

  factory PluginPageActionsSection.fromJson(Map<String, dynamic> json) =>
      PluginPageActionsSection(
        id: _reqId(json, 'id'),
        title: _optText(json, 'title', maxLength: _maxTitleLength),
        actions: _reqMaps(
          json,
          'actions',
          maxLength: _maxActions,
        ).map(PluginPageAction.fromJson),
      );

  final List<PluginPageAction> actions;
}

/// Validated declarative plugin page resource (`licoup.ui.page-resource.v1`).
final class PluginPageResource {
  PluginPageResource({
    required this.pluginId,
    required this.generation,
    required this.title,
    this.badgeCount = 0,
    this.banner,
    Iterable<PluginPageSection> sections = const [],
  }) : sections = List<PluginPageSection>.unmodifiable(sections) {
    if (pluginId.length > _maxIdLength ||
        !_pluginIdPattern.hasMatch(pluginId)) {
      _invalid('pluginId');
    }
    if (generation < 0) _invalid('generation');
    if (badgeCount < 0) _invalid('badgeCount');
    if (this.sections.length > _maxSections) _invalid('sections');
  }

  factory PluginPageResource.fromJson(Map<String, dynamic> json) {
    _rejectForbiddenKeys(json);
    final schema = json['schema'];
    if (schema != pluginPageResourceSchema) _invalid('schema');
    final bannerMap = _optMap(json['banner']);
    return PluginPageResource(
      pluginId: _reqText(json, 'pluginId', maxLength: _maxIdLength),
      generation: _reqNonNegInt(json, 'generation'),
      title: _reqText(json, 'title', maxLength: _maxTitleLength),
      badgeCount: _optNonNegInt(json, 'badgeCount'),
      banner: bannerMap == null ? null : PluginPageBanner.fromJson(bannerMap),
      sections: _optMaps(
        json,
        'sections',
        maxLength: _maxSections,
      ).map(PluginPageSection.fromJson),
    );
  }

  static PluginPageResource parseJsonString(String raw) {
    if (!pluginBridgePayloadFits(raw)) {
      _invalid('payload_size');
    }
    final decoded = jsonDecode(raw);
    return PluginPageResource.fromJson(_reqMap(decoded));
  }

  final String pluginId;
  final int generation;
  final String title;
  final int badgeCount;
  final PluginPageBanner? banner;
  final List<PluginPageSection> sections;
}
