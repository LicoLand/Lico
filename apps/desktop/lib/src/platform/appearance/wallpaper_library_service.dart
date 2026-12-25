import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'package:licoup/src/contracts/presentation/wallpaper_preference.dart';
import 'package:licoup/src/platform/appearance/wallpaper_video_channel.dart';
import 'package:licoup/src/platform/storage/portable_data_root.dart';

/// The pictures and videos the user imported as wallpapers.
///
/// Each one is a media file of its own plus a JSON record written last, so an
/// import that never finished is not listed. One that moves also keeps a still frame.
final class WallpaperLibraryService {
  const WallpaperLibraryService({
    WallpaperVideoChannel video = WallpaperVideoChannel.instance,
    this.maxImageBytes = 64 * 1024 * 1024,
    this.maxVideoBytes = 2 * 1024 * 1024 * 1024,
  }) : _video = video;

  static const _directoryName = 'wallpapers';
  static const _videoExtensions = {'.mp4', '.mov', '.m4v'};

  /// Frames of an animated picture that are measured; the rest are assumed to
  /// look alike.
  static const _maxSampledFrames = 24;

  final WallpaperVideoChannel _video;
  final int maxImageBytes;
  final int maxVideoBytes;

  Future<List<ImportedWallpaper>> load(PortableDataRoot portableData) async {
    final wallpapers = <ImportedWallpaper>[];
    try {
      final directory = await _directory(portableData);
      if (!await directory.exists()) return const [];
      await for (final entity in directory.list()) {
        if (entity is! File || p.extension(entity.path) != '.json') continue;
        final wallpaper = await _read(entity);
        if (wallpaper != null) wallpapers.add(wallpaper);
      }
    } on FileSystemException {
      // The theme's own wallpaper serves until the folder can be read again.
    }
    // Ids are time-ordered, so this is the order they were imported in.
    return wallpapers..sort((left, right) => left.id.compareTo(right.id));
  }

  /// Brings [sourcePath] into the library, or throws
  /// [WallpaperImportException] and leaves nothing behind.
  Future<ImportedWallpaper> import(
    PortableDataRoot portableData,
    String sourcePath, {
    void Function(int percent)? onProgress,
  }) => portableData.withAppManagedWriter(() async {
    final source = File(sourcePath);
    final extension = p.extension(sourcePath).toLowerCase();
    final kind = _videoExtensions.contains(extension)
        ? WallpaperKind.video
        : WallpaperKind.image;
    final directory = await _directory(portableData);
    final key = const Uuid().v7();
    final media = File(p.join(directory.path, '$key$extension'));
    final still = File(p.join(directory.path, '$key.still'));
    final record = File(p.join(directory.path, '$key.json'));
    try {
      final limit = kind == WallpaperKind.video ? maxVideoBytes : maxImageBytes;
      if (await source.length() > limit) {
        throw const WallpaperImportException(WallpaperImportFailure.tooLarge);
      }
      await directory.create(recursive: true);
      final List<Uint8List>? samples;
      if (kind == WallpaperKind.video) {
        samples = await _video.import(
          source.path,
          mediaPath: media.path,
          stillPath: still.path,
          onProgress: onProgress,
        );
      } else {
        samples = [await (await source.copy(media.path)).readAsBytes()];
      }
      final tone = samples == null ? null : await _measure(samples);
      if (samples == null || tone == null) {
        throw const WallpaperImportException(
          WallpaperImportFailure.unsupported,
        );
      }
      final animated = kind == WallpaperKind.video || tone.frames > 1;
      if (animated && kind == WallpaperKind.image) {
        await still.writeAsBytes(await _firstFrame(samples.single));
      }
      final draft = File('${record.path}.tmp');
      await draft.writeAsString(
        jsonEncode({
          'name': p.basenameWithoutExtension(sourcePath),
          'kind': kind.name,
          'media': p.basename(media.path),
          if (animated) 'still': p.basename(still.path),
          'tones': tone.colors,
        }),
        flush: true,
      );
      await draft.rename(record.path);
      return (await _read(record))!;
    } on Object catch (error) {
      await _deleteAll([media, still, record, File('${record.path}.tmp')]);
      if (error is WallpaperImportException) rethrow;
      throw const WallpaperImportException(WallpaperImportFailure.unreadable);
    }
  });

  Future<void> remove(
    PortableDataRoot portableData,
    ImportedWallpaper wallpaper,
  ) => portableData.withAppManagedWriter(() async {
    final directory = await _directory(portableData);
    final key = wallpaper.id.substring(WallpaperIds.importedPrefix.length);
    // The record goes first: without it the media is no longer listed.
    await _deleteAll([
      File(p.join(directory.path, '$key.json')),
      File(wallpaper.stillPath),
      File(wallpaper.path),
    ]);
  });

  Future<Directory> _directory(PortableDataRoot portableData) async =>
      Directory(
        p.join((await portableData.clientDirectory()).path, _directoryName),
      );

  Future<ImportedWallpaper?> _read(File record) async {
    try {
      final json = jsonDecode(await record.readAsString()) as Map;
      final directory = record.parent.path;
      String local(Object? name) =>
          p.join(directory, p.basename(name! as String));
      final media = local(json['media']);
      final animated = json['still'] != null;
      final still = animated ? local(json['still']) : media;
      if (!await File(media).exists() || !await File(still).exists()) {
        return null;
      }
      return ImportedWallpaper(
        id:
            '${WallpaperIds.importedPrefix}'
            '${p.basenameWithoutExtension(record.path)}',
        name: json['name'] as String,
        kind: WallpaperKind.values.byName(json['kind'] as String),
        animated: animated,
        path: media,
        stillPath: still,
        tones: (json['tones'] as List).cast<int>(),
      );
    } on Object {
      return null;
    }
  }

  /// The colors covering 98% of every sample, or null when one of them does
  /// not decode as a picture.
  static Future<({List<int> colors, int frames})?> _measure(
    List<Uint8List> samples,
  ) async {
    // Red, green, blue and count per bucket of eight levels a channel.
    final buckets = <int, (int, int, int, int)>{};
    var total = 0;
    var frameCount = 0;
    try {
      for (final sample in samples) {
        // Small enough that single specks average away, as they do to the eye.
        final codec = await ui.instantiateImageCodec(sample, targetWidth: 48);
        frameCount = codec.frameCount;
        final frames = math.min(frameCount, _maxSampledFrames);
        for (var frame = 0; frame < frames; frame++) {
          final image = (await codec.getNextFrame()).image;
          final pixels = (await image.toByteData())!.buffer.asUint8List();
          for (var i = 0; i < pixels.length; i += 4) {
            final (r, g, b) = (pixels[i], pixels[i + 1], pixels[i + 2]);
            final key = r >> 5 << 6 | g >> 5 << 3 | b >> 5;
            final (red, green, blue, count) = buckets[key] ?? (0, 0, 0, 0);
            buckets[key] = (red + r, green + g, blue + b, count + 1);
          }
          total += pixels.length ~/ 4;
          image.dispose();
        }
        codec.dispose();
      }
    } on Object {
      return null;
    }
    final common = buckets.values.toList()
      ..sort((left, right) => right.$4.compareTo(left.$4));
    final colors = <int>[];
    var covered = 0;
    for (final (red, green, blue, count) in common) {
      if (covered >= total * 0.98) break;
      covered += count;
      colors.add(red ~/ count << 16 | green ~/ count << 8 | blue ~/ count);
    }
    return (colors: colors, frames: frameCount);
  }

  static Future<Uint8List> _firstFrame(Uint8List encoded) async {
    final codec = await ui.instantiateImageCodec(encoded);
    final image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    codec.dispose();
    return png!.buffer.asUint8List();
  }

  static Future<void> _deleteAll(List<File> files) async {
    for (final file in files) {
      try {
        await file.delete();
      } on FileSystemException {
        // Already gone, or held by the player that is about to release it.
      }
    }
  }
}
