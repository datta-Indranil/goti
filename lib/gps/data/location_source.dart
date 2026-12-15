/// One fix from the platform, before the recorder assigns it a sequence
/// number. Unknown values are null (never zero-filled).
class GpsFix {
  const GpsFix({
    required this.timestampMs,
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.horizontalAccuracy,
    this.verticalAccuracy,
    this.speed,
    this.speedAccuracy,
    this.isMocked = false,
  });

  final int timestampMs;
  final double latitude;
  final double longitude;
  final double? altitude;
  final double? horizontalAccuracy;
  final double? verticalAccuracy;
  final double? speed;
  final double? speedAccuracy;
  final bool isMocked;
}

/// Result of checking (and, if needed, requesting) location access.
enum LocationAccess {
  granted,

  /// The user declined this time; asking again is allowed.
  denied,

  /// Declined permanently; only the system settings can change it.
  deniedForever,

  /// Location services (GPS) are switched off on the device.
  serviceDisabled,

  /// This device cannot record (e.g. desktop without a precise source).
  unsupported,
}

/// Platform location stream. The recorder depends on this interface only, so
/// tests can drive it with scripted fixes and a native Android service can
/// replace the plugin later without touching the recorder (GPS_RECORDING §6).
abstract interface class LocationSource {
  /// Checks permission and service state, prompting the user when allowed.
  Future<LocationAccess> ensureAccess();

  /// Android 13+: asks to show the persistent "recording" notification.
  /// No-op elsewhere. Recording works even if the user says no.
  Future<void> requestNotificationPermission();

  /// Fixes at the highest available rate (about 1 Hz) until cancelled.
  /// Keeps running in the background while a recording is active.
  Stream<GpsFix> fixes();

  /// Position for showing "you are here" on a map: foreground only, no
  /// recording service or notification, and only every few metres. Nothing
  /// from it is stored.
  Stream<GpsFix> previewFixes();

  Future<void> openAppSettings();
  Future<void> openLocationSettings();
}
