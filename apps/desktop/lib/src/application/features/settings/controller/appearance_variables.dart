import 'package:licoup/src/contracts/appearance/appearance_preset_config.dart';
import 'package:licoup/src/contracts/presentation/loading_effect_preference.dart';
import 'package:licoup/src/contracts/presentation/presentation_preferences.dart';
import 'package:licoup/src/contracts/presentation/wallpaper_preference.dart';
import 'package:licoup/src/presentation/environment/locale_preferences.dart';
import 'package:licoup/src/presentation/layout/layout_catalog.dart';

/// Prefix that brings a picture or video in by its path.
const wallpaperFilePrefix = 'file:';

/// The path a wallpaper value asks to be imported, or null when it is not one.
String? wallpaperFileOf(Object? value) =>
    value is String &&
        value.startsWith(wallpaperFilePrefix) &&
        value.length > wallpaperFilePrefix.length
    ? value.substring(wallpaperFilePrefix.length)
    : null;

/// Every appearance setting as a variable that can be edited from outside:
/// what it means, what it is now, and what it may become.
/// Values only an earlier release wrote are accepted without being offered.
///
/// The published description and the check of an edited document both come from
/// here, so neither can promise something the other refuses.
final class AppearanceVariables {
  AppearanceVariables({
    required List<AppearancePresetConfig> presets,
    required List<ImportedWallpaper> wallpapers,
    required LayoutCatalog layouts,
  }) : _presets = presets,
       settings = [
         AppearanceVariable(
           'appearancePresetId',
           'The theme. default-system follows the light or dark mode of the '
               'operating system.',
           {
             for (final preset in presets)
               preset.id: '${preset.labelFor()}, ${preset.mode.id}',
           },
         ),
         AppearanceVariable(
           'wallpaperId',
           'What sits behind the interface. A color too dark or too light for '
               'the text of the theme is shown in the nearest readable shade.',
           {
             WallpaperIds.theme: 'the pattern of the theme',
             WallpaperIds.none: 'the plain background color of the theme',
             'color/#RRGGBB': 'any plain color',
             '$wallpaperFilePrefix/absolute/path':
                 'imports a picture or video and then becomes its local id',
             for (final wallpaper in wallpapers)
               wallpaper.id: 'imported ${wallpaper.kind.name}',
           },
           accepts: (value) =>
               value is String && WallpaperIds.colorOf(value) != null ||
               wallpaperFileOf(value) != null,
         ),
         AppearanceVariable(
           'loadingEffectId',
           'How "still working" is drawn.',
           {
             LoadingEffectIds.theme: 'what the theme names',
             for (final style in LoadingEffectIds.styles) style: '',
           },
           accepts: (value) => value == LoadingEffectIds.unchosen,
         ),
         AppearanceVariable(
           'reduceMotion',
           'Whether to hold motion still.',
           {for (final value in ReduceMotionPreference.values) value.name: ''},
           accepts: (value) => value is bool,
         ),
         AppearanceVariable('localePreference', 'The interface language.', {
           for (final value in LocalePreference.values) value: '',
         }),
         AppearanceVariable(
           'layoutProfileId',
           'The arrangement of the window.',
           {
             for (final profile in layouts.profiles)
               profile.id.value: profile.label.english,
           },
           accepts: (value) => PresentationPreferences
               .legacyLayoutProfileIdAliases
               .containsKey(value),
         ),
         AppearanceVariable(
           'layoutStyleIds',
           'The panel style of each arrangement, as {"arrangement": "style"}.',
           {
             for (final profile in layouts.profiles)
               for (final style in profile.styles)
                 '${profile.id.value}: ${style.id.value}': style.label.english,
           },
           accepts: (value) =>
               value is Map &&
               value.entries.every(
                 (entry) => layouts.profiles.any(
                   (profile) =>
                       profile.id.value == entry.key &&
                       profile.styles.any(
                         (style) => style.id.value == entry.value,
                       ),
                 ),
               ),
         ),
       ];

  /// The file that carries the description, beside the ones it describes.
  static const fileName = 'appearance-variables.json';

  final List<AppearancePresetConfig> _presets;
  final List<AppearanceVariable> settings;

  /// The settings in [document] that cannot be used, each with its reason.
  Map<String, String> check(Map<String, Object?> document) => {
    for (final setting in settings)
      if (document.containsKey(setting.name) &&
          !setting.allows(document[setting.name]))
        setting.name:
            'must be one of ${setting.choices.keys.join(', ')}; the current '
            'value stays in use',
    for (final name in document.keys)
      if (!PresentationPreferences.fields.contains(name))
        name: 'is not an appearance setting and has no effect',
  };

  Map<String, Object?> describe({
    required String settingsFile,
    required String themesFolder,
    required Map<String, Object?> current,
    required List<String> problems,
  }) => {
    'about':
        'Written by Lico. Edit $settingsFile, or add theme files to '
        '$themesFolder, both beside this file. Lico applies a saved file '
        'within a second and rewrites this one: "current" shows what is in '
        'use and "problems" what could not be used and why. Change only the '
        'members you mean to: one that is removed returns to its default. '
        'Edits to this file itself have no effect.',
    'problems': problems,
    settingsFile: {
      'schemaVersion': {
        'meaning':
            'Required. A file that does not exist yet needs this and the '
            'settings you want to change.',
        'current': PresentationPreferences.schemaVersion,
      },
      for (final setting in settings)
        setting.name: {
          'meaning': setting.meaning,
          'current': current[setting.name],
          'choices': setting.choices,
        },
    },
    themesFolder: {
      'meaning':
          'One JSON file per theme. It starts from the theme it extends and '
          'changes only the tokens it lists. Give it a new id and select that '
          'id as appearancePresetId, or keep the id of a built-in theme to '
          'change that theme in place; deleting the file undoes it.',
      'example': {
        'schemaVersion': 2,
        'id': 'my-theme',
        'extends': AppearancePresetIds.taroWaffle,
        'label': {'en': 'My theme', 'zh-CN': '我的主题'},
        'tokens': {'brand': '#3F6FA8', 'brand-strong': '#2C5485'},
      },
      'tokenChoices': {
        for (final MapEntry(:key, :value) in appearanceTokenChoices.entries)
          key: value.toList(),
        'any other token': ['#RRGGBB', 'rgba(r, g, b, a)'],
      },
      'tokens': {
        for (final preset in _presets)
          if (preset.tokens.isNotEmpty) preset.id: preset.tokens,
      },
    },
  };
}

final class AppearanceVariable {
  const AppearanceVariable(
    this.name,
    this.meaning,
    this.choices, {
    bool Function(Object? value)? accepts,
  }) : _accepts = accepts;

  final String name;
  final String meaning;

  /// What it may be set to, with a word on each where the value alone does not
  /// say enough.
  final Map<String, String> choices;
  final bool Function(Object? value)? _accepts;

  bool allows(Object? value) =>
      choices.containsKey(value) || (_accepts?.call(value) ?? false);
}
