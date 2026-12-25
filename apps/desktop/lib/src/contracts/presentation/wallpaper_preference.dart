/// Identifiers for what the client paints behind its surfaces.
///
/// The preference stays a plain string end to end: an id this build does not
/// know, or an imported wallpaper whose file is gone, renders as [theme] and is
/// stored unchanged.
abstract final class WallpaperIds {
  /// The ambient effect the selected theme declares.
  static const theme = 'theme';

  /// The theme's plain background colour.
  static const none = 'none';

  /// Prefix of a wallpaper the user imported on this device.
  static const importedPrefix = 'local/';

  /// A plain color of the user's own, as `color/#RRGGBB`.
  static String color(int rgb) =>
      '$_colorPrefix${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';

  /// The 0xRRGGBB color [id] names, or null when it is not one.
  static int? colorOf(String id) =>
      _color.hasMatch(id) ? int.parse(id.substring(7), radix: 16) : null;

  static const _colorPrefix = 'color/#';
  static final _color = RegExp(r'^color/#[0-9a-fA-F]{6}$');
}

enum WallpaperKind { image, video }

/// A picture or looping video the user imported, copied into the client's own
/// data so it outlives the original file.
final class ImportedWallpaper {
  const ImportedWallpaper({
    required this.id,
    required this.name,
    required this.animated,
    required this.path,
    required this.stillPath,
    this.kind = WallpaperKind.image,
    required this.tones,
  });

  final String id;

  /// The original file name without its extension.
  final String name;
  final WallpaperKind kind;

  /// Whether it moves: a video, or a picture with more than one frame.
  final bool animated;
  final String path;

  /// A picture of it that never moves; [path] itself when it does not either.
  final String stillPath;

  /// The colors that make up nearly all of it, as 0xRRGGBB. The ground uses
  /// them to decide how far the wallpaper must recede for text to read.
  final List<int> tones;

  // An import is never edited, so its id and place on disk identify it.
  @override
  bool operator ==(Object other) =>
      other is ImportedWallpaper && other.id == id && other.path == path;

  @override
  int get hashCode => Object.hash(id, path);
}

enum WallpaperImportFailure { unsupported, tooLarge, unreadable }

final class WallpaperImportException implements Exception {
  const WallpaperImportException(this.failure);

  final WallpaperImportFailure failure;

  @override
  String toString() => 'wallpaper_import_${failure.name}';
}
