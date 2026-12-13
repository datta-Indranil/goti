import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/providers.dart';
import '../../../core/router/app_gate.dart';
import '../../../sync/guest_rides.dart';
import '../../../sync/sync_providers.dart';
import '../../../sync/sync_status.dart';
import '../../auth/application/auth_providers.dart';

final syncStatusRepositoryProvider = Provider<SyncStatusRepository>(
  (ref) => SyncStatusRepository(
    ref.watch(databaseProvider),
    clock: ref.watch(clockProvider),
  ),
);

final syncOverviewProvider = StreamProvider<SyncOverview>(
  (ref) => ref.watch(syncStatusRepositoryProvider).watchOverview(),
);

final syncIssuesProvider = StreamProvider<List<SyncIssue>>(
  (ref) => ref.watch(syncStatusRepositoryProvider).watchIssues(),
);

final guestRidesProvider = Provider<GuestRides>(
  (ref) =>
      GuestRides(ref.watch(databaseProvider), clock: ref.watch(clockProvider)),
);

/// Device-only rides the signed-in user hasn't decided about yet.
final pendingGuestRidesProvider = StreamProvider<int>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return Stream.value(0);
  return ref.watch(guestRidesProvider).watchPending(userId);
});

/// Status line, "Sync now" and the way to the issues list (Settings).
class SyncSection extends ConsumerStatefulWidget {
  const SyncSection({super.key});

  @override
  ConsumerState<SyncSection> createState() => _SyncSectionState();
}

class _SyncSectionState extends ConsumerState<SyncSection> {
  var _syncing = false;

  Future<void> _syncNow() async {
    setState(() => _syncing = true);
    try {
      await ref.read(syncCoordinatorProvider).syncAll();
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = ref.watch(syncOverviewProvider).value ?? SyncOverview.empty;
    final (icon, color, text) = switch (o) {
      SyncOverview(issues: > 0) => (
        Icons.sync_problem_outlined,
        GotiColors.warning,
        '${o.issues} ${o.issues == 1 ? 'item needs' : 'items need'} your attention',
      ),
      SyncOverview(pending: > 0) => (
        Icons.cloud_upload_outlined,
        GotiColors.textSecondary,
        '${o.pending} waiting to sync',
      ),
      _ => (
        Icons.cloud_done_outlined,
        GotiColors.success,
        'Everything is synced',
      ),
    };
    return Column(
      children: [
        ListTile(
          leading: Icon(icon, color: color),
          title: Text(text),
          subtitle: const Text('Rides and goals sync when you are online.'),
          trailing: _syncing
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : TextButton(onPressed: _syncNow, child: const Text('Sync now')),
        ),
        if (o.issues > 0)
          ListTile(
            leading: const Icon(Icons.list_alt_outlined),
            title: const Text('Sync issues'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.syncIssues),
          ),
      ],
    );
  }
}

class SyncIssuesScreen extends ConsumerWidget {
  const SyncIssuesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final issues = ref.watch(syncIssuesProvider);
    final repo = ref.read(syncStatusRepositoryProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Sync issues')),
      body: switch (issues) {
        AsyncData(:final value) when value.isEmpty => const Padding(
          padding: EdgeInsets.all(GotiSpace.lg),
          child: EmptyState(
            icon: Icons.cloud_done_outlined,
            title: 'No sync issues',
            message: 'Everything on this device is in your account.',
          ),
        ),
        AsyncData(:final value) => ListView(
          padding: const EdgeInsets.all(GotiSpace.lg),
          children: [
            ReadableWidth(
              maxWidth: 720,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final i in value)
                    Padding(
                      padding: const EdgeInsets.only(bottom: GotiSpace.md),
                      child: _IssueCard(issue: i, repo: repo),
                    ),
                ],
              ),
            ),
          ],
        ),
        AsyncError() => const Center(
          child: Text(
            "Sync status couldn't be loaded.",
            style: GotiText.bodySecondary,
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _IssueCard extends ConsumerWidget {
  const _IssueCard({required this.issue, required this.repo});

  final SyncIssue issue;
  final SyncStatusRepository repo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final i = issue;
    final deleted = i.kind == SyncIssueKind.deletedElsewhere;
    return GotiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(i.title, style: GotiText.title),
          const SizedBox(height: GotiSpace.xs),
          Text(
            deleted
                ? 'Deleted on another device while it had changes here that '
                      'were not synced yet.'
                : 'Could not be uploaded after ${i.attempts} '
                      '${i.attempts == 1 ? 'try' : 'tries'}. It is safe on '
                      'this device.',
            style: GotiText.bodySecondary,
          ),
          if (i.error != null) ...[
            const SizedBox(height: GotiSpace.xs),
            Text(
              i.error!,
              style: GotiText.label.copyWith(fontSize: 12),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: GotiSpace.md),
          Wrap(
            spacing: GotiSpace.sm,
            runSpacing: GotiSpace.sm,
            children: deleted
                ? [
                    OutlinedButton(
                      onPressed: () =>
                          repo.resolveDeletedElsewhere(i.entityId, keep: true),
                      child: const Text('Keep on this device'),
                    ),
                    TextButton(
                      onPressed: () =>
                          repo.resolveDeletedElsewhere(i.entityId, keep: false),
                      style: TextButton.styleFrom(
                        foregroundColor: GotiColors.danger,
                      ),
                      child: const Text('Delete here too'),
                    ),
                  ]
                : [
                    FilledButton(
                      onPressed: () async {
                        await repo.retry(i.jobId!);
                        await ref.read(syncCoordinatorProvider).syncAll();
                      },
                      child: const Text('Try again'),
                    ),
                    TextButton(
                      onPressed: () => repo.giveUp(i.jobId!),
                      child: const Text('Keep only on this device'),
                    ),
                  ],
          ),
        ],
      ),
    );
  }
}

/// Offered once after sign-in when rides were saved without an account.
class GuestRidesBanner extends ConsumerWidget {
  const GuestRidesBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(pendingGuestRidesProvider).value ?? 0;
    final userId = ref.watch(currentUserIdProvider);
    if (n == 0 || userId == null) return const SizedBox.shrink();
    final rides = ref.read(guestRidesProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: GotiSpace.lg),
      child: GotiCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$n ${n == 1 ? 'ride was' : 'rides were'} saved on this device '
              'without an account',
              style: GotiText.title,
            ),
            const SizedBox(height: GotiSpace.xs),
            const Text(
              'Add them to your account to back them up and see them on your '
              'other devices. Nothing is uploaded unless you choose to.',
              style: GotiText.bodySecondary,
            ),
            const SizedBox(height: GotiSpace.md),
            Wrap(
              spacing: GotiSpace.sm,
              runSpacing: GotiSpace.sm,
              children: [
                FilledButton(
                  onPressed: () async {
                    await rides.attach(userId);
                    ref.read(syncCoordinatorProvider).syncAll().ignore();
                  },
                  child: const Text('Add to my account'),
                ),
                TextButton(
                  onPressed: () => rides.keepLocal(userId),
                  child: const Text('Keep on this device'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
