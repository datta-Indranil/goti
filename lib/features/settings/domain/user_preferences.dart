import 'package:freezed_annotation/freezed_annotation.dart';

import '../../../core/domain/activity_visibility.dart';
import '../../../core/units/units.dart';

part 'user_preferences.freezed.dart';

/// Device + account preferences. The first two fields are device-only; the
/// rest mirror `public.user_settings` and sync when signed in.
@freezed
abstract class UserPreferences with _$UserPreferences {
  const factory UserPreferences({
    @Default(false) bool onboardingCompleted,
    @Default(false) bool guestMode,
    @Default(DistanceUnit.metric) DistanceUnit distanceUnit,
    @Default(ActivityVisibility.followers) ActivityVisibility defaultVisibility,
    @Default(true) bool hideStartEnd,
    @Default(200) int startEndTrimM,
    @Default(true) bool autoAcceptFollowers,
    @Default(false) bool needsSync,
  }) = _UserPreferences;

  const UserPreferences._();

  /// The subset stored on the server, in `public.user_settings` column names.
  Map<String, Object> toServerJson() => {
    'distance_unit': distanceUnit.name,
    'default_activity_visibility': defaultVisibility.name,
    'hide_start_end': hideStartEnd,
    'start_end_trim_m': startEndTrimM,
    'auto_accept_followers': autoAcceptFollowers,
  };

  bool sameSyncedValuesAs(UserPreferences other) =>
      distanceUnit == other.distanceUnit &&
      defaultVisibility == other.defaultVisibility &&
      hideStartEnd == other.hideStartEnd &&
      startEndTrimM == other.startEndTrimM &&
      autoAcceptFollowers == other.autoAcceptFollowers;
}
