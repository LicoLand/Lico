import 'dart:async';

import 'package:licoup/src/frontend/features/agents/ui/conversation_execution_binding_viewer.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:licoup/src/contracts/agent_conversation_models.dart';
import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:licoup/src/frontend/features/continuous_assistant/continuous_assistant.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/header.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/members_panel.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/projection.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/reveal.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/roster.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/strategy.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/support.dart';
import 'package:licoup/src/frontend/features/agents/ui/acativa_dialog.dart';
import 'package:licoup/src/frontend/features/agents/ui/acativa_renderer_models.dart';
import 'package:licoup/src/frontend/features/agents/ui/assistant_configuration_dialog.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_conversation_display_names.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_conversation_pane.dart';
import 'package:licoup/src/frontend/features/agents/ui/agent_participant_runtime_profile.dart';
import 'package:licoup/src/frontend/features/agents/ui/history_session_models.dart';
import 'package:licoup/src/frontend/layout/layout_agents_strategy.dart';
import 'package:licoup/src/frontend/layout/layout_destination_presentation.dart';
import 'package:licoup/src/frontend/shared/mascot/self_mascot_identity.dart';
import 'package:licoup/src/frontend/shared/platform/client_platform.dart';
import 'package:licoup/src/frontend/shared/ui/messaging_desktop_tokens.dart';
import 'package:licoup/src/frontend/shared/ui/panel_frame.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/presentation/agents/agents_binding.dart';
import 'package:licoup/src/presentation/agents/agents_intent.dart';
import 'package:licoup/src/presentation/conversation/conversation_binding.dart';
import 'package:licoup/src/presentation/conversation/conversation_intent.dart';
import 'package:licoup/src/presentation/conversation/conversation_projection.dart';
import 'package:licoup/src/presentation/conversation/prism_room_runs_providers.dart';
import 'package:licoup/src/presentation/presentation_semantics.dart';
import 'package:presentation_flutter/presentation_flutter.dart';

import 'prism_approvals.dart';
import 'room_blackboard.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_conversation_header_bar.dart';

/// Canonical Conversation renderer. Durable Events and Parts stay distinct
/// from native catalog sessions; the live Membership turns only contribute
/// their transient messages to the shared visual timeline.
class CanonicalGroupConversationPane extends StatefulWidget {
  const CanonicalGroupConversationPane({
    super.key,
    required this.conversation,
    required this.agents,
    required this.canonical,
    required this.turns,
    required this.composer,
    required this.attachments,
    this.approvals,
    this.onOpenMemberHistory,
    this.onOpenSettings,
    this.onOpenAcativa,
    this.onPickComposerImages,
    this.onClearComposerImages,
    this.framed = true,
  });

  final ConversationBinding conversation;
  final AgentsBinding agents;
  final CanonicalConversationProjection canonical;
  final PersistentTurnProjection turns;
  final ComposerProjection composer;
  final ConversationAttachmentsProjection attachments;

  /// Requests that wait for the user, docked above the composer.
  final Widget? approvals;

  /// Opens the member's in-group conversation history anchored at the tap
  /// position; the workspace owns the member-session view it selects into.
  final void Function(TargetCandidate target, Offset globalPosition)?
  onOpenMemberHistory;

  /// Opens the settings destination from the member self profile card.
  final VoidCallback? onOpenSettings;
  final Future<void> Function(String? revision)? onOpenAcativa;
  final VoidCallback? onPickComposerImages;
  final VoidCallback? onClearComposerImages;
  final bool framed;

  @override
  State<CanonicalGroupConversationPane> createState() =>
      _CanonicalGroupConversationPaneState();
}

class _CanonicalGroupConversationPaneState
    extends State<CanonicalGroupConversationPane> {
  /// The user's last explicit choice; the panel starts collapsed until the
  /// header toggle or the panel's own collapse affordance changes it.
  bool? _rosterVisibleChoice;

  /// The self avatar identity is shared session state — see
  /// [selfMascotIdentity]; the pane only writes the picker's choice back to
  /// it so every surface stays on the same face.

  /// Members side-panel width, adjusted by dragging its left edge.
  double _membersPanelWidth = canonicalGroupMembersPanelExtent;
  static const double _membersPanelMinWidth = 176;
  static const double _membersPanelMaxWidth = 320;
  double? _topChromeExtent;
  double _composerExtent =
      MessagingDesktopMetrics.conversationComposerOverlayExtent;
  final _messageScrollController = ReadingPositionScrollController();
  final Map<String, bool> _assistantActiveByConversation = <String, bool>{};
  List<RoomSpecialist> _roster = const [];
  bool _rosterLoading = false;
  int _rosterGeneration = 0;
  AgentConversationSession? _cachedSession;
  ClientConversation? _cachedSessionConversation;
  List<ClientConversationEvent>? _cachedSessionEvents;
  String _cachedSessionLocale = '';
  List<AgentConversationMessage>? _cachedLiveMessages;
  List<List<AgentConversationMessage>>? _cachedLiveParts;

  @override
  void initState() {
    super.initState();
    _scheduleSurfaceRefresh(attach: true);
  }

  void _scheduleSurfaceRefresh({bool attach = false}) {
    final conversation = widget.conversation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(conversation, widget.conversation)) return;
      if (attach) {
        conversation.intents.send(
          const SetCanonicalConversationSurfaceAttached(true),
        );
      }
      // Refresh publishes projections, so it must follow the mounting frame.
      conversation.intents.send(const RefreshCanonicalAssistantProfile());
      widget.agents.intents.send(const ReadAcativaAssistantProfile());
      final conv = widget.canonical.conversation;
      if (conv != null) {
        final targetsByAgent = <String, TargetCandidate>{
          for (final t in widget.agents.projection.current.targetDetails)
            t.target: t,
        };
        final uncachedAgents = <String>{
          for (final m in conv.activeAgentMemberships)
            if (m.principal.agentId.trim().isNotEmpty &&
                !(targetsByAgent[m.principal.agentId.trim()]
                        ?.hasSelectedAgentModelCatalog ??
                    false))
              m.principal.agentId.trim(),
        };
        if (uncachedAgents.isNotEmpty) {
          widget.agents.intents.send(
            RefreshAcativaModelCatalogs(agentIds: uncachedAgents),
          );
        }
      }
    });
  }

  @override
  void didUpdateWidget(covariant CanonicalGroupConversationPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.canonical.conversationId != widget.canonical.conversationId) {
      _rosterGeneration++;
      _rosterLoading = false;
      _roster = const [];
    }
    if (!identical(oldWidget.conversation, widget.conversation)) {
      oldWidget.conversation.intents.send(
        const SetCanonicalConversationSurfaceAttached(false),
      );
      _scheduleSurfaceRefresh(attach: true);
    } else if (oldWidget.canonical.conversation?.assistantMembershipId !=
        widget.canonical.conversation?.assistantMembershipId) {
      _scheduleSurfaceRefresh();
    }
  }

  @override
  void dispose() {
    widget.conversation.intents.send(
      const SetCanonicalConversationSurfaceAttached(false),
    );
    _messageScrollController.dispose();
    super.dispose();
  }

  bool _assistantActive(ClientConversation conversation) =>
      _assistantActiveByConversation[conversation.id] ??
      conversation.assistantMembership != null;

  void _toggleAssistant(ClientConversation conversation) {
    final nextActive = !_assistantActive(conversation);
    setState(() {
      _assistantActiveByConversation[conversation.id] = nextActive;
    });
  }

  String _mentionLabel(
    ClientConversationMembership membership,
    TargetCandidate target,
  ) => canonicalGroupMentionLabel(membership, target);

  String _assistantCapsuleLabel(
    ClientConversationMembership membership,
    TargetCandidate target,
  ) => canonicalGroupAssistantCapsuleLabel(membership, target);

  TargetCandidate? _assistantTarget(
    ClientConversation conversation,
    List<TargetCandidate> targets,
  ) {
    final agentId =
        conversation.assistantMembership?.principal.agentId.trim() ?? '';
    if (agentId.isEmpty) return null;
    for (final target in targets) {
      if (target.target == agentId) return target;
    }
    return null;
  }

  String _assistantModelLabel(
    CanonicalConversationProjection canonical,
    TargetCandidate? assistantTarget,
    LicoStrings strings,
  ) {
    final pretty = prettyPrintPersistedModelAndEffort(
      target: assistantTarget,
      rawModel: canonical.assistantModel,
      rawEffort: canonical.assistantReasoningEffort,
      formatEffort: strings.reasoningEffortOptionLabel,
    );
    return pretty.modelLabel;
  }

  String _assistantEffortLabel(
    CanonicalConversationProjection canonical,
    TargetCandidate? assistantTarget,
    LicoStrings strings,
  ) {
    final pretty = prettyPrintPersistedModelAndEffort(
      target: assistantTarget,
      rawModel: canonical.assistantModel,
      rawEffort: canonical.assistantReasoningEffort,
      formatEffort: strings.reasoningEffortOptionLabel,
    );
    return pretty.effortLabel;
  }

  /// Localized permission-mode label for the readout; empty unless the stored
  /// mode is one the assistant's agent can still execute.
  String _assistantPermissionLabel(
    CanonicalConversationProjection canonical,
    TargetCandidate? assistantTarget,
    LicoStrings strings,
  ) {
    final mode = canonical.assistantPermissionMode.trim();
    if (mode.isEmpty) return '';
    final modes = assistantTarget?.conversationPermissionModes ?? const [];
    if (!modes.contains(mode)) return '';
    return strings.permissionModeOptionLabel(mode, mode);
  }

  Map<String, AgentParticipantRuntimeProfile> get _runtimeProfiles {
    final map = <String, AgentParticipantRuntimeProfile>{
      for (final profile in widget.canonical.participantRuntimeProfiles)
        profile.agentId: AgentParticipantRuntimeProfile(
          model: profile.model,
          reasoningEffort: profile.reasoningEffort,
        ),
    };
    final assistantAgentId =
        widget.canonical.conversation?.assistantMembership?.principal.agentId
            .trim() ??
        '';
    final assistantModel = widget.canonical.assistantModel.trim();
    final assistantEffort = widget.canonical.assistantReasoningEffort.trim();
    if (assistantAgentId.isNotEmpty &&
        (assistantModel.isNotEmpty || assistantEffort.isNotEmpty)) {
      map[assistantAgentId] = AgentParticipantRuntimeProfile(
        model: assistantModel,
        reasoningEffort: assistantEffort,
      );
    }
    return map;
  }

  GroupAssistantStatusLight _assistantStatus(ClientConversation conversation) =>
      canonicalGroupAssistantStatus(
        conversation: conversation,
        assistantActive: _assistantActive(conversation),
        canonical: widget.canonical,
        turns: widget.turns,
      );

  List<AgentConversationMessage> get _timelineMessages {
    final history = widget.canonical.dynamicRoomHistory;
    final parts = <List<AgentConversationMessage>>[
      for (final membership in widget.turns.memberships)
        if (!history.hidesLiveBubble(
          membership.membershipId,
          membership.turnHandle,
        ))
          canonicalGroupLiveTurnMessages(membership.messages),
    ];
    final cachedParts = _cachedLiveParts;
    final cachedMessages = _cachedLiveMessages;
    var unchanged =
        cachedParts != null &&
        cachedMessages != null &&
        cachedParts.length == parts.length;
    if (unchanged) {
      for (var index = 0; index < parts.length; index += 1) {
        if (identical(cachedParts[index], parts[index])) continue;
        unchanged = false;
        break;
      }
    }
    final live = unchanged
        ? cachedMessages!
        : List<AgentConversationMessage>.unmodifiable([
            for (final part in parts) ...part,
          ]);
    if (!unchanged) {
      _cachedLiveParts = List<List<AgentConversationMessage>>.unmodifiable(
        parts,
      );
      _cachedLiveMessages = live;
    }
    if (widget.attachments.attachments.isEmpty) return live;
    final identity = 'draft:${widget.canonical.conversationId}:attachments';
    return List<AgentConversationMessage>.unmodifiable([
      ...live,
      AgentConversationMessage(
        id: identity,
        role: 'user',
        text: widget.composer.draft,
        createdAt: DateTime.now().toUtc().toIso8601String(),
        stableIdentity: identity,
        images: [
          for (final attachment in widget.attachments.attachments)
            AgentConversationImageAttachment(
              mediaType: attachment.mediaKind,
              dataBase64: attachment.dataBase64,
              name: attachment.displayName,
            ),
        ],
      ),
    ]);
  }

  bool get _turnActive =>
      widget.canonical.dispatchPending ||
      widget.turns.memberships.any(
        (turn) =>
            turn.phase == PersistentTurnPhase.running ||
            turn.phase == PersistentTurnPhase.waiting,
      );

  Future<void> _openAcativa(String? revision) async {
    final override = widget.onOpenAcativa;
    if (override != null) {
      await override(revision);
    } else {
      await showAcativaDialog(
        context,
        conversation: widget.conversation,
        agents: widget.agents,
        initialRevision: revision ?? '',
      );
    }
  }

  Future<void> _openAssistantConfiguration() async {
    await showAssistantConfigurationDialog(
      context,
      conversation: widget.conversation,
      agents: widget.agents,
    );
    if (!mounted) return;
    widget.conversation.intents.send(const RefreshCanonicalAssistantProfile());
  }

  void _archiveAndReopen() {
    if (_turnActive || widget.canonical.sending) {
      widget.conversation.intents.send(
        SurfaceConversationFailure(
          stage: 'canonical-archive',
          reasonCode: 'conversation_clear_blocked',
          conversationId: widget.canonical.conversationId,
        ),
      );
      return;
    }
    unawaited(_confirmAndArchive());
  }

  Future<void> _confirmAndArchive() async {
    final conversation = widget.canonical.conversation;
    if (conversation == null) return;
    final strings = LicoStrings.of(context);
    final title = conversation.title.trim().isEmpty
        ? strings.groupConversation
        : conversation.title.trim();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final dialogStrings = LicoStrings.of(dialogContext);
        final isReservedDefaultGroup =
            conversation.id == ClientConversation.defaultLocalAgentGroupId;
        return AlertDialog(
          title: Text(dialogStrings.archiveGroupConversationTitle),
          content: Text(
            isReservedDefaultGroup
                ? dialogStrings.archiveDefaultGroupConversationMessage(title)
                : dialogStrings.archiveGroupConversationMessage(title),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(dialogStrings.cancel),
            ),
            FilledButton(
              key: const Key('canonical-group-archive-confirm'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(dialogStrings.archive),
            ),
          ],
        );
      },
    );
    if (confirmed == true && mounted) {
      widget.conversation.intents.send(const ArchiveAndReopenConversation());
    }
  }

  Future<void> _loadMentionRoster() async {
    if (_rosterLoading) return;
    final generation = ++_rosterGeneration;
    final id = widget.canonical.conversationId;
    final local = widget.agents.projection.current.targetDetails
        .where(
          (target) =>
              target.visibleInClient &&
              target.location == 'local' &&
              target.isConversationAgent,
        )
        .map((target) => target.target)
        .toSet();
    if (local.isNotEmpty) {
      widget.agents.intents.send(RefreshAcativaModelCatalogs(agentIds: local));
    }
    setState(() => _rosterLoading = true);
    final result = Completer<List<RoomSpecialist>>();
    widget.conversation.intents.send(
      LoadRoomRoster(id, result, refreshModels: local.isEmpty),
    );
    try {
      final roster = await result.future;
      if (!mounted || generation != _rosterGeneration) return;
      _roster = roster;
      final missing = roster
          .map((agent) => agent.agentId)
          .where((agent) => !local.contains(agent))
          .toList();
      if (local.isNotEmpty && missing.isNotEmpty) {
        widget.agents.intents.send(
          RefreshAcativaModelCatalogs(agentIds: missing),
        );
      }
    } on Object {
      // Discovery and existing memberships remain usable on older hosts.
    } finally {
      if (mounted && generation == _rosterGeneration) {
        setState(() => _rosterLoading = false);
      }
    }
  }

  void _updateDraft(String text, [RoomMention? mention]) {
    widget.conversation.intents.send(
      UpdateConversationDraft(
        widget.composer.conversationId,
        text,
        mention: mention,
      ),
    );
  }

  Future<bool?> _sendComposerMessage(
    ClientConversation conversation,
    String text,
  ) async {
    if (widget.attachments.attachments.isNotEmpty &&
        !widget.attachments.acceptsImages) {
      widget.conversation.intents.send(
        SurfaceConversationFailure(
          stage: 'send',
          reasonCode: 'attachment_transport_unsupported',
          conversationId: widget.canonical.conversationId,
        ),
      );
      return false;
    }
    final assistant = conversation.assistantMembership;
    final assistantActive = _assistantActive(conversation);
    // Native dispatch resolves explicit mentions from the posted event.
    // Roster membership alone never addresses a subsequent plain turn.
    final explicitMention = RegExp(r'(?:^|\s)@\S').hasMatch(text);
    // An immediate Enter can precede the next frame's composer projection.
    final composer = widget.conversation.composer.current;
    if (composer.conversationId != widget.composer.conversationId) return false;
    widget.conversation.intents.send(
      PostConversationMessage(
        conversationId: widget.composer.conversationId,
        content: text,
        mentions: composer.mentions.where((item) => item.matchesDraft(text)),
        addressedMembershipIds: [
          if (!conversation.group)
            for (final member in conversation.activeAgentMemberships) member.id
          else if (!explicitMention && assistantActive && assistant != null)
            assistant.id,
        ],
        dispatchCanonical: true,
        suppressAssistant: !assistantActive,
      ),
    );
    return null;
  }

  Future<void> _cancelVisibleTurn() async {
    final cancellable = widget.turns.memberships
        .where((membership) => membership.cancelEnabled)
        .toList(growable: false);
    if (cancellable.isEmpty) return;
    for (final membership in cancellable) {
      widget.conversation.intents.send(
        InterruptConversationTurn(
          widget.canonical.conversationId,
          membership.membershipId,
        ),
      );
    }
  }

  void _mentionAgent(ClientConversation conversation, TargetCandidate target) {
    final membership = canonicalGroupAgentMembership(conversation, target);
    final label = membership == null
        ? agentConversationTargetDisplayName(target)
        : _mentionLabel(membership, target);
    final separator =
        widget.composer.draft.isEmpty ||
            RegExp(r'\s$').hasMatch(widget.composer.draft)
        ? ''
        : ' ';
    _updateDraft(
      '${widget.composer.draft}$separator@$label ',
      RoomMention(agentId: target.target, displayName: label),
    );
  }

  void _continueConversationScroll(double overscroll) {
    if (!_messageScrollController.hasClients || overscroll == 0) return;
    final position = _messageScrollController.position;
    _messageScrollController.jumpTo(
      (position.pixels - overscroll).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
  }

  Future<void> _copyText(String text) async {
    widget.conversation.intents.send(CopyConversationText(text));
  }

  @override
  Widget build(BuildContext context) {
    final strings = LicoStrings.of(context);
    final canonical = widget.canonical;
    final conversation = canonical.conversation;
    if (conversation == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          CanonicalGroupLoadingOrEmpty(
            loading: canonical.phase == PresentationPhase.loading,
          ),
          if ((canonical.notice?.reasonCode ?? '').isNotEmpty)
            Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 32, 16, 0),
                child: _failureCapsule(),
              ),
            ),
        ],
      );
    }

    final allTargets = widget.agents.projection.current.targetDetails;
    final participantTargets = resolveCanonicalGroupParticipantTargets(
      conversation,
      allTargets,
    );
    final ordered = resolveCanonicalGroupOrderedParticipantTargets(
      conversation,
      participantTargets,
      canonical.recentParticipantAgentIds,
    );
    final rosterTargets = [
      ...ordered,
      for (final target in participantTargets)
        if (!ordered.any(
          (seen) =>
              (seen.target.trim().isEmpty ? seen.id : seen.target) ==
              (target.target.trim().isEmpty ? target.id : target.target),
        ))
          target,
    ];
    final stage = resolveDynamicRoomStage(
      canonical: canonical,
      turns: widget.turns,
      rosterTargets: rosterTargets,
    );
    final membersSidePanel =
        !isMobileClientPlatform(context) &&
        maybeLayoutAgentsPresentationOf(context)?.groupMembersPlacement ==
            LayoutGroupMembersPlacement.sidePanel;
    final rosterVisible = _rosterVisibleChoice ?? false;
    final memberCount =
        (conversation.localOwnerMembership == null ? 0 : 1) +
        rosterTargets.length;
    final session = _canonicalSession(
      conversation,
      canonical.canonicalEvents,
      strings,
    );
    final assistantStatus = _assistantStatus(conversation);
    final assistant = conversation.assistantMembership;
    final assistantTarget = _assistantTarget(conversation, allTargets);
    final assistantSeat =
        assistantTarget ?? _assistantTarget(conversation, participantTargets);
    final paneTarget = participantTargets.isNotEmpty
        ? participantTargets.first
        : assistantTarget ??
              TargetCandidate(
                target: conversation.id,
                label: conversation.title.trim().isEmpty
                    ? strings.groupConversation
                    : conversation.title.trim(),
                kind: 'group',
                status: TargetCandidateStatus.unavailable,
                configured: false,
                confidence: 0,
                adapterStatus: 'runtime-unavailable',
              );
    final mentionTargets = <String, TargetCandidate>{
      for (final target in participantTargets) target.target: target,
      if (conversation.group)
        for (final target in allTargets)
          if (target.location == 'local' &&
              target.visibleInClient &&
              target.isConversationAgent)
            target.target: target,
    };
    final mentionLabels = <String, String>{};
    for (final entry in _roster) {
      if (isRetiredAgentProduct(entry.agentId)) continue;
      final current = mentionTargets[entry.agentId];
      if (current == null ||
          current.status == TargetCandidateStatus.synthesizedMembership ||
          (entry.models.isNotEmpty &&
              scannedCatalogModels(current.modelCatalog).isEmpty)) {
        final target =
            current ??
            TargetCandidate(
              target: entry.agentId,
              label: entry.displayName,
              kind: 'cli',
              status: TargetCandidateStatus.detected,
              configured: false,
              confidence: 1,
              adapterStatus: 'implemented',
            );
        mentionTargets[entry.agentId] = target.withModelCatalog({
          'models': [
            for (final id in entry.models)
              {
                'id': id,
                'reasoningEfforts': entry.efforts[id] ?? const <String>[],
              },
          ],
        });
      }
      mentionLabels[entry.agentId] = entry.displayName;
    }
    for (final membership in conversation.activeAgentMemberships) {
      final target = canonicalGroupParticipantTarget(
        participantTargets,
        membership.principal.agentId,
      );
      if (target == null) continue;
      mentionLabels[target.target] = _mentionLabel(membership, target);
    }
    final state = AgentConversationPaneState(
      target: paneTarget,
      session: session,
      liveMessages: _timelineMessages,
      recentSessions: const [],
      loading: canonical.phase == PresentationPhase.loading,
      turnActive: _turnActive,
      hasEarlierMessages: canonical.hasEarlier,
      messagePageLoading: canonical.earlierLoading,
      messagePageError: canonical.earlierError,
      composerBusy: canonical.sending || _turnActive,
      inputEnabled: widget.turns.memberships.every(
        (membership) => membership.inputEnabled,
      ),
      cancelEnabled: widget.turns.memberships.any(
        (membership) => membership.cancelEnabled,
      ),
      preparingNewConversation: false,
      composerEnabled: conversation.localOwnerMembership != null,
      sendGateReasonCode: '',
      composerDraft: widget.composer.draft,
      hasAttachments: widget.attachments.attachments.isNotEmpty,
      conversationLabel: historySessionDisplayTitle(
        conversation.title,
        fallback: strings.groupConversation,
      ),
      modelOptions: const [],
      selectedModel: '',
      defaultModel: '',
      reasoningEffortOptions: const [],
      selectedReasoningEffort: '',
      participantTargets: participantTargets,
      composerMentionLabels: mentionLabels,
      composerMentionTargets: conversation.group
          ? mentionTargets.values.toList(growable: false)
          : null,
      mentionRosterLoading: _rosterLoading,
      refreshingMentions: {
        for (final target
            in widget.agents.projection.current.acativa.callableAgents)
          if (target.refreshingModelCatalog) target.id,
      },
      participantConversationIds: {
        for (final membership in conversation.activeAgentMemberships)
          membership.principal.agentId:
              conversation.prismSessionId.trim().isNotEmpty
              ? conversation.prismSessionId.trim()
              : (conversation.id == ClientConversation.defaultLocalAgentGroupId
                    ? ''
                    : conversation.id),
      },
      participantRuntimeProfiles: _runtimeProfiles,
      assistantActive: _assistantActive(conversation),
      composerFlywheel: PrismCapsule(
        key: const Key('canonical-group-prism-capsule'),
        selectedRevision: conversation.strategyRevision.trim().isEmpty
            ? null
            : conversation.strategyRevision.trim(),
        onOpen: (revision) => unawaited(_openAcativa(revision)),
        active: _assistantActive(conversation),
        configured: assistant != null,
        label: assistant == null
            ? strings.assistantNeedsConfigurationStatus
            : assistantSeat != null
            ? _assistantCapsuleLabel(assistant, assistantSeat)
            : assistant.principal.displayName.trim().isNotEmpty
            ? assistant.principal.displayName
            : assistant.principal.agentId,
        status: assistantStatus,
        onTap: () => _toggleAssistant(conversation),
        onEdit: () => unawaited(_openAssistantConfiguration()),
      ),
      composerFieldTrailing: AssistantModelReadout(
        visible:
            _assistantActive(conversation) &&
            canonical.assistantModel.trim().isNotEmpty,
        modelLabel: _assistantModelLabel(canonical, assistantTarget, strings),
        effortLabel: _assistantEffortLabel(canonical, assistantTarget, strings),
        permissionLabel: _assistantPermissionLabel(
          canonical,
          assistantTarget,
          strings,
        ),
        tooltip: strings.configureAssistantTooltip,
        onTap: () => unawaited(_openAssistantConfiguration()),
      ),
      composerLeading: CanonicalGroupAssistantActions(
        onArchive: _archiveAndReopen,
        onDiscardImages:
            widget.onClearComposerImages ??
            () => widget.conversation.intents.send(
              ClearConversationAttachments(widget.composer.conversationId),
            ),
        showDiscardImages: widget.attachments.attachments.isNotEmpty,
      ),
    );
    final actions = AgentConversationPaneActions(
      onOpenExecution: (context, message, speakingTarget, returnFocusNode) =>
          unawaited(
            showBoundConversationExecution(
              context: context,
              message: message,
              target: speakingTarget,
              conversationTitle: state.conversationLabel,
              projection: widget.conversation.execution,
              intents: widget.conversation.intents,
              onCopyText: _copyText,
              returnFocusNode: returnFocusNode,
            ),
          ),
      onAttach:
          widget.onPickComposerImages ??
          (widget.attachments.acceptsImages
              ? () => widget.conversation.intents.send(
                  AddConversationAttachment(widget.composer.conversationId),
                )
              : null),
      onPasteImage: widget.attachments.acceptsImages
          ? createConversationPasteImageHandler(
              (consumed) => widget.conversation.intents.send(
                PasteConversationAttachment(
                  widget.composer.conversationId,
                  consumed: consumed,
                ),
              ),
            )
          : null,
      onModelChanged: (_) {},
      onReasoningEffortChanged: (_) {},
      onDraftChanged: _updateDraft,
      onSend: (text) => _sendComposerMessage(conversation, text),
      onMentionOpen: conversation.group
          ? () => unawaited(_loadMentionRoster())
          : null,
      onMentionSelected: conversation.group ? _updateDraft : null,
      onCancel: _cancelVisibleTurn,
      onSelectSession: (_) {},
      onLoadEarlierMessages: () async => widget.conversation.intents.send(
        LoadEarlierConversationEvents(conversation.id),
      ),
      onCopyText: _copyText,
      onRetryMessage: (messageId) async => widget.conversation.intents.send(
        RetryCanonicalConversationMessage(
          resolveCanonicalGroupSourceEventId(
            messageId,
            canonical.canonicalEvents,
          ),
        ),
      ),
      onDeleteMessage: (messageId) async => widget.conversation.intents.send(
        DeleteCanonicalConversationMessage(
          resolveCanonicalGroupSourceEventId(
            messageId,
            canonical.canonicalEvents,
          ),
        ),
      ),
      onNewConversation: _archiveAndReopen,
    );
    final hasFailureBanner = (canonical.notice?.reasonCode ?? '').isNotEmpty;
    final assistantPresenceLabel = assistantTarget == null
        ? null
        : strings.memberPresenceStatus(
            conversation.assistantMembership != null
                ? _assistantCapsuleLabel(
                    conversation.assistantMembership!,
                    assistantTarget,
                  )
                : agentConversationTargetDisplayName(assistantTarget),
            (!assistantTarget.canRelayRuntime ||
                    assistantTarget.status == TargetCandidateStatus.unavailable)
                ? strings.memberStatusOffline
                : switch (assistantStatus) {
                    GroupAssistantStatusLight.working =>
                      strings.memberStatusWorking,
                    GroupAssistantStatusLight.waiting =>
                      strings.memberStatusNeedsApproval,
                    GroupAssistantStatusLight.paused =>
                      strings.memberStatusPaused,
                    _ => strings.memberStatusOnline,
                  },
          );
    final roomHeader = ValueListenableBuilder<String?>(
      valueListenable: selfMascotIdentity,
      builder: (context, mascotId, _) => CanonicalGroupConversationHeader(
        conversation: conversation,
        stage: stage,
        assistantActive: _assistantActive(conversation),
        rosterVisible: rosterVisible,
        memberCount: memberCount,
        rosterTargets: rosterTargets,
        selfMascotId: mascotId,
        presenceLabel: assistantPresenceLabel,
        onOpenBoard: conversation.group
            ? () => showDialog<void>(
                context: context,
                builder: (_) => RoomBlackboardDialog(
                  room: conversation,
                  binding: widget.conversation,
                ),
              )
            : null,
        onToggleRoster: () =>
            setState(() => _rosterVisibleChoice = !rosterVisible),
      ),
    );
    final headerHeight = messagingConversationHeaderExtentOf(context);
    final pane = AgentConversationActivePane(
      key: const Key('canonical-group-conversation-pane'),
      state: state,
      actions: actions,
      header: membersSidePanel ? SizedBox(height: headerHeight) : roomHeader,
      topBanner: hasFailureBanner ? _failureCapsule() : null,
      approvals: _approvals(conversation),
      framed: false,
      messageScrollController: _messageScrollController,
      onTopChromeExtentChanged: (extent) {
        if (mounted && _topChromeExtent != extent) {
          setState(() => _topChromeExtent = extent);
        }
      },
      onComposerExtentChanged: (extent) {
        if (mounted && _composerExtent != extent) {
          setState(() => _composerExtent = extent);
        }
      },
    );

    final strategy = LayoutAgentsStrategyScope.maybeOf(context);
    final rosterFloats =
        !isMobileClientPlatform(context) &&
        strategy.messageStyle == AgentsMessageStyle.participantFlow;
    final conversationBody = membersSidePanel
        ? LayoutBuilder(
            builder: (context, constraints) {
              final fits =
                  constraints.maxWidth - _membersPanelWidth >=
                  MessagingDesktopMetrics.conversationDetailMinExtent;
              final showPanel = rosterVisible && memberCount > 0;
              final panel = PaneEdgeDragHandle(
                dragHandleKey: const Key(
                  'canonical-group-members-resize-handle',
                ),
                width: 6,
                onDragDelta: (delta) => setState(
                  () => _membersPanelWidth = (_membersPanelWidth - delta)
                      .clamp(_membersPanelMinWidth, _membersPanelMaxWidth)
                      .toDouble(),
                ),
                child: ValueListenableBuilder<String?>(
                  valueListenable: selfMascotIdentity,
                  builder: (context, mascotId, _) => CanonicalGroupMembersPanel(
                    conversation: conversation,
                    targets: rosterTargets,
                    turnPhases: stage.turnPhases,
                    onMentionAgent: (target) =>
                        _mentionAgent(conversation, target),
                    onOpenMemberHistory: widget.onOpenMemberHistory,
                    onOpenSettings: widget.onOpenSettings,
                    selfMascotId: mascotId,
                    onSelfMascotChanged: (id) => selfMascotIdentity.value = id,
                    memberSessionCounts: _memberSessionCounts(),
                    availableTargets: allTargets,
                    onAddMember: conversation.group
                        ? (target) => widget.conversation.intents.send(
                            EnsureCanonicalAgentMembership(
                              agentId: target.target,
                              displayName: agentConversationTargetDisplayName(
                                target,
                              ),
                            ),
                          )
                        : null,
                    width: _membersPanelWidth,
                  ),
                ),
              );
              return Stack(
                fit: StackFit.expand,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: pane),
                      if (showPanel && fits)
                        Padding(
                          padding: EdgeInsets.only(top: headerHeight),
                          child: panel,
                        ),
                    ],
                  ),
                  if (showPanel && !fits)
                    Positioned(
                      top: headerHeight,
                      right: 0,
                      bottom: 0,
                      child: panel,
                    ),
                  Positioned(top: 0, left: 0, right: 0, child: roomHeader),
                ],
              );
            },
          )
        : rosterFloats
        ? LayoutBuilder(
            builder: (context, constraints) {
              const headerExtent =
                  MessagingDesktopMetrics.conversationHeaderOverlayExtent;
              final topInset =
                  (hasFailureBanner
                      ? math.max(headerExtent, _topChromeExtent ?? headerExtent)
                      : headerExtent) +
                  MessagingDesktopMetrics.groupRosterHeaderGap;
              final bottomInset =
                  _composerExtent +
                  MessagingDesktopMetrics.groupRosterComposerGap;
              final visibleExtent =
                  constraints.maxHeight - topInset - bottomInset;
              if (visibleExtent <
                      MessagingDesktopMetrics.groupRosterMinimumVisibleExtent ||
                  rosterTargets.isEmpty) {
                return pane;
              }
              return Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [
                  pane,
                  Positioned(
                    right:
                        MessagingDesktopMetrics.conversationHeaderCapsuleInsetH,
                    top: topInset,
                    bottom: bottomInset,
                    width: MessagingDesktopMetrics.groupRosterExtent,
                    child: CanonicalGroupRosterReveal(
                      visible: rosterVisible,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: math.min(
                            visibleExtent,
                            MessagingDesktopMetrics.groupRosterMaxVisibleExtent,
                          ),
                        ),
                        child: CanonicalGroupRosterSurface(
                          child: CanonicalGroupRoster(
                            conversation: conversation,
                            targets: rosterTargets,
                            quotaSnapshots: canonical.quotaSnapshots,
                            onMentionAgent: (target) =>
                                _mentionAgent(conversation, target),
                            onOpenMemberHistory: widget.onOpenMemberHistory,
                            onBoundaryOverscroll: _continueConversationScroll,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: pane),
              if (rosterVisible && rosterTargets.isNotEmpty)
                CanonicalGroupRoster(
                  conversation: conversation,
                  targets: rosterTargets,
                  quotaSnapshots: canonical.quotaSnapshots,
                  onMentionAgent: (target) =>
                      _mentionAgent(conversation, target),
                  onOpenMemberHistory: widget.onOpenMemberHistory,
                  onBoundaryOverscroll: _continueConversationScroll,
                ),
            ],
          );

    final scopedBody = ContinuousAssistantHostScope(
      conversationId: conversation.id,
      progressByGoalId: continuousAssistantProgressByGoalId(
        widget.canonical.taskViews,
      ),
      onCommand: (intent) => widget.conversation.intents.send(
        ExecuteContinuousAssistantCommand(
          conversationId: conversation.id,
          command: intent.command.wireName,
          goalId: intent.goalId,
        ),
      ),
      onOpenChild: (childId) => widget.conversation.intents.send(
        SelectCanonicalConversation(childId),
      ),
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          conversationBody,
          if (conversation.group)
            Positioned(
              top: 0,
              left: 0,
              child: _PrismRoomLiveSupervisor(conversationId: conversation.id),
            ),
        ],
      ),
    );
    return widget.framed ? PanelFrame(child: scopedBody) : scopedBody;
  }

  /// In-group session counts keyed by agent id for the member profile card's
  /// facts grid — the same catalog the workspace's history menu reads.
  Map<String, int> _memberSessionCounts() {
    return {
      for (final entry
          in widget
              .conversation
              .nativeCatalog
              .current
              .groupSessionsByAgent
              .entries)
        entry.key: entry.value.length,
    };
  }

  AgentConversationSession _canonicalSession(
    ClientConversation conversation,
    List<ClientConversationEvent> events,
    LicoStrings strings,
  ) {
    final cached = _cachedSession;
    if (cached != null &&
        identical(_cachedSessionConversation, conversation) &&
        _sameEventObjects(_cachedSessionEvents, events) &&
        _cachedSessionLocale == strings.locale.languageCode) {
      return cached;
    }
    final session = canonicalGroupConversationSession(
      conversation,
      events,
      strings,
      dynamicRoomHistory: widget.canonical.dynamicRoomHistory,
    );
    _cachedSession = session;
    _cachedSessionConversation = conversation;
    _cachedSessionEvents = events;
    _cachedSessionLocale = strings.locale.languageCode;
    return session;
  }

  bool _sameEventObjects(
    List<ClientConversationEvent>? previous,
    List<ClientConversationEvent> next,
  ) {
    if (previous == null || previous.length != next.length) return false;
    for (var index = 0; index < next.length; index += 1) {
      if (!identical(previous[index], next[index])) return false;
    }
    return true;
  }

  /// Requests from members' own turns and from Prism runs.
  Widget? _approvals(ClientConversation conversation) {
    if (!conversation.group || !_hasProviders(context)) return widget.approvals;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?widget.approvals,
        PrismRoomApprovals(conversationId: conversation.id),
      ],
    );
  }

  Widget _failureCapsule() => CanonicalGroupFailureCapsule(
    code: widget.canonical.notice?.reasonCode ?? '',
    failureRef: widget.canonical.failureRef,
    recovery: widget.canonical.failureRecovery,
    copyBlob: widget.canonical.failureCopyBlob,
    onCopy: _copyText,
  );
}

bool _hasProviders(BuildContext context) {
  try {
    ProviderScope.containerOf(context, listen: false);
    return true;
  } on Object {
    return false;
  }
}

/// Keep the room subscription alive even when its workcards scroll offscreen.
class _PrismRoomLiveSupervisor extends StatelessWidget {
  const _PrismRoomLiveSupervisor({required this.conversationId});

  final String conversationId;

  @override
  Widget build(BuildContext context) {
    if (!_hasProviders(context)) return const SizedBox.shrink();
    return Consumer(
      builder: (context, ref, _) {
        ref.watch(
          prismRoomRunsProvider(conversationId).select((s) => s.activeCount),
        );
        return const SizedBox.shrink();
      },
    );
  }
}
