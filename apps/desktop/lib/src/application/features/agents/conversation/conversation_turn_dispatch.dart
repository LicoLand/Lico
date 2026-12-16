part of 'conversation_message_controller.dart';

extension _ConversationTurnDispatch on AgentConversationMessageController {
  Future<bool> _sendConversationTurn(
    ConversationQueuedTurn initialTurn, {
    void Function()? onAccepted,
  }) async {
    var queuedTurn = initialTurn;
    final conversationOwnerAgentId =
        queuedTurn.conversationOwnerAgentId.trim().isEmpty
        ? queuedTurn.agent.target
        : queuedTurn.conversationOwnerAgentId.trim();
    final messageText = queuedTurn.text;
    final selectedSession = queuedTurn.session;
    final unread = conversationPresentationSignals.unread;
    final direct = queuedTurn.groupId.isEmpty;
    final prior = queuedTurn.nativeSessionId.isEmpty
        ? null
        : conversationSessionsByAgent[conversationOwnerAgentId]
                  ?.where(
                    (item) =>
                        item.nativeSessionId == queuedTurn.nativeSessionId,
                  )
                  .firstOrNull ??
              selectedSession;
    final before = prior?.unreadMessageTotal ?? 0;
    var engaged = false;
    void engagePrompt(String nativeId) {
      if (!direct || engaged || nativeId.isEmpty) return;
      final id = prior?.id ?? nativeId;
      engaged = true;
      // The native history total counts projected messages, including the
      // prompt. Freeze just past our own message if the user leaves now.
      unread.engage(id, before + 1);
    }

    engagePrompt(queuedTurn.nativeSessionId);
    var completedSuccessfully = false;
    _sendingScopeKey = queuedTurn.scopeKey;
    _sendGeneration++;
    _sendCompleted = false;
    isSendingConversationMessage = true;
    conversationTurnCancellationRequested = false;
    sendingConversationAgentId = queuedTurn.agent.target;
    sendingConversationSessionId = selectedSession?.id.trim() ?? '';
    sendingConversationNativeSessionId = queuedTurn.nativeSessionId;
    sendingConversationTurnId = '';
    _clearPersistentTurn();
    var firstTerminalFailureCode = '';

    statusCaption = 'Agent chat';
    agentWorkspaceNotifyActiveConversationChanged();
    agentWorkspaceNotifyStateChanged();
    conversationAttentionContextChanged();
    try {
      while (true) {
        final agent = queuedTurn.agent;
        sendingConversationAgentId = agent.target;
        sendingConversationSessionId = selectedSession?.id.trim() ?? '';
        sendingConversationNativeSessionId = queuedTurn.nativeSessionId;
        sendingConversationTurnId = '';
        _clearPersistentTurn();
        lastError = '';
        setConversationTabActivity(
          agent.target,
          AgentConversationTabActivity.none,
        );
        agentWorkspaceSetLocalizedStatusMessage(
          'Sending the message through the ${agent.label} runtime adapter.',
          'Sending the message through the ${agent.label} runtime adapter.',
        );
        statusCaption = 'Agent chat';
        agentWorkspaceNotifyStateChanged();
        final sessionId = queuedTurn.nativeSessionId;
        final workingDirectory = queuedTurn.workingDirectory;
        late final Map<String, dynamic> result;
        var streamedText = '';
        final streamedTextByParticipant = <String, String>{};
        Map<String, dynamic>? terminalResult;
        var conflictingTerminal = false;
        await for (final event in conversationGateway.sendStreaming(
          agentId: agent.target,
          text: messageText,
          sessionId: sessionId,
          bind: AgentDispatchBind(
            sessionPath: selectedSession?.sourcePath ?? '',
            workingDirectory: workingDirectory,
            binaryPath: agent.binaryPath ?? '',
            model: queuedTurn.model,
            reasoningEffort: queuedTurn.reasoningEffort,
            licoProfile: queuedTurn.licoProfile,
            acceptanceMode: '',
            // The composer's explicit selection is the user's own decision;
            // empty keeps the agent's interactive default so native requests
            // are never auto-allowed without that choice.
            permissionMode: queuedTurn.permissionMode,
            allowedTools: queuedTurn.allowedTools,
            runtimeConnection: agent.runtimeConnection,
          ),
          attachments: queuedTurn.attachments,
        )) {
          // Closing the UI only detaches its projection. The native host
          // still owns this turn and must keep draining it to completion.
          // Returning here would cancel the Dart subscription and close the
          // transport that carries the already accepted Agent work.
          final terminalTransition = event.payload['terminalTransition'];
          if (terminalTransition is Map &&
              terminalTransition['kind'] == 'failed') {
            conflictingTerminal = true;
          }
          if (event.kind == 'dispatch.turn.completed' ||
              event.kind == 'dispatch.turn.failed') {
            conflictingTerminal |=
                terminalResult != null || event.kind == 'dispatch.turn.failed';
            terminalResult = Map<String, dynamic>.from(event.payload);
          }
          if (agentWorkspaceDisposed) continue;
          _capturePersistentTurn(event);
          final eventSessionId = event.sessionId.trim();
          final eventTurnId = event.turnId.trim();
          if (eventSessionId.isNotEmpty) {
            sendingConversationNativeSessionId = eventSessionId;
            engagePrompt(eventSessionId);
          }
          if (eventTurnId.isNotEmpty) {
            sendingConversationTurnId = eventTurnId;
          }
          // Session-only frames would give every turn the same message IDs.
          // Keep the fallback local to presentation, never native controls.
          final projectionEvent =
              eventTurnId.isEmpty && _persistentTurnHandle.isEmpty
              ? AgentDispatchEvent(
                  kind: event.kind,
                  sessionId: event.sessionId,
                  turnId: sendingConversationTurnId.isEmpty
                      ? 'submission:${queuedTurn.submissionId}'
                      : sendingConversationTurnId,
                  payload: event.payload,
                )
              : event;
          conversationApplyDelta(
            scopeKey: queuedTurn.scopeKey,
            event: projectionEvent,
            participantAgentId: agent.target,
            participantLabel: queuedTurn.participantLabel,
            participantRole: queuedTurn.participantRole,
          );
          if (terminalTransition is Map) {
            final terminalKind = (terminalTransition['kind'] ?? '').toString();
            if (terminalKind == 'failed') {
              final code = (terminalTransition['code'] ?? '').toString().trim();
              if (firstTerminalFailureCode.isEmpty && code.isNotEmpty) {
                firstTerminalFailureCode = code;
              }
            }
          }
          if (onAccepted != null &&
              (event.kind == 'agent.turn.accepted' ||
                  event.kind == 'agent.turn.processing' ||
                  event.kind == 'agent.turn.started' ||
                  event.kind == 'agent.message.chunk' ||
                  event.kind == 'agent.message.completed')) {
            onAccepted();
            onAccepted = null;
          }
          if (event.kind == 'dispatch.turn.bound' ||
              event.kind == 'agent.turn.accepted' ||
              event.kind == 'agent.turn.processing') {
            continue;
          }
          if (event.kind == 'agent.message.chunk' ||
              event.kind == 'agent.message.completed') {
            final chunk = (event.payload['text'] ?? '').toString();
            if (chunk.isNotEmpty) {
              final participantAgentId =
                  (event.payload['participantAgentId'] ?? agent.target)
                      .toString()
                      .trim();
              final participantRole =
                  (event.payload['participantRole'] ??
                          queuedTurn.participantRole)
                      .toString()
                      .trim();
              final participantKey =
                  '$participantAgentId\u0000$participantRole\u0000${(event.payload['messageUnit'] ?? '').toString().trim()}';
              final participantText =
                  ConversationRuntimeResultPolicy.mergeProgressiveText(
                    streamedTextByParticipant[participantKey] ?? '',
                    chunk,
                    completed: event.kind == 'agent.message.completed',
                  );
              streamedTextByParticipant[participantKey] = participantText;
              if (participantAgentId == agent.target) {
                streamedText = participantText;
              }
            }
          } else if (event.kind == 'permission.denied') {
            final toolName = (event.payload['toolName'] ?? '')
                .toString()
                .trim();
            if (toolName.isNotEmpty) {
              pendingPermissionRetryAgentId = agent.target;
              pendingPermissionRetryTool = toolName;
              pendingPermissionRetryText = queuedTurn.text;
              pendingPermissionRetryAttachments = queuedTurn.attachments;
            }
          } else if (event.kind == 'agent.approval.needed') {
            await conversationHandleNativeApprovalNeeded(
              agentId: agent.target,
              event: event,
            );
          } else if (event.kind == 'dispatch.turn.completed' ||
              event.kind == 'dispatch.turn.failed') {
            final raw = event.payload;
            final ok = raw['ok'] == true;
            // Defer lifecycle `failed` until quota fallback is ruled out so a
            // later Daily Conversation capsule can still advance the turn.
            final nested = raw['error'];
            final rawCode = nested is Map
                ? (nested['code'] ?? '')
                : (raw['code'] ?? '');
            if (!ok && firstTerminalFailureCode.isEmpty) {
              firstTerminalFailureCode = rawCode.toString().trim();
            }
            if (ok && streamedText.trim().isEmpty) {
              final terminalText = (raw['text'] ?? '').toString().trim();
              if (terminalText.isNotEmpty) {
                streamedText = terminalText;
              }
            }
          }
        }
        result =
            terminalResult ??
            const <String, dynamic>{
              'ok': false,
              'code': 'dispatch_stream_incomplete',
            };
        final returnedSessionId =
            (result['nativeSessionId'] ??
                    result['threadId'] ??
                    result['sessionId'] ??
                    '')
                .toString()
                .trim();
        if (agentWorkspaceDisposed) {
          return !conflictingTerminal &&
              result['ok'] == true &&
              returnedSessionId.isNotEmpty &&
              (sessionId.isEmpty || returnedSessionId == sessionId) &&
              ConversationRuntimeResultPolicy.effectiveSettingsMatch(
                result,
                requestedModel: queuedTurn.model,
                requestedReasoningEffort: queuedTurn.reasoningEffort,
              );
        }
        if (returnedSessionId.isNotEmpty) {
          sendingConversationNativeSessionId = returnedSessionId;
        }
        if (result['ok'] == true) {
          if (returnedSessionId.isEmpty) {
            if (sessionId.isNotEmpty &&
                conversationComposerScopeKey == queuedTurn.scopeKey) {
              conversationMarkNativeSessionPending(agent.target, sessionId);
            }
            lastError = 'native_session_id_missing_from_result';
            recordConversationTabSendOutcome(
              agentId: agent.target,
              ok: false,
              failureCode: lastError,
            );
            agentWorkspaceSetLocalizedStatusMessage(
              '${agent.label} did not return a native session ID. The result was rejected.',
              '${agent.label} did not return a native session ID. The result was rejected.',
            );
            statusCaption = 'Agent chat';
            break;
          }
          if (sessionId.isNotEmpty && returnedSessionId != sessionId) {
            if (conversationComposerScopeKey == queuedTurn.scopeKey) {
              setSelectedConversationSessionId(
                agent.target,
                conversationSessionLoadFailedSelectionId,
              );
            }
            lastError = 'native_session_id_mismatch';
            recordConversationTabSendOutcome(
              agentId: agent.target,
              ok: false,
              failureCode: lastError,
            );
            agentWorkspaceSetLocalizedStatusMessage(
              '${agent.label} returned a different native session. The result was rejected.',
              '${agent.label} returned a different native session. The result was rejected.',
            );
            statusCaption = 'Agent chat';
            break;
          }
          if (!ConversationRuntimeResultPolicy.effectiveSettingsMatch(
            result,
            requestedModel: queuedTurn.model,
            requestedReasoningEffort: queuedTurn.reasoningEffort,
          )) {
            if (conversationComposerScopeKey == queuedTurn.scopeKey) {
              conversationMarkNativeSessionPending(
                agent.target,
                returnedSessionId,
              );
            }
            lastError = 'native_effective_settings_mismatch';
            recordConversationTabSendOutcome(
              agentId: agent.target,
              ok: false,
              failureCode: lastError,
            );
            agentWorkspaceSetLocalizedStatusMessage(
              '${agent.label} did not confirm the requested native model settings. The result was rejected.',
              '${agent.label} did not confirm the requested native model settings. The result was rejected.',
            );
            statusCaption = 'Agent chat';
            break;
          }
        }
        if (result['ok'] != true) {
          final clientError = ConversationRuntimeResultPolicy.clientError(
            result,
          );
          lastError = ConversationRuntimeResultPolicy.surfacedFailureCode(
            result,
          );
          recordConversationTabSendOutcome(
            agentId: agent.target,
            ok: false,
            result: result,
            failureCode: lastError,
          );
          if (ConversationRuntimeResultPolicy.outcomeMayBeUnknown(
            clientError,
          )) {
            if (sessionId.isNotEmpty &&
                conversationComposerScopeKey == queuedTurn.scopeKey) {
              conversationMarkNativeSessionPending(agent.target, sessionId);
            }
          }
          final localized = ClientApplicationStrings.forPreference(
            'system',
          ).conversationClientError(clientError);
          agentWorkspaceSetLocalizedStatusMessage(localized, localized);
          statusCaption = 'Agent chat';
          break;
        }
        engagePrompt(returnedSessionId);
        onAccepted?.call();
        if (agentWorkspaceDisposed) return true;
        recordConversationTabSendOutcome(agentId: agent.target, ok: true);
        agentWorkspaceSetLocalizedStatusMessage(
          'Sent the message through the ${agent.label} runtime adapter.',
          'Sent the message through the ${agent.label} runtime adapter.',
        );

        // The streamed turn is authoritative for immediate interaction. Keep
        // it selected and usable, then reconcile provider history in the
        // background once the runtime has finished persisting its transcript.
        final projectionSaved = await conversationCommitTurnBoundNativeReadback(
          agentId: conversationOwnerAgentId,
          originatingScope: queuedTurn.scopeKey,
          originatingGroupId: queuedTurn.groupId,
          originatingSession: selectedSession,
          nativeSessionId: returnedSessionId,
          messages: conversationStateHolder.messagesFor(queuedTurn.scopeKey),
          mergeWithSelectedSession: sessionId.isNotEmpty,
          workingDirectory: workingDirectory,
          sourcePath: selectedSession?.sourcePath.trim() ?? '',
        );
        if (agentWorkspaceDisposed) return true;
        if (direct) {
          final completed =
              conversationSessionsByAgent[conversationOwnerAgentId]
                  ?.where(
                    (session) => session.nativeSessionId == returnedSessionId,
                  )
                  .firstOrNull;
          if (completed != null) {
            final viewing =
                unread.visible &&
                groupNativeSessions.conversationId.isEmpty &&
                selectedConversationAgentId == conversationOwnerAgentId &&
                selectedConversationSessionId == completed.id;
            final total = completed.unreadMessageTotal;
            if (viewing) {
              unread.markSeen(completed.id, total);
            } else if (total == before + 1 &&
                completed.threadMessages.lastOrNull?.role == 'assistant') {
              // Some projections expose only the answer for a completed turn.
              unread.engage(completed.id, before);
            }
          }
        }
        if (!projectionSaved) {
          agentWorkspaceSetLocalizedStatusMessage(
            '消息已发送，但本地会话记录保存失败。',
            'The message was sent, but its local conversation record could not be saved.',
          );
        }
        if (sessionId.isEmpty) {
          _moveUnsubmittedDraft(
            queuedTurn,
            'session:$conversationOwnerAgentId:$returnedSessionId',
          );
        }
        conversationTurnQueue.bindAwaitingSession(
          agentId: agent.target,
          nativeSessionId: returnedSessionId,
          scopeKey: queuedTurn.scopeKey,
        );
        final finishedDraft = finishNewConversationDraft(
          conversationOwnerAgentId,
          queuedTurn.newConversationDraftToken,
        );
        if (queuedTurn.groupId == groupNativeSessions.conversationId) {
          unawaited(
            reloadSelectedConversationSessionsAfterSend(
              agent.target,
              preferredNativeSessionId: returnedSessionId,
            ),
          );
        }
        if (finishedDraft ||
            conversationComposerScopeKey == queuedTurn.scopeKey) {
          newConversationWorkingDirectories =
              {...newConversationWorkingDirectories}
                ..remove(agent.target)
                ..remove(conversationOwnerAgentId);
        }
        statusCaption = 'Agent chat';
        if (queuedTurn.attachments.isNotEmpty) {
          await clearConversationComposerAttachmentsForScope(
            queuedTurn.attachmentScopeKey,
            ifMatching: queuedTurn.attachments,
          );
        }
        completedSuccessfully = true;
        break;
      }
    } on AgentDispatchStreamException catch (error) {
      if (agentWorkspaceDisposed) return false;
      lastError = firstTerminalFailureCode.isNotEmpty
          ? firstTerminalFailureCode
          : 'native_agent_${error.failureCode}';
      recordConversationTabSendOutcome(
        agentId: queuedTurn.agent.target,
        ok: false,
        failureCode: lastError,
      );
      agentWorkspaceSetLocalizedStatusMessage(
        'The send did not complete. Your input was preserved.',
        'The send did not complete. Your input was preserved.',
      );
      statusCaption = 'Agent chat';
    } catch (error) {
      if (agentWorkspaceDisposed) return false;
      lastError = firstTerminalFailureCode.isNotEmpty
          ? firstTerminalFailureCode
          : 'native_agent_transport_failed';
      recordConversationTabSendOutcome(
        agentId: queuedTurn.agent.target,
        ok: false,
        failureCode: lastError,
      );
      agentWorkspaceSetLocalizedStatusMessage(
        'The send did not complete. Your input was preserved.',
        'The send did not complete. Your input was preserved.',
      );
      statusCaption = 'Agent chat';
    } finally {
      if (!agentWorkspaceDisposed) {
        _sendCompleted = completedSuccessfully;
        _sendingScopeKey = '';
        isSendingConversationMessage = false;
        sendingConversationAgentId = '';
        sendingConversationSessionId = '';
        sendingConversationNativeSessionId = '';
        sendingConversationTurnId = '';
        _clearPersistentTurn();
        agentWorkspaceNotifyConversationStructureChanged();
        agentWorkspaceNotifyStateChanged();
        conversationAttentionContextChanged();
        _finishConversationQueue(
          completedSuccessfully || conversationTurnCancellationRequested,
        );
      }
    }
    return completedSuccessfully;
  }

  void _moveUnsubmittedDraft(ConversationQueuedTurn turn, String target) {
    final source = turn.scopeKey;
    final signals = conversationPresentationSignals;
    if (source == target ||
        signals.composerDraftFor(target).isNotEmpty ||
        signals.composerAttachmentsFor(target).isNotEmpty ||
        signals.composerAttachmentStatusFor(target).isNotEmpty) {
      return;
    }
    final draft = signals.composerDraftFor(source);
    if (draft.isNotEmpty) {
      signals.replaceComposerDraft(target, draft);
      signals.replaceComposerDraft(source, '');
    }
    final attachments = signals.composerAttachmentsFor(source);
    final submitted = {
      for (final item in turn.attachments) item.id,
      for (final item in conversationTurnQueue.pendingAttachments(source))
        item.id,
    };
    final unsent = attachments
        .where((item) => !submitted.contains(item.id))
        .toList();
    if (unsent.isNotEmpty) {
      signals.replaceComposerAttachments(target, unsent);
      signals.replaceComposerAttachments(source, [
        for (final item in attachments)
          if (submitted.contains(item.id)) item,
      ]);
    }
    final status = signals.composerAttachmentStatusFor(source);
    if (status.isNotEmpty) {
      signals.replaceComposerAttachmentStatus(target, status);
      signals.replaceComposerAttachmentStatus(source, '');
    }
  }

  void _restoreUnsentQueue({String? cancelledScope}) {
    final signals = conversationPresentationSignals;
    final texts = <String, List<String>>{};
    while (!conversationTurnQueue.isEmpty) {
      final turn = conversationTurnQueue.removeFirst()!;
      if (turn.scopeKey == cancelledScope) continue;
      if (turn.text.isNotEmpty) {
        (texts[turn.scopeKey] ??= []).add(turn.text);
      }
      if (turn.attachments.isNotEmpty &&
          signals.composerAttachmentsFor(turn.scopeKey).isEmpty) {
        signals.replaceComposerAttachments(turn.scopeKey, turn.attachments);
      }
    }
    for (final entry in texts.entries) {
      final current = signals.composerDraftFor(entry.key);
      signals.replaceComposerDraft(
        entry.key,
        [...entry.value, if (current.isNotEmpty) current].join('\n'),
      );
    }
  }

  void _finishConversationQueue(bool canContinue) {
    if (agentWorkspaceDisposed) return;
    if (canContinue) {
      // A completed turn drains its follow-ups. A cancelled turn stops only
      // itself: the cancel already cleared the queue, so anything enqueued
      // afterwards is new user intent and must still drain instead of being
      // discarded by the cancelled turn's teardown.
      _scheduleNextConversationTurn();
    } else if (!conversationTurnQueue.isEmpty) {
      // The turn failed. Pending messages cannot keep sending on a session
      // whose last turn did not complete, so the queue is dropped — but
      // never silently: the user must see exactly how many messages were
      // discarded.
      final droppedCount = conversationTurnQueue.length;
      _restoreUnsentQueue();
      agentWorkspaceSetLocalizedStatusMessage(
        '发送未完成，已丢弃 $droppedCount 个排队请求，未发送的内容已恢复到草稿。',
        'The send did not complete. $droppedCount queued '
            '${droppedCount == 1 ? 'message was' : 'messages were'} returned to drafts.',
      );
      statusCaption = 'Agent chat';
      agentWorkspaceNotifyStateChanged();
    }
  }

  void _scheduleNextConversationTurn() {
    if (conversationTurnDrainScheduled ||
        conversationTurnQueue.isEmpty ||
        agentWorkspaceDisposed) {
      return;
    }
    conversationTurnDrainScheduled = true;
    scheduleMicrotask(() async {
      conversationTurnDrainScheduled = false;
      if (agentWorkspaceDisposed || isSendingConversationMessage) return;
      final next = conversationTurnQueue.removeFirst();
      if (next == null) return;
      if (next.awaitActiveSession) {
        conversationTurnQueue.clear();
        lastError = 'queued_conversation_session_unresolved';
        agentWorkspaceSetLocalizedStatusMessage(
          'A queued message could not bind to the completed native session. The queue was stopped.',
          'A queued message could not bind to the completed native session. The queue was stopped.',
        );
        statusCaption = 'Agent chat';
        agentWorkspaceNotifyStateChanged();
        return;
      }
      await _sendConversationTurn(next);
    });
  }
}
