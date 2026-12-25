import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import 'package:licoup/src/contracts/presentation/wallpaper_preference.dart';
import 'package:licoup/src/frontend/features/settings/ui/settings_preview_tile.dart';
import 'package:licoup/src/frontend/l10n/lico_strings.dart';
import 'package:licoup/src/frontend/shared/ui/apple_buttons.dart';
import 'package:licoup/src/frontend/shared/ui/lico_color_picker.dart';
import 'package:licoup/src/frontend/shared/ui/lico_content_spacing.dart';
import 'package:licoup/src/frontend/shared/ui/lico_galaxy.dart';
import 'package:licoup/src/frontend/shared/ui/lico_loading_indicator.dart';
import 'package:licoup/src/frontend/shared/ui/lico_motion.dart';
import 'package:licoup/src/frontend/shared/ui/lico_toast.dart';
import 'package:licoup/src/frontend/shared/ui/lico_waffle_ground.dart';
import 'package:licoup/src/frontend/shared/ui/lico_wallpaper_ground.dart';
import 'package:licoup/src/frontend/shared/ui/lico_wallpaper_wash.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/presentation/settings/settings_binding.dart';
import 'package:licoup/src/presentation/settings/settings_effect.dart';
import 'package:licoup/src/presentation/settings/settings_intent.dart';

const _imageExtensions = ['jpg', 'jpeg', 'png', 'webp', 'gif', 'heic'];
const _videoExtensions = ['mp4', 'mov', 'm4v'];

typedef WallpaperFilePicker =
    Future<String?> Function(List<String> extensions, String label);

Future<String?> _pickWallpaperFile(
  List<String> extensions,
  String label,
) async => (await openFile(
  acceptedTypeGroups: [XTypeGroup(label: label, extensions: extensions)],
))?.path;

/// Ready-made plain colors. Each keeps its hue in every theme and takes the
/// lightness that theme's text reads on.
enum WallpaperColorPreset {
  oat(0xF1E8D9),
  apricot(0xF6E3CF),
  rose(0xF0DEDB),
  taro(0xE6DFF2),
  mist(0xDAE6EF),
  sage(0xDCE7DA),
  stone(0xE4E3E0),
  slate(0xCDD3DF);

  const WallpaperColorPreset(this.rgb);

  final int rgb;

  String get id => WallpaperIds.color(rgb);
}

enum _Source { theme, color, custom }

/// Picks what sits behind the interface: the theme's own ground, a plain
/// color, or a picture or video of the user's own. The chosen one opens its
/// choices below the three.
class WallpaperSelector extends StatefulWidget {
  const WallpaperSelector({
    super.key,
    required this.binding,
    required this.selectedId,
    required this.wallpapers,
    required this.canImport,
    this.pickFile = _pickWallpaperFile,
  });

  final SettingsBinding binding;
  final String selectedId;
  final List<ImportedWallpaper> wallpapers;
  final bool canImport;
  final WallpaperFilePicker pickFile;

  @override
  State<WallpaperSelector> createState() => _WallpaperSelectorState();
}

class _WallpaperSelectorState extends State<WallpaperSelector> {
  StreamSubscription<SettingsEffect>? _effects;
  bool _importing = false;
  int? _percent;

  /// Opened without having anything to apply yet.
  bool _customOpened = false;
  bool _paletteOpened = false;

  /// What each source showed last, so that returning to it restores it.
  String _lastColor = WallpaperIds.none;
  String? _lastImport;

  /// Set while colors arrive faster than they are worth storing.
  Timer? _colorPause;
  String? _pendingColor;

  @override
  void initState() {
    super.initState();
    _effects = widget.binding.effects.effects.listen(_handleEffect);
    _remember();
  }

  @override
  void didUpdateWidget(WallpaperSelector old) {
    super.didUpdateWidget(old);
    if (widget.selectedId == old.selectedId) return;
    _customOpened = false;
    _remember();
  }

  void _remember() {
    switch (_applied) {
      case _Source.color:
        _lastColor = widget.selectedId;
      case _Source.custom:
        _lastImport = widget.selectedId;
      case _Source.theme:
    }
  }

  @override
  void dispose() {
    _colorPause?.cancel();
    unawaited(_effects?.cancel());
    super.dispose();
  }

  _Source get _applied {
    if (widget.selectedId == WallpaperIds.none ||
        WallpaperIds.colorOf(widget.selectedId) != null) {
      return _Source.color;
    }
    return widget.wallpapers.any((item) => item.id == widget.selectedId)
        ? _Source.custom
        : _Source.theme;
  }

  void _open(_Source source) {
    setState(() => _customOpened = source == _Source.custom);
    switch (source) {
      case _Source.theme:
        _select(WallpaperIds.theme);
      case _Source.color:
        _select(_lastColor);
      case _Source.custom:
        final kept = widget.wallpapers.where((item) => item.id == _lastImport);
        final next = kept.firstOrNull ?? widget.wallpapers.lastOrNull;
        if (next != null) _select(next.id);
    }
  }

  void _handleEffect(SettingsEffect effect) {
    if (!mounted) return;
    switch (effect) {
      case WallpaperImportProgressed(:final percent):
        setState(() => _percent = percent);
      case WallpaperImportCompleted(:final failure):
        setState(() {
          _importing = false;
          _percent = null;
        });
        if (failure != null) {
          showLicoToast(
            context,
            message: LicoStrings.of(context).wallpaperImportFailure(failure),
            kind: LicoToastKind.error,
          );
        }
      default:
    }
  }

  Future<void> _import() async {
    final strings = LicoStrings.of(context);
    final path = await widget.pickFile([
      ..._imageExtensions,
      if (_playsVideo(context)) ..._videoExtensions,
    ], strings.wallpaper);
    if (path == null || !mounted) return;
    setState(() => _importing = true);
    widget.binding.intents.send(ImportWallpaper(path));
  }

  /// The copy goes for good, and the original may no longer exist.
  Future<void> _remove(ImportedWallpaper wallpaper) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final strings = LicoStrings.of(context);
        return AlertDialog(
          title: Text(strings.wallpaperRemove),
          content: Text(strings.wallpaperRemoveConfirmation(wallpaper.name)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(strings.cancel),
            ),
            FilledButton(
              key: const Key('settings-wallpaper-remove-confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: context.licoColors.error,
                backgroundBuilder: AppleControlButtons.flatBackground,
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(strings.wallpaperRemoveAction),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    widget.binding.intents.send(RemoveWallpaper(wallpaper.id));
  }

  static bool _playsVideo(BuildContext context) =>
      Theme.of(context).platform == TargetPlatform.macOS;

  void _select(String id) =>
      widget.binding.intents.send(SetWallpaperPreference(id));

  /// Applies the first color at once and then the newest every so often, so the
  /// window follows a drag without a write to disk per pointer event.
  void _pick(Color color) {
    _pendingColor = WallpaperIds.color(color.toARGB32() & 0xFFFFFF);
    if (_colorPause?.isActive ?? false) return;
    _applyPendingColor();
  }

  void _applyPendingColor() {
    final next = _pendingColor;
    _pendingColor = null;
    if (next == null) return;
    _select(next);
    _colorPause = Timer(LicoMotion.micro, _applyPendingColor);
  }

  @override
  Widget build(BuildContext context) {
    final strings = LicoStrings.of(context);
    final colors = context.licoColors;
    final shown = _customOpened ? _Source.custom : _applied;
    final offersCustom = widget.canImport || widget.wallpapers.isNotEmpty;
    final import =
        widget.wallpapers.where((item) => item.id == _lastImport).firstOrNull ??
        widget.wallpapers.lastOrNull;
    return SettingsPreviewGrid(
      key: const Key('settings-wallpaper-selector'),
      title: strings.wallpaper,
      minTileWidth: 120,
      maxColumns: 3,
      gap: LicoContentSpacing.item,
      details: switch (shown) {
        _Source.theme => null,
        _Source.color => _colorChoices(context),
        _Source.custom => _importedChoices(context),
      },
      children: [
        _source(
          _Source.theme,
          shown: shown,
          label: strings.wallpaperFollowsTheme,
          preview: _ThemeGroundPreview(effect: colors.ambientEffect),
        ),
        _source(
          _Source.color,
          shown: shown,
          label: strings.wallpaperColor,
          preview: _ColorPreview(id: _lastColor),
        ),
        if (offersCustom)
          _source(
            _Source.custom,
            shown: shown,
            label: strings.wallpaperCustom,
            preview: import == null
                ? Icon(
                    Icons.add_photo_alternate_outlined,
                    size: 22,
                    color: colors.textMuted,
                  )
                : LicoWallpaperPicture(path: import.stillPath, maxSide: 640),
          ),
      ],
    );
  }

  Widget _source(
    _Source source, {
    required _Source shown,
    required String label,
    required Widget preview,
  }) => SettingsPreviewTile(
    key: Key('settings-wallpaper-source-${source.name}'),
    label: label,
    frame: SettingsPreviewFrame.picture,
    selected: source == shown,
    onPressed: () => _open(source),
    previewBuilder: (context, _) => ColoredBox(
      color: context.licoColors.background,
      child: AspectRatio(aspectRatio: 2.2, child: preview),
    ),
  );

  Widget _colorChoices(BuildContext context) {
    final strings = LicoStrings.of(context);
    final colors = context.licoColors;
    final rgb = WallpaperIds.colorOf(widget.selectedId);
    final own =
        rgb != null &&
        !WallpaperColorPreset.values.any((preset) => preset.rgb == rgb);
    final open = own || _paletteOpened;
    final chosen = rgb == null ? colors.background : Color(0xFF000000 | rgb);
    final result = readableGround(colors, chosen);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: LicoContentSpacing.compact,
          runSpacing: LicoContentSpacing.compact,
          children: [
            LicoColorSwatch(
              key: const Key('settings-wallpaper-none'),
              label: strings.wallpaperColorOfTheme,
              color: colors.background,
              selected: widget.selectedId == WallpaperIds.none && !open,
              onPressed: () => _chooseSwatch(WallpaperIds.none),
              child: Icon(
                Icons.auto_awesome_rounded,
                size: 12,
                color: colors.textMuted,
              ),
            ),
            for (final preset in WallpaperColorPreset.values)
              LicoColorSwatch(
                key: Key('settings-wallpaper-${preset.id}'),
                label: strings.wallpaperColorName(preset.name),
                color: readableGround(colors, Color(0xFF000000 | preset.rgb)),
                selected: preset.rgb == rgb && !open,
                onPressed: () => _chooseSwatch(preset.id),
              ),
            LicoColorSwatch(
              key: const Key('settings-wallpaper-palette'),
              label: strings.wallpaperPalette,
              gradient: SweepGradient(
                colors: [
                  for (var stop = 0; stop <= 6; stop++)
                    HSVColor.fromAHSV(1, stop * 60 % 360, 0.55, 0.95).toColor(),
                ],
              ),
              selected: open,
              onPressed: () => setState(() => _paletteOpened = true),
            ),
          ],
        ),
        if (open) ...[
          const SizedBox(height: LicoContentSpacing.item),
          LicoColorPicker(
            color: chosen,
            onChanged: _pick,
            shadeLabel: strings.colorPickerShade,
            hueLabel: strings.colorPickerHue,
            hexLabel: strings.colorPickerHex,
          ),
        ],
        // Always there while the palette is, so a drag across the line between
        // readable and not does not move the page.
        if (open)
          _caption(
            context,
            result == chosen
                ? strings.wallpaperColorHint(darker: colors.isDark)
                : strings.wallpaperColorAdjusted(
                    colorHex(result),
                    darker: colors.isDark,
                  ),
          ),
      ],
    );
  }

  void _chooseSwatch(String id) {
    setState(() => _paletteOpened = false);
    _colorPause?.cancel();
    _pendingColor = null;
    _select(id);
  }

  Widget _caption(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: LicoContentSpacing.compact),
    child: Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: context.licoColors.textMuted),
    ),
  );

  Widget _importedChoices(BuildContext context) {
    final strings = LicoStrings.of(context);
    final colors = context.licoColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsPreviewWrap(
          minTileWidth: 104,
          gap: 12,
          children: [
            for (final item in widget.wallpapers) _imported(item),
            if (widget.canImport)
              SettingsPreviewTile(
                key: const Key('settings-wallpaper-import'),
                label: _importing
                    ? strings.wallpaperImporting(_percent)
                    : strings.wallpaperImport,
                frame: SettingsPreviewFrame.picture,
                onPressed: _importing ? null : () => unawaited(_import()),
                previewBuilder: (context, active) => AspectRatio(
                  aspectRatio: _previewAspect,
                  child: ColoredBox(
                    color: active ? colors.hoverOverlay : Colors.transparent,
                    child: Center(
                      child: _importing
                          ? const LicoLoadingIndicator()
                          : Icon(
                              Icons.add_rounded,
                              size: 22,
                              color: colors.selectionInk,
                            ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (widget.canImport)
          _caption(
            context,
            strings.wallpaperImportHint(video: _playsVideo(context)),
          ),
      ],
    );
  }

  Widget _imported(ImportedWallpaper item) => SettingsPreviewTile(
    key: Key('settings-wallpaper-${item.id}'),
    label: item.name,
    frame: SettingsPreviewFrame.picture,
    selected: item.id == widget.selectedId,
    onPressed: () => _select(item.id),
    onRemove: () => unawaited(_remove(item)),
    removeLabel: LicoStrings.of(context).wallpaperRemove,
    previewBuilder: (context, _) => ColoredBox(
      color: context.licoColors.background,
      child: AspectRatio(
        aspectRatio: _previewAspect,
        child: Stack(
          fit: StackFit.expand,
          children: [
            LicoWallpaperPicture(path: item.stillPath, maxSide: 480),
            if (item.animated)
              const Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: EdgeInsets.all(LicoContentSpacing.compact),
                  child: Icon(
                    Icons.play_circle_fill_rounded,
                    size: 16,
                    color: Colors.white,
                    shadows: [Shadow(blurRadius: 4)],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

const _previewAspect = 16 / 10;

/// The plain color in use, or a run of the ready-made ones while it is the
/// theme's own.
class _ColorPreview extends StatelessWidget {
  const _ColorPreview({required this.id});

  final String id;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    Color shown(int rgb) => readableGround(colors, Color(0xFF000000 | rgb));
    final rgb = WallpaperIds.colorOf(id);
    if (rgb != null) return ColoredBox(color: shown(rgb));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final preset in WallpaperColorPreset.values)
          Expanded(child: ColoredBox(color: shown(preset.rgb))),
      ],
    );
  }
}

/// The theme's ground at rest, shrunk from a window-sized piece of it.
class _ThemeGroundPreview extends StatelessWidget {
  const _ThemeGroundPreview({required this.effect});

  final LicoAmbientEffect effect;

  @override
  Widget build(BuildContext context) => switch (effect) {
    LicoAmbientEffect.none => const SizedBox.shrink(),
    LicoAmbientEffect.waffle => const FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(width: 264, height: 120, child: LicoWaffleGround()),
    ),
    LicoAmbientEffect.starfield => const TickerMode(
      enabled: false,
      child: LicoGalaxy(),
    ),
  };
}
