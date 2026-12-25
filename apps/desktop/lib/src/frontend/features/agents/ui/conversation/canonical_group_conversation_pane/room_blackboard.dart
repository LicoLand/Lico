import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/message_markdown.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/presentation/conversation/conversation_binding.dart';
import 'package:licoup/src/presentation/conversation/conversation_intent.dart';

class RoomMarkdown extends StatelessWidget {
  const RoomMarkdown({super.key, required this.data, required this.identity});
  final String data;
  final String identity;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    return SelectionArea(
      child: MessageMarkdown(
        data: data,
        identity: identity,
        foreground: colors.text,
        accent: colors.selectionInk,
        codeBackground: colors.surfaceSunken,
        blockBackground: colors.surfaceLow,
        borderColor: colors.line,
      ),
    );
  }
}

class RoomBlackboardDialog extends StatefulWidget {
  const RoomBlackboardDialog({
    super.key,
    required this.room,
    required this.binding,
  });
  final ClientConversation room;
  final ConversationBinding binding;
  @override
  State<RoomBlackboardDialog> createState() => _RoomBlackboardDialogState();
}

class _RoomBlackboardDialogState extends State<RoomBlackboardDialog> {
  final _editor = TextEditingController();
  RoomBlackboard? _board;
  Timer? _timer;
  bool _editing = false;
  bool _saving = false;
  bool _reading = false;
  bool _conflict = false;
  bool _failed = false;
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
    _timer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_read()),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _editor.dispose();
    super.dispose();
  }

  Future<void> _read({bool reload = false}) async {
    if (_reading || _saving) return;
    _reading = true;
    final result = Completer<RoomBlackboard>();
    widget.binding.intents.send(ReadRoomBlackboard(widget.room.id, result));
    try {
      final board = await result.future;
      if (!mounted || _saving || board.revision < (_board?.revision ?? 0)) {
        return;
      }
      if (_editing && !reload) {
        if (board.revision != _board?.revision && !_conflict) {
          setState(() => _conflict = true);
        }
        return;
      }
      if (board.revision == _board?.revision && !_failed && !reload) return;
      setState(() {
        _board = board;
        _failed = false;
        _conflict = false;
        _editing = false;
        _invalid = false;
      });
    } on Object {
      if (mounted && !_failed) setState(() => _failed = true);
    } finally {
      _reading = false;
    }
  }

  Future<void> _write({bool clear = false}) async {
    final board = _board;
    if (board == null || _saving || _conflict) return;
    final content = clear ? '' : _editor.text;
    if (content.contains('\x00') ||
        utf8.encode(content).length > RoomBlackboard.maxBytes) {
      setState(() => _invalid = true);
      return;
    }
    setState(() {
      _saving = true;
      _invalid = false;
      _failed = false;
    });
    final result = Completer<RoomBlackboard>();
    widget.binding.intents.send(
      WriteRoomBlackboard(
        widget.room.id,
        result,
        expectedRevision: board.revision,
        content: content,
        clear: clear,
      ),
    );
    try {
      final saved = await result.future;
      if (!mounted) return;
      setState(() {
        _board = saved;
        _editing = false;
        _conflict = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _conflict = error.toString() == 'blackboard_revision_conflict';
        _failed = !_conflict;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = LicoStrings.of(context);
    final colors = context.licoColors;
    final board = _board;
    final assistant =
        board?.updatedByMembershipId != null &&
        board?.updatedByMembershipId == widget.room.assistantMembershipId;
    return AlertDialog(
      key: const Key('room-blackboard'),
      title: Row(
        children: [
          const Icon(Icons.dashboard_customize_outlined, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(strings.sharedBlackboard)),
          IconButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            tooltip: strings.close,
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
      content: SizedBox(
        width: 500,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (board != null) ...[
              Text(
                strings.boardRevision(board.revision, assistant),
                style: TextStyle(fontSize: 12, color: colors.textMuted),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: _editing
                    ? TextField(
                        key: const Key('room-board-editor'),
                        controller: _editor,
                        autofocus: true,
                        minLines: 4,
                        maxLines: 12,
                        enabled: !_saving,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                        ),
                      )
                    : SingleChildScrollView(
                        child: board.content.isEmpty
                            ? Text(
                                strings.emptyBlackboard,
                                style: TextStyle(color: colors.textMuted),
                              )
                            : RoomMarkdown(
                                data: board.content,
                                identity:
                                    'board:${board.conversationId}:${board.revision}',
                              ),
                      ),
              ),
            ] else if (!_failed)
              const LinearProgressIndicator(),
            if (_failed || _invalid || _conflict)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _conflict
                      ? strings.boardChanged
                      : _invalid
                      ? strings.boardTooLarge
                      : strings.boardFailed,
                  style: TextStyle(color: colors.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (_conflict || (_failed && !_editing))
          TextButton(
            key: const Key('room-board-reload'),
            onPressed: () => _read(reload: true),
            child: Text(strings.refresh),
          ),
        if (board != null &&
            widget.room.localOwnerMembership != null &&
            !_conflict) ...[
          if (_editing) ...[
            if (board.content.isNotEmpty)
              TextButton(
                key: const Key('room-board-clear'),
                onPressed: _saving ? null : () => _write(clear: true),
                child: Text(strings.clearBlackboard),
              ),
            TextButton(
              onPressed: _saving
                  ? null
                  : () => setState(() {
                      _editing = false;
                      _invalid = false;
                      _failed = false;
                    }),
              child: Text(strings.cancel),
            ),
            FilledButton(
              key: const Key('room-board-save'),
              onPressed: _saving ? null : _write,
              child: Text(strings.save),
            ),
          ] else
            FilledButton(
              key: const Key('room-board-edit'),
              onPressed: () => setState(() {
                _editor.text = board.content;
                _editing = true;
              }),
              child: Text(strings.edit),
            ),
        ],
      ],
    );
  }
}
