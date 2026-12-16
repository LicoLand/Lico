import 'dart:async';

import 'package:flutter/material.dart';
import 'package:licoup/src/contracts/client_conversation_models.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/lico_toast.dart';
import 'package:licoup/src/presentation/conversation/conversation_binding.dart';
import 'package:licoup/src/presentation/conversation/conversation_intent.dart';

Future<void> showRoomSpecialistPicker(
  BuildContext context,
  ConversationBinding binding,
  String conversationId,
) async {
  final request = await showDialog<RoomSummon>(
    context: context,
    builder: (_) =>
        _SpecialistPicker(binding: binding, conversationId: conversationId),
  );
  if (request == null || !context.mounted) return;
  final result = Completer<void>();
  binding.intents.send(SummonRoomSpecialist(request, result));
  try {
    await result.future;
  } on Object {
    if (!context.mounted ||
        binding.canonicalEvents.current.conversationId != conversationId) {
      return;
    }
    showLicoToast(
      context,
      message: LicoStrings.of(context).roomSummonError,
      kind: LicoToastKind.error,
    );
  }
}

class _SpecialistPicker extends StatefulWidget {
  const _SpecialistPicker({
    required this.binding,
    required this.conversationId,
  });

  final ConversationBinding binding;
  final String conversationId;

  @override
  State<_SpecialistPicker> createState() => _SpecialistPickerState();
}

class _SpecialistPickerState extends State<_SpecialistPicker> {
  final _model = TextEditingController();
  final _prompt = TextEditingController();
  late Future<List<RoomSpecialist>> _roster = _load();
  RoomSpecialist? _selected;
  RoomPosture _posture = RoomPosture.speech;
  String _effort = '';
  bool _readOnly = true;
  bool _fresh = false;

  Future<List<RoomSpecialist>> _load() {
    final result = Completer<List<RoomSpecialist>>();
    widget.binding.intents.send(LoadRoomRoster(widget.conversationId, result));
    return result.future;
  }

  @override
  void dispose() {
    _model.dispose();
    _prompt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = LicoStrings.of(context);
    return FutureBuilder<List<RoomSpecialist>>(
      future: _roster,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState != ConnectionState.done;
        final agents = snapshot.data ?? const [];
        final selected = _selected ?? agents.firstOrNull;
        return AlertDialog(
          key: const Key('prism-specialist-picker'),
          title: Text(strings.roomSummon),
          scrollable: true,
          content: SizedBox(
            width: 420,
            child: loading
                ? const LinearProgressIndicator()
                : selected == null
                ? Text(
                    snapshot.hasError
                        ? strings.roomRosterError
                        : strings.roomRosterEmpty,
                  )
                : _fields(strings, agents, selected),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
            if (selected == null && !loading)
              TextButton(
                onPressed: () => setState(() => _roster = _load()),
                child: Text(strings.retry),
              ),
            if (selected != null)
              ValueListenableBuilder(
                valueListenable: _prompt,
                builder: (context, value, _) => FilledButton(
                  key: const Key('prism-confirm-summon'),
                  onPressed: value.text.trim().isEmpty
                      ? null
                      : () => Navigator.pop(
                          context,
                          RoomSummon(
                            conversationId: widget.conversationId,
                            agentId: selected.agentId,
                            prompt: value.text.trim(),
                            model: _model.text.trim(),
                            reasoningEffort: _effort,
                            posture: _posture,
                            readOnly: _readOnly,
                            freshSession: _fresh,
                          ),
                        ),
                  child: Text(strings.roomSummon),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _fields(
    LicoStrings strings,
    List<RoomSpecialist> agents,
    RoomSpecialist selected,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        DropdownButtonFormField<RoomSpecialist>(
          key: const Key('prism-specialist'),
          initialValue: selected,
          isExpanded: true,
          decoration: InputDecoration(labelText: strings.roomSpecialist),
          items: [
            for (final agent in agents)
              DropdownMenuItem(
                value: agent,
                child: Text(agent.displayName, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (value) {
            if (value == null || value == selected) return;
            setState(() {
              _selected = value;
              _model.clear();
              _effort = '';
            });
          },
        ),
        TextField(
          key: const Key('prism-model'),
          controller: _model,
          decoration: InputDecoration(
            labelText: strings.model,
            hintText: strings.roomModelHint,
            suffixIcon: selected.models.isEmpty
                ? null
                : PopupMenuButton<String>(
                    key: const Key('prism-catalog'),
                    tooltip: strings.roomModelHint,
                    icon: const Icon(Icons.expand_more),
                    itemBuilder: (_) => [
                      for (final id in selected.models)
                        PopupMenuItem(value: id, child: Text(id)),
                    ],
                    onSelected: (id) => _model.text = id,
                  ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<RoomPosture>(
                key: const Key('prism-posture'),
                initialValue: _posture,
                isExpanded: true,
                decoration: InputDecoration(labelText: strings.roomPosture),
                items: [
                  for (final posture in RoomPosture.values)
                    DropdownMenuItem(
                      value: posture,
                      child: Text(switch (posture) {
                        RoomPosture.speech => strings.roomSpeech,
                        RoomPosture.workcard => strings.dynamicRoomWorkcard,
                        RoomPosture.backstage => strings.roomBackstage,
                      }, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (value) => _posture = value ?? _posture,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('prism-effort-${selected.agentId}'),
                initialValue: _effort,
                isExpanded: true,
                decoration: InputDecoration(labelText: strings.reasoningEffort),
                items: [
                  for (final value in const [
                    '',
                    'low',
                    'medium',
                    'high',
                    'xhigh',
                    'max',
                  ])
                    DropdownMenuItem(
                      value: value,
                      child: Text(value.isEmpty ? strings.roomDefault : value),
                    ),
                ],
                onChanged: (value) => _effort = value ?? '',
              ),
            ),
          ],
        ),
        TextField(
          key: const Key('prism-prompt'),
          controller: _prompt,
          minLines: 2,
          maxLines: 5,
          decoration: InputDecoration(
            labelText: strings.roomTask,
            border: const OutlineInputBorder(),
          ),
        ),
        SwitchListTile(
          key: const Key('prism-read-only'),
          contentPadding: EdgeInsets.zero,
          title: Text(strings.roomReadOnly),
          subtitle: Text(strings.roomReadOnlyHint),
          value: _readOnly,
          onChanged: (value) => setState(() => _readOnly = value),
        ),
        SwitchListTile(
          key: const Key('prism-fresh-session'),
          contentPadding: EdgeInsets.zero,
          title: Text(strings.roomFreshSession),
          value: _fresh,
          onChanged: (value) => setState(() => _fresh = value),
        ),
      ],
    );
  }
}
