import 'dart:math' as math;

/// A "nice" step (1, 2 or 5 × 10ⁿ) so that [span] splits into about
/// [ticks] intervals.
double niceStep(double span, {int ticks = 4}) {
  if (span <= 0 || !span.isFinite) return 1;
  final raw = span / ticks;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  for (final m in const [1.0, 2.0, 2.5, 5.0, 10.0]) {
    if (raw <= m * mag) return m * mag;
  }
  return 10 * mag;
}

/// Axis bounds rounded outward to multiples of a nice step.
({double min, double max, double step}) niceRange(
  double min,
  double max, {
  int ticks = 4,
}) {
  if (max <= min) max = min + 1;
  final step = niceStep(max - min, ticks: ticks);
  return (
    min: (min / step).floorToDouble() * step,
    max: (max / step).ceilToDouble() * step,
    step: step,
  );
}
