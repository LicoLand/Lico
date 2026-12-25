import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:licoup/src/platform/appearance/appearance_preset_catalog_service.dart';
import 'package:licoup/src/platform/presentation/file_presentation_preferences_repository.dart';
import 'package:licoup/src/platform/storage/portable_data_root.dart';

/// Watches the files that hold the client's appearance and reads them as they
/// were written, for a client that follows edits made outside it.
final class AppearanceFilesService {
  const AppearanceFilesService();

  static const settingsFileName =
      FilePresentationPreferencesRepository.fileName;
  static const themesDirectoryName =
      AppearancePresetCatalogService.presetsDirectoryName;

  /// Fires each time the settings document or a theme file changes, including
  /// when this client wrote it.
  Future<Stream<void>> watch(PortableDataRoot portableData) async {
    if (!FileSystemEntity.isWatchSupported) return const Stream.empty();
    final root = await portableData.clientDirectory();
    final themes = Directory(p.join(root.path, themesDirectoryName));
    await portableData.withAppManagedWriter(
      () => themes.create(recursive: true),
    );
    bool settings(String? path) =>
        path != null && p.basename(path) == settingsFileName;
    bool theme(String? path) => path != null && p.extension(path) == '.json';
    final changes = StreamController<void>();
    final watches = [
      for (final (directory, concerns) in [(root, settings), (themes, theme)])
        directory.watch().listen((event) {
          // Editors save by moving a finished file into place.
          final arrived = event is FileSystemMoveEvent
              ? event.destination
              : null;
          if (concerns(event.path) || concerns(arrived)) changes.add(null);
        }, onError: (Object _) {}),
    ];
    changes.onCancel = () => [for (final watch in watches) watch.cancel()].wait;
    return changes.stream;
  }

  /// The settings document exactly as it stands, null when there is none.
  /// Throws a [FormatException] when it is not a JSON object.
  Future<Map<String, Object?>?> readSettings(
    PortableDataRoot portableData,
  ) async {
    final root = await portableData.clientDirectory();
    final String text;
    try {
      text = await File(p.join(root.path, settingsFileName)).readAsString();
    } on FileSystemException {
      return null;
    }
    final decoded = jsonDecode(text);
    if (decoded is! Map) throw const FormatException('must be a JSON object');
    return Map<String, Object?>.from(decoded);
  }

  /// Replaces [name] with [document] in one step, unless it already says so.
  Future<void> publish(
    PortableDataRoot portableData,
    String name,
    Map<String, Object?> document,
  ) => portableData.withAppManagedWriter(() async {
    final root = await portableData.clientDirectory();
    final file = File(p.join(root.path, name));
    final text = '${const JsonEncoder.withIndent('  ').convert(document)}\n';
    try {
      if (await file.exists() && await file.readAsString() == text) return;
      final draft = File('${file.path}.tmp');
      await draft.writeAsString(text, flush: true);
      await draft.rename(file.path);
    } on FileSystemException {
      // It only describes the settings; the next change writes it again.
    }
  });
}
