import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/persistent_turn_diagnostic.dart';
import 'package:licoup/src/contracts/prism_live_run.dart';
import 'package:licoup/src/contracts/prism_tree.dart';
import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/frontend/features/agents/ui/acativa_renderer_models.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_agent_bubble.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_bubble_edge_glow.dart';
import 'package:licoup/src/frontend/features/continuous_assistant/continuous_assistant_host_scope.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/agent_brand_icon.dart';
import 'package:licoup/src/frontend/shared/ui/lico_loading_indicator.dart';
import 'package:licoup/src/frontend/shared/ui/lico_motion.dart';
import 'package:licoup/src/frontend/shared/ui/lico_pane_card.dart';
import 'package:licoup/src/frontend/shared/ui/lico_status_dot.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/presentation/conversation/prism_room_runs_providers.dart';
import 'package:licoup/src/presentation/conversation/prism_tree_providers.dart';

import 'prism_approvals.dart';
import 'room_blackboard.dart';

class DynamicRoomWorkcard extends StatefulWidget {
  const DynamicRoomWorkcard({
    super.key,
    required this.message,
    this.conversationId = '',
    this.target,
    this.initiallyExpanded = true,
  });

  final AgentConversationMessage message;

  /// Canonical room id used to resolve the native activity tree lazily.
  final String conversationId;

  /// Real scanned target carrying the persisted modelCatalog for Pretty Print.
  final TargetCandidate? target;

  /// Workcards start expanded by default so conclusions are immediately readable.
  final bool initiallyExpanded;

  @override
  State<DynamicRoomWorkcard> createState() => _DynamicRoomWorkcardState();
}

class _DynamicRoomWorkcardState extends State<DynamicRoomWorkcard> {
  /// Trailing action-menu gutter reserved beside agent message bubbles in
  /// [MessagingParticipantFlow] (`6px` gap + `28px` [ConversationExecutionMenu]).
  static const double _agentBubbleTrailingGutter = 34;

  static const _bandPadding = EdgeInsets.fromLTRB(16, 0, 16, 14);

  late bool _expanded = widget.initiallyExpanded;
  bool _hovered = false;

  @override
  void didUpdateWidget(covariant DynamicRoomWorkcard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldWork = oldWidget.message.workcard;
    final nextWork = widget.message.workcard;
    final oldRun = oldWidget.message.prismRunId?.trim() ?? '';
    final nextRun = widget.message.prismRunId?.trim() ?? '';
    // The settled specialist-turn event is the native terminal notification;
    // refresh only that run's lazy tree instead of polling for it.
    if (oldRun.isNotEmpty &&
        oldRun == nextRun &&
        oldWork?.status == RoomWorkStatus.running &&
        nextWork?.status != RoomWorkStatus.running) {
      final conversationId = _resolvedConversationId();
      if (conversationId.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final container = _maybeContainer(context);
          if (container == null) return;
          container.invalidate(
            prismTreeProvider((conversationId: conversationId, runId: nextRun)),
          );
        });
      }
    }
  }

  ProviderContainer? _maybeContainer(BuildContext context) {
    try {
      return ProviderScope.containerOf(context, listen: false);
    } on Object {
      return null;
    }
  }

  String _resolvedConversationId() {
    final explicit = widget.conversationId.trim();
    if (explicit.isNotEmpty) return explicit;
    final scope =
        context
                .getElementForInheritedWidgetOfExactType<
                  ContinuousAssistantHostScope
                >()
                ?.widget
            as ContinuousAssistantHostScope?;
    return scope?.conversationId.trim() ?? '';
  }

  String _resolvedConversationIdInBuild(BuildContext context) {
    final explicit = widget.conversationId.trim();
    if (explicit.isNotEmpty) return explicit;
    return ContinuousAssistantHostScope.maybeOf(
          context,
        )?.conversationId.trim() ??
        '';
  }

  void _toggleExpanded() {
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final runId = message.prismRunId?.trim() ?? '';
    final hasActivity = runId.isNotEmpty;
    final hasDetails = message.text.isNotEmpty || hasActivity;
    final conversationId = _resolvedConversationIdInBuild(context);
    final canUseProvider =
        hasActivity &&
        conversationId.isNotEmpty &&
        _maybeContainer(context) != null;

    // Keep expanded Markdown and the lazy tree stable across progress updates.
    final details = _reveal(
      context,
      _expanded && hasDetails
          ? _buildDetails(
              context,
              conversationId: conversationId,
              runId: runId,
              canUseProvider: canUseProvider,
            )
          : const SizedBox.shrink(),
    );
    Widget buildCard(PrismLiveRun? liveRun) => _buildCard(
      context,
      conversationId: conversationId,
      runId: runId,
      liveRun: liveRun,
      hasDetails: hasDetails,
      details: details,
    );
    if (!canUseProvider) return buildCard(null);
    return Consumer(
      builder: (context, ref, _) {
        final liveRun = ref.watch(
          prismLiveRunProvider((conversationId: conversationId, runId: runId)),
        );
        return buildCard(liveRun);
      },
    );
  }

  Widget _buildCard(
    BuildContext context, {
    required String conversationId,
    required String runId,
    required PrismLiveRun? liveRun,
    required bool hasDetails,
    required Widget details,
  }) {
    final colors = context.licoColors;
    final strings = LicoStrings.of(context);
    final message = widget.message;
    final work = message.workcard!;
    final radius = BorderRadius.circular(16);
    final activeRun =
        work.status == RoomWorkStatus.running &&
            liveRun != null &&
            liveRun.isActive
        ? liveRun
        : null;
    final (statusTitle, tone, icon) = switch (work.status) {
      RoomWorkStatus.running when liveRun?.cancelRequested == true => (
        strings.dynamicRoomCancelling,
        colors.warning,
        null,
      ),
      _ when liveRun?.state == 'cancelled' => (
        strings.dynamicRoomCancelled,
        colors.textMuted,
        Icons.cancel_outlined,
      ),
      RoomWorkStatus.running when liveRun?.isWaitingApproval == true => (
        strings.dynamicRoomWaitingApproval,
        colors.warning,
        null,
      ),
      RoomWorkStatus.running when liveRun?.isVerifying == true => (
        strings.dynamicRoomVerifying,
        colors.selectionInk,
        null,
      ),
      RoomWorkStatus.running when liveRun?.isQueued == true => (
        strings.dynamicRoomQueued,
        colors.textSecondary,
        null,
      ),
      RoomWorkStatus.running when liveRun?.stalled == true => (
        strings.dynamicRoomStalled,
        colors.warning,
        null,
      ),
      RoomWorkStatus.running => (message.cardTitle, colors.selectionInk, null),
      RoomWorkStatus.completed => (
        message.cardTitle,
        colors.success,
        Icons.check_circle_rounded,
      ),
      RoomWorkStatus.failed => (
        message.cardTitle,
        colors.error,
        Icons.error_outline_rounded,
      ),
      RoomWorkStatus.escalated => (
        message.cardTitle,
        colors.warning,
        Icons.north_east_rounded,
      ),
    };
    final rawModel = work.model.isNotEmpty
        ? work.model
        : (message.runtimeModel.isNotEmpty
              ? message.runtimeModel
              : (liveRun?.model ?? ''));
    final rawEffort = message.workcardReasoningEffort.isNotEmpty
        ? message.workcardReasoningEffort
        : (message.runtimeReasoningEffort.isNotEmpty
              ? message.runtimeReasoningEffort
              : (liveRun?.reasoningEffort ?? ''));
    final prettyRuntime = prettyPrintPersistedModelAndEffort(
      target: widget.target,
      rawModel: rawModel,
      rawEffort: rawEffort,
      formatEffort: strings.reasoningEffortOptionLabel,
    );
    final showModel =
        prettyRuntime.modelLabel.isNotEmpty &&
        !message.participantLabel.toLowerCase().contains(
          prettyRuntime.modelLabel.toLowerCase(),
        );
    final effort = prettyRuntime.effortLabel;
    // A waiting request says what it is about on its own line.
    final summary = activeRun == null || activeRun.pendingApprovals.isNotEmpty
        ? ''
        : _liveProgressSummary(activeRun, strings);
    final showSubtitle =
        summary.isNotEmpty ||
        (message.cardSubtitle.isNotEmpty &&
            !(_expanded &&
                message.text.trim().isNotEmpty &&
                message.cardSubtitle.trim() == message.text.trim()));
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          message.participantLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.text,
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (showModel) _workcardChip(prettyRuntime.modelLabel, colors),
            if (effort.isNotEmpty) _workcardChip(effort, colors),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon == null)
                  LicoStatusDot(color: tone, size: 7, pulsing: true)
                else
                  Icon(icon, color: tone, size: 13),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    statusTitle,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: tone,
                    ),
                  ),
                ),
              ],
            ),
            if (liveRun != null && liveRun.createdAtUnixMs > 0)
              if (activeRun != null)
                RepaintBoundary(
                  child: _WorkcardElapsedBadge(
                    createdAtUnixMs: liveRun.createdAtUnixMs,
                  ),
                )
              else if (!liveRun.isActive &&
                  liveRun.updatedAtUnixMs - liveRun.createdAtUnixMs >= 1000)
                _workcardDuration(
                  (liveRun.updatedAtUnixMs - liveRun.createdAtUnixMs) ~/ 1000,
                  colors,
                ),
          ],
        ),
        if (showSubtitle)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              summary.isNotEmpty ? summary : message.cardSubtitle,
              key: summary.isNotEmpty
                  ? Key('dynamic-room-workcard-live-summary-$runId')
                  : null,
              maxLines: summary.isNotEmpty ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ),
      ],
    );
    final header = InkWell(
      key: Key('dynamic-room-workcard-toggle-${message.id}'),
      borderRadius: radius,
      onTap: hasDetails ? _toggleExpanded : null,
      excludeFromSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                key: Key('dynamic-room-workcard-semantics-${message.id}'),
                container: true,
                excludeSemantics: true,
                button: hasDetails,
                expanded: hasDetails ? _expanded : null,
                label: '${message.participantLabel}, $statusTitle',
                onTap: hasDetails ? _toggleExpanded : null,
                child: Row(
                  children: [
                    AgentBrandIcon(
                      target:
                          widget.target ??
                          TargetCandidate.synthesizedHistory(
                            message.participantAgentId,
                          ),
                      size: 32,
                      iconSize: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: info),
                  ],
                ),
              ),
            ),
            if (activeRun != null) ...[
              const SizedBox(width: 8),
              _cancelButton(context, activeRun, conversationId, runId),
              const SizedBox(width: 6),
            ],
            if (hasDetails)
              AnimatedRotation(
                turns: _expanded ? .5 : 0,
                duration: context.motion(LicoMotion.short),
                curve: LicoMotion.standard,
                child: Icon(
                  Icons.expand_more,
                  size: 18,
                  color: colors.textMuted,
                ),
              ),
          ],
        ),
      ),
    );
    final participantTarget =
        widget.target ??
        TargetCandidate.synthesizedHistory(message.participantAgentId);
    final bubbleGlowKey = messagingAgentBubbleGlowKey(participantTarget);
    final card = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: MessagingAgentBubble(
        key: Key('dynamic-room-workcard-surface-${message.id}'),
        borderRadius: radius,
        hovered: _hovered,
        agentKey: bubbleGlowKey,
        child: ClipRRect(
          borderRadius: radius,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                if (activeRun != null &&
                    !activeRun.cancelRequested &&
                    activeRun.pendingApprovals.isNotEmpty)
                  Padding(
                    padding: _bandPadding,
                    child: PrismRunApprovals(
                      conversationId: conversationId,
                      run: activeRun,
                    ),
                  ),
                if (liveRun != null &&
                    liveRun.approvalDecisions.any((item) => item.delegated))
                  Padding(
                    padding: _bandPadding,
                    child: PrismDecisionTrail(
                      run: liveRun,
                      onStop: activeRun == null || !liveRun.canCancel
                          ? null
                          : () => _cancel(conversationId, runId),
                    ),
                  ),
                details,
              ],
            ),
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final trailingInset =
            constraints.hasBoundedWidth && constraints.maxWidth > 420
            ? _agentBubbleTrailingGutter
            : 0.0;
        return Padding(
          padding: EdgeInsets.only(right: trailingInset),
          child: SizedBox(width: double.infinity, child: card),
        );
      },
    );
  }

  void _cancel(String conversationId, String runId) {
    final container = _maybeContainer(context);
    if (container == null) return;
    unawaited(
      container
          .read(prismRoomRunsProvider(conversationId).notifier)
          .cancelRun(runId),
    );
  }

  Widget _cancelButton(
    BuildContext context,
    PrismLiveRun liveRun,
    String conversationId,
    String runId,
  ) {
    final strings = LicoStrings.of(context);
    final colors = context.licoColors;
    return TextButton(
      key: Key('dynamic-room-workcard-cancel-$runId'),
      style: TextButton.styleFrom(
        foregroundColor: colors.textSecondary,
        backgroundColor: colors.isDark
            ? LicoPaneGlass.contentInnerCardRim
            : colors.text.withValues(alpha: .06),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        minimumSize: const Size(56, 30),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: liveRun.canCancel
          ? () => _cancel(conversationId, runId)
          : null,
      child: liveRun.cancelRequested
          ? LicoLoadingIndicator(
              size: 14,
              color: colors.textMuted,
              semanticsLabel: strings.dynamicRoomCancelling,
            )
          : Text(strings.dynamicRoomCancelRun),
    );
  }

  Widget _buildDetails(
    BuildContext context, {
    required String conversationId,
    required String runId,
    required bool canUseProvider,
  }) {
    final colors = context.licoColors;
    final hasActivity = runId.isNotEmpty;
    final hasMarkdown = widget.message.text.isNotEmpty;
    final dividerColor = colors.isDark
        ? LicoPaneGlass.contentInnerCardRim
        : colors.line.withAlpha(100);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(height: 1, color: dividerColor),
        if (hasMarkdown)
          Padding(
            key: Key(
              'dynamic-room-workcard-markdown-body-${widget.message.id}',
            ),
            padding: const EdgeInsets.all(16),
            child: RoomMarkdown(
              data: widget.message.text,
              identity: 'workcard:${widget.message.id}',
            ),
          ),
        if (hasMarkdown && hasActivity) Divider(height: 1, color: dividerColor),
        if (hasActivity)
          _PrismActivitySection(
            key: ValueKey('prism-activity:$conversationId:$runId'),
            conversationId: conversationId,
            runId: runId,
            canUseProvider: canUseProvider,
          ),
      ],
    );
  }

  Widget _reveal(BuildContext context, Widget child) {
    final duration = context.motion(LicoMotion.medium);
    if (duration == Duration.zero) return child;
    return AnimatedSize(
      alignment: Alignment.topCenter,
      duration: duration,
      curve: LicoMotion.decelerate,
      child: child,
    );
  }
}

Widget _workcardChip(String label, LicoThemeColors colors) => DecoratedBox(
  decoration: BoxDecoration(
    color: colors.isDark
        ? LicoPaneGlass.contentInnerCardRim
        : colors.text.withValues(alpha: .06),
    borderRadius: BorderRadius.circular(6),
  ),
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: colors.textSecondary, fontSize: 11),
    ),
  ),
);

final _progressToolName = RegExp(
  r'\btool(?:[ _]?name|[ _]call)?(?:\s*[:=]\s*|\s+)"?([a-z][\w-]*)',
  caseSensitive: false,
);
final _bareToolName = RegExp(r'^[a-zA-Z][\w-]*$');
final _wireApproval = RegExp(
  r'^[\w.-]+$|\b\w+(?:\.\w+){2,}\b|\bapproval_pending\b|\(\+\d+ bytes?\)|[{}\r\n]',
  caseSensitive: false,
);

String _liveProgressSummary(PrismLiveRun run, LicoStrings strings) {
  if (run.cancelRequested) return '';
  final kind = run.lastProgressKind.trim().toLowerCase();
  final summary = run.lastProgressSummary.trim();
  final progress = '$kind $summary'.toLowerCase();
  if (progress.contains('approval_pending')) {
    return summary.isEmpty || _wireApproval.hasMatch(summary)
        ? strings.dynamicRoomWaitingApproval
        : redactConversationPaths(summary);
  }

  // Extract only the tool identifier. Arguments and raw events stay off the card.
  final toolName = _progressToolName.firstMatch(summary)?.group(1);
  if (toolName != null || kind.contains('tool')) {
    final name = toolName ?? (_bareToolName.hasMatch(summary) ? summary : '');
    return name.isEmpty ? strings.toolCall : '${strings.toolCall}: $name';
  }
  if (progress.contains('conversation.state.delta') ||
      progress.contains('dispatch.turn.bound')) {
    return strings.dynamicRoomLivePreparing;
  }
  if (progress.contains('processing') ||
      progress.contains('thinking') ||
      progress.contains('reasoning')) {
    return strings.dynamicRoomLiveThinking;
  }
  if (progress.contains('chunk') ||
      progress.contains('delta') ||
      progress.contains('message')) {
    return strings.dynamicRoomLiveResponding;
  }
  if (progress.contains('queued') || progress.contains('running')) {
    return strings.dynamicRoomLivePreparing;
  }
  return '';
}

Widget _workcardDuration(int seconds, LicoThemeColors colors) {
  final label = seconds < 60
      ? '${seconds}s'
      : '${seconds ~/ 60}m ${(seconds % 60).toString().padLeft(2, '0')}s';
  return Text(
    label,
    maxLines: 1,
    style: TextStyle(
      color: colors.textMuted,
      fontSize: 11,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

class _WorkcardElapsedBadge extends StatefulWidget {
  const _WorkcardElapsedBadge({required this.createdAtUnixMs});

  final int createdAtUnixMs;

  @override
  State<_WorkcardElapsedBadge> createState() => _WorkcardElapsedBadgeState();
}

class _WorkcardElapsedBadgeState extends State<_WorkcardElapsedBadge> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsedMs =
        DateTime.now().millisecondsSinceEpoch - widget.createdAtUnixMs;
    return _workcardDuration(
      math.max(0, elapsedMs ~/ 1000),
      context.licoColors,
    );
  }
}

class _PrismActivityUnavailable extends StatelessWidget {
  const _PrismActivityUnavailable();

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final strings = LicoStrings.of(context);
    return Padding(
      key: const Key('prism-tree-unavailable'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            strings.dynamicRoomNativeActivity,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            strings.dynamicRoomActivityUnavailable,
            style: TextStyle(
              color: colors.text,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            strings.dynamicRoomActivityUnavailableDetail,
            style: TextStyle(
              color: colors.textMuted,
              fontSize: 11,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _PrismActivitySection extends StatefulWidget {
  const _PrismActivitySection({
    super.key,
    required this.conversationId,
    required this.runId,
    this.canUseProvider = true,
  });

  final String conversationId;
  final String runId;
  final bool canUseProvider;

  @override
  State<_PrismActivitySection> createState() => _PrismActivitySectionState();
}

class _PrismActivitySectionState extends State<_PrismActivitySection> {
  bool _activityExpanded = false;

  void _toggleActivity() {
    setState(() => _activityExpanded = !_activityExpanded);
  }

  Widget _buildHeader(BuildContext context, {VoidCallback? onRefresh}) {
    final colors = context.licoColors;
    final strings = LicoStrings.of(context);
    return InkWell(
      key: const Key('prism-activity-disclosure'),
      onTap: _toggleActivity,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        child: Row(
          children: [
            Icon(
              Icons.account_tree_outlined,
              size: 15,
              color: colors.textMuted,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                strings.dynamicRoomNativeActivity,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (_activityExpanded && onRefresh != null)
              IconButton(
                key: const Key('prism-tree-refresh'),
                tooltip: strings.refresh,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                icon: Icon(
                  Icons.refresh_rounded,
                  size: 15,
                  color: colors.textMuted,
                ),
                onPressed: onRefresh,
              ),
            const SizedBox(width: 2),
            Icon(
              _activityExpanded
                  ? Icons.expand_less_rounded
                  : Icons.chevron_right_rounded,
              size: 17,
              color: colors.textMuted,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_activityExpanded) {
      return _buildHeader(context);
    }
    if (!widget.canUseProvider) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [_buildHeader(context), const _PrismActivityUnavailable()],
      );
    }
    return _PrismActivityProviderBody(
      conversationId: widget.conversationId,
      runId: widget.runId,
      headerBuilder: (onRefresh) => _buildHeader(context, onRefresh: onRefresh),
    );
  }
}

class _PrismActivityProviderBody extends ConsumerStatefulWidget {
  const _PrismActivityProviderBody({
    required this.conversationId,
    required this.runId,
    required this.headerBuilder,
  });

  final String conversationId;
  final String runId;
  final Widget Function(VoidCallback onRefresh) headerBuilder;

  @override
  ConsumerState<_PrismActivityProviderBody> createState() =>
      _PrismActivityProviderBodyState();
}

class _PrismActivityProviderBodyState
    extends ConsumerState<_PrismActivityProviderBody> {
  final Set<String> _collapsedNodeIds = <String>{};
  final Set<String> _expandedDetailIds = <String>{};

  PrismTreeKey get _treeKey =>
      (conversationId: widget.conversationId, runId: widget.runId);

  void _toggleNode(String nodeId) {
    setState(() {
      if (!_collapsedNodeIds.add(nodeId)) {
        _collapsedNodeIds.remove(nodeId);
      }
    });
  }

  void _toggleDetail(String nodeId) {
    setState(() {
      if (!_expandedDetailIds.add(nodeId)) {
        _expandedDetailIds.remove(nodeId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final strings = LicoStrings.of(context);
    final provider = prismTreeProvider(_treeKey);
    final header = widget.headerBuilder(() => ref.invalidate(provider));
    final async = ref.watch(provider);
    final data = async.value;
    final hasError = async.hasError;
    final error = hasError ? async.error : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        header,
        if (async.isLoading && data != null)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: LinearProgressIndicator(minHeight: 2),
          ),
        if (async.isLoading && !async.hasValue)
          _loadingState(strings, colors)
        else if (hasError)
          _errorState(strings, colors, error)
        else if (data == null)
          _loadingState(strings, colors)
        else
          _dataState(strings, colors, data),
      ],
    );
  }

  Widget _loadingState(LicoStrings strings, LicoThemeColors colors) {
    return Padding(
      key: const Key('prism-tree-loading'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: Row(
        children: [
          LicoLoadingIndicator(
            size: 16,
            strokeWidth: 2,
            color: colors.textMuted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              strings.dynamicRoomActivityLoading,
              style: TextStyle(color: colors.textMuted, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorState(
    LicoStrings strings,
    LicoThemeColors colors,
    Object? error,
  ) {
    final code = prismFailureCode(error ?? const FormatException());
    if (code == 'prism_context_unavailable') {
      return Padding(
        key: const Key('prism-tree-unavailable'),
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              strings.dynamicRoomActivityUnavailable,
              style: TextStyle(
                color: colors.text,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              strings.dynamicRoomActivityUnavailableDetail,
              style: TextStyle(
                color: colors.textMuted,
                fontSize: 11,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 6),
            TextButton(
              key: const Key('prism-tree-retry'),
              onPressed: () => ref.invalidate(prismTreeProvider(_treeKey)),
              child: Text(strings.retry),
            ),
          ],
        ),
      );
    }
    return Padding(
      key: const Key('prism-tree-error'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            strings.dynamicRoomActivityFailed,
            style: TextStyle(color: colors.error, fontSize: 12),
          ),
          const SizedBox(height: 6),
          TextButton(
            key: const Key('prism-tree-retry'),
            onPressed: () => ref.invalidate(prismTreeProvider(_treeKey)),
            child: Text(strings.retry),
          ),
        ],
      ),
    );
  }

  Widget _dataState(
    LicoStrings strings,
    LicoThemeColors colors,
    PrismTreeViewState data,
  ) {
    final coverage = data.coverage.trim().toLowerCase();
    if (coverage == 'unavailable') {
      return Padding(
        key: const Key('prism-tree-unavailable'),
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              strings.dynamicRoomActivityUnavailable,
              style: TextStyle(
                color: colors.text,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              strings.dynamicRoomActivityUnavailableDetail,
              style: TextStyle(
                color: colors.textMuted,
                fontSize: 11,
                height: 1.35,
              ),
            ),
          ],
        ),
      );
    }
    if (data.nodes.isEmpty) {
      return Padding(
        key: const Key('prism-tree-empty'),
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
        child: Text(
          strings.dynamicRoomActivityEmpty,
          style: TextStyle(color: colors.textMuted, fontSize: 12),
        ),
      );
    }
    final rows = _flattenVisibleRows(data.nodes, _collapsedNodeIds);
    final plaintextRecords = prismPlaintextRecordsFor(data.nodes);
    final maxHeight = (MediaQuery.sizeOf(context).height * .38).clamp(
      160.0,
      340.0,
    );
    final hasValidRollup = _hasAnyUsageMetric(data.rollup);
    final needsInnerTreeScroll = rows.length > 8 || plaintextRecords.length > 6;
    final treeList = ListView(
      key: Key('prism-tree-list-${widget.runId}'),
      shrinkWrap: true,
      primary: false,
      physics: needsInnerTreeScroll
          ? const ClampingScrollPhysics()
          : const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 4),
      children: [
        for (final row in rows)
          _PrismNodeRow(
            row: row,
            detail: prismNodeDetailFor(data.nodes, row.node.id),
            expanded: !_collapsedNodeIds.contains(row.node.id),
            detailExpanded: _expandedDetailIds.contains(row.node.id),
            onToggle: () => _toggleNode(row.node.id),
            onToggleDetail: () => _toggleDetail(row.node.id),
            colors: colors,
            strings: strings,
          ),
        if (plaintextRecords.isNotEmpty)
          _PrismPlaintextTranscriptSection(
            records: plaintextRecords,
            colors: colors,
            strings: strings,
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasValidRollup)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _coverageBadge(strings, colors, data.coverage),
                _PrismStructuredUsageBar(
                  key: const Key('prism-tree-usage'),
                  usage: data.rollup!,
                  strings: strings,
                  colors: colors,
                ),
              ],
            ),
          ),
        if (needsInnerTreeScroll)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: _WorkcardScrollBoundaryHandoff(child: treeList),
          )
        else
          treeList,
        if (data.loadingMore)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: Row(
              key: const Key('prism-tree-load-more-loading'),
              children: [
                LicoLoadingIndicator(
                  size: 14,
                  strokeWidth: 2,
                  color: colors.textMuted,
                ),
                const SizedBox(width: 8),
                Text(
                  strings.dynamicRoomActivityLoading,
                  style: TextStyle(color: colors.textMuted, fontSize: 11),
                ),
              ],
            ),
          )
        else if (data.loadMoreFailure.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              key: const Key('prism-tree-load-more-error'),
              children: [
                Expanded(
                  child: Text(
                    strings.dynamicRoomActivityLoadMoreFailed,
                    style: TextStyle(color: colors.error, fontSize: 11),
                  ),
                ),
                TextButton(
                  key: const Key('prism-tree-load-more-retry'),
                  onPressed: () {
                    unawaited(
                      ref.read(prismTreeProvider(_treeKey).notifier).loadMore(),
                    );
                  },
                  child: Text(strings.retry),
                ),
              ],
            ),
          )
        else if (data.hasMore)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('prism-tree-load-more'),
                onPressed: () {
                  unawaited(
                    ref.read(prismTreeProvider(_treeKey).notifier).loadMore(),
                  );
                },
                child: Text(strings.dynamicRoomActivityLoadMore),
              ),
            ),
          ),
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _coverageBadge(
    LicoStrings strings,
    LicoThemeColors colors,
    String coverage,
  ) {
    final tone = _coverageTone(coverage, colors);
    return Tooltip(
      message: strings.dynamicRoomCoverageLabel(coverage),
      child: DecoratedBox(
        key: const Key('prism-tree-coverage'),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: .14),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(Icons.equalizer_rounded, size: 13, color: tone),
        ),
      ),
    );
  }
}

bool _hasAnyUsageMetric(PrismUsage? usage) =>
    usage != null &&
    (usage.input != null ||
        usage.output != null ||
        usage.cacheRead != null ||
        (usage.cacheWrite != null && usage.cacheWrite! > 0));

String _formatTokenNumber(int value) {
  final raw = value.toString();
  final buffer = StringBuffer();
  for (var index = 0; index < raw.length; index++) {
    final fromEnd = raw.length - index;
    buffer.write(raw[index]);
    if (fromEnd > 1 && fromEnd % 3 == 1) {
      buffer.write(',');
    }
  }
  return buffer.toString();
}

class _PrismStructuredUsageBar extends StatelessWidget {
  const _PrismStructuredUsageBar({
    super.key,
    required this.usage,
    required this.strings,
    required this.colors,
  });

  final PrismUsage usage;
  final LicoStrings strings;
  final LicoThemeColors colors;

  @override
  Widget build(BuildContext context) {
    final zh = strings.isChinese;
    final items = <({IconData icon, String label, int count})>[
      if (usage.input != null)
        (
          icon: Icons.south_west_rounded,
          label: zh ? '输入' : 'In',
          count: usage.input!,
        ),
      if (usage.output != null)
        (
          icon: Icons.north_east_rounded,
          label: zh ? '输出' : 'Out',
          count: usage.output!,
        ),
      if (usage.cacheRead != null)
        (
          icon: Icons.bolt_rounded,
          label: zh ? '缓存' : 'Cache',
          count: usage.cacheRead!,
        ),
      if (usage.cacheWrite != null && usage.cacheWrite! > 0)
        (
          icon: Icons.save_alt_rounded,
          label: zh ? '写入' : 'Write',
          count: usage.cacheWrite!,
        ),
    ];
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final item in items)
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.isDark
                  ? const Color(0x14FFFFFF)
                  : colors.text.withValues(alpha: .05),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: colors.isDark
                    ? const Color(0x1AFFFFFF)
                    : colors.line.withValues(alpha: .5),
                width: 0.75,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(item.icon, size: 11, color: colors.textMuted),
                  const SizedBox(width: 3),
                  Text(
                    item.label,
                    style: TextStyle(
                      color: colors.textMuted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _formatTokenNumber(item.count),
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

Color _coverageTone(String coverage, LicoThemeColors colors) =>
    switch (coverage.trim().toLowerCase()) {
      'observed' => colors.success,
      'partial' || 'unverified' => colors.warning,
      'unsupported' || 'unavailable' => colors.error,
      _ => colors.textMuted,
    };

Color _nodeStateTone(String state, LicoThemeColors colors) =>
    switch (state.trim().toLowerCase()) {
      'running' => colors.selectionInk,
      'completed' => colors.success,
      'failed' => colors.error,
      'cancelled' || 'interrupted' => colors.warning,
      _ => colors.textMuted,
    };

String? _formatPrismUsage(PrismUsage? usage, LicoStrings strings) {
  if (usage == null) return null;
  final parts = <String>[
    if (usage.input != null)
      strings.dynamicRoomUsageField('input', usage.input!),
    if (usage.output != null)
      strings.dynamicRoomUsageField('output', usage.output!),
    if (usage.cacheRead != null)
      strings.dynamicRoomUsageField('cacheRead', usage.cacheRead!),
    if (usage.cacheWrite != null)
      strings.dynamicRoomUsageField('cacheWrite', usage.cacheWrite!),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

typedef _PrismRow = ({PrismNode node, int depth, bool hasChildren});

/// Iteratively flattens the visible tree rows in depth-first pre-order.
List<_PrismRow> _flattenVisibleRows(
  List<PrismNode> nodes,
  Set<String> collapsedNodeIds,
) {
  final knownIds = <String>{for (final node in nodes) node.id};
  final children = <String, List<PrismNode>>{};
  final roots = <PrismNode>[];
  for (final node in nodes) {
    final parentId = node.parentId;
    if (parentId != null && knownIds.contains(parentId)) {
      children.putIfAbsent(parentId, () => <PrismNode>[]).add(node);
    } else {
      roots.add(node);
    }
  }
  final rows = <_PrismRow>[];
  final visited = <String>{};
  final stack = <(PrismNode, int)>[];
  for (var index = roots.length - 1; index >= 0; index -= 1) {
    stack.add((roots[index], 0));
  }
  while (stack.isNotEmpty) {
    final (node, depth) = stack.removeLast();
    if (!visited.add(node.id)) continue;
    final nodeChildren = children[node.id] ?? const <PrismNode>[];
    rows.add((node: node, depth: depth, hasChildren: nodeChildren.isNotEmpty));
    if (!collapsedNodeIds.contains(node.id)) {
      for (var index = nodeChildren.length - 1; index >= 0; index -= 1) {
        stack.add((nodeChildren[index], depth + 1));
      }
    }
  }
  return rows;
}

class _PrismNodeRow extends StatelessWidget {
  const _PrismNodeRow({
    required this.row,
    required this.detail,
    required this.expanded,
    required this.detailExpanded,
    required this.onToggle,
    required this.onToggleDetail,
    required this.colors,
    required this.strings,
  });

  final _PrismRow row;
  final PrismNodeDetail? detail;
  final bool expanded;
  final bool detailExpanded;
  final VoidCallback onToggle;
  final VoidCallback onToggleDetail;
  final LicoThemeColors colors;
  final LicoStrings strings;

  @override
  Widget build(BuildContext context) {
    final node = row.node;
    final label = node.label.trim().isEmpty
        ? strings.dynamicRoomNativeActivity
        : node.label.trim();
    final stateLabel = strings.dynamicRoomNodeStateLabel(node.state);
    final coverageLabel = strings.dynamicRoomCoverageLabel(node.coverage);
    final hasUsage = _hasAnyUsageMetric(node.usage);
    final usageSummary = hasUsage
        ? _formatPrismUsage(node.usage, strings)
        : null;
    final semanticLabel = [
      label,
      stateLabel,
      coverageLabel,
      ?usageSummary,
    ].join(', ');
    final tone = _nodeStateTone(node.state, colors);
    final coverageTone = _coverageTone(node.coverage, colors);
    final hasDetail =
        detail != null &&
        (detail!.input.trim().isNotEmpty ||
            (detail!.output?.trim().isNotEmpty ?? false));
    final interactive = row.hasChildren || hasDetail;
    void handleTap() {
      if (hasDetail) {
        onToggleDetail();
      } else if (row.hasChildren) {
        onToggle();
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          key: Key('prism-tree-node-${node.id}'),
          container: true,
          excludeSemantics: true,
          button: interactive,
          expanded: hasDetail
              ? detailExpanded
              : (row.hasChildren ? expanded : null),
          label: semanticLabel,
          onTap: interactive ? handleTap : null,
          child: InkWell(
            key: Key('prism-tree-node-toggle-${node.id}'),
            onTap: interactive ? handleTap : null,
            child: Padding(
              padding: EdgeInsets.only(
                left: 10 + row.depth * 16,
                right: 12,
                top: 5,
                bottom: 5,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 22,
                    child: row.hasChildren
                        ? GestureDetector(
                            onTap: onToggle,
                            child: Icon(
                              expanded
                                  ? Icons.expand_more_rounded
                                  : Icons.chevron_right_rounded,
                              size: 17,
                              color: colors.textMuted,
                            ),
                          )
                        : hasDetail
                        ? Icon(
                            detailExpanded
                                ? Icons.expand_more_rounded
                                : Icons.chevron_right_rounded,
                            size: 16,
                            color: colors.textMuted,
                          )
                        : const SizedBox.shrink(),
                  ),
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: tone,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          maxLines: detailExpanded ? 4 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.text,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 6,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              stateLabel,
                              style: TextStyle(
                                color: tone,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Tooltip(
                              message: coverageLabel,
                              child: Icon(
                                Icons.equalizer_rounded,
                                size: 11,
                                color: coverageTone,
                              ),
                            ),
                            if (hasUsage)
                              _PrismStructuredUsageBar(
                                usage: node.usage!,
                                strings: strings,
                                colors: colors,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (hasDetail && detailExpanded)
          Padding(
            key: Key('prism-node-detail-${node.id}'),
            padding: EdgeInsets.fromLTRB(32 + row.depth * 16, 2, 16, 8),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.isDark
                    ? const Color(0x33000000)
                    : colors.surfaceSunken,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: colors.isDark
                      ? const Color(0x1AFFFFFF)
                      : colors.line.withValues(alpha: .6),
                  width: 0.75,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (detail!.input.trim().isNotEmpty) ...[
                      Text(
                        strings.isChinese ? '执行命令 / 参数' : 'Input / Arguments',
                        style: TextStyle(
                          color: colors.textMuted,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        detail!.input.trim(),
                        style: TextStyle(
                          color: colors.text,
                          fontSize: 11,
                          height: 1.4,
                          fontFamily: 'Menlo',
                        ),
                      ),
                    ],
                    if (detail!.output?.trim().isNotEmpty ?? false) ...[
                      if (detail!.input.trim().isNotEmpty)
                        const SizedBox(height: 8),
                      Text(
                        strings.isChinese ? '明文输出' : 'Output',
                        style: TextStyle(
                          color: colors.textMuted,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        detail!.output!.trim(),
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 11,
                          height: 1.4,
                          fontFamily: 'Menlo',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _PrismPlaintextTranscriptSection extends StatefulWidget {
  const _PrismPlaintextTranscriptSection({
    required this.records,
    required this.colors,
    required this.strings,
  });

  final List<PrismPlaintextRecord> records;
  final LicoThemeColors colors;
  final LicoStrings strings;

  @override
  State<_PrismPlaintextTranscriptSection> createState() =>
      _PrismPlaintextTranscriptSectionState();
}

class _PrismPlaintextTranscriptSectionState
    extends State<_PrismPlaintextTranscriptSection> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final zh = widget.strings.isChinese;
    return Column(
      key: const Key('prism-plaintext-transcript'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          key: const Key('prism-plaintext-transcript-toggle'),
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
            child: Row(
              children: [
                Icon(Icons.notes_rounded, size: 14, color: colors.textMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    zh
                        ? '完整明文对话与工具记录 (${widget.records.length})'
                        : 'Full plaintext transcript (${widget.records.length})',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  _open
                      ? Icons.expand_less_rounded
                      : Icons.chevron_right_rounded,
                  size: 16,
                  color: colors.textMuted,
                ),
              ],
            ),
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final record in widget.records)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.isDark
                            ? const Color(0x28000000)
                            : colors.surfaceSunken,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: colors.isDark
                              ? const Color(0x16FFFFFF)
                              : colors.line.withValues(alpha: .5),
                          width: 0.75,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              switch (record.kind) {
                                'user' => zh ? '输入 Prompt' : 'User Prompt',
                                'assistant' => zh ? '智能体回复' : 'Assistant',
                                'tool-call' => zh ? '工具调用' : 'Tool Call',
                                'tool-result' => zh ? '执行结果' : 'Tool Output',
                                _ => record.kind,
                              },
                              style: TextStyle(
                                color: switch (record.kind) {
                                  'user' => colors.selectionInk,
                                  'assistant' => colors.success,
                                  _ => colors.textMuted,
                                },
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            SelectableText(
                              record.text.trim(),
                              style: TextStyle(
                                color: colors.text,
                                fontSize: 11,
                                height: 1.4,
                                fontFamily: record.kind.startsWith('tool-')
                                    ? 'Menlo'
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _WorkcardClampingScrollBehavior extends MaterialScrollBehavior {
  const _WorkcardClampingScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

/// Hands off unconsumed boundary scroll (macOS trackpad pan-zoom, drag, and
/// ballistic overscroll) from an expanded workcard inner scrollable directly
/// to the ancestor conversation scrollable instead of rubber-banding inside.
class _WorkcardScrollBoundaryHandoff extends StatelessWidget {
  const _WorkcardScrollBoundaryHandoff({required this.child});

  final Widget child;

  void _forwardOverscroll(
    BuildContext context,
    OverscrollNotification notification,
  ) {
    final outer = Scrollable.maybeOf(context);
    if (outer == null) return;
    final position = outer.position;
    if (!position.hasPixels || !position.hasContentDimensions) return;
    final reversed = axisDirectionIsReversed(outer.axisDirection);
    final overscroll = notification.overscroll;
    if (overscroll != 0) {
      final signedDelta = reversed ? -overscroll : overscroll;
      final target = (position.pixels + signedDelta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (target != position.pixels) {
        position.jumpTo(target);
      }
    }
    if (notification.dragDetails == null &&
        notification.velocity.abs() > 50 &&
        position is ScrollPositionWithSingleContext) {
      position.goBallistic(
        reversed ? -notification.velocity : notification.velocity,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScrollConfiguration(
      behavior: const _WorkcardClampingScrollBehavior(),
      child: NotificationListener<OverscrollNotification>(
        onNotification: (notification) {
          if (notification.depth == 0) {
            _forwardOverscroll(context, notification);
            return true;
          }
          return false;
        },
        child: child,
      ),
    );
  }
}
