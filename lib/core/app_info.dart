/// The app's version, kept equal to `pubspec.yaml` by
/// `test/core/app_info_test.dart` (bump both together).
abstract final class AppInfo {
  static const name = 'GOTI';
  static const version = '0.6.0';
  static const build = 6;

  /// Shown next to the version until the first store release.
  static const stage = 'Release candidate';

  static String get versionLabel => 'Version $version ($build)';
}
