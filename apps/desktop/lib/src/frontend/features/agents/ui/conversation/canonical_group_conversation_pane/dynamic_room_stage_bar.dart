import 'package:flutter/material.dart';
import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_conversation_display_names.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_agent_avatar.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/continuous_stroke.dart';
import 'package:licoup/src/frontend/shared/ui/lico_motion.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/presentation/conversation/conversation_projection.dart';

final class DynamicRoomStageBar extends StatelessWidget {
  const DynamicRoomStageBar({
    super.key,
    required this.activeTargets,
    required this.turnPhases,
    required this.recentCastCount,
    this.onTapRecentCast,
  });

  final List<TargetCandidate> activeTargets;
  final Map<String, PersistentTurnPhase> turnPhases;
  final int recentCastCount;
  final VoidCallback? onTapRecentCast;

  @override
  Widget build(BuildContext context) {
    if (activeTargets.isEmpty && recentCastCount <= 0) {
      return const SizedBox.shrink();
    }
    final strings = LicoStrings.of(context);
    final colors = context.licoColors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 155 || activeTargets.length > 1;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          primary: false,
          child: Row(
            key: const Key('dynamic-room-stage-bar'),
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final target in activeTargets)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _DynamicRoomActiveSeatPill(
                    key: Key('dynamic-room-active-seat-${target.target}'),
                    target: target,
                    compact: compact || recentCastCount > 0,
                    waiting:
                        turnPhases[target.target] ==
                        PersistentTurnPhase.waiting,
                  ),
                ),
              if (recentCastCount > 0)
                Tooltip(
                  message: strings.dynamicRoomRecentCastTooltip,
                  child: Material(
                    color: colors.surfaceLow,
                    borderRadius: BorderRadius.circular(999),
                    child: Ink(
                      decoration: continuousHairlineDecoration(
                        stroke: colors.line,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: InkWell(
                        key: const Key('dynamic-room-recent-cast'),
                        onTap: onTapRecentCast,
                        borderRadius: BorderRadius.circular(999),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.history_rounded,
                                size: 12,
                                color: colors.textMuted,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                compact
                                    ? '$recentCastCount'
                                    : strings.dynamicRoomRecentCast(
                                        recentCastCount,
                                      ),
                                style: TextStyle(
                                  color: colors.textMuted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

final class _DynamicRoomActiveSeatPill extends StatefulWidget {
  const _DynamicRoomActiveSeatPill({
    super.key,
    required this.target,
    required this.waiting,
    required this.compact,
  });

  final TargetCandidate target;
  final bool waiting;
  final bool compact;

  @override
  State<_DynamicRoomActiveSeatPill> createState() =>
      _DynamicRoomActiveSeatPillState();
}

final class _DynamicRoomActiveSeatPillState
    extends State<_DynamicRoomActiveSeatPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _opacity = Tween<double>(begin: 0.35, end: 1).animate(_controller);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.allowsAmbientMotion) {
      if (!_controller.isAnimating) {
        _controller.repeat(reverse: true);
      }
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
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final dotColor = widget.waiting ? colors.warning : colors.accent;
    final name = agentConversationTargetDisplayName(widget.target);
    final strings = LicoStrings.of(context);
    final status = widget.waiting
        ? strings.waiting
        : strings.dynamicRoomWorking;
    final dot = SizedBox(
      width: 6,
      height: 6,
      child: FadeTransition(
        opacity: _opacity,
        child: DecoratedBox(
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
      ),
    );
    return Tooltip(
      message: '$name · $status',
      child: Container(
        decoration: continuousHairlineDecoration(
          color: dotColor.withValues(alpha: 0.08),
          stroke: dotColor.withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(999),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MessagingAgentAvatar(target: widget.target, size: 18, iconSize: 13),
            const SizedBox(width: 5),
            if (!widget.compact)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: Text(
                  '$name · $status',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (!widget.compact) const SizedBox(width: 5),
            dot,
          ],
        ),
      ),
    );
  }
}
