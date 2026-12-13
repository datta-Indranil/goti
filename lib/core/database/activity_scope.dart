import 'package:drift/drift.dart';

import 'app_database.dart';

/// The local activities the person using the app may see: their own, plus
/// rides recorded on this device without an account (which they can attach
/// to their account). Another account's rides on a shared device stay hidden.
Expression<bool> visibleTo($ActivitiesTable t, String? userId) => userId == null
    ? t.userId.isNull()
    : (t.userId.equals(userId) | t.userId.isNull());

/// Finished, not deleted, and visible to [userId].
Expression<bool> finishedFor($ActivitiesTable t, String? userId) =>
    t.status.equals('finished') & t.deletedAt.isNull() & visibleTo(t, userId);
