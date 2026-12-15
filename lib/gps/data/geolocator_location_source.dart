import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

import 'location_source.dart';

/// [LocationSource] backed by the geolocator plugin.
///
/// * Android: a foreground service of type `location` with a persistent
///   notification, started while the app is visible (when the user taps
///   Start), so ACCESS_BACKGROUND_LOCATION is not needed.
/// * iOS: background location updates with the blue status-bar indicator,
///   activity type fitness, automatic pausing disabled.
/// * macOS/Windows: foreground updates only.
class GeolocatorLocationSource implements LocationSource {
  const GeolocatorLocationSource();

  bool get _android => defaultTargetPlatform == TargetPlatform.android;
  bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Future<LocationAccess> ensureAccess() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return LocationAccess.serviceDisabled;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return switch (permission) {
      LocationPermission.whileInUse ||
      LocationPermission.always => LocationAccess.granted,
      LocationPermission.deniedForever => LocationAccess.deniedForever,
      LocationPermission.denied => LocationAccess.denied,
      LocationPermission.unableToDetermine => LocationAccess.unsupported,
    };
  }

  @override
  Future<void> requestNotificationPermission() async {
    if (!_android) return;
    final status = await ph.Permission.notification.status;
    if (!status.isGranted && !status.isPermanentlyDenied) {
      await ph.Permission.notification.request();
    }
  }

  LocationSettings _settings() {
    if (_android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 1),
        useMSLAltitude: true,
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'GOTI is recording your ride',
          notificationText: 'Tap to return to the recorder.',
          notificationChannelName: 'Ride recording',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }
    if (_ios || defaultTargetPlatform == TargetPlatform.macOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        activityType: ActivityType.fitness,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: _ios,
        allowBackgroundLocationUpdates: _ios,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.best,
      distanceFilter: 0,
    );
  }

  @override
  Stream<GpsFix> fixes() =>
      Geolocator.getPositionStream(locationSettings: _settings()).map(_toFix);

  @override
  Stream<GpsFix> previewFixes() => Geolocator.getPositionStream(
    locationSettings: const LocationSettings(distanceFilter: 5),
  ).map(_toFix);

  static GpsFix _toFix(Position p) => GpsFix(
    timestampMs: p.timestamp.millisecondsSinceEpoch,
    latitude: p.latitude,
    longitude: p.longitude,
    altitude: p.hasAltitude ? p.altitude : null,
    horizontalAccuracy: p.hasAccuracy && p.accuracy > 0 ? p.accuracy : null,
    verticalAccuracy: p.hasAltitudeAccuracy && p.altitudeAccuracy > 0
        ? p.altitudeAccuracy
        : null,
    speed: p.hasSpeed && p.speed >= 0 ? p.speed : null,
    speedAccuracy: p.hasSpeedAccuracy && p.speedAccuracy > 0
        ? p.speedAccuracy
        : null,
    isMocked: p.isMocked,
  );

  @override
  Future<void> openAppSettings() => Geolocator.openAppSettings();

  @override
  Future<void> openLocationSettings() => Geolocator.openLocationSettings();
}
