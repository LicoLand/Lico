import 'package:flutter/painting.dart';

import 'package:licoup/src/frontend/shared/ui/theme_colors.dart';

/// Whether text placed straight on a ground this bright stays readable:
/// secondary text at 4.5:1 and metadata at 3:1.
bool _reads(LicoThemeColors colors, double luminance) {
  double contrast(Color ink) {
    final other = ink.computeLuminance();
    return colors.isDark
        ? (other + 0.05) / (luminance + 0.05)
        : (luminance + 0.05) / (other + 0.05);
  }

  return contrast(colors.textSecondary) >= 4.5 &&
      contrast(colors.textMuted) >= 3;
}

/// The plain ground [color] becomes in this theme: itself while text reads on
/// it, else the nearest lightness of the same hue on which it does.
Color readableGround(LicoThemeColors colors, Color color) {
  if (_reads(colors, color.computeLuminance())) return color;
  final chosen = HSLColor.fromColor(color);
  var fails = chosen.lightness;
  var reads = colors.isDark ? 0.0 : 1.0;
  while ((reads - fails).abs() > 0.004) {
    final middle = (reads + fails) / 2;
    final candidate = chosen.withLightness(middle).toColor();
    _reads(colors, candidate.computeLuminance())
        ? reads = middle
        : fails = middle;
  }
  return chosen.withLightness(reads).toColor();
}

/// How an imported wallpaper recedes into the ground so that text placed
/// straight on it stays readable.
///
/// The ground color covers [veil] of the picture. Covering drains color, so
/// what is left is saturated first; otherwise a dark photo turns to grey milk
/// on a light ground.
final class LicoWallpaperWash {
  const LicoWallpaperWash({required this.ground, required this.veil});

  /// The lightest wash under which secondary text reads at 4.5:1 and metadata
  /// at 3:1 over every one of [tones].
  factory LicoWallpaperWash.of(LicoThemeColors colors, List<Color> tones) {
    bool reads(double veil) {
      final wash = LicoWallpaperWash(ground: colors.background, veil: veil);
      return tones.every(
        (tone) => _reads(colors, wash.apply(tone).computeLuminance()),
      );
    }

    var low = _lightest;
    var high = _heaviest;
    if (reads(low)) high = low;
    while (high - low > 0.01) {
      final middle = (low + high) / 2;
      reads(middle) ? high = middle : low = middle;
    }
    return LicoWallpaperWash(ground: colors.background, veil: high);
  }

  static const _lightest = 0.2;
  static const _heaviest = 0.94;
  static const _saturation = 1.35;
  static const _red = 0.2126;
  static const _green = 0.7152;
  static const _blue = 0.0722;

  final Color ground;
  final double veil;

  /// The wash as one color matrix, so picture and veil are a single pass.
  ColorFilter get filter {
    final keep = 1 - veil;
    List<double> row(double red, double green, double blue, double ground) => [
      keep * red,
      keep * green,
      keep * blue,
      0,
      veil * ground * 255,
    ];
    const grey = 1 - _saturation;
    return ColorFilter.matrix([
      ...row(grey * _red + _saturation, grey * _green, grey * _blue, ground.r),
      ...row(grey * _red, grey * _green + _saturation, grey * _blue, ground.g),
      ...row(grey * _red, grey * _green, grey * _blue + _saturation, ground.b),
      ...const [0, 0, 0, 1, 0],
    ]);
  }

  /// What [filter] makes of [color].
  Color apply(Color color) {
    final grey = color.r * _red + color.g * _green + color.b * _blue;
    double channel(double value, double ground) =>
        ((1 - veil) * (grey + (value - grey) * _saturation) + veil * ground)
            .clamp(0, 1);
    return Color.from(
      alpha: 1,
      red: channel(color.r, ground.r),
      green: channel(color.g, ground.g),
      blue: channel(color.b, ground.b),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LicoWallpaperWash &&
      other.ground == ground &&
      other.veil == veil;

  @override
  int get hashCode => Object.hash(ground, veil);
}
