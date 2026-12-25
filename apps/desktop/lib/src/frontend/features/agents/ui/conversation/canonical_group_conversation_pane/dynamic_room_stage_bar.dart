import 'package:flutter/material.dart';
import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_conversation_display_names.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_agent_avatar.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/continuous_stroke.dart';
import 'package:licoup/src/frontend/shared/ui/lico_icon_button.dart';
import 'package:licoup/src/frontend/shared/ui/lico_status_dot.dart';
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
              for (var index = 0; index < activeTargets.length; index++)
                Padding(
                  padding: EdgeInsets.only(
                    right:
                        index < activeTargets.length - 1 || recentCastCount > 0
                        ? 8
                        : 0,
                  ),
                  child: _DynamicRoomActiveSeatPill(
                    key: Key(
                      'dynamic-room-active-seat-${activeTargets[index].target}',
                    ),
                    target: activeTargets[index],
                    compact: compact || recentCastCount > 0,
                    waiting:
                        turnPhases[activeTargets[index].target] ==
                        PersistentTurnPhase.waiting,
                  ),
                ),
              if (recentCastCount > 0)
                LicoIconButton(
                  key: const Key('dynamic-room-recent-cast'),
                  tooltip: strings.dynamicRoomRecentCast(recentCastCount),
                  onPressed: onTapRecentCast,
                  size: LicoIconButtonSize.compact,
                  icon: const Icon(Icons.history_rounded),
                ),
            ],
          ),
        );
      },
    );
  }
}

final class _DynamicRoomActiveSeatPill extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final dotColor = waiting ? colors.warning : colors.selectionInk;
    final name = agentConversationTargetDisplayName(target);
    final strings = LicoStrings.of(context);
    final status = waiting ? strings.waiting : strings.dynamicRoomWorking;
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
            MessagingAgentAvatar(target: target, size: 18, iconSize: 13),
            const SizedBox(width: 5),
            if (!compact)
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
            if (!compact) const SizedBox(width: 5),
            LicoStatusDot(color: dotColor, pulsing: true),
          ],
        ),
      ),
    );
  }
}
