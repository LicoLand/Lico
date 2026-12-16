import 'package:flutter/material.dart';

import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/continuous_stroke.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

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
    final hasDetails = message.text.isNotEmpty;
    final radius = BorderRadius.circular(14);
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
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
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.terminal_rounded,
                            color: colors.textMuted,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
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
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Wrap(
                                  spacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      strings.dynamicRoomWorkcard,
                                      style: TextStyle(
                                        color: colors.textMuted,
                                        fontSize: 12,
                                      ),
                                    ),
                                    Container(
                                      decoration: continuousHairlineDecoration(
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        stroke: colors.line,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1,
                                      ),
                                      child: Text(
                                        message.cardTitle,
                                        style: TextStyle(
                                          color: colors.text,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (message.cardSubtitle.isNotEmpty)
                                  Text(
                                    message.cardSubtitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.textMuted,
                                      fontSize: 12,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (hasDetails)
                            Icon(
                              _expanded ? Icons.expand_less : Icons.expand_more,
                              color: colors.textMuted,
                              size: 18,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_expanded && hasDetails)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: SingleChildScrollView(
                      primary: false,
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                      child: SelectableText(
                        message.text,
                        style: TextStyle(
                          color: colors.text,
                          fontSize: 12,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
