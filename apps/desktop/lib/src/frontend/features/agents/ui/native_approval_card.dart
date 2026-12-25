import 'package:flutter/material.dart';
import 'package:presentation_contract/presentation_contract.dart';

import 'package:licoup/src/frontend/features/agents/ui/agent_conversation_display_names.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/continuous_stroke.dart';
import 'package:licoup/src/frontend/shared/ui/lico_approval_card.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/presentation/conversation/conversation_intent.dart';
import 'package:licoup/src/presentation/conversation/conversation_projection.dart';

/// Allow/Deny decisions for the local native permission requests an Agent
/// parked in the visible conversation: one card per request, above the
/// composer.
final class NativeApprovalCards extends StatelessWidget {
  const NativeApprovalCards({
    super.key,
    required this.approvals,
    required this.intents,
    this.errorCode = '',
  });

  static const double _gutter = 16;

  final List<NativeApprovalRequestProjection> approvals;
  final IntentSink<ConversationIntent> intents;
  final String errorCode;

  @override
  Widget build(BuildContext context) {
    final strings = LicoStrings.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      label: strings.nativeApprovalWaiting,
      child: ConstrainedBox(
        key: const Key('native-approval-card'),
        // Several long requests scroll here instead of covering the
        // transcript, which stays reachable on both sides of the cards.
        constraints: BoxConstraints(
          maxWidth: LicoApprovalCard.maxWidth + _gutter * 2,
          maxHeight: MediaQuery.sizeOf(context).height * 0.4,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(_gutter, 4, _gutter, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, approval) in approvals.indexed)
                Padding(
                  padding: EdgeInsets.only(top: index == 0 ? 0 : 8),
                  child: _card(strings, approval),
                ),
              if (errorCode.isNotEmpty) _failure(context, strings),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(LicoStrings strings, NativeApprovalRequestProjection approval) {
    final id = approval.pendingOperationId;
    VoidCallback? decide({required bool allow}) => approval.resolving
        ? null
        : () => intents.send(ResolveNativeApproval(id, allow: allow));
    return LicoApprovalCard(
      key: Key('native-approval-$id'),
      message: strings.nativeApprovalRequest(
        agentProductDisplayName(approval.agentId) ?? approval.agentId,
        approval.summary,
      ),
      detail: approval.requestedTools.isEmpty
          ? ''
          : strings.nativeApprovalTools(approval.requestedTools),
      busy: approval.resolving,
      actions: [
        LicoApprovalAction(
          key: Key('native-approval-deny-$id'),
          label: strings.conversationPermissionDenyAction,
          kind: LicoApprovalActionKind.deny,
          onPressed: decide(allow: false),
        ),
        LicoApprovalAction(
          key: Key('native-approval-allow-$id'),
          label: strings.nativeApprovalAllowOnceAction,
          kind: LicoApprovalActionKind.primary,
          onPressed: decide(allow: true),
        ),
      ],
    );
  }

  Widget _failure(BuildContext context, LicoStrings strings) {
    final colors = context.licoColors;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      constraints: const BoxConstraints(maxWidth: LicoApprovalCard.maxWidth),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: continuousHairlineDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(10),
        stroke: colors.line,
      ),
      child: Text(
        strings.nativeApprovalNotDelivered(errorCode),
        key: const Key('native-approval-error'),
        style: TextStyle(color: colors.error, fontSize: 12, height: 1.4),
      ),
    );
  }
}
