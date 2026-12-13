/// Every tunable threshold of the GPS pipeline. Defaults were validated against
/// simulated rides (see docs/GPS_RECORDING.md §3 and tool/gps_reference/), and
/// must stay identical to `GpsConfig` in tool/gps_reference/reference.py; the
/// golden tests compare them field by field.
///
/// [version] is stored with each activity so statistics can be explained or
/// recomputed after the algorithm changes.
class GpsConfig {
  const GpsConfig({
    this.version = 1,
    this.maxHorizontalAccuracyM = 25.0,
    this.unknownAccuracyM = 10.0,
    this.maxSampleAgeMs = 10000,
    this.maxPlausibleSpeedMps = 33.0,
    this.jumpResetCount = 3,
    this.kalmanAccelSigmaMps2 = 1.0,
    this.accuracyToSigma = 1.5,
    this.initialVelocitySigmaMps = 5.0,
    this.maxIntegrationGapMs = 3000,
    this.motionMedianSamples = 5,
    this.deviceSpeedHoldMs = 3000,
    this.displacementWindowMs = 10000,
    this.movingSpeedMps = 0.8,
    this.stoppedSpeedMps = 0.5,
    this.stopHoldMs = 5000,
    this.maxDeviceSpeedAccuracyMps = 2.0,
    this.speedWindowMs = 5000,
    this.maxSpeedHorizontalAccuracyM = 15.0,
    this.maxVerticalAccuracyM = 20.0,
    this.elevationWindowMs = 20000,
    this.elevationThresholdM = 5.0,
    this.gapInterruptionMs = 30000,
  });

  final int version;

  /// Fixes reporting a worse horizontal accuracy are rejected.
  final double maxHorizontalAccuracyM;

  /// Accuracy assumed when the platform reports none.
  final double unknownAccuracyM;

  /// Fixes delivered later than this after their own timestamp are stale.
  final int maxSampleAgeMs;

  /// Implied speeds above this (≈119 km/h) are treated as GPS jumps.
  final double maxPlausibleSpeedMps;

  /// After this many mutually consistent "jumps" the anchor itself was wrong
  /// and the segment restarts at the new position.
  final int jumpResetCount;

  /// Kalman process noise (white acceleration), m/s².
  final double kalmanAccelSigmaMps2;

  /// Reported accuracy is ~68 % radius ≈ 1.5 σ per axis.
  final double accuracyToSigma;
  final double initialVelocitySigmaMps;

  /// Distance is the integral of speed over intervals up to this long; longer
  /// gaps use the straight line between smoothed positions.
  final int maxIntegrationGapMs;

  /// Moving/stopped decisions use the median of this many recent speeds.
  final int motionMedianSamples;

  /// A missing Doppler speed is bridged with the last one for this long.
  final int deviceSpeedHoldMs;

  /// Without Doppler speed, motion is judged from smoothed displacement over
  /// this window, less the fix accuracy.
  final int displacementWindowMs;

  final double movingSpeedMps;
  final double stoppedSpeedMps;

  /// Speed must stay below [stoppedSpeedMps] this long to count as a stop;
  /// the hold period is then removed from moving time and distance.
  final int stopHoldMs;

  final double maxDeviceSpeedAccuracyMps;

  /// Max speed is the best average over a full window of this length.
  final int speedWindowMs;
  final double maxSpeedHorizontalAccuracyM;

  final double maxVerticalAccuracyM;

  /// Altitude is median-smoothed over this window, then counted with a
  /// hysteresis of [elevationThresholdM].
  final int elevationWindowMs;
  final double elevationThresholdM;

  /// Gaps between accepted fixes longer than this count as interruptions.
  final int gapInterruptionMs;

  /// Snake-case map matching the reference implementation's field names.
  Map<String, num> toJson() => {
    'version': version,
    'max_horizontal_accuracy_m': maxHorizontalAccuracyM,
    'unknown_accuracy_m': unknownAccuracyM,
    'max_sample_age_ms': maxSampleAgeMs,
    'max_plausible_speed_mps': maxPlausibleSpeedMps,
    'jump_reset_count': jumpResetCount,
    'kalman_accel_sigma_mps2': kalmanAccelSigmaMps2,
    'accuracy_to_sigma': accuracyToSigma,
    'initial_velocity_sigma_mps': initialVelocitySigmaMps,
    'max_integration_gap_ms': maxIntegrationGapMs,
    'motion_median_samples': motionMedianSamples,
    'device_speed_hold_ms': deviceSpeedHoldMs,
    'displacement_window_ms': displacementWindowMs,
    'moving_speed_mps': movingSpeedMps,
    'stopped_speed_mps': stoppedSpeedMps,
    'stop_hold_ms': stopHoldMs,
    'max_device_speed_accuracy_mps': maxDeviceSpeedAccuracyMps,
    'speed_window_ms': speedWindowMs,
    'max_speed_horizontal_accuracy_m': maxSpeedHorizontalAccuracyM,
    'max_vertical_accuracy_m': maxVerticalAccuracyM,
    'elevation_window_ms': elevationWindowMs,
    'elevation_threshold_m': elevationThresholdM,
    'gap_interruption_ms': gapInterruptionMs,
  };
}
