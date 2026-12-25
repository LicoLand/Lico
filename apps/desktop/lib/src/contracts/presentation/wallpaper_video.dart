/// Plays one looping, silent video into a texture.
abstract interface class WallpaperVideoSession {
  int get textureId;
  double get width;
  double get height;
  Future<void> setPlaying(bool playing);
  Future<void> close();
}

/// Opens the video at [path] for looping playback, or returns null where the
/// host cannot play it. The caller then keeps the wallpaper's still picture.
typedef WallpaperVideoOpener =
    Future<WallpaperVideoSession?> Function(String path);
