import 'package:drift/drift.dart';
import 'package:logging/logging.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import '../../../core/database/app_database.dart';
import '../../../core/domain/activity_visibility.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/units/units.dart';
import '../domain/user_preferences.dart';

/// Local-first settings. Every change is written to SQLite immediately and
/// marked `needsSync`; a push to `public.user_settings` follows when a user is
/// signed in and the server is reachable.
class SettingsRepository {
  SettingsRepository(this._db, this._client);

  final AppDatabase _db;
  final SupabaseClient? _client;
  static final _log = Logger('settings');

  SimpleSelectStatement<$LocalSettingsTable, LocalSettingsRow> get _row =>
      _db.select(_db.localSettings)..where((t) => t.id.equals(1));

  Stream<UserPreferences> watch() => _row.watchSingle().map(fromRow);

  Future<UserPreferences> read() async => fromRow(await _row.getSingle());

  static UserPreferences fromRow(LocalSettingsRow row) => UserPreferences(
    onboardingCompleted: row.onboardingCompleted,
    guestMode: row.guestMode,
    distanceUnit: DistanceUnit.fromName(row.distanceUnit),
    defaultVisibility: ActivityVisibility.fromName(row.defaultVisibility),
    hideStartEnd: row.hideStartEnd,
    startEndTrimM: row.startEndTrimM,
    autoAcceptFollowers: row.autoAcceptFollowers,
    needsSync: row.settingsNeedSync,
  );

  Future<void> _write(LocalSettingsCompanion changes) =>
      (_db.update(_db.localSettings)..where((t) => t.id.equals(1))).write(
        changes.copyWith(updatedAt: Value(DateTime.now().toUtc())),
      );

  Future<void> completeOnboarding(DistanceUnit unit) => _write(
    LocalSettingsCompanion(
      onboardingCompleted: const Value(true),
      distanceUnit: Value(unit.name),
      settingsNeedSync: const Value(true),
    ),
  );

  Future<void> setGuestMode(bool enabled) =>
      _write(LocalSettingsCompanion(guestMode: Value(enabled)));

  /// Saves locally, then tries to push. Never throws for network problems:
  /// the change stays queued (`needsSync`) and is retried later.
  Future<void> update(UserPreferences next, {String? userId}) async {
    await _write(
      LocalSettingsCompanion(
        distanceUnit: Value(next.distanceUnit.name),
        defaultVisibility: Value(next.defaultVisibility.name),
        hideStartEnd: Value(next.hideStartEnd),
        startEndTrimM: Value(next.startEndTrimM),
        autoAcceptFollowers: Value(next.autoAcceptFollowers),
        settingsNeedSync: const Value(true),
      ),
    );
    if (userId != null) await pushIfNeeded(userId);
  }

  /// Pushes pending local changes. Returns true when the server is up to date.
  Future<bool> pushIfNeeded(String userId) async {
    final client = _client;
    if (client == null) return false;
    final pending = await read();
    if (!pending.needsSync) return true;
    try {
      await client
          .from('user_settings')
          .update(pending.toServerJson())
          .eq('user_id', userId);
    } catch (error, stack) {
      final failure = mapDataError(error);
      if (failure is! NetworkFailure) {
        _log.warning('Settings push rejected', error, stack);
      }
      return false;
    }
    // Clear the flag only if nothing changed while the request was in flight.
    await _db.transaction(() async {
      final now = await read();
      if (now.sameSyncedValuesAs(pending)) {
        await _write(
          const LocalSettingsCompanion(settingsNeedSync: Value(false)),
        );
      }
    });
    return true;
  }

  /// Applies the server copy unless local changes are still pending, in which
  /// case local wins and is pushed instead.
  Future<void> syncWithServer(String userId) async {
    final client = _client;
    if (client == null) return;
    if (!await pushIfNeeded(userId)) return;
    try {
      final data = await client
          .from('user_settings')
          .select()
          .eq('user_id', userId)
          .maybeSingle();
      if (data == null) return;
      await _db.transaction(() async {
        if ((await read()).needsSync) return; // edited meanwhile; push later
        await _write(
          LocalSettingsCompanion(
            distanceUnit: Value(
              DistanceUnit.fromName(data['distance_unit'] as String?).name,
            ),
            defaultVisibility: Value(
              ActivityVisibility.fromName(
                data['default_activity_visibility'] as String?,
              ).name,
            ),
            hideStartEnd: Value(data['hide_start_end'] as bool? ?? true),
            startEndTrimM: Value(
              (data['start_end_trim_m'] as num?)?.toInt() ?? 200,
            ),
            autoAcceptFollowers: Value(
              data['auto_accept_followers'] as bool? ?? true,
            ),
          ),
        );
      });
    } catch (error, stack) {
      if (mapDataError(error) is! NetworkFailure) {
        _log.warning('Settings pull failed', error, stack);
      }
    }
  }
}
