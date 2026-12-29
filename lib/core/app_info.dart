/// The app's version, kept equal to `pubspec.yaml` by
/// `test/core/app_info_test.dart` (bump both together).
abstract final class AppInfo {
  static const name = 'GOTI';
  static const version = '0.6.1';
  static const build = 7;

  /// Shown next to the version until the first store release.
  static const stage = 'Release candidate';

  static String get versionLabel => 'Version $version ($build)';

  /// Where the project lives. Public map services ask apps to identify
  /// themselves with a way to reach the developer.
  static const homepage = 'https://github.com/datta-Indranil/goti';

  /// Sent to routing and place-search services (their usage policies ask
  /// for an identifying User-Agent).
  static const userAgent = '$name/$version (+$homepage)';
}
