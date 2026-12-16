import 'package:licoup/src/contracts/presentation/messaging_unread_cursors.dart';
import 'package:licoup/src/platform/storage/client_json_document_store.dart';

final class PlatformMessagingUnreadCursorStore {
  const PlatformMessagingUnreadCursorStore({
    ClientJsonDocumentStore jsonStore = const ClientJsonDocumentStore(),
  }) : _jsonStore = jsonStore;

  static const _fileName = 'messaging-unread-cursors.json';
  static const _schemaVersion = 3;
  final ClientJsonDocumentStore _jsonStore;

  Future<MessagingUnreadCursorSnapshot?> load(Object portableData) async {
    final document = await _readDocument(portableData);
    if (document == null) return null;
    if (document['schemaVersion'] != _schemaVersion) {
      // Earlier schemas cannot distinguish a send from a passive history read.
      await save(portableData, const {});
      return const MessagingUnreadCursorSnapshot(cursors: {});
    }
    final raw = document['cursors'];
    if (raw is! Map) throw const FormatException('invalid_unread_cursors');
    final cursors = <String, int>{};
    for (final entry in raw.entries) {
      final id = entry.key;
      final value = entry.value;
      if (id is String && id.trim().isNotEmpty && value is int && value >= 0) {
        cursors[id.trim()] = value;
      }
    }
    return MessagingUnreadCursorSnapshot(cursors: Map.unmodifiable(cursors));
  }

  Future<Map<String, int>> save(
    Object portableData,
    Map<String, int> cursors,
  ) async {
    final resolved = <String, int>{
      for (final entry in cursors.entries)
        if (entry.key.trim().isNotEmpty && entry.value >= 0)
          entry.key.trim(): entry.value,
    };
    await _jsonStore.write(portableData, _fileName, {
      'schemaVersion': _schemaVersion,
      'cursors': resolved,
    }, lock: true);
    return Map.unmodifiable(resolved);
  }

  Future<Map<String, dynamic>?> _readDocument(Object portableData) async {
    final decoded = await _jsonStore.readCurrent(portableData, _fileName);
    if (decoded == null) return null;
    if (decoded is! Map<String, dynamic> ||
        !const {1, 2, _schemaVersion}.contains(decoded['schemaVersion'])) {
      throw StateError('messaging_unread_cursors_requires_startup_migration');
    }
    return decoded;
  }
}
