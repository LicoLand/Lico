import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:licoup/src/composition/client_hydration.dart';
import 'package:licoup/src/contracts/presentation/semantic_destination.dart';
import 'package:licoup/src/frontend/binding/projection_builder.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_usage_formatters.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shell/panel_recovery.dart';
import 'package:licoup/src/presentation/agents/agents_binding.dart';
import 'package:licoup/src/presentation/agents/agents_intent.dart';
import 'package:licoup/src/presentation/agents/agents_projection.dart';
import 'package:licoup/src/presentation/shell/shell_binding.dart';
import 'package:licoup/src/presentation/shell/shell_intent.dart';

class ClientHydrationBanner extends ConsumerWidget {
  const ClientHydrationBanner({
    super.key,
    required this.enabled,
    required this.section,
    required this.binding,
    required this.agents,
    required this.chooseRoot,
    required this.dataHomeFailure,
    required this.dataHomeOperation,
    required this.dismissFailure,
    required this.child,
  });

  final bool enabled;
  final ClientSection section;
  final ShellBinding binding;
  final AgentsBinding agents;
  final Future<void> Function(BuildContext) chooseRoot;
  final String? dataHomeFailure;
  final String dataHomeOperation;
  final VoidCallback dismissFailure;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lifecycle = enabled ? ref.watch(shellHydrationProvider) : null;
    final phase = lifecycle?.value;
    final panels = <HydrationPanel, AsyncValue<void>>{
      if (phase != null)
        for (final panel in HydrationPanel.values)
          if (panel != HydrationPanel.gateway || phase == HydrationPhase.ready)
            panel: ref.watch(panelHydrationProvider(panel)),
    };
    final strings = LicoStrings.of(context);
    final storageFailed =
        lifecycle != null && !lifecycle.isLoading && lifecycle.hasError;
    final missingRoot = switch (lifecycle?.error) {
      HydrationFailure(step: 'client_storage_root') => true,
      _ => false,
    };
    final conversations = panels[HydrationPanel.conversations];
    final pending =
        enabled && (conversations == null || conversations.isLoading);
    void retryConversations() {
      final provider = panelHydrationProvider(HydrationPanel.conversations);
      final current = ref.read(provider);
      if (!current.isLoading && current.hasError) ref.invalidate(provider);
    }

    return ProjectionBuilder<AgentsProjection, bool>(
      source: agents.projection,
      select: (value) =>
          !value.scanning && value.notice?.reasonCode == 'target_scan_failed',
      builder: (context, scanFailed) {
        final panel = switch (section) {
          ClientSection.agents => HydrationPanel.conversations,
          ClientSection.agentHub => HydrationPanel.catalog,
          ClientSection.models => HydrationPanel.gateway,
          _ => null,
        };
        final state = panels[panel];
        final failed = state != null && !state.isLoading && state.hasError;
        String? message;
        VoidCallback? retry;
        if (storageFailed) {
          message = missingRoot
              ? strings.localized(
                  'dataRootUnavailable',
                  strings.isChinese ? '无法访问数据目录。' : 'Data folder unavailable.',
                )
              : strings.localized(
                  'localDataUnavailable',
                  strings.isChinese
                      ? '无法加载本地数据。'
                      : 'Local data could not be loaded.',
                );
          retry = () => ref.invalidate(shellHydrationProvider);
        } else if (failed && panel != null) {
          message =
              '${switch (panel) {
                HydrationPanel.conversations => strings.conversations,
                HydrationPanel.catalog => strings.agentHub,
                HydrationPanel.gateway => strings.modelGateway,
              }}: ${strings.unavailable}';
          retry = panel == HydrationPanel.conversations
              ? retryConversations
              : () => ref.invalidate(panelHydrationProvider(panel));
        } else if (section == ClientSection.agents && scanFailed && !pending) {
          message = agentUsageWarningLabel('target_scan_failed', strings);
          retry = () => agents.intents.send(
            const ScanAgents(showProgress: true, forceRescanKnown: true),
          );
        }
        final operationFailed = dataHomeFailure != null;
        return PanelRecovery(
          section: section,
          retryConversations:
              !storageFailed && !pending && conversations?.hasError == true
              ? retryConversations
              : null,
          scanFailed: scanFailed,
          bootstrapping: enabled && phase != HydrationPhase.ready,
          conversationPlaceholder: storageFailed
              ? strings.unavailable
              : pending
              ? strings.loading
              : conversations?.hasError == true
              ? strings.unavailable
              : null,
          footer: message == null && !operationFailed
              ? null
              : (
                  message: [
                    ?message,
                    if (dataHomeFailure case final failure?)
                      strings.dataHomeOperationFailed(
                        dataHomeOperation,
                        failure,
                      ),
                  ].join('\n'),
                  actions: <Widget>[
                    if (message != null) ...[
                      OutlinedButton(
                        key: storageFailed || failed
                            ? const Key('hydration-retry')
                            : const Key('target-scan-retry'),
                        onPressed: retry,
                        child: Text(strings.retry),
                      ),
                      if (storageFailed && missingRoot)
                        TextButton(
                          onPressed: () => chooseRoot(context),
                          child: Text(strings.chooseExistingDataHome),
                        ),
                      if (section != ClientSection.settings)
                        TextButton(
                          onPressed: () => binding.intents.send(
                            const SelectShellDestination(
                              ClientSection.settings,
                            ),
                          ),
                          child: Text(strings.openSettings),
                        ),
                    ],
                    if (operationFailed)
                      TextButton(
                        onPressed: dismissFailure,
                        child: Text(strings.dismiss),
                      ),
                  ],
                ),
          child: child,
        );
      },
    );
  }
}
