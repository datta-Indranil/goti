import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/core/providers.dart';
import 'package:goti/features/activities/presentation/activity_photos_section.dart';
import 'package:goti/photos/photos_repository.dart';
import 'package:goti/sync/sync_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/harness.dart';
import '../../helpers/test_database.dart';
import '../../photos/photo_processing_test.dart' show cameraJpeg;

void main() {
  late AppDatabase db;
  late List<Uint8List> picked;

  setUp(() {
    db = openTestDatabase();
    picked = [];
  });
  tearDown(() => db.close());

  Future<LocalActivity> guestRide(WidgetTester tester) async {
    late LocalActivity a;
    await tester.runAsync(() async {
      await insertActivity(db, id: 'g1', start: DateTime.utc(2026, 12, 18));
      a = await (db.select(
        db.activities,
      )..where((t) => t.id.equals('g1'))).getSingle();
    });
    return a;
  }

  Future<void> pumpSection(WidgetTester tester, LocalActivity a) async {
    await tester.pumpWidget(
      harness(
        Scaffold(
          body: SingleChildScrollView(
            child: ActivityPhotosSection(activity: a),
          ),
        ),
        overrides: [
          databaseProvider.overrideWithValue(db),
          syncRemoteProvider.overrideWithValue(null),
          photoPickerProvider.overrideWithValue((max) async => picked),
        ],
      ),
    );
    await settle(tester);
  }

  testWidgets('add a photo, see it with its status, delete it', (tester) async {
    useSurface(tester);
    final a = await guestRide(tester);
    await pumpSection(tester, a);
    expect(find.text('0/10'), findsOneWidget);
    expect(find.textContaining('without location'), findsOneWidget);

    picked = [cameraJpeg(width: 600, height: 400, orientation: 1)];
    await tester.tap(find.text('Add photos'));
    await settle(tester, rounds: 20);
    expect(find.text('1/10'), findsOneWidget);
    expect(find.bySemanticsLabel('Photo, On this device only'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    await tester.tap(find.byTooltip('Delete photo'));
    await settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await settle(tester);
    expect(find.text('0/10'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('an unreadable file is explained', (tester) async {
    useSurface(tester);
    final a = await guestRide(tester);
    await pumpSection(tester, a);
    picked = [Uint8List.fromList(utf8.encode('HEIC pretending'))];
    await tester.tap(find.text('Add photos'));
    await settle(tester, rounds: 20);
    expect(find.textContaining('HEIC and RAW'), findsOneWidget);
    expect(find.text('0/10'), findsOneWidget);
    await finish(tester);
  });
}

Future<void> settle(WidgetTester tester, {int rounds = 6}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Lets Drift's stream timers finish before the test ends.
Future<void> finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}
