import 'package:flutter/material.dart';

import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/agent_brand_icon.dart';
import 'package:licoup/src/frontend/shared/ui/continuous_stroke.dart';
import 'package:licoup/src/frontend/shared/ui/lico_motion.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

import 'room_blackboard.dart';

class DynamicRoomWorkcard extends StatefulWidget {
  const DynamicRoomWorkcard({super.key, required this.message});
  final AgentConversationMessage message;

  @override
  State<DynamicRoomWorkcard> createState() => _DynamicRoomWorkcardState();
}

class _DynamicRoomWorkcardState extends State<DynamicRoomWorkcard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final colors = context.licoColors;
    final strings = LicoStrings.of(context);
    final work = message.workcard!;
    final hasDetails = message.text.isNotEmpty;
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
                  expanded: hasDetails ? _expanded : null,
                  child: InkWell(
                    key: Key('dynamic-room-workcard-toggle-${message.id}'),
                    borderRadius: radius,
                    onTap: hasDetails
                        ? () => setState(() => _expanded = !_expanded)
                        : null,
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
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Divider(height: 1, color: colors.line),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxHeight:
                                    (MediaQuery.sizeOf(context).height * .38)
                                        .clamp(140, 320),
                              ),
                              child: SingleChildScrollView(
                                primary: false,
                                padding: const EdgeInsets.all(16),
                                child: RoomMarkdown(
                                  data: message.text,
                                  identity: 'workcard:${message.id}',
                                ),
                              ),
                            ),
                          ],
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
