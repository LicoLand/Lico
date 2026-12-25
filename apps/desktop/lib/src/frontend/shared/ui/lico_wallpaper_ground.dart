import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import 'package:licoup/src/contracts/presentation/wallpaper_preference.dart';
import 'package:licoup/src/contracts/presentation/wallpaper_video.dart';
import 'package:licoup/src/frontend/shared/client_platform_ports.dart';
import 'package:licoup/src/frontend/shared/ui/lico_motion.dart';
import 'package:licoup/src/frontend/shared/ui/lico_wallpaper_wash.dart';
import 'package:licoup/src/frontend/shared/ui/theme_colors.dart';

/// Longest side a picture is decoded at. A camera original would otherwise
/// hold several times the memory any window can show.
const _maxDecodedSide = 3840;

/// An imported wallpaper filling the window ground, washed toward the ground
/// color because text sits straight on it.
final class LicoWallpaperGround extends StatelessWidget {
  const LicoWallpaperGround({super.key, required this.wallpaper});

  final ImportedWallpaper wallpaper;

  @override
  Widget build(BuildContext context) {
    final moves = wallpaper.animated && context.allowsAmbientMotion;
    final wash = LicoWallpaperWash.of(context.licoColors, [
      for (final tone in wallpaper.tones) Color(0xFF000000 | tone),
    ]);
    return ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: ColorFiltered(
            colorFilter: wash.filter,
            child: Stack(
              fit: StackFit.expand,
              children: [
                LicoWallpaperPicture(
                  path: moves && wallpaper.kind == WallpaperKind.image
                      ? wallpaper.path
                      : wallpaper.stillPath,
                  maxSide: _maxDecodedSide,
                ),
                if (wallpaper.kind == WallpaperKind.video)
                  _WallpaperVideo(
                    key: ValueKey(wallpaper.id),
                    path: wallpaper.path,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A picture file covering its box. A file that stops decoding shows nothing,
/// which leaves the ground color.
final class LicoWallpaperPicture extends StatelessWidget {
  const LicoWallpaperPicture({
    super.key,
    required this.path,
    required this.maxSide,
  });

  final String path;
  final int maxSide;

  @override
  Widget build(BuildContext context) => Image(
    image: ResizeImage(
      FileImage(File(path)),
      width: maxSide,
      height: maxSide,
      policy: ResizeImagePolicy.fit,
    ),
    fit: BoxFit.cover,
    gaplessPlayback: true,
    filterQuality: FilterQuality.medium,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );
}

/// The moving picture itself. It opens the first time it may play and holds its
/// frame while the window is hidden; until then the still below it shows.
final class _WallpaperVideo extends StatefulWidget {
  const _WallpaperVideo({super.key, required this.path});

  final String path;

  @override
  State<_WallpaperVideo> createState() => _WallpaperVideoState();
}

final class _WallpaperVideoState extends State<_WallpaperVideo>
    with WidgetsBindingObserver {
  WallpaperVideoSession? _session;
  bool _opening = false;
  bool _playing = false;
  bool _windowVisible = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null) _windowVisible = _shows(state);
  }

  static bool _shows(AppLifecycleState state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _windowVisible = _shows(state);
    unawaited(_sync());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    unawaited(_sync());
  }

  bool get _mayPlay => _windowVisible && context.allowsAmbientMotion;

  Future<void> _sync() async {
    if (_session == null) {
      if (!_mayPlay || _opening) return;
      _opening = true;
      final session = await ClientPlatformPorts.openWallpaperVideo(widget.path);
      _opening = false;
      if (session == null) return;
      if (!mounted) {
        await session.close();
        return;
      }
      setState(() => _session = session);
    }
    if (_playing == _mayPlay) return;
    _playing = _mayPlay;
    await _session!.setPlaying(_playing);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_session?.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    // Under reduced motion the still is the picture, not the frame it was
    // paused on.
    if (session == null || MediaQuery.disableAnimationsOf(context)) {
      return const SizedBox.shrink();
    }
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: session.width,
        height: session.height,
        child: Texture(textureId: session.textureId),
      ),
    );
  }
}
