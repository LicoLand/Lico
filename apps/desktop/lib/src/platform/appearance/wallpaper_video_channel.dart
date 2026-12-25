import 'package:flutter/services.dart';

import 'package:licoup/src/contracts/presentation/wallpaper_video.dart';

/// Channel name shared with `macos/Runner/WallpaperVideoHost.swift`.
const String wallpaperVideoChannelName = 'licoup/wallpaper_video';

/// The macOS side of video wallpapers. Every call answers "cannot" where no
/// native handler is registered.
final class WallpaperVideoChannel {
  const WallpaperVideoChannel({
    MethodChannel channel = const MethodChannel(wallpaperVideoChannelName),
  }) : _channel = channel;

  static const WallpaperVideoChannel instance = WallpaperVideoChannel();

  final MethodChannel _channel;

  /// Stores a version of the video at [path] that plays smoothly at
  /// [mediaPath] and a still frame of it at [stillPath]. Returns small encoded
  /// samples taken across its length, or null when the file is not a video this
  /// host can play.
  ///
  /// A long one takes a while; [onProgress] hears how far it is, in percent.
  Future<List<Uint8List>?> import(
    String path, {
    required String mediaPath,
    required String stillPath,
    void Function(int percent)? onProgress,
  }) async {
    _channel.setMethodCallHandler((call) async {
      final arguments = call.arguments;
      if (call.method == 'importProgress' &&
          arguments is Map &&
          arguments['path'] == path) {
        onProgress?.call(arguments['percent'] as int);
      }
    });
    try {
      final samples = await _channel.invokeListMethod<Uint8List>('import', {
        'path': path,
        'mediaPath': mediaPath,
        'stillPath': stillPath,
      });
      return samples == null || samples.isEmpty ? null : samples;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } finally {
      _channel.setMethodCallHandler(null);
    }
  }

  Future<WallpaperVideoSession?> open(String path) async {
    try {
      final opened = await _channel.invokeMapMethod<String, Object?>('open', {
        'path': path,
      });
      if (opened == null) return null;
      return _ChannelWallpaperVideoSession(
        _channel,
        textureId: opened['textureId']! as int,
        width: (opened['width']! as num).toDouble(),
        height: (opened['height']! as num).toDouble(),
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

final class _ChannelWallpaperVideoSession implements WallpaperVideoSession {
  const _ChannelWallpaperVideoSession(
    this._channel, {
    required this.textureId,
    required this.width,
    required this.height,
  });

  final MethodChannel _channel;

  @override
  final int textureId;

  @override
  final double width;

  @override
  final double height;

  @override
  Future<void> setPlaying(bool playing) => _channel.invokeMethod<void>(
    'setPlaying',
    {'textureId': textureId, 'playing': playing},
  );

  @override
  Future<void> close() =>
      _channel.invokeMethod<void>('close', {'textureId': textureId});
}
