import 'dart:async';

import 'package:presentation_contract/presentation_contract.dart';
import 'package:presentation_runtime/presentation_runtime.dart';

import 'package:licoup/src/application/controller/client_controller.dart';
import 'package:licoup/src/application/features/agents/acativa/acativa_controller.dart';
import 'package:licoup/src/composition/renderer_intent_trace.dart';
import 'package:licoup/src/contracts/acativa_models.dart';
import 'package:licoup/src/contracts/agent_conversation_session.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation_session_ordering.dart';
import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/contracts/presentation/semantic_destination.dart';
import 'package:licoup/src/presentation/agents/agents_binding.dart';
import 'package:licoup/src/presentation/agents/agents_effect.dart';
import 'package:licoup/src/presentation/agents/agents_intent.dart';
import 'package:licoup/src/presentation/agents/acativa_projection.dart';
import 'package:licoup/src/presentation/agents/agents_projection.dart';
import 'package:licoup/src/presentation/agents/agents_view.dart';
import 'package:licoup/src/projections/agents/agents_presentation_source.dart';
import 'package:licoup/src/projections/agents/agents_projection_producer.dart';
import 'package:licoup/src/projections/close_broadcast_controller.dart';

final class AgentsFeatureComposition {
  AgentsFeatureComposition(
    ClientController controller, {
    RendererIntentTraceFactory? beginRendererIntent,
  }) {
    _acativa = AcativaController(gateway: controller.acativaGateway);
    _effects = _AgentsEffects();
    _projection = AgentsProjectionProducer(controller, acativa: _acativa);
    _intents = _AgentsIntents.pending(
      controller,
      beginRendererIntent: beginRendererIntent,
    );
    _intents.attach(acativa: _acativa, projection: _projection);
    _intents.effects = _effects;
    _catalogSource = AgentsPresentationSource(projection: _projection);
    catalogEntry = presentationProviderEntry(_catalogSource);
    catalogActions = AgentsCatalogActions.fromIntents(_intents);
    binding = AgentsBinding(
      projection: _projection,
      intents: _intents,
      effects: _effects,
    );
  }

  late final AcativaController _acativa;
  late final AgentsProjectionProducer _projection;
  late final _AgentsEffects _effects;
  late final _AgentsIntents _intents;
  late final AgentsPresentationSource _catalogSource;

  /// F01 Riverpod entry for the agent catalog resource.
  late final PresentationProviderEntry<AgentsProjection> catalogEntry;

  /// Narrow renderer actions with the agents scope pinned.
  late final AgentsCatalogActions catalogActions;
  late final AgentsBinding binding;
  bool _closed = false;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _catalogSource.dispose();
    await _projection.close();
    _acativa.dispose();
    await _effects.close();
  }
}

final class _AgentsEffects implements EffectSource<AgentsEffect> {
  final StreamController<AgentsEffect> _controller =
      StreamController<AgentsEffect>.broadcast(sync: true);

  @override
  Stream<AgentsEffect> get effects => _controller.stream;

  void add(AgentsEffect effect) => _controller.add(effect);

  Future<void> close() => closeBroadcastController(_controller);
}

final class _AgentsIntents implements IntentSink<AgentsIntent> {
  _AgentsIntents.pending(
    this._controller, {
    RendererIntentTraceFactory? beginRendererIntent,
  }) : _beginRendererIntent = beginRendererIntent;

  final ClientController _controller;
  final RendererIntentTraceFactory? _beginRendererIntent;
  late AcativaController _acativa;
  late AgentsProjectionProducer _projection;
  late _AgentsEffects effects;
  Map<String, dynamic>? _assistantProfile;
  String _assistantProfileConversationId = '';
  String _assistantProfileMembershipId = '';

  void attach({
    required AcativaController acativa,
    required AgentsProjectionProducer projection,
  }) {
    _acativa = acativa;
    _projection = projection;
  }

  @override
  void send(AgentsIntent intent) {
    final trace = resolveRendererIntentTrace(
      intent.trace,
      _beginRendererIntent,
    );
    switch (intent) {
      case InitializeAcativa(:final initialRevision):
        _run(
          () async {
            await Future.wait([
              _acativa.initialize(),
              _loadAssistantProfile(trace: trace),
            ]);
            if (initialRevision.isNotEmpty &&
                _acativa.definitions.any(
                  (definition) => definition.revisionDigest == initialRevision,
                ) &&
                _acativa.selectedRevision != initialRevision) {
              await _acativa.selectDefinition(initialRevision);
            }
            await _refreshSelectedModelCatalogs();
          },
          trace,
          reasonCode: 'acativa_initialize_failed',
        );
      case ImportAcativaPackage(:final path):
        if (path.trim().isEmpty) {
          effects.add(
            AcativaActionRejected('acativa_package_required', trace: trace),
          );
          return;
        }
        final conversation =
            _controller.clientConversationController.selectedConversation;
        final conversationId = conversation != null && conversation.group
            ? conversation.id
            : '';
        _run(
          () => _acativa.importPackage(
            path.trim(),
            conversationId: conversationId,
          ),
          trace,
          reasonCode: 'acativa_import_failed',
        );
      case SelectAcativaDefinition(:final revision):
        if (revision.trim().isEmpty) return;
        _run(
          () => _acativa.selectDefinition(revision.trim()),
          trace,
          reasonCode: 'acativa_selection_failed',
        );
      case RenameAcativaRoleSlot(:final revision, :final slotId, :final title):
        _run(
          () =>
              _acativa.renameSlot(revision.trim(), slotId.trim(), title.trim()),
          trace,
          reasonCode: 'acativa_slot_rename_failed',
        );
      case DeleteAcativaRoleSlot(:final revision, :final slotId):
        _run(
          () => _acativa.deleteSlot(revision.trim(), slotId.trim()),
          trace,
          reasonCode: 'acativa_slot_delete_failed',
        );
      case DeleteAcativaDefinition(:final revision):
        if (revision.trim().isEmpty) return;
        _run(
          () => _acativa.deleteDefinition(revision.trim()),
          trace,
          reasonCode: 'acativa_definition_delete_failed',
        );
      case SaveAcativaActorBindings(:final assignments):
        _run(
          () async {
            await _saveActorBindings(assignments, trace: trace);
          },
          trace,
          reasonCode: 'acativa_bindings_save_failed',
        );
      case RefreshAcativaModelCatalogs(:final agentIds, :final sourceId):
        final directAgent = _controller.selectedConversationAgentId;
        final directPicker =
            agentIds.length == 1 &&
            agentIds.single == directAgent &&
            (_controller
                    .clientConversationController
                    .selectedConversationId
                    .isEmpty ||
                _controller.viewingGroupMemberNativeSession);
        if (sourceId.trim().isNotEmpty && agentIds.length == 1) {
          _run(
            () => _controller.targetController
                .refreshAgentModelCatalogForSource(agentIds.single, sourceId),
            trace,
            reasonCode: 'acativa_model_refresh_failed',
          );
          return;
        }
        _run(
          () => directPicker
              ? _controller.targetController.refreshAgentModelCatalogs([
                  directAgent,
                ], onlyIfNeeded: true)
              : _controller.targetController.refreshPickerModelCatalogs(
                  agentIds,
                ),
          trace,
          reasonCode: 'acativa_model_refresh_failed',
        );
      case ReadAcativaAssistantProfile():
        _run(
          () => _loadAssistantProfile(trace: trace),
          trace,
          reasonCode: 'acativa_profile_read_failed',
        );
      case UpdateAcativaAssistantProfile(
        :final agentId,
        :final modelId,
        :final reasoningEffort,
        :final permissionMode,
        :final sourceId,
      ):
        _run(
          () async {
            await _updateAssistantProfile(
              agentId: agentId,
              modelId: modelId,
              reasoningEffort: reasoningEffort,
              permissionMode: permissionMode,
              sourceId: sourceId,
              trace: trace,
            );
          },
          trace,
          reasonCode: 'acativa_profile_update_failed',
        );
      case ScanAgents(:final showProgress, :final forceRescanKnown):
        _run(
          () => _controller.scanTargets(
            showProgress: showProgress,
            forceRescanKnown: forceRescanKnown,
          ),
          trace,
        );
      case SelectAgent(:final agentId):
        _run(() => _controller.selectConversationAgent(agentId), trace);
      case SelectAgentConversationSession(
        :final agentId,
        :final sessionId,
        :final nativeSessionId,
      ):
        _run(() async {
          _controller.selectSection(ClientSection.agents);
          _controller.clientConversationController.clearSelection();
          final resolved = _resolveSessionId(
            agentId,
            sessionId,
            nativeSessionId,
          );
          if (_controller.selectedConversationAgentId != agentId) {
            await _controller.selectConversationAgent(agentId);
          }
          if (resolved.isNotEmpty) {
            _controller.selectConversationSession(resolved);
          }
        }, trace);
      case SelectGroupAgentConversationSession(
        :final groupConversationId,
        :final agentId,
        :final sessionId,
        :final nativeSessionId,
      ):
        final selectedGroupId =
            _controller.clientConversationController.selectedConversationId;
        if (selectedGroupId != groupConversationId) {
          effects.add(
            AgentSelectionRejected(
              'canonical_group_selection_changed',
              trace: trace,
            ),
          );
          return;
        }
        _controller.selectGroupConversationSession(
          groupConversationId,
          agentId,
          nativeSessionId.isNotEmpty ? nativeSessionId : sessionId,
        );
      case StartAgentConversation(:final agentId):
        _run(() {
          _controller.clientConversationController.clearSelection();
          // Desktop selection creates the editable draft before awaiting
          // binding. Reusing a selected Agent can skip that step.
          final previous = _controller.newConversationDraftTokenFor(agentId);
          final selection = _controller.selectConversationAgent(agentId);
          if (_controller.selectedConversationAgentId == agentId &&
              _controller.selectedNewConversationDraftToken == previous) {
            _controller.startNewConversationSession();
          }
          return selection;
        }, trace);
      case OpenAgentConversation(:final agentId):
        _run(() async {
          _controller.clientConversationController.clearSelection();
          final selection = _controller.selectConversationAgent(agentId);
          final scope = _controller.conversationComposerScopeKey;
          final draft = _controller.conversationComposerDraft;
          final attachments = _controller.conversationComposerAttachments;
          final sending = _controller.sendingConversationAgentId;
          bool stillCurrent() =>
              !_controller.agentWorkspaceDisposed &&
              _controller
                  .clientConversationController
                  .selectedConversationId
                  .isEmpty &&
              _controller.selectedConversationAgentId == agentId &&
              _controller.conversationComposerScopeKey == scope &&
              _controller.conversationComposerDraft == draft &&
              identical(
                _controller.conversationComposerAttachments,
                attachments,
              ) &&
              _controller.sendingConversationAgentId == sending;
          await selection;
          if (!stillCurrent()) return;
          if (!_controller.conversationSessionsByAgent.containsKey(agentId)) {
            await _controller.loadConversationSessions(agentId);
            if (!stillCurrent()) return;
          }
          AgentConversationSession? latest;
          for (final session
              in _controller.conversationSessionsByAgent[agentId] ??
                  const <AgentConversationSession>[]) {
            // Sub-agent threads merge into their parent conversation and are
            // never themselves the Agent's latest row.
            if (session.parentSessionId.trim().isNotEmpty) continue;
            if (latest == null ||
                conversationSessionSortTime(session) >
                    conversationSessionSortTime(latest)) {
              latest = session;
            }
          }
          if (latest == null) {
            if (!_controller.preparingNewConversation) {
              _controller.startNewConversationSession();
            }
          } else {
            _controller.selectConversationSession(latest.id);
          }
        }, trace);
      case AddManualAgent(
        :final command,
        :final configPath,
        :final binaryPath,
        :final historyRoot,
        :final location,
        :final runtimeConnection,
      ):
        _run(
          () => _controller.addManualTarget(
            target: command,
            configPath: configPath,
            binaryPath: binaryPath,
            historyRoot: historyRoot,
            location: location,
            runtimeConnection: runtimeConnection,
          ),
          trace,
        );
      case ToggleAgentPinned(:final agentId):
        _run(() => _controller.toggleConversationTargetPinned(agentId), trace);
      case SelectAgentWorkingDirectory(:final path):
        final normalized = path.trim();
        if (normalized.isEmpty) {
          effects.add(
            AgentWorkingDirectorySelectionRejected(
              'working_directory_required',
              trace: trace,
            ),
          );
          return;
        }
        _controller.selectNewConversationWorkingDirectory(normalized);
    }
  }

  String _resolveSessionId(
    String agentId,
    String sessionId,
    String nativeSessionId,
  ) {
    final sessions =
        _controller.conversationSessionsByAgent[agentId] ?? const <Never>[];
    final normalizedId = sessionId.trim();
    for (final session in sessions) {
      if (session.id == normalizedId) return session.id;
    }
    final normalizedNativeId = nativeSessionId.trim();
    if (normalizedNativeId.isNotEmpty) {
      for (final session in sessions) {
        if (session.nativeSessionId.trim() == normalizedNativeId) {
          return session.id;
        }
      }
    }
    return normalizedId;
  }

  Future<void> _refreshSelectedModelCatalogs() {
    final projection = _projection.current.acativa;
    final agentIds = <String>{
      for (final assignment
          in projection.inspection?.assignments ?? const <Never>[])
        if (assignment.agentId.trim().isNotEmpty) assignment.agentId.trim(),
      if (projection.assistant.agentId.trim().isNotEmpty)
        projection.assistant.agentId.trim(),
    };
    return _controller.targetController.refreshAgentModelCatalogs(
      agentIds,
      onlyIfNeeded: true,
    );
  }

  Future<bool> _saveActorBindings(
    List<AcativaAssignmentIntent> assignments, {
    required TraceContext? trace,
    bool emitCompletion = true,
  }) async {
    final bySlot = <String, List<AcativaBinding>>{};
    for (final assignment in assignments) {
      final slotId = assignment.slotId.trim();
      final agentId = assignment.agentId.trim();
      if (slotId.isEmpty || agentId.isEmpty) continue;
      bySlot
          .putIfAbsent(slotId, () => <AcativaBinding>[])
          .add(
            AcativaBinding(
              slotId: slotId,
              ordinal: assignment.ordinal,
              valueId: agentId,
              model: assignment.modelId.trim(),
              reasoningEffort: assignment.reasoningEffort.trim(),
              sourceId: assignment.sourceId.trim(),
            ),
          );
    }
    for (final values in bySlot.values) {
      values.sort((left, right) => left.ordinal.compareTo(right.ordinal));
    }
    await _acativa.saveActorBindings(bySlot);
    if (_acativa.error.isNotEmpty) return false;
    if (emitCompletion) {
      effects.add(AcativaSaveCompleted(trace: trace));
    }
    return true;
  }

  Future<void> _loadAssistantProfile({TraceContext? trace}) async {
    final conversation =
        _controller.clientConversationController.selectedConversation;
    if (conversation == null) {
      _clearAssistantProfile();
      _projection.setAssistantProfile(
        const AcativaAssistantProjection.empty(),
        trace: trace,
      );
      return;
    }
    final membership =
        conversation.assistantMembership ??
        (conversation.activeAgentMemberships.isEmpty
            ? null
            : conversation.activeAgentMemberships.first);
    final agentId = membership?.principal.agentId.trim().isNotEmpty == true
        ? membership!.principal.agentId.trim()
        : (_projection.current.acativa.callableAgents.firstOrNull?.id ?? '');
    _projection.setAssistantProfile(
      AcativaAssistantProjection(
        conversationId: conversation.id,
        membershipId: membership?.id ?? '',
        agentId: agentId,
        modelId: '',
        reasoningEffort: '',
        permissionMode: '',
        profileRevision: 0,
        loading: membership != null,
        saving: false,
      ),
      trace: trace,
    );
    if (membership == null) {
      _clearAssistantProfile();
      return;
    }
    final profile = await _controller.clientConversationController
        .membershipProfile(membership.id);
    final selected =
        _controller.clientConversationController.selectedConversation;
    if (selected == null || selected.id != conversation.id) {
      return;
    }
    _assistantProfile = profile == null
        ? null
        : Map<String, dynamic>.unmodifiable(profile);
    _assistantProfileConversationId = conversation.id;
    _assistantProfileMembershipId = membership.id;
    var modelId = (profile?['preferredModel'] ?? '').toString().trim();
    var effort = (profile?['preferredReasoningEffort'] ?? '').toString().trim();
    final rawStoredPerm = (profile?['preferredPermissionMode'] ?? '')
        .toString();
    var permissionMode = _assistantPermissionMode(agentId, rawStoredPerm);
    final sourceId = (profile?['preferredSourceId'] ?? '').toString().trim();
    if (modelId.isEmpty && agentId.isNotEmpty) {
      final inherited = _resolveInheritedAssistantDefaults(agentId);
      if (inherited.modelId.isNotEmpty) {
        modelId = inherited.modelId;
        if (effort.isEmpty) effort = inherited.reasoningEffort;
        if (rawStoredPerm.trim().isEmpty && permissionMode.isNotEmpty) {
          // Persist the inherited defaults once so backend DB becomes the
          // single durable source of truth.
        }
        unawaited(
          _persistInheritedAssistantProfileIfUnset(
            conversationId: conversation.id,
            membershipId: membership.id,
            agentId: agentId,
            profile: profile,
            modelId: modelId,
            reasoningEffort: effort,
            permissionMode: permissionMode,
          ),
        );
      }
    }
    _projection.setAssistantProfile(
      AcativaAssistantProjection(
        conversationId: conversation.id,
        membershipId: membership.id,
        agentId: agentId,
        modelId: modelId,
        reasoningEffort: effort,
        permissionMode: permissionMode,
        sourceId: sourceId,
        profileRevision: (profile?['revision'] as num?)?.toInt() ?? 0,
        loading: false,
        saving: false,
      ),
      trace: trace,
    );
  }

  ({String modelId, String reasoningEffort}) _resolveInheritedAssistantDefaults(
    String agentId,
  ) {
    // Inherit only from persisted Acativa actor assignments (never auto-bind
    // the first catalog model when an agent has zero persisted configuration).
    final assignments =
        _projection.current.acativa.inspection?.assignments ?? const <Never>[];
    for (final item in assignments) {
      if (item.agentId.trim() == agentId && item.modelId.trim().isNotEmpty) {
        return (
          modelId: item.modelId.trim(),
          reasoningEffort: item.reasoningEffort.trim(),
        );
      }
    }
    return (modelId: '', reasoningEffort: '');
  }

  Future<void> _persistInheritedAssistantProfileIfUnset({
    required String conversationId,
    required String membershipId,
    required String agentId,
    required Map<String, dynamic>? profile,
    required String modelId,
    required String reasoningEffort,
    required String permissionMode,
  }) async {
    if (modelId.trim().isEmpty) return;
    final controller = _controller.clientConversationController;
    final current = controller.selectedConversation;
    if (current == null || current.id != conversationId) return;
    final effectiveProfile = profile ?? const <String, dynamic>{'revision': 0};
    if ((effectiveProfile['preferredModel'] ?? '')
        .toString()
        .trim()
        .isNotEmpty) {
      return;
    }
    try {
      final rawEnv = (effectiveProfile['preferredEnvironment'] ?? '')
          .toString()
          .trim();
      final rawSource = (effectiveProfile['preferredSourceId'] ?? '')
          .toString()
          .trim();
      await controller.updateMembershipProfileIntent(
        membershipId: membershipId,
        expectedRevision: (effectiveProfile['revision'] as num?)?.toInt() ?? 0,
        intent: {
          'requiredCapabilities': _profileStringList(
            effectiveProfile['requiredCapabilities'],
          ),
          'preferredCapabilities': _profileStringList(
            effectiveProfile['preferredCapabilities'],
          ),
          'skillReferences': _profileStringList(
            effectiveProfile['skillReferences'],
          ),
          'preferredModel': modelId.trim(),
          'preferredReasoningEffort': reasoningEffort.trim().isEmpty
              ? null
              : reasoningEffort.trim(),
          'preferredEnvironment': rawEnv.isEmpty ? null : rawEnv,
          'preferredPermissionMode': _persistedPermissionMode(
            agentId: agentId,
            requested: permissionMode.trim().isEmpty ? null : permissionMode,
            profile: effectiveProfile,
          ),
          'preferredSourceId': rawSource.isEmpty ? null : rawSource,
        },
      );
      await _loadAssistantProfile(trace: null);
    } on Object {
      // Concurrent update already populated the profile.
    }
  }

  /// Resolve the persisted permission mode against the agent's executable
  /// modes: an unsupported stored value falls back to empty rather than being
  /// displayed or re-persisted as applied.
  String _assistantPermissionMode(String agentId, String stored) {
    final modes = _projection.callableAgent(agentId)?.permissionModes;
    if (modes == null || modes.isEmpty) {
      return '';
    }
    final trimmed = stored.trim();
    if (trimmed.isEmpty) {
      return modes.first;
    }
    return modes.contains(trimmed) ? trimmed : '';
  }

  Future<bool> _updateAssistantProfile({
    required String agentId,
    required String modelId,
    required String reasoningEffort,
    String? permissionMode,
    String? sourceId,
    TraceContext? trace,
    bool emitCompletion = true,
  }) async {
    final normalizedAgentId = agentId.trim();
    final controller = _controller.clientConversationController;
    final conversation = controller.selectedConversation;
    if (conversation == null || normalizedAgentId.isEmpty) {
      effects.add(
        AcativaActionRejected('acativa_assistant_required', trace: trace),
      );
      return false;
    }
    _projection.setAssistantProfile(
      _projection.current.acativa.assistant.copyWith(saving: true),
      trace: trace,
    );
    var membership = _membershipForAgent(conversation, normalizedAgentId);
    if (membership == null) {
      final agent = _projection.callableAgent(normalizedAgentId);
      final joined = await controller.ensureSelectedAgentMembership(
        agentId: normalizedAgentId,
        displayName: agent?.displayName ?? normalizedAgentId,
      );
      if (!joined) {
        _rejectProfileUpdate('acativa_membership_unavailable', trace);
        return false;
      }
      final refreshed = controller.selectedConversation;
      if (refreshed == null || refreshed.id != conversation.id) {
        _rejectProfileUpdate('acativa_conversation_changed', trace);
        return false;
      }
      membership = _membershipForAgent(refreshed, normalizedAgentId);
    }
    if (membership == null ||
        !await controller.setSelectedAssistantMembership(membership.id)) {
      _rejectProfileUpdate('acativa_assistant_unavailable', trace);
      return false;
    }
    var profile =
        _assistantProfileConversationId == conversation.id &&
            _assistantProfileMembershipId == membership.id
        ? _assistantProfile
        : null;
    profile ??= await controller.membershipProfile(membership.id);
    profile ??= const <String, dynamic>{'revision': 0};
    final rawEnv = (profile['preferredEnvironment'] ?? '').toString().trim();
    final resolvedSourceId =
        (sourceId ?? (profile['preferredSourceId'] ?? '').toString()).trim();
    await controller.updateMembershipProfileIntent(
      membershipId: membership.id,
      expectedRevision: (profile['revision'] as num?)?.toInt() ?? 0,
      intent: {
        'requiredCapabilities': _profileStringList(
          profile['requiredCapabilities'],
        ),
        'preferredCapabilities': _profileStringList(
          profile['preferredCapabilities'],
        ),
        'skillReferences': _profileStringList(profile['skillReferences']),
        'preferredModel': modelId.trim().isEmpty ? null : modelId.trim(),
        'preferredReasoningEffort': reasoningEffort.trim().isEmpty
            ? null
            : reasoningEffort.trim(),
        'preferredEnvironment': rawEnv.isEmpty ? null : rawEnv,
        'preferredPermissionMode': _persistedPermissionMode(
          agentId: normalizedAgentId,
          requested: permissionMode,
          profile: profile,
        ),
        'preferredSourceId': resolvedSourceId.isEmpty ? null : resolvedSourceId,
      },
    );
    await _loadAssistantProfile(trace: trace);
    if (emitCompletion) {
      effects.add(AcativaSaveCompleted(trace: trace));
    }
    return true;
  }

  /// Persist only a mode the agent's adapter can actually execute: an
  /// explicit supported selection wins, an omitted update preserves the
  /// stored value when still valid, and anything else clears the field so an
  /// unsupported mode is never re-persisted as applied.
  String? _persistedPermissionMode({
    required String agentId,
    required String? requested,
    required Map<String, dynamic> profile,
  }) {
    final modes = _projection.callableAgent(agentId)?.permissionModes;
    if (modes == null || modes.isEmpty) {
      return null;
    }
    final candidate =
        (requested ?? (profile['preferredPermissionMode'] ?? '').toString())
            .trim();
    if (candidate.isEmpty) {
      return null;
    }
    return modes.contains(candidate) ? candidate : null;
  }

  void _rejectProfileUpdate(String reasonCode, TraceContext? trace) {
    _projection.setAssistantProfile(
      _projection.current.acativa.assistant.copyWith(saving: false),
      trace: trace,
    );
    effects.add(AcativaActionRejected(reasonCode, trace: trace));
  }

  ClientConversationMembership? _membershipForAgent(
    ClientConversation conversation,
    String agentId,
  ) {
    for (final membership in conversation.activeAgentMemberships) {
      if (membership.principal.agentId == agentId) return membership;
    }
    return null;
  }

  List<String> _profileStringList(Object? value) => value is List
      ? value
            .map((entry) => entry.toString().trim())
            .where((entry) => entry.isNotEmpty)
            .toList(growable: false)
      : const [];

  void _clearAssistantProfile() {
    _assistantProfile = null;
    _assistantProfileConversationId = '';
    _assistantProfileMembershipId = '';
  }

  void _run(
    Future<void> Function() action,
    TraceContext? trace, {
    String reasonCode = 'agents_action_failed',
  }) {
    unawaited(
      Future<void>.microtask(action).catchError((Object _) {
        effects.add(
          reasonCode == 'agents_action_failed'
              ? AgentSelectionRejected(reasonCode, trace: trace)
              : AcativaActionRejected(reasonCode, trace: trace),
        );
      }),
    );
  }
}
