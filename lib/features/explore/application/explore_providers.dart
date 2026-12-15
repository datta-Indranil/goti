import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' show Geographic, UserLocation;

import '../../../core/database/app_database.dart';
import '../../../gps/application/recorder_controller.dart';
import '../../../gps/data/location_source.dart';
import '../../../routing/application/route_planner.dart';
import '../../../routing/domain/route_math.dart';
import '../../../routing/domain/route_models.dart';
import '../../auth/application/auth_providers.dart';

final savedRoutesProvider = StreamProvider<List<LocalRoute>>(
  (ref) => ref
      .watch(routesRepositoryProvider)
      .watchAll(ref.watch(currentUserIdProvider)),
);

final savedRouteProvider = StreamProvider.family<LocalRoute?, String>(
  (ref, id) => ref.watch(routesRepositoryProvider).watch(id),
);

final routePointsProvider = FutureProvider.family<List<GeoPoint>, String>(
  (ref, id) => ref.watch(routesRepositoryProvider).points(id),
);

final routeElevationProvider =
    Provider.family<AsyncValue<List<ElevationSample>>, String>(
      (ref, id) => ref.watch(routePointsProvider(id)).whenData(elevationAlong),
    );

enum MyLocationStatus {
  off,
  asking,
  on,
  denied,
  deniedForever,
  serviceDisabled,
  unsupported,
}

class MyLocationState {
  const MyLocationState(this.status, [this.locations]);

  final MyLocationStatus status;
  final Stream<UserLocation>? locations;
}

/// "Show my position" on maps. Location is requested only when the user
/// taps the button, used only while a map shows it, and never stored.
class MyLocationController extends Notifier<MyLocationState> {
  @override
  MyLocationState build() => const MyLocationState(MyLocationStatus.off);

  LocationSource get _source => ref.read(locationSourceProvider);

  Future<void> show() async {
    state = const MyLocationState(MyLocationStatus.asking);
    final access = await _source.ensureAccess();
    if (!ref.mounted) return;
    state = switch (access) {
      LocationAccess.granted => MyLocationState(
        MyLocationStatus.on,
        _source
            .previewFixes()
            .map(
              (f) => UserLocation(
                position: Geographic(lon: f.longitude, lat: f.latitude),
                accuracy: f.horizontalAccuracy,
                timestamp: DateTime.fromMillisecondsSinceEpoch(f.timestampMs),
              ),
            )
            .asBroadcastStream(),
      ),
      LocationAccess.denied => const MyLocationState(MyLocationStatus.denied),
      LocationAccess.deniedForever => const MyLocationState(
        MyLocationStatus.deniedForever,
      ),
      LocationAccess.serviceDisabled => const MyLocationState(
        MyLocationStatus.serviceDisabled,
      ),
      LocationAccess.unsupported => const MyLocationState(
        MyLocationStatus.unsupported,
      ),
    };
  }

  void hide() => state = const MyLocationState(MyLocationStatus.off);

  Future<void> openSettings() => _source.openAppSettings();
}

final myLocationProvider =
    NotifierProvider<MyLocationController, MyLocationState>(
      MyLocationController.new,
    );
