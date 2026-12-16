import 'dart:async';

import 'package:licoup/src/contracts/agent_conversation_session.dart';

final class MessagingUnreadCursorSnapshot {
  const MessagingUnreadCursorSnapshot({required this.cursors});

  final Map<String, int> cursors;
}

abstract class MessagingUnreadCursorStore {
  const MessagingUnreadCursorStore();

  Future<MessagingUnreadCursorSnapshot?> load(Object portableData);
  Future<void> save(Object portableData, Map<String, int> cursors);
}

extension MessagingSessionCount on AgentConversationSession {
  int get unreadMessageTotal {
    // Catalog pages can contain only the tail. The interim turn-bound
    // projection also carries lifecycle cards and a mirrored terminal event.
    final total = sourceMessageCount > messageCount
        ? sourceMessageCount
        : messageCount;
    if (messages.isEmpty) return total;
    final loaded = total < messages.length ? messages.length : total;
    return loaded -
        messages
            .where(
              (m) =>
                  m.role == 'event' &&
                  (m.cardType == 'lifecycle' || m.cardType == 'event'),
            )
            .length;
  }
}

/// One live cursor owner per client, independent of the sidebar's lifetime.
final class MessagingUnreadTracker {
  final _changes = StreamController<void>.broadcast();
  final _cursors = <String, int>{};
  MessagingUnreadCursorStore? _store;
  Object? _root;
  Future<void>? _loading;
  Future<void>? _saving;
  Future<void> Function(Future<void> Function())? _admitWrite;
  bool _dirty = false;
  bool _visible = true;

  bool get loaded => _loading == null;
  bool get visible => _visible;
  set visible(bool value) {
    if (value == _visible || _changes.isClosed) return;
    _visible = value;
    _changes.add(null);
  }

  Stream<void> get changes => _changes.stream;
  int? seen(String id) => _cursors[id];

  Future<void> bind(
    MessagingUnreadCursorStore store,
    Object root, {
    Future<void> Function(Future<void> Function())? admitWrite,
  }) {
    if (_loading != null) return _loading!;
    if (_store != null || _changes.isClosed) return Future.value();
    _admitWrite = admitWrite;
    return _loading = _load(store, root);
  }

  Future<void> _load(MessagingUnreadCursorStore store, Object root) async {
    try {
      final snapshot = await store.load(root);
      // A send can finish before the initial read. Its cursor wins.
      for (final entry
          in snapshot?.cursors.entries ?? const <MapEntry<String, int>>[]) {
        _cursors.putIfAbsent(entry.key, () => entry.value);
      }
      _store = store;
      _root = root;
    } on Object {
      // Never overwrite an unreadable or newer document. Keep this session live.
    } finally {
      _loading = null;
      if (!_changes.isClosed) _changes.add(null);
      if (_dirty && !_changes.isClosed) _scheduleSave();
    }
  }

  void engage(String id, int count) {
    if (_changes.isClosed || id.isEmpty || count < 0 || _cursors[id] == count) {
      return;
    }
    _cursors[id] = count;
    _changed();
  }

  void markSeen(String id, int count) {
    final prior = _cursors[id];
    // A stale catalog must not roll back a cursor anchored at the sent prompt.
    if (prior != null && count > prior) engage(id, count);
  }

  // New turns initially use a native ID. The catalog can later replace it
  // with a provider-derived ID. Only carry over a proven matching session.
  void reconcileSessions(
    List<AgentConversationSession> previous,
    List<AgentConversationSession> next,
  ) {
    if (_changes.isClosed || _cursors.isEmpty) return;
    final tracked = {
      for (final session in previous)
        if (_cursors.containsKey(session.id) &&
            session.nativeSessionId.isNotEmpty)
          session.nativeSessionId: session.id,
    };
    for (final session in next) {
      final old = tracked[session.nativeSessionId];
      if (old == null || old == session.id || session.id.isEmpty) continue;
      final count = _cursors.remove(old);
      if (count == null) continue;
      _cursors[session.id] = count;
      _changed();
    }
  }

  void _changed() {
    _changes.add(null);
    _dirty = true;
    _scheduleSave();
  }

  void _scheduleSave() {
    if (_store == null || _saving != null) return;
    // Reserve the entire coalesced drain before relocation closes admission.
    _saving = _admitWrite?.call(_drain) ?? _drain();
  }

  Future<void> _drain() async {
    while (_dirty) {
      _dirty = false;
      try {
        await _store!.save(_root!, Map.unmodifiable(_cursors));
      } on Object {
        // Live positions survive storage errors; the next edit retries.
      }
    }
    _saving = null;
  }

  Future<void> flush() async {
    await _loading;
    await _saving;
  }

  void dispose() {
    if (!_changes.isClosed) unawaited(_changes.close());
  }
}
