import 'dart:async';

import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/lico_toast.dart';
import 'package:licoup/src/presentation/plugin_management/plugin_management_binding.dart';
import 'package:licoup/src/presentation/plugin_management/plugin_management_effect.dart';
import 'package:licoup/src/presentation/plugin_management/plugin_management_intent.dart';

/// Shared handler for [PluginManagementEffect] confirmation dialogs and toasts
/// across both standalone [AdapterPluginPanel] and embedded Agent Hub shelves.
void handlePluginManagementEffect(
  BuildContext context,
  PluginManagementBinding binding,
  PluginManagementEffect effect,
) {
  switch (effect) {
    case PluginLifecyclePlanReady():
      unawaited(_confirmPluginLifecycle(context, binding, effect));
    case PluginActionCompleted():
      showLicoToast(
        context,
        message: _completedMessage(context, effect),
        kind: LicoToastKind.success,
      );
    case CollaborationInstallPlanReady():
      unawaited(_confirmCollaborationInstall(context, binding, effect));
    case PluginActionRejected():
      showLicoToast(
        context,
        message: _rejectionMessage(context, effect),
        kind: LicoToastKind.error,
      );
  }
}

Future<void> _confirmPluginLifecycle(
  BuildContext context,
  PluginManagementBinding binding,
  PluginLifecyclePlanReady effect,
) async {
  final strings = LicoStrings.of(context);
  final installing = effect.action == PluginLifecyclePlanAction.install;
  final title = strings.isChinese
      ? '${installing ? '安装' : '卸载'} ${effect.pluginLabel}？'
      : '${installing ? 'Install' : 'Uninstall'} ${effect.pluginLabel}?';
  final message = strings.isChinese
      ? '此操作只会调用目录为该适配器声明的管理动作。'
      : 'This runs only the management action declared for this adapter '
            'by the catalog.';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const Key('plugin-lifecycle-plan'),
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(strings.isChinese ? '取消' : 'Cancel'),
        ),
        FilledButton(
          key: Key('confirm-adapter-${effect.action.name}'),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(
            strings.isChinese
                ? (installing ? '确认安装' : '确认卸载')
                : (installing ? 'Install' : 'Uninstall'),
          ),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  binding.intents.send(
    ApplyPluginLifecyclePlan(effect.planId, trace: effect.trace),
  );
}

Future<void> _confirmCollaborationInstall(
  BuildContext context,
  PluginManagementBinding binding,
  CollaborationInstallPlanReady effect,
) async {
  final confirmed = await _confirmPlan(context, effect.summary);
  if (confirmed) {
    binding.intents.send(ApplyCollaborationInstall(trace: effect.trace));
  }
}

Future<bool> _confirmPlan(BuildContext context, String summary) async {
  return await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          key: const Key('plugin-install-plan'),
          title: Text(LicoStrings.of(dialogContext).installPlan),
          content: SelectableText(summary),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(LicoStrings.of(dialogContext).cancel),
            ),
            FilledButton(
              key: const Key('plugin-install-confirm'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(LicoStrings.of(dialogContext).install),
            ),
          ],
        ),
      ) ??
      false;
}

String _completedMessage(BuildContext context, PluginActionCompleted effect) {
  final chinese = LicoStrings.of(context).isChinese;
  return switch (effect.reasonCode) {
    'adapter_plugin_installed' => chinese ? '适配器已安装。' : 'Adapter installed.',
    'adapter_plugin_uninstalled' =>
      chinese ? '适配器已卸载。' : 'Adapter uninstalled.',
    _ => effect.reasonCode,
  };
}

String _rejectionMessage(BuildContext context, PluginActionRejected effect) {
  final chinese = LicoStrings.of(context).isChinese;
  return switch (effect.reasonCode) {
    'adapter_plugin_plan_expired' =>
      chinese
          ? '插件操作确认已失效，请重试。'
          : 'The plugin confirmation expired. Try again.',
    'adapter_plugin_missing' =>
      chinese
          ? '找不到指定的适配器插件。'
          : 'The requested adapter plugin is not in the catalog.',
    'adapter_plugin_action_not_declared' =>
      chinese
          ? '目录未声明此适配器操作。'
          : 'The catalog does not declare this adapter action.',
    'adapter_plugin_install_failed' =>
      chinese ? '适配器安装失败。' : 'Adapter installation failed.',
    'adapter_plugin_uninstall_failed' =>
      chinese ? '适配器卸载失败。' : 'Adapter uninstall failed.',
    'adapter_plugin_catalog_refresh_failed' =>
      chinese
          ? '操作成功，但无法刷新插件目录。'
          : 'The action succeeded, but the plugin catalog could not be '
                'refreshed.',
    _ => effect.reasonCode,
  };
}
