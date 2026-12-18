// Host side of integration_test/perf_test.dart: turns the recorded timeline
// into build/perf_timeline.timeline_summary.json (frame build/raster times).
import 'package:flutter_driver/flutter_driver.dart' as driver;
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  responseDataCallback: (data) async {
    if (data == null) return;
    final timeline = driver.Timeline.fromJson(
      data['timeline'] as Map<String, dynamic>,
    );
    final summary = driver.TimelineSummary.summarize(timeline);
    await summary.writeTimelineToFile(
      'perf_timeline',
      pretty: true,
      includeSummary: true,
    );
  },
);
