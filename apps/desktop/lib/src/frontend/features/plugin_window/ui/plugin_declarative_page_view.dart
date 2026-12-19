import 'package:flutter/material.dart';

import 'package:licoup/src/contracts/plugin_page_resource_models.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/layout/layout_palette.dart';
import 'package:licoup/src/frontend/shared/ui/apple_buttons.dart';
import 'package:licoup/src/frontend/shared/ui/continuous_stroke.dart';
import 'package:licoup/src/frontend/shared/ui/lico_pane_card.dart';
import 'package:licoup/src/frontend/shared/ui/lico_radius.dart';
import 'package:licoup/src/frontend/shared/ui/theme_colors.dart';

typedef PluginPageActionCallback =
    void Function(
      String actionId, {
      String? targetId,
      Map<String, Object?> values,
    });

/// Native LicoUp-styled declarative renderer for `licoup.ui.page-resource.v1`.
final class PluginDeclarativePageView extends StatelessWidget {
  const PluginDeclarativePageView({
    super.key,
    required this.pageJson,
    required this.onAction,
  });

  final String pageJson;
  final PluginPageActionCallback onAction;

  @override
  Widget build(BuildContext context) {
    final PluginPageResource page;
    try {
      page = PluginPageResource.parseJsonString(pageJson);
    } on FormatException {
      final colors = context.licoColors;
      final strings = LicoStrings.of(context);
      return Center(
        key: const Key('plugin-declarative-page-invalid'),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _PaneSurface(
            borderRadius: BorderRadius.circular(LicoRadius.card),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 28,
                    color: colors.error,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    strings.pluginWindowErrorTitle,
                    style: Theme.of(
                      context,
                    ).textTheme.titleSmall?.copyWith(color: colors.text),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    pluginPageInvalidPayload,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: colors.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final colors = context.licoColors;
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      key: const Key('plugin-declarative-page'),
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  page.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.text,
                  ),
                ),
              ),
              if (page.badgeCount > 0) ...[
                const SizedBox(width: 12),
                _ToneBadge(
                  key: const Key('plugin-page-badge'),
                  label: '${page.badgeCount}',
                  tone: PluginPageTone.info,
                ),
              ],
            ],
          ),
          if (page.banner case final banner?) ...[
            const SizedBox(height: 16),
            _BannerCard(banner: banner, onAction: onAction),
          ],
          for (final section in page.sections) ...[
            const SizedBox(height: 16),
            _SectionCard(
              key: ValueKey<String>('plugin-page-section-${section.id}'),
              section: section,
              generation: page.generation,
              onAction: onAction,
            ),
          ],
          if (page.actions.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final action in page.actions)
                  _ActionButton(action: action, onAction: onAction),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

final class _BannerCard extends StatelessWidget {
  const _BannerCard({required this.banner, required this.onAction});

  final PluginPageBanner banner;
  final PluginPageActionCallback onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final textTheme = Theme.of(context).textTheme;
    final palette = _toneColors(colors, banner.tone);
    return Container(
      key: const Key('plugin-page-banner'),
      padding: const EdgeInsets.all(16),
      decoration: continuousHairlineDecoration(
        color: palette.fill,
        borderRadius: BorderRadius.circular(LicoRadius.card),
        stroke: palette.border,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(palette.icon, size: 18, color: palette.ink),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      banner.title,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.text,
                      ),
                    ),
                    if (banner.detail case final detail?) ...[
                      const SizedBox(height: 4),
                      Text(
                        detail,
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (banner.actions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final action in banner.actions)
                  _ActionButton(action: action, onAction: onAction),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

final class _SectionCard extends StatelessWidget {
  const _SectionCard({
    super.key,
    required this.section,
    required this.generation,
    required this.onAction,
  });

  final PluginPageSection section;
  final int generation;
  final PluginPageActionCallback onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final textTheme = Theme.of(context).textTheme;
    return _PaneSurface(
      borderRadius: BorderRadius.circular(LicoRadius.card),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (section.title case final title?) ...[
              Text(
                title,
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colors.text,
                ),
              ),
              const SizedBox(height: 12),
            ],
            switch (section) {
              PluginPageSummarySection(:final items, :final actions) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SummaryGrid(items: items),
                  if (actions.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _ActionWrap(actions: actions, onAction: onAction),
                  ],
                ],
              ),
              PluginPageTableSection() => _TableBody(
                section: section as PluginPageTableSection,
                onAction: onAction,
              ),
              PluginPageProgressSection() => _ProgressBody(
                section: section as PluginPageProgressSection,
                onAction: onAction,
              ),
              PluginPageSettingsSection() => _SettingsBody(
                section: section as PluginPageSettingsSection,
                generation: generation,
                onAction: onAction,
              ),
              PluginPageActionsSection(:final actions) => _ActionWrap(
                actions: actions,
                onAction: onAction,
              ),
            },
          ],
        ),
      ),
    );
  }
}

final class _PaneSurface extends StatelessWidget {
  const _PaneSurface({required this.borderRadius, required this.child});

  final BorderRadius borderRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (context.dependOnInheritedWidgetOfExactType<LayoutPaletteScope>() !=
        null) {
      return LicoPaneCard(borderRadius: borderRadius, child: child);
    }
    final colors = context.licoColors;
    return Container(
      decoration: continuousHairlineDecoration(
        color: colors.isDark
            ? LicoPaneGlass.paneGlassVeil
            : colors.surfaceRaised,
        borderRadius: borderRadius,
        stroke: colors.line,
      ),
      child: child,
    );
  }
}

final class _SummaryGrid extends StatelessWidget {
  const _SummaryGrid({required this.items});

  final List<PluginPageSummaryItem> items;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final textTheme = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 560 ? 3 : 2;
        const gap = 12.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final item in items)
              Container(
                width: width,
                padding: const EdgeInsets.all(12),
                decoration: continuousHairlineDecoration(
                  color: colors.isDark
                      ? LicoPaneGlass.contentInnerCardFill
                      : colors.surfaceRaised,
                  borderRadius: BorderRadius.circular(LicoRadius.chip),
                  stroke: colors.line,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontFamily: item.monospace ? 'monospace' : null,
                        color: item.tone == PluginPageTone.neutral
                            ? colors.text
                            : _toneColors(colors, item.tone).ink,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

final class _TableBody extends StatelessWidget {
  const _TableBody({required this.section, required this.onAction});

  final PluginPageTableSection section;
  final PluginPageActionCallback onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final textTheme = Theme.of(context).textTheme;
    if (section.rows.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            section.emptyLabel ?? '',
            style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
          ),
          if (section.actions.isNotEmpty) ...[
            const SizedBox(height: 12),
            _ActionWrap(actions: section.actions, onAction: onAction),
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              for (final col in section.columns)
                Expanded(
                  child: Text(
                    col.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelSmall?.copyWith(
                      color: colors.textMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              const SizedBox(width: 8),
            ],
          ),
        ),
        Divider(height: 1, color: colors.line),
        for (final row in section.rows)
          Container(
            key: ValueKey<String>('plugin-page-row-${row.id}'),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.line)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    for (final col in section.columns)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Text(
                            row.cells[col.key] ?? '',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.text,
                            ),
                          ),
                        ),
                      ),
                    if (row.badge case final badge?) ...[
                      _ToneBadge(label: badge.label, tone: badge.tone),
                      const SizedBox(width: 8),
                    ],
                    for (final action in row.actions) ...[
                      _ActionButton(
                        action: action,
                        targetId: row.id,
                        onAction: onAction,
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
                if (row.detail case final detail?) ...[
                  const SizedBox(height: 4),
                  Text(
                    detail,
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (section.actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          _ActionWrap(actions: section.actions, onAction: onAction),
        ],
      ],
    );
  }
}

final class _ProgressBody extends StatelessWidget {
  const _ProgressBody({required this.section, required this.onAction});

  final PluginPageProgressSection section;
  final PluginPageActionCallback onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (section.progress case final progress?) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              color: colors.primary,
              backgroundColor: colors.line,
            ),
          ),
          const SizedBox(height: 12),
        ],
        for (final step in section.steps)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: _stepIcon(colors, step.status),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        step.label,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.text,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (step.detail case final detail?)
                        Text(
                          detail,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (section.actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          _ActionWrap(actions: section.actions, onAction: onAction),
        ],
      ],
    );
  }

  Widget _stepIcon(LicoThemeColors colors, PluginPageProgressStatus status) =>
      switch (status) {
        PluginPageProgressStatus.succeeded => Icon(
          Icons.check_circle_rounded,
          size: 16,
          color: colors.success,
        ),
        PluginPageProgressStatus.failed => Icon(
          Icons.cancel_rounded,
          size: 16,
          color: colors.error,
        ),
        PluginPageProgressStatus.running => SizedBox.square(
          dimension: 14,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: colors.primary,
          ),
        ),
        PluginPageProgressStatus.pending => Icon(
          Icons.radio_button_unchecked_rounded,
          size: 16,
          color: colors.textDisabled,
        ),
        PluginPageProgressStatus.skipped => Icon(
          Icons.skip_next_rounded,
          size: 16,
          color: colors.textMuted,
        ),
        PluginPageProgressStatus.blocked => Icon(
          Icons.block_rounded,
          size: 16,
          color: colors.warning,
        ),
        PluginPageProgressStatus.cancelled => Icon(
          Icons.cancel_outlined,
          size: 16,
          color: colors.textMuted,
        ),
      };
}

final class _SettingsBody extends StatefulWidget {
  const _SettingsBody({
    required this.section,
    required this.generation,
    required this.onAction,
  });

  final PluginPageSettingsSection section;
  final int generation;
  final PluginPageActionCallback onAction;

  @override
  State<_SettingsBody> createState() => _SettingsBodyState();
}

final class _SettingsBodyState extends State<_SettingsBody> {
  late Map<String, Object?> _drafts;
  final Map<String, TextEditingController> _controllers = {};

  @override
  void initState() {
    super.initState();
    _syncFromWidget();
  }

  @override
  void didUpdateWidget(_SettingsBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.generation != widget.generation ||
        oldWidget.section.id != widget.section.id) {
      _syncFromWidget();
    }
  }

  void _syncFromWidget() {
    _drafts = {
      for (final field in widget.section.fields) field.id: field.value,
    };
    for (final field in widget.section.fields) {
      if (field.kind == PluginPageSettingKind.text ||
          field.kind == PluginPageSettingKind.number) {
        final controller = _controllers.putIfAbsent(
          field.id,
          () => TextEditingController(),
        );
        controller.text = field.value == null ? '' : '${field.value}';
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.section.description case final description?) ...[
          Text(
            description,
            style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: 8),
        ],
        for (final field in widget.section.fields) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        field.label,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.text,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (field.description case final description?)
                        Text(
                          description,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                _buildFieldControl(field),
              ],
            ),
          ),
        ],
        if (widget.section.submitActionId case final submitId?) ...[
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: AppleGlassActionButton(
              key: Key('plugin-page-action-$submitId'),
              label: widget.section.submitLabel ?? submitId,
              emphasized: true,
              onPressed: () =>
                  widget.onAction(submitId, values: Map.of(_drafts)),
            ),
          ),
        ],
        if (widget.section.actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          _ActionWrap(
            actions: widget.section.actions,
            onAction: widget.onAction,
          ),
        ],
      ],
    );
  }

  Widget _buildFieldControl(PluginPageSettingField field) {
    final key = Key('plugin-page-setting-${field.id}');
    switch (field.kind) {
      case PluginPageSettingKind.boolean:
        final current =
            (_drafts[field.id] as bool?) ?? (field.value as bool?) ?? false;
        return Switch(
          key: key,
          value: current,
          onChanged: field.disabled
              ? null
              : (next) {
                  setState(() => _drafts[field.id] = next);
                  final actionId =
                      field.actionId ?? widget.section.submitActionId;
                  if (actionId != null) {
                    widget.onAction(
                      actionId,
                      targetId: field.id,
                      values: {field.id: next},
                    );
                  }
                },
        );
      case PluginPageSettingKind.select:
        final current =
            (_drafts[field.id] as String?) ?? (field.value as String?);
        return DropdownButton<String>(
          key: key,
          value: current,
          items: [
            for (final option in field.options)
              DropdownMenuItem<String>(
                value: option.value,
                child: Text(option.label),
              ),
          ],
          onChanged: field.disabled
              ? null
              : (next) {
                  if (next == null) return;
                  setState(() => _drafts[field.id] = next);
                  final actionId =
                      field.actionId ?? widget.section.submitActionId;
                  if (actionId != null) {
                    widget.onAction(
                      actionId,
                      targetId: field.id,
                      values: {field.id: next},
                    );
                  }
                },
        );
      case PluginPageSettingKind.text:
      case PluginPageSettingKind.number:
        final controller = _controllers[field.id]!;
        return SizedBox(
          width: 200,
          child: TextField(
            key: key,
            controller: controller,
            enabled: !field.disabled,
            keyboardType: field.kind == PluginPageSettingKind.number
                ? TextInputType.number
                : TextInputType.text,
            onChanged: (raw) {
              if (field.kind == PluginPageSettingKind.number) {
                final parsed = num.tryParse(raw.trim());
                if (parsed != null) _drafts[field.id] = parsed;
              } else {
                _drafts[field.id] = raw;
              }
            },
          ),
        );
    }
  }
}

final class _ActionWrap extends StatelessWidget {
  const _ActionWrap({required this.actions, required this.onAction});

  final List<PluginPageAction> actions;
  final PluginPageActionCallback onAction;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final action in actions)
        _ActionButton(action: action, onAction: onAction),
    ],
  );
}

final class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.action,
    required this.onAction,
    this.targetId,
  });

  final PluginPageAction action;
  final PluginPageActionCallback onAction;
  final String? targetId;

  @override
  Widget build(BuildContext context) {
    final resolvedTargetId = targetId ?? action.targetId;
    return AppleGlassActionButton(
      key: Key(
        resolvedTargetId == null
            ? 'plugin-page-action-${action.id}'
            : 'plugin-page-action-${action.id}-$resolvedTargetId',
      ),
      label: action.label,
      emphasized: action.emphasized,
      danger: action.isDanger,
      onPressed: action.disabled
          ? null
          : () => onAction(action.id, targetId: resolvedTargetId),
    );
  }
}

final class _ToneBadge extends StatelessWidget {
  const _ToneBadge({super.key, required this.label, required this.tone});

  final String label;
  final PluginPageTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final palette = _toneColors(colors, tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: continuousHairlineDecoration(
        color: palette.fill,
        borderRadius: BorderRadius.circular(999),
        stroke: palette.border,
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: palette.ink,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

({Color fill, Color border, Color ink, IconData icon}) _toneColors(
  LicoThemeColors colors,
  PluginPageTone tone,
) => switch (tone) {
  PluginPageTone.info => (
    fill: colors.brandSurface,
    border: colors.brandBorder,
    ink: colors.primary,
    icon: Icons.info_outline_rounded,
  ),
  PluginPageTone.success => (
    fill: colors.success.withValues(alpha: 0.14),
    border: colors.success.withValues(alpha: 0.4),
    ink: colors.success,
    icon: Icons.check_circle_outline_rounded,
  ),
  PluginPageTone.warning => (
    fill: colors.warning.withValues(alpha: 0.14),
    border: colors.warning.withValues(alpha: 0.4),
    ink: colors.warning,
    icon: Icons.warning_amber_rounded,
  ),
  PluginPageTone.danger => (
    fill: colors.error.withValues(alpha: 0.14),
    border: colors.error.withValues(alpha: 0.4),
    ink: colors.error,
    icon: Icons.error_outline_rounded,
  ),
  PluginPageTone.neutral => (
    fill: colors.isDark
        ? LicoPaneGlass.contentInnerCardFill
        : colors.surfaceLow,
    border: colors.line,
    ink: colors.textSecondary,
    icon: Icons.layers_outlined,
  ),
};
