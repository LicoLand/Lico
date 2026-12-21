import 'package:flutter/material.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/dynamic_room_workcard.dart';
import 'package:licoup/src/contracts/persistent_turn_diagnostic.dart';
import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/frontend/shared/ui/lico_pane_card.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation_execution_entry.dart';

import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/frontend/shared/ui/continuous_stroke.dart';

/// Visible failure evidence, outside the execution record viewer. No maximum
/// line count hides the stage or cause of an unsuccessful turn.
class ConversationFailureNotice extends StatelessWidget {
  const ConversationFailureNotice({
    super.key,
    required this.message,
    required this.target,
  });

  final AgentConversationMessage message;
  final TargetCandidate target;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final strings = LicoStrings.of(context);
    final lifecycle = message.cardType == 'lifecycle';
    final label = lifecycle
        ? strings.lifecycleFailed
        : _formatDiagnosticLabel(message.text, strings);
    return Row(
      key: const Key('conversation-turn-failure'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            Icons.error_outline_rounded,
            size: 16,
            color: colors.error,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: colors.error, fontSize: 13, height: 1.4),
          ),
        ),
        ConversationExecutionMenu(message: message, target: target),
      ],
    );
  }
}

String _formatDiagnosticLabel(String raw, LicoStrings strings) {
  final diagnostic = persistentTurnDiagnosticFailure(raw);
  if (diagnostic == null) return redactConversationPaths(raw);
  final lowerMessage = diagnostic.message.toLowerCase();
  if (diagnostic.code == 'antigravity_cli_turn_failed' &&
      (lowerMessage.contains('desktop-only') ||
          lowerMessage.contains('cannot be resumed'))) {
    return strings.isChinese
        ? '该会话来自 Antigravity 桌面端，Antigravity CLI 无法直接续聊，请新建 Antigravity 对话。'
        : 'This conversation is from Antigravity Desktop and cannot be resumed by Antigravity CLI. Start a new Antigravity conversation instead.';
  }
  final redacted = redactConversationPaths(diagnostic.message);
  if (redacted.isNotEmpty) return redacted;
  return strings.isChinese
      ? '执行失败（${diagnostic.code}）'
      : 'Turn failed (${diagnostic.code})';
}

/// Centered system capsule mirroring the site's `.sys-pill`: muted text on a
/// subtle surface with a hairline border, so membership and lifecycle notices
/// read as ambient rows rather than bare text.
class ConversationNotice extends StatelessWidget {
  const ConversationNotice({
    super.key,
    required this.message,
    this.conversationId = '',
    this.target,
  });
  final AgentConversationMessage message;
  final String conversationId;
  final TargetCandidate? target;
  @override
  Widget build(BuildContext context) {
    if (message.cardType == 'dynamic-room.workcard' &&
        message.workcard != null) {
      return DynamicRoomWorkcard(
        key: ValueKey(message.id),
        message: message,
        conversationId: conversationId,
        target: target,
      );
    }
    final colors = context.licoColors;
    return Center(
      child: Container(
        key: const Key('conversation-domain-notice'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: continuousHairlineDecoration(
          color: colors.isDark
              ? colors.background
              : (colors.isDark
                    ? LicoPaneGlass.contentInnerCardFill
                    : colors.surfaceLow),
          borderRadius: BorderRadius.circular(999),
          stroke: colors.line,
        ),
        child: Text(
          message.text,
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.textMuted, fontSize: 11, height: 1.4),
        ),
      ),
    );
  }
}
