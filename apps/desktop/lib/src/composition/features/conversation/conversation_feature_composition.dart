import 'dart:async';

import 'package:presentation_contract/presentation_contract.dart';

import 'package:licoup/src/application/controller/client_controller.dart';
import 'package:licoup/src/application/features/runtime_control/controller/work_control_controller.dart';
import 'package:licoup/src/composition/renderer_intent_trace.dart';
import 'package:licoup/src/contracts/agent_conversation_attachment.dart';
import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/contracts/conversation_image_byte_reader.dart';
import 'package:licoup/src/contracts/generated/conversation.g.dart';
import 'package:licoup/src/frontend/shared/messaging/conversation_profile_registry.dart';
import 'package:licoup/src/presentation/conversation/conversation_binding.dart';
import 'package:licoup/src/presentation/conversation/conversation_effect.dart';
import 'package:licoup/src/presentation/conversation/conversation_intent.dart';
import 'package:licoup/src/projections/conversation/conversation_projection_producer.dart';

final class ConversationFeatureComposition {
  ConversationFeatureComposition(
    ClientController controller, {
    RendererIntentTraceFactory? beginRendererIntent,
    WorkControlController? workControl,
  }) : _projection = ConversationProjectionProducer(controller),
       _effects = _ConversationEffects() {
    _intents = _ConversationIntents(
      controller,
      _projection,
      _effects,
      beginRendererIntent: beginRendererIntent,
      workControl: workControl,
    );
    binding = ConversationBinding(
      unread: controller.conversationPresentationSignals.unread,
      projection: _projection.projection,
      execution: _projection.execution,
      nativeCatalog: _projection.nativeCatalog,
      canonicalEvents: _projection.canonicalEvents,
      persistentTurns: _projection.persistentTurns,
      composer: _projection.composer,
      attachments: _projection.attachments,
      tabActivity: _projection.tabActivity,
      notifications: _projection.notifications,
      archive: _projection.archive,
      intents: _intents,
      effects: _effects,
    );
  }

  final ConversationProjectionProducer _projection;
  final _ConversationEffects _effects;
  late final _ConversationIntents _intents;
  late final ConversationBinding binding;
  bool _closed = false;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _intents.close();
    await _projection.close();
    await _effects.close();
  }
}

final class _ConversationEffects implements EffectSource<ConversationEffect> {
  final StreamController<ConversationEffect> _controller =
      StreamController<ConversationEffect>.broadcast(sync: true);

  @override
  Stream<ConversationEffect> get effects => _controller.stream;

  void add(ConversationEffect effect) => _controller.add(effect);

  Future<void> close() => _controller.close();
}

final class _ConversationIntents implements IntentSink<ConversationIntent> {
  _ConversationIntents(
    this._controller,
    this._projection,
    this._effects, {
    RendererIntentTraceFactory? beginRendererIntent,
    this.workControl,
  }) : _beginRendererIntent = beginRendererIntent;

  final ClientController _controller;
  final ConversationProjectionProducer _projection;
  final _ConversationEffects _effects;

  /// Projection of the stops this client performs through its existing
  /// conversation cancel control. Null keeps the surface silent.
  final WorkControlController? workControl;
  final RendererIntentTraceFactory? _beginRendererIntent;
  final Map<String, Object> _pendingDraftPosts = {};

  void close() => _controller.providerQuotaController.releasePollingOwner(this);

  @override
  void send(ConversationIntent intent) {
    final trace = resolveRendererIntentTrace(
      intent.trace,
      _beginRendererIntent,
    );
    switch (intent) {
      case LoadRoomRoster(:final conversationId, :final result):
        result.complete(
          _controller.clientConversationController.roomRoster(
            conversationId,
            refreshModels: intent.refreshModels,
          ),
        );
      case ReadRoomBlackboard(:final conversationId, :final result):
        result.complete(
          _controller.clientConversationController.readRoomBlackboard(
            conversationId,
          ),
        );
      case WriteRoomBlackboard(
        :final conversationId,
        :final result,
        :final expectedRevision,
        :final content,
        :final clear,
      ):
        result.complete(
          _controller.clientConversationController.writeRoomBlackboard(
            conversationId,
            expectedRevision: expectedRevision,
            content: content,
            clear: clear,
          ),
        );
      case OpenConversationExecutionView(:final viewId, :final reference):
        _projection.execution.open(viewId, reference, trace: trace);
      case CloseConversationExecutionView(:final viewId):
        _projection.execution.dismiss(viewId, trace: trace);
      case ResolveNativeApproval(:final pendingOperationId, :final allow):
        _run(
          () => _controller.resolveNativeApproval(
            pendingOperationId,
            allow: allow,
          ),
          trace,
          stage: 'native-approval',
        );
      case RefreshConversationCatalog(:final agentId):
        final requestedAgentId = agentId.trim();
        if (requestedAgentId.isNotEmpty) {
          _run(
            () => _controller.ensureAgentBrowseCatalog(requestedAgentId),
            trace,
            stage: 'catalog-prefetch',
          );
          break;
        }
        _run(
          () async {
            final groupId = _controller.groupNativeSessions.conversationId;
            await _controller.clientConversationController.refresh();
            if (groupId.isNotEmpty &&
                _controller.groupNativeSessions.conversationId == groupId) {
              await _controller.refreshGroupConversationSessions();
              return;
            }
            final selectedAgentId = _controller.selectedConversationAgentId
                .trim();
            if (selectedAgentId.isNotEmpty &&
                _controller
                        .clientConversationController
                        .selectedConversation
                        ?.group !=
                    true) {
              await _controller.refreshConversationSessions(selectedAgentId);
            }
          },
          trace,
          stage: 'canonical-refresh',
        );
      case LoadMoreConversationSessions():
        _run(
          () => _controller.loadMoreConversationSessions(
            _controller.selectedConversationAgentId,
          ),
          trace,
          stage: 'catalog-load-more',
        );
      case SelectConversationSession(:final sessionId):
        _controller.clientConversationController.clearSelection();
        _controller.selectConversationSession(sessionId);
      case SelectCanonicalConversation(:final conversationId):
        _controller.exitGroupMemberNativeSession();
        _run(
          () => _controller.clientConversationController.selectConversation(
            conversationId,
          ),
          trace,
          stage: 'canonical-select',
          conversationId: conversationId,
        );
      case ClearCanonicalConversationSelection():
        _controller.clientConversationController.clearSelection();
      case CreateConversationProfile(:final profile):
        _runResult(
          () async {
            final conversationId = await _controller
                .clientConversationController
                .createProfileConversation(
                  profileId: profile.id,
                  displayName: profile.name,
                  agentId: profile.agentId,
                  profileIntent: profile.intent,
                );
            if (conversationId == null) return false;
            addConversationProfile(
              profile.copyWith(conversationId: conversationId),
            );
            return true;
          },
          trace,
          stage: 'profile-create',
          onSuccess: () {
            _effects.add(
              ConversationProfileCreated(
                _controller.clientConversationController.selectedConversationId,
                trace: trace,
              ),
            );
          },
        );
      case CreateCanonicalConversationGroup(:final title, :final members):
        _runResult(
          () => _controller.clientConversationController.createGroup(
            title: title,
            members: members,
          ),
          trace,
          stage: 'canonical-create',
          onSuccess: () {
            _effects.add(
              CanonicalConversationGroupCreated(
                _controller.clientConversationController.selectedConversationId,
                trace: trace,
              ),
            );
          },
        );
      case StartConversationSession():
        if (_controller.selectedConversationAgent == null) return;
        _controller.clientConversationController.clearSelection();
        _controller.startNewConversationSession();
      case LoadEarlierConversationEvents(:final conversationId):
        if (_controller
            .clientConversationController
            .selectedConversationId
            .isNotEmpty) {
          _run(
            () async {
              final owner = _controller.clientConversationController;
              if (owner.selectedConversationId == conversationId) {
                await owner.loadEarlierEvents();
              }
            },
            trace,
            stage: 'canonical-load-earlier',
            conversationId: conversationId,
          );
        } else {
          _run(
            _controller.loadEarlierConversationMessages,
            trace,
            stage: 'native-load-earlier',
          );
        }
      case LoadChildConversationMessages(:final childSessionId, :final earlier):
        _run(
          () => _controller.loadChildConversationMessages(
            childSessionId,
            earlier: earlier,
          ),
          trace,
          stage: 'native-child-messages',
        );
      case PostConversationMessage(
        :final conversationId,
        :final content,
        :final dispatchCanonical,
        :final suppressAssistant,
        :final mentions,
      ):
        _post(
          conversationId,
          content,
          dispatchCanonical,
          suppressAssistant,
          mentions,
          trace,
        );
      case UpdateConversationDraft(
        :final conversationId,
        :final draft,
        :final mention,
      ):
        if (mention != null ||
            _controller.conversationPresentationSignals.composerDraftFor(
                  conversationId,
                ) !=
                draft) {
          _pendingDraftPosts.remove(conversationId);
        }
        _controller.conversationPresentationSignals.replaceComposerDraft(
          conversationId,
          draft,
          mention: mention,
        );
        _projection.publishComposerDraft(trace: trace);
      case CopyConversationText(:final text):
        _run(
          () => _controller.clientClipboardService.writeText(text),
          trace,
          stage: 'copy',
        );
      case AddConversationAttachment(:final conversationId):
        _effects.add(
          ConversationAttachmentSelectionRequested(
            conversationId,
            trace: trace,
          ),
        );
      case PasteConversationAttachment(:final conversationId, :final consumed):
        _runPasteAttachment(conversationId, consumed, trace);
      case StageConversationAttachments(
        :final conversationId,
        :final attachments,
      ):
        _runStageAttachments(conversationId, attachments, trace);
      case SetConversationAttachmentStatus(
        :final conversationId,
        :final statusCode,
      ):
        _setAttachmentStatus(conversationId, statusCode, trace: trace);
      case ClearConversationAttachments(:final conversationId):
        final attachments = _controller.conversationPresentationSignals
            .composerAttachmentsFor(conversationId);
        _controller.conversationPresentationSignals.replaceComposerAttachments(
          conversationId,
          const [],
        );
        _controller.conversationPresentationSignals
            .replaceComposerAttachmentStatus(conversationId, '');
        _releaseAttachments(attachments);
        _projection.cacheAttachmentBytes(
          const <String, List<int>>{},
          trace: trace,
        );
        _projection.publishLocalChange(trace: trace);
      case SelectConversationModel(:final model):
        _controller.selectConversationModel(model);
        _projection.publishLocalChange(trace: trace);
      case SelectConversationReasoningEffort(:final effort):
        _controller.selectConversationReasoningEffort(effort);
        _projection.publishLocalChange(trace: trace);
      case SelectConversationPermissionMode(:final mode):
        _controller.selectConversationPermissionMode(mode);
        _projection.publishLocalChange(trace: trace);
      case SelectConversationLicoProfile(:final profile):
        _controller.selectConversationLicoProfile(profile);
        _projection.publishLocalChange(trace: trace);
      case RetryConversationPermission(:final remember):
        _runResult(
          () => _controller.retryDeniedConversationTurn(remember: remember),
          trace,
          stage: 'permission-retry',
        );
      case DismissConversationPermission():
        _controller.dismissDeniedConversationTurn();
        _projection.publishLocalChange(trace: trace);
      case AuthorizeConversationRuntime():
        _run(
          _controller.authorizeSelectedConversationRuntime,
          trace,
          stage: 'runtime-authorize',
        );
      case CopyConversationFailure(:final content):
        _run(
          () => _controller.clientClipboardService.writeText(content),
          trace,
          stage: 'failure-copy',
        );
      case ReplaceConversationAttachments(
        :final conversationId,
        :final attachments,
        :final statusCode,
      ):
        _controller.conversationPresentationSignals.replaceComposerAttachments(
          conversationId,
          attachments,
        );
        _controller.conversationPresentationSignals
            .replaceComposerAttachmentStatus(conversationId, statusCode);
        _projection.publishLocalChange(trace: trace);
      case RemoveConversationAttachment(
        :final conversationId,
        :final attachmentId,
      ):
        final current = _controller.conversationPresentationSignals
            .composerAttachmentsFor(conversationId);
        final removed = current
            .where((attachment) => attachment.id == attachmentId)
            .toList(growable: false);
        _controller.conversationPresentationSignals.replaceComposerAttachments(
          conversationId,
          current
              .where((attachment) => attachment.id != attachmentId)
              .toList(growable: false),
        );
        unawaited(
          _controller.conversationAttachmentRelease.releaseAttachments(removed),
        );
        _projection.publishLocalChange(trace: trace);
      case RetryConversationDispatch(
        :final conversationId,
        :final membershipId,
      ):
        if (_controller.clientConversationController.selectedConversationId ==
            conversationId) {
          _runResult(
            () => _controller.clientConversationController.retryMessage(
              membershipId,
            ),
            trace,
            stage: 'canonical-retry',
            conversationId: conversationId,
          );
        } else {
          _runResult(
            () => _controller.retryDeniedConversationTurn(),
            trace,
            stage: 'native-retry',
            conversationId: conversationId,
          );
        }
      case DismissConversationFailure():
        _controller.dismissDeniedConversationTurn();
        _projection.publishLocalChange(trace: trace);
      case InterruptConversationTurn(
        :final conversationId,
        :final membershipId,
      ):
        if (_controller.clientConversationController.selectedConversationId ==
            conversationId) {
          _run(
            () async {
              await _projection.cancelGroupTurn(membershipId);
              workControl?.recordStopOutcome(ok: true);
            },
            trace,
            stage: 'canonical-cancel',
            conversationId: conversationId,
          );
        } else {
          _run(
            () async {
              await _controller.cancelActiveConversationTurn();
              final failure = _controller.lastError.trim();
              workControl?.recordStopOutcome(
                ok: failure.isEmpty,
                failureCode: failure,
              );
            },
            trace,
            stage: 'native-cancel',
            conversationId: conversationId,
          );
        }
      case RetryCanonicalConversationMessage(:final eventId):
        _runResult(
          () => _controller.clientConversationController.retryMessage(eventId),
          trace,
          stage: 'canonical-retry',
        );
      case DeleteCanonicalConversationMessage(:final eventId):
        _runResult(
          () => _controller.clientConversationController.deleteMessage(eventId),
          trace,
          stage: 'canonical-delete',
        );
      case ArchiveAndReopenConversation():
        _runResult(
          _controller.clientConversationController.archiveAndReopenSelected,
          trace,
          stage: 'canonical-archive',
        );
      case RefreshCanonicalAssistantProfile():
        _run(
          _projection.refreshCanonicalAssistantProfile,
          trace,
          stage: 'assistant-profile-refresh',
        );
      case SurfaceConversationFailure(
        :final stage,
        :final reasonCode,
        :final conversationId,
      ):
        _controller.clientConversationController.surfaceFailure(
          stage,
          reasonCode,
          conversationId: conversationId,
        );
        _projection.publishLocalChange(trace: trace);
      case EnsureCanonicalAgentMembership(:final agentId, :final displayName):
        _runResult(
          () => _controller.clientConversationController
              .ensureSelectedAgentMembership(
                agentId: agentId,
                displayName: displayName,
              ),
          trace,
          stage: 'member-add',
        );
      case SetCanonicalAssistantMembership(:final membershipId):
        _runResult(
          () => _controller.clientConversationController
              .setSelectedAssistantMembership(membershipId),
          trace,
          stage: 'assistant-set',
        );
      case SetCanonicalStrategyRevision(:final revision):
        _runResult(
          () => _controller.clientConversationController
              .setSelectedStrategyRevision(revision),
          trace,
          stage: 'strategy-set',
          onSuccess: () {
            unawaited(_projection.refreshCanonicalAssistantProfile());
            unawaited(_projection.refreshCanonicalStrategyProjection());
          },
        );
      case SetCanonicalConversationPinned(:final conversationId, :final pinned):
        _run(
          () => _controller.clientConversationController.setPinned(
            conversationId,
            pinned,
          ),
          trace,
          stage: 'canonical-pin',
          conversationId: conversationId,
        );
      case SetCanonicalConversationSurfaceAttached(:final attached):
        attached
            ? _controller.providerQuotaController.acquirePollingOwner(this)
            : _controller.providerQuotaController.releasePollingOwner(this);
      case SetConversationTabActive(:final active):
        if (active) {
          _controller.acknowledgeConversationTabWorkFinished(
            _controller.selectedConversationAgentId,
          );
        }
      case ArchiveConversation(:final conversationId):
        _runResult(
          () => _controller.clientConversationController.archiveConversation(
            conversationId,
          ),
          trace,
          stage: 'archive',
          conversationId: conversationId,
        );
      case RestoreConversation(:final conversationId):
        _runResult(
          () => _controller.clientConversationController.restoreArchived(
            conversationId,
          ),
          trace,
          stage: 'restore',
          conversationId: conversationId,
        );
      case BackupAllNativeConversations(
        :final sourceAgentId,
        :final destination,
      ):
        _runArchive(
          () => _controller.archiveAllConversations(
            sourceAgentId: sourceAgentId,
            path: destination,
          ),
          trace,
        );
      case ExecuteContinuousAssistantCommand(
        :final conversationId,
        :final command,
        :final goalId,
      ):
        _run(
          () =>
              _controller.clientConversationController.executeContinuityCommand(
                conversationId: conversationId,
                command: ContinuityCommand.fromWire(command),
                goalId: goalId,
              ),
          trace,
          stage: 'continuity-command',
          conversationId: conversationId,
        );
      case ActivateContinuityCompletionNotice(:final notificationId):
        _run(
          () => _controller.clientConversationController
              .activateCompletionNotice(notificationId: notificationId),
          trace,
          stage: 'continuity-notice',
        );
      case BackupNativeConversationsByExactKeyword(
        :final query,
        :final sourceAgentId,
        :final destination,
      ):
        _controller.archiveQueryDraft = query;
        _runArchive(
          () => _controller.archiveConversationExactKeyword(
            query: query,
            sourceAgentId: sourceAgentId,
            path: destination,
          ),
          trace,
        );
    }
  }

  void _runPasteAttachment(
    String conversationId,
    Completer<bool>? consumed,
    TraceContext? trace,
  ) {
    void completeConsumed(bool value) {
      if (consumed != null && !consumed.isCompleted) {
        consumed.complete(value);
      }
    }

    unawaited(
      () async {
        final result = await _controller.clientClipboardService
            .readImageAttachment();
        completeConsumed(result.consumed);
        if (!result.consumed) return;
        final attachment = result.attachment;
        if (!result.succeeded || attachment == null) {
          _setAttachmentStatus(
            conversationId,
            result.failureCode,
            trace: trace,
          );
          return;
        }
        await _stageAttachments(conversationId, [attachment], trace);
      }().catchError((Object _) {
        completeConsumed(false);
        _setAttachmentStatus(
          conversationId,
          conversationAttachmentStatusFailed,
          trace: trace,
        );
      }),
    );
  }

  void _runStageAttachments(
    String conversationId,
    List<ConversationAttachment> attachments,
    TraceContext? trace,
  ) {
    unawaited(
      _stageAttachments(conversationId, attachments, trace).catchError((
        Object _,
      ) {
        _setAttachmentStatus(
          conversationId,
          conversationAttachmentStatusFailed,
          trace: trace,
        );
      }),
    );
  }

  Future<void> _stageAttachments(
    String conversationId,
    List<ConversationAttachment> additions,
    TraceContext? trace,
  ) async {
    final current = _controller.conversationPresentationSignals
        .composerAttachmentsFor(conversationId);
    Future<void> reject(String code) async {
      await _controller.conversationAttachmentRelease.releaseAttachments(
        additions,
      );
      _setAttachmentStatus(conversationId, code, trace: trace);
    }

    if (current.length + additions.length > maxConversationImageAttachments) {
      await reject(conversationAttachmentStatusLimit);
      return;
    }
    var totalBytes = 0;
    final bytesById = <String, List<int>>{};
    for (final attachment in [...current, ...additions]) {
      final read = await _controller.conversationImageByteReader.read(
        localPath: attachment.path,
        mediaType: attachment.mediaType,
      );
      if (!read.succeeded) {
        await reject(read.failureCode);
        return;
      }
      final bytes = read.bytes!;
      totalBytes += bytes.length;
      bytesById[attachment.id] = bytes;
      if (totalBytes > maxConversationImageBytesTotal) {
        await reject(conversationAttachmentFailureSizeLimit);
        return;
      }
    }
    _controller.conversationPresentationSignals.replaceComposerAttachments(
      conversationId,
      [...current, ...additions],
    );
    _projection.cacheAttachmentBytes(bytesById, trace: trace);
    _setAttachmentStatus(conversationId, '', trace: trace);
  }

  void _setAttachmentStatus(
    String conversationId,
    String code, {
    TraceContext? trace,
  }) {
    _controller.conversationPresentationSignals.replaceComposerAttachmentStatus(
      conversationId,
      code,
    );
    _projection.publishLocalChange(trace: trace);
  }

  void _runArchive(
    Future<void> Function() action,
    TraceContext? trace, {
    String conversationId = '',
  }) {
    final origin = _originConversationId(conversationId);
    _projection.publishLocalChange(trace: trace);
    unawaited(
      action()
          .catchError((Object _) {
            _reject(trace, 'native-archive', origin);
          })
          .whenComplete(() {
            _projection.publishLocalChange(trace: trace);
          }),
    );
  }

  void _post(
    String conversationId,
    String content,
    bool dispatchCanonical,
    bool suppressAssistant,
    List<RoomMention> mentions,
    TraceContext? trace,
  ) {
    final signals = _controller.conversationPresentationSignals;
    final canonicalId =
        _controller.clientConversationController.selectedConversationId;
    final canonical =
        canonicalId.isNotEmpty && !_controller.viewingGroupMemberNativeSession;
    final scope = canonical
        ? 'group:$canonicalId'
        : _controller.conversationComposerScopeKey;
    final stage = canonical ? 'canonical-send' : 'native-send';
    if (scope.isEmpty || conversationId != scope) {
      _reject(trace, stage, conversationId);
      return;
    }
    final attachments = signals.composerAttachmentsFor(scope);
    final draft = signals.composerDraftFor(scope);
    // Sticker actions post independently of the text currently being edited.
    final submittingDraft = draft.trim() == content.trim();
    final request = Object();
    if (submittingDraft) {
      if (_pendingDraftPosts.containsKey(scope)) return;
      _pendingDraftPosts[scope] = request;
    }

    void finish({required bool accepted}) {
      if (identical(_pendingDraftPosts[scope], request)) {
        _pendingDraftPosts.remove(scope);
        if (accepted && signals.composerDraftFor(scope) == draft) {
          signals.replaceComposerDraft(scope, '');
        }
      }
    }

    void accepted() {
      finish(accepted: true);
      if (canonical &&
          attachments.isNotEmpty &&
          identical(signals.composerAttachmentsFor(scope), attachments)) {
        signals.replaceComposerAttachments(scope, const []);
        signals.replaceComposerAttachmentStatus(scope, '');
        _releaseAttachments(attachments);
        if (_projection.composer.current.conversationId == scope) {
          _projection.cacheAttachmentBytes(const {}, trace: trace);
        }
      }
      _projection.publishComposerDraft(trace: trace);
    }

    _runResult(
      () async {
        try {
          return canonical
              ? await _controller.clientConversationController.postMessage(
                  content,
                  dispatch: dispatchCanonical,
                  mentions: mentions,
                  suppressAssistant: suppressAssistant,
                  attachments: attachments,
                  onAccepted: accepted,
                )
              : await _controller.sendConversationMessage(
                  content,
                  attachmentOverride: attachments,
                  onAccepted: accepted,
                );
        } finally {
          finish(accepted: false);
        }
      },
      trace,
      stage: stage,
      conversationId: canonical ? canonicalId : scope,
    );
  }

  void _releaseAttachments(List<ConversationAttachment> attachments) {
    if (attachments.isEmpty) return;
    unawaited(() async {
      try {
        await _controller.conversationAttachmentRelease.releaseAttachments(
          attachments,
        );
      } on Object {
        // Staging cleanup must not turn a committed send or an explicit clear
        // into a failed Conversation action. Semantic state is already clear.
      }
    }());
  }

  void _run(
    Future<void> Function() action,
    TraceContext? trace, {
    required String stage,
    String conversationId = '',
  }) {
    final origin = _originConversationId(conversationId);
    unawaited(() async {
      try {
        final pending = action();
        _projection.publishLocalChange(trace: trace);
        await pending;
        _projection.publishLocalChange(trace: trace);
      } on Object {
        _reject(trace, stage, origin);
      }
    }());
  }

  void _runResult(
    Future<bool> Function() action,
    TraceContext? trace, {
    required String stage,
    String conversationId = '',
    void Function()? onSuccess,
  }) {
    final origin = _originConversationId(conversationId);
    unawaited(() async {
      try {
        final pending = action();
        _projection.publishLocalChange(trace: trace);
        final ok = await pending;
        if (ok) {
          onSuccess?.call();
          _projection.publishLocalChange(trace: trace);
        } else {
          _reject(trace, stage, origin);
        }
      } on Object {
        _reject(trace, stage, origin);
      }
    }());
  }

  /// Pins a rejection to the Conversation the intent targeted. The origin is
  /// captured when the intent is dispatched, so an asynchronous failure is
  /// never attributed to whatever Conversation is selected when it lands.
  String _originConversationId(String explicit) {
    final trimmed = explicit.trim();
    if (trimmed.isNotEmpty) return trimmed;
    final canonical = _controller
        .clientConversationController
        .selectedConversationId
        .trim();
    if (canonical.isNotEmpty) return canonical;
    return _projection.projection.current.conversationId;
  }

  void _reject(TraceContext? trace, String stage, String conversationId) {
    _effects.add(
      ConversationActionRejected(
        conversationId: conversationId,
        stage: stage,
        reasonCode: 'conversation_action_failed',
        trace: trace,
      ),
    );
  }
}
