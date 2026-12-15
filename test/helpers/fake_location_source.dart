import 'dart:async';

import 'package:goti/gps/data/location_source.dart';
import 'package:goti/gps/domain/geo.dart';

/// Scripted [LocationSource] for recorder tests.
class FakeLocationSource implements LocationSource {
  FakeLocationSource({this.access = LocationAccess.granted});

  LocationAccess access;
  final _controller = StreamController<GpsFix>.broadcast();
  int listens = 0;
  int settingsOpened = 0;

  @override
  Future<LocationAccess> ensureAccess() async => access;

  @override
  Future<void> requestNotificationPermission() async {}

  @override
  Stream<GpsFix> fixes() {
    listens++;
    return _controller.stream;
  }

  int previewListens = 0;

  @override
  Stream<GpsFix> previewFixes() {
    previewListens++;
    return _controller.stream;
  }

  @override
  Future<void> openAppSettings() async => settingsOpened++;

  @override
  Future<void> openLocationSettings() async => settingsOpened++;

  void emit(GpsFix fix) => _controller.add(fix);
}

const startLat = 23.7808;
const startLon = 90.4135;

double northOf(double lat, double metres) =>
    lat + metres / earthRadiusM * 180 / 3.141592653589793;

/// A fix [i] seconds after [t0Ms], [i]·[speed] metres north of the start.
GpsFix fixAt(int t0Ms, int i, {double speed = 5}) => GpsFix(
  timestampMs: t0Ms + i * 1000,
  latitude: northOf(startLat, i * speed),
  longitude: startLon,
  horizontalAccuracy: 5,
  verticalAccuracy: 5,
  speed: speed,
  speedAccuracy: 0.3,
);
