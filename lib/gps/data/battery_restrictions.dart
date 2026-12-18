import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Android battery optimisation, which on some phones stops long recordings
/// even with the foreground service. Other platforms have nothing to check.
abstract interface class BatteryRestrictions {
  /// True when GOTI may run unrestricted (or the platform has no such limit).
  Future<bool> isUnrestricted();

  /// Opens the system list where the user can exempt GOTI.
  Future<void> openSettings();
}

class AndroidBatteryRestrictions implements BatteryRestrictions {
  static const _channel = MethodChannel('app.goti/battery');

  @override
  Future<bool> isUnrestricted() async {
    try {
      return await _channel.invokeMethod<bool>('isUnrestricted') ?? true;
    } on PlatformException {
      return true; // can't tell: don't nag
    } on MissingPluginException {
      return true;
    }
  }

  @override
  Future<void> openSettings() => _channel.invokeMethod<void>('openSettings');
}

class NoBatteryRestrictions implements BatteryRestrictions {
  const NoBatteryRestrictions();

  @override
  Future<bool> isUnrestricted() async => true;

  @override
  Future<void> openSettings() async {}
}

final batteryRestrictionsProvider = Provider<BatteryRestrictions>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? AndroidBatteryRestrictions()
      : const NoBatteryRestrictions(),
);

/// Re-read when the Record screen opens and when the app comes back from the
/// settings screen.
final batteryUnrestrictedProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(batteryRestrictionsProvider).isUnrestricted(),
);
