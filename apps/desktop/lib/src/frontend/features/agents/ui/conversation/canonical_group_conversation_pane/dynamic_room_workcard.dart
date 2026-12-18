import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/prism_tree.dart';
import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/frontend/features/continuous_assistant/continuous_assistant_host_scope.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/agent_brand_icon.dart';
import 'package:licoup/src/frontend/shared/ui/continuous_stroke.dart';
import 'package:licoup/src/frontend/shared/ui/lico_loading_indicator.dart';
import 'package:licoup/src/frontend/shared/ui/lico_motion.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/presentation/conversation/prism_tree_providers.dart';

import 'room_blackboard.dart';

class DynamicRoomWorkcard extends StatefulWidget {
  const DynamicRoomWorkcard({
    super.key,
    required this.message,
    this.conversationId = '',
  });

  final AgentConversationMessage message;

  /// Canonical room id used to resolve the native activity tree lazily.
  final String conversationId;

  @override
  State<DynamicRoomWorkcard> createState() => _DynamicRoomWorkcardState();
}

class _DynamicRoomWorkcardState extends State<DynamicRoomWorkcard> {
  bool _expanded = false;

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
    final colors = context.licoColors;
    final strings = LicoStrings.of(context);
    final work = message.workcard!;
    final runId = message.prismRunId?.trim() ?? '';
    final hasActivity = runId.isNotEmpty;
    final hasDetails = message.text.isNotEmpty || hasActivity;
    final conversationId = _resolvedConversationIdInBuild(context);
    final radius = BorderRadius.circular(16);
    final (icon, tone) = switch (work.status) {
      RoomWorkStatus.running => (Icons.circle, colors.accent),
      RoomWorkStatus.completed => (Icons.check_circle_rounded, colors.success),
      RoomWorkStatus.failed => (Icons.error_outline_rounded, colors.error),
      RoomWorkStatus.escalated => (Icons.north_east_rounded, colors.warning),
    };
    final model = work.model;
    final showModel =
        model.isNotEmpty &&
        !message.participantLabel.toLowerCase().contains(model.toLowerCase());
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Material(
          color: colors.surfaceLow,
          borderRadius: radius,
          child: DecoratedBox(
            decoration: continuousHairlineDecoration(
              borderRadius: radius,
              stroke: colors.line,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  key: Key('dynamic-room-workcard-semantics-${message.id}'),
                  container: true,
                  excludeSemantics: true,
                  button: hasDetails,
                  expanded: hasDetails ? _expanded : null,
                  label:
                      '${message.participantLabel}, ${strings.dynamicRoomWorkcard}, ${message.cardTitle}',
                  onTap: hasDetails ? _toggleExpanded : null,
                  child: InkWell(
                    key: Key('dynamic-room-workcard-toggle-${message.id}'),
                    borderRadius: radius,
                    onTap: hasDetails ? _toggleExpanded : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        children: [
                          AgentBrandIcon(
                            target: TargetCandidate.synthesizedHistory(
                              message.participantAgentId,
                            ),
                            size: 32,
                            iconSize: 24,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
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
                                    Text(
                                      strings.dynamicRoomWorkcard,
                                      style: TextStyle(
                                        color: colors.textMuted,
                                        fontSize: 11,
                                      ),
                                    ),
                                    if (showModel)
                                      DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: colors.text.withValues(
                                            alpha: .06,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          child: Text(
                                            model,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: colors.textSecondary,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ),
                                      ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (work.status ==
                                            RoomWorkStatus.running)
                                          _WorkPulse(color: tone)
                                        else
                                          Icon(icon, color: tone, size: 13),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            message.cardTitle,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: tone,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                if (message.cardSubtitle.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Text(
                                      message.cardSubtitle,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: colors.textSecondary,
                                        fontSize: 12,
                                        height: 1.4,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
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
                  ),
                ),
                _reveal(
                  context,
                  _expanded && hasDetails
                      ? _buildDetails(
                          context,
                          colors: colors,
                          strings: strings,
                          conversationId: conversationId,
                          runId: runId,
                          hasActivity: hasActivity,
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDetails(
    BuildContext context, {
    required LicoThemeColors colors,
    required LicoStrings strings,
    required String conversationId,
    required String runId,
    required bool hasActivity,
  }) {
    final hasMarkdown = widget.message.text.isNotEmpty;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final markdownMax = hasActivity
        ? (screenHeight * .2).clamp(96.0, 150.0)
        : (screenHeight * .38).clamp(140.0, 320.0);
    final canUseProvider =
        hasActivity &&
        conversationId.isNotEmpty &&
        _maybeContainer(context) != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(height: 1, color: colors.line),
        if (hasMarkdown)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: markdownMax),
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.all(16),
              child: RoomMarkdown(
                data: widget.message.text,
                identity: 'workcard:${widget.message.id}',
              ),
            ),
          ),
        if (hasMarkdown && hasActivity) Divider(height: 1, color: colors.line),
        if (hasActivity)
          if (canUseProvider)
            _PrismActivitySection(
              key: ValueKey('prism-activity:$conversationId:$runId'),
              conversationId: conversationId,
              runId: runId,
            )
          else
            const _PrismActivityUnavailable(),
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

class _PrismActivitySection extends ConsumerStatefulWidget {
  const _PrismActivitySection({
    super.key,
    required this.conversationId,
    required this.runId,
  });

  final String conversationId;
  final String runId;

  @override
  ConsumerState<_PrismActivitySection> createState() =>
      _PrismActivitySectionState();
}

class _PrismActivitySectionState extends ConsumerState<_PrismActivitySection> {
  final Set<String> _collapsedNodeIds = <String>{};

  PrismTreeKey get _treeKey =>
      (conversationId: widget.conversationId, runId: widget.runId);

  void _toggleNode(String nodeId) {
    setState(() {
      if (!_collapsedNodeIds.add(nodeId)) {
        _collapsedNodeIds.remove(nodeId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final strings = LicoStrings.of(context);
    final provider = prismTreeProvider(_treeKey);
    final async = ref.watch(provider);
    final data = async.value;
    final hasError = async.hasError;
    final error = hasError ? async.error : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 2),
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
              IconButton(
                key: const Key('prism-tree-refresh'),
                tooltip: strings.refresh,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                icon: Icon(
                  Icons.refresh_rounded,
                  size: 16,
                  color: colors.textMuted,
                ),
                onPressed: () => ref.invalidate(provider),
              ),
            ],
          ),
        ),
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              strings.dynamicRoomActivityEmpty,
              style: TextStyle(color: colors.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 6),
            _coverageBadge(strings, colors, data.coverage),
          ],
        ),
      );
    }
    final rows = _flattenVisibleRows(data.nodes, _collapsedNodeIds);
    final maxHeight = (MediaQuery.sizeOf(context).height * .32).clamp(
      140.0,
      260.0,
    );
    final listHeight = math.min(maxHeight, rows.length * 46.0 + 4.0);
    final rollup = _formatPrismUsage(data.rollup, strings);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _coverageBadge(strings, colors, data.coverage),
              Text(
                rollup ?? strings.dynamicRoomUsageUnknown,
                key: const Key('prism-tree-usage'),
                style: TextStyle(
                  color: rollup == null
                      ? colors.textMuted
                      : colors.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SizedBox(
            height: listHeight,
            child: ListView.builder(
              key: Key('prism-tree-list-${widget.runId}'),
              primary: false,
              padding: const EdgeInsets.only(bottom: 2),
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final row = rows[index];
                return _PrismNodeRow(
                  row: row,
                  expanded: !_collapsedNodeIds.contains(row.node.id),
                  onToggle: () => _toggleNode(row.node.id),
                  colors: colors,
                  strings: strings,
                );
              },
            ),
          ),
        ),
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
    return DecoratedBox(
      key: const Key('prism-tree-coverage'),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          strings.dynamicRoomCoverageLabel(coverage),
          style: TextStyle(
            color: tone,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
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
      'running' => colors.accent,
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
    required this.expanded,
    required this.onToggle,
    required this.colors,
    required this.strings,
  });

  final _PrismRow row;
  final bool expanded;
  final VoidCallback onToggle;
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
    final usageLabel =
        _formatPrismUsage(node.usage, strings) ??
        strings.dynamicRoomUsageUnknown;
    final semanticLabel = '$label, $stateLabel, $coverageLabel, $usageLabel';
    final tone = _nodeStateTone(node.state, colors);
    final coverageTone = _coverageTone(node.coverage, colors);
    return Semantics(
      key: Key('prism-tree-node-${node.id}'),
      container: true,
      excludeSemantics: true,
      button: row.hasChildren,
      expanded: row.hasChildren ? expanded : null,
      label: semanticLabel,
      onTap: row.hasChildren ? onToggle : null,
      child: InkWell(
        key: Key('prism-tree-node-toggle-${node.id}'),
        onTap: row.hasChildren ? onToggle : null,
        child: Padding(
          padding: EdgeInsets.only(
            left: 10 + row.depth * 16,
            right: 12,
            top: 4,
            bottom: 4,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 22,
                child: row.hasChildren
                    ? Icon(
                        expanded
                            ? Icons.expand_more_rounded
                            : Icons.chevron_right_rounded,
                        size: 17,
                        color: colors.textMuted,
                      )
                    : const SizedBox.shrink(),
              ),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Wrap(
                      spacing: 6,
                      runSpacing: 1,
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
                        Text(
                          coverageLabel,
                          style: TextStyle(color: coverageTone, fontSize: 10),
                        ),
                        Text(
                          usageLabel,
                          style: TextStyle(
                            color: colors.textMuted,
                            fontSize: 10,
                          ),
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
    );
  }
}

class _WorkPulse extends StatefulWidget {
  const _WorkPulse({required this.color});
  final Color color;
  @override
  State<_WorkPulse> createState() => _WorkPulseState();
}

class _WorkPulseState extends State<_WorkPulse>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: LicoMotion.loopShort,
    lowerBound: .35,
    value: 1,
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.allowsAmbientMotion) {
      if (!_controller.isAnimating) _controller.repeat(reverse: true);
    } else {
      _controller.stop();
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _controller,
    child: Icon(Icons.circle, color: widget.color, size: 9),
  );
}
