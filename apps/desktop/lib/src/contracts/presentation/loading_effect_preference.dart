/// Identifiers for how the client draws "still working".
///
/// Like the wallpaper, the preference stays a plain string end to end: an id
/// this build does not know renders as [theme] and is stored unchanged.
///
/// Every document written before the styles existed carries [unchosen], whether
/// or not anyone chose it, so that id is left unlisted and follows the theme.
/// A user who wants the plain ring selects [ring].
abstract final class LoadingEffectIds {
  static const unchosen = 'spinner';

  /// The style the selected theme names in its `loading-effect` token.
  static const theme = 'theme';

  static const pearls = 'pearls';
  static const waffle = 'waffle';
  static const scoop = 'scoop';
  static const mochi = 'mochi';
  static const stars = 'stars';
  static const ribbon = 'ribbon';
  static const ripple = 'ripple';
  static const orb = 'orb';
  static const ring = 'ring';
  static const particles = 'particles';
  static const still = 'static';

  /// The styles a theme may name. [theme] is absent: a theme cannot defer to
  /// itself.
  static const styles = {
    pearls,
    waffle,
    scoop,
    mochi,
    stars,
    ribbon,
    ripple,
    orb,
    ring,
    particles,
    still,
  };
}
