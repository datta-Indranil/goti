import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../community/application/community_providers.dart';
import '../../../community/domain/community_models.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/router/app_gate.dart';
import '../../auth/application/auth_providers.dart';
import '../../settings/application/settings_providers.dart';
import 'community_widgets.dart';

/// Someone's profile as you may see it, with their visible activities.
class AthleteScreen extends ConsumerWidget {
  const AthleteScreen({required this.userId, super.key});

  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(communityRemoteProvider) == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Profile')),
        body: const CommunityUnavailable(),
      );
    }
    final profile = ref.watch(profileCardProvider(userId));
    final p = profile.value;
    return Scaffold(
      appBar: AppBar(
        title: Text(p?.person.label ?? 'Profile'),
        actions: [
          if (p != null && !p.isMe)
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (v) => switch (v) {
                'block' => _block(context, ref, p.person),
                _ => showReportSheet(
                  context,
                  ref,
                  ReportTarget(userId: p.person.id),
                  what: p.person.label,
                ),
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'block', child: Text('Block')),
                PopupMenuItem(value: 'report', child: Text('Report')),
              ],
            ),
        ],
      ),
      body: switch (profile) {
        AsyncData(value: null) => const Center(
          child: Padding(
            padding: EdgeInsets.all(GotiSpace.lg),
            child: EmptyState(
              icon: Icons.person_off_outlined,
              title: 'Profile not available',
              message: "This person doesn't exist or isn't visible to you.",
            ),
          ),
        ),
        AsyncData(value: final card?) => _Profile(card: card),
        AsyncError(:final error) => Center(
          child: Padding(
            padding: const EdgeInsets.all(GotiSpace.lg),
            child: EmptyState(
              icon: Icons.cloud_off_outlined,
              title: "Couldn't load this profile",
              message: describeError(error),
              action: SecondaryButton(
                label: 'Try again',
                onPressed: () => ref.invalidate(profileCardProvider(userId)),
              ),
            ),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Future<void> _block(
    BuildContext context,
    WidgetRef ref,
    Person person,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Block ${person.label}?'),
        content: const Text(
          "You'll stop following each other. Neither of you will see the "
          "other's profile, rides, likes or comments. They aren't told. "
          'You can unblock in Settings › Blocked people.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Block'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final failure = await ref.read(peopleActionsProvider).block(person.id);
    if (!context.mounted) return;
    if (failure != null) {
      showFailure(context, failure);
      return;
    }
    showGotiSnackBar(context, '${person.label} is blocked.');
    if (context.canPop()) context.pop();
  }
}

class _Profile extends ConsumerWidget {
  const _Profile({required this.card});

  final ProfileCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fmt = ref.watch(unitFormatterProvider);
    final feed = ref.watch(feedProvider(card.person.id));
    final p = card.person;
    final items = feed.value?.items ?? const <ActivityCard>[];
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(profileCardProvider(p.id));
        await ref.read(feedProvider(p.id).notifier).refresh();
      },
      child: ListView.builder(
        padding: const EdgeInsets.all(GotiSpace.lg),
        itemCount: items.length + 2,
        itemBuilder: (context, i) {
          if (i == 0) return _Header(card: card, fmtDistance: fmt.distance);
          if (i == items.length + 1) {
            return switch (feed) {
              AsyncData(value: final s) when s.items.isEmpty => Padding(
                padding: const EdgeInsets.all(GotiSpace.lg),
                child: Text(
                  card.isMe
                      ? 'Your synced rides appear here.'
                      : card.iFollow == FollowState.accepted
                      ? 'No rides to show yet.'
                      : 'No public rides. Follow ${p.label} to see rides '
                            'shared with followers.',
                  style: GotiText.bodySecondary,
                  textAlign: TextAlign.center,
                ),
              ),
              AsyncData(value: final s) when s.hasMore => Center(
                child: TextButton(
                  onPressed: s.loadingMore
                      ? null
                      : () => ref.read(feedProvider(p.id).notifier).loadMore(),
                  child: Text(s.moreError != null ? 'Try again' : 'Show more'),
                ),
              ),
              AsyncError(:final error) => Padding(
                padding: const EdgeInsets.all(GotiSpace.lg),
                child: Text(describeError(error)),
              ),
              AsyncLoading() => const Padding(
                padding: EdgeInsets.all(GotiSpace.lg),
                child: Center(child: CircularProgressIndicator()),
              ),
              _ => const SizedBox.shrink(),
            };
          }
          final c = items[i - 1];
          return Padding(
            padding: const EdgeInsets.only(bottom: GotiSpace.md),
            child: ReadableWidth(
              maxWidth: 640,
              child: ActivityFeedCard(card: c, line: feed.value!.lines[c.id]),
            ),
          );
        },
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.card, required this.fmtDistance});

  final ProfileCard card;
  final Object Function(double) fmtDistance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = card.person;
    return ReadableWidth(
      maxWidth: 640,
      child: Padding(
        padding: const EdgeInsets.only(bottom: GotiSpace.lg),
        child: GotiCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  PersonAvatar(person: p, size: 72),
                  const SizedBox(width: GotiSpace.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.label, style: GotiText.title),
                        if (p.username != null)
                          Text('@${p.username}', style: GotiText.label),
                        if (p.city != null)
                          Text(p.city!, style: GotiText.bodySecondary),
                        if (card.joined != null)
                          Text(
                            'Joined ${DateFormat.yMMMM().format(card.joined!.toLocal())}',
                            style: GotiText.label,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (card.bio != null && card.bio!.trim().isNotEmpty) ...[
                const SizedBox(height: GotiSpace.md),
                Text(card.bio!, style: GotiText.body),
              ],
              const SizedBox(height: GotiSpace.md),
              Wrap(
                spacing: GotiSpace.sm,
                runSpacing: GotiSpace.xs,
                children: [
                  _Count(
                    label: plural(card.followerCount, 'follower'),
                    onTap: () => context.push(Routes.followers(p.id)),
                  ),
                  _Count(
                    label: '${card.followingCount} following',
                    onTap: () => context.push(Routes.following(p.id)),
                  ),
                  _Count(
                    label: plural(card.activityCount, 'activity', 'activities'),
                  ),
                  Chip(
                    label: Text('${fmtDistance(card.totalDistanceM)} total'),
                  ),
                ],
              ),
              if (card.isMe && card.pendingRequestCount > 0) ...[
                const SizedBox(height: GotiSpace.sm),
                InlineBanner(
                  message:
                      '${card.pendingRequestCount} follow '
                      '${card.pendingRequestCount == 1 ? 'request' : 'requests'}'
                      ' waiting',
                  icon: Icons.person_add_alt_outlined,
                  actionLabel: 'Review',
                  onAction: () => context.push(Routes.followers(p.id)),
                ),
              ],
              if (!card.isMe) ...[
                const SizedBox(height: GotiSpace.md),
                Wrap(
                  spacing: GotiSpace.md,
                  runSpacing: GotiSpace.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FollowButton(person: p, state: card.iFollow),
                    if (card.followsMe == FollowState.accepted)
                      const Text('Follows you', style: GotiText.label),
                  ],
                ),
                if (card.iFollow == FollowState.pending)
                  const Padding(
                    padding: EdgeInsets.only(top: GotiSpace.xs),
                    child: Text(
                      'They approve followers. You will see their '
                      'followers-only rides once they accept.',
                      style: GotiText.label,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Text(label);
    return onTap == null
        ? Chip(label: text)
        : ActionChip(label: text, onPressed: onTap);
  }
}

/// Followers or following of a person. Your own lists can approve, decline
/// and remove.
class FollowListScreen extends ConsumerWidget {
  const FollowListScreen({required this.userId, required this.kind, super.key});

  final String userId;
  final FollowListKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = kind == FollowListKind.followers ? 'Followers' : 'Following';
    if (ref.watch(communityRemoteProvider) == null) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const CommunityUnavailable(),
      );
    }
    final me = ref.watch(currentUserIdProvider);
    final mine = me == userId;
    final list = ref.watch(followListProvider((userId, kind)));
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: switch (list) {
        AsyncData(value: final rows) when rows.isEmpty => Center(
          child: Padding(
            padding: const EdgeInsets.all(GotiSpace.lg),
            child: EmptyState(
              icon: Icons.people_outline,
              title: kind == FollowListKind.followers
                  ? 'No followers yet'
                  : 'Not following anyone yet',
              message: mine && kind == FollowListKind.following
                  ? 'Find riders from the Community tab.'
                  : '',
            ),
          ),
        ),
        AsyncData(value: final rows) => ListView(
          children: [
            for (final row in rows)
              _FollowRow(
                entry: row,
                kind: kind,
                mine: mine,
                isMe: row.person.id == me,
              ),
          ],
        ),
        AsyncError(:final error) => Center(
          child: EmptyState(
            icon: Icons.cloud_off_outlined,
            title: "Couldn't load the list",
            message: describeError(error),
            action: SecondaryButton(
              label: 'Try again',
              onPressed: () =>
                  ref.invalidate(followListProvider((userId, kind))),
            ),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _FollowRow extends ConsumerWidget {
  const _FollowRow({
    required this.entry,
    required this.kind,
    required this.mine,
    required this.isMe,
  });

  final FollowEntry entry;
  final FollowListKind kind;
  final bool mine;
  final bool isMe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = entry.person;
    final actions = ref.read(peopleActionsProvider);
    final pending = entry.status == FollowState.pending;

    Widget? trailing;
    if (mine && kind == FollowListKind.followers && pending) {
      // Buttons go under the name, so they fit on narrow screens and with
      // large text.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PersonTile(person: p, subtitle: 'Wants to follow you'),
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: 72,
              end: GotiSpace.lg,
              bottom: GotiSpace.sm,
            ),
            child: Wrap(
              spacing: GotiSpace.sm,
              runSpacing: GotiSpace.xs,
              children: [
                FilledButton(
                  onPressed: () async {
                    final f = await actions.approve(p.id);
                    if (context.mounted) showFailure(context, f);
                  },
                  child: const Text('Approve'),
                ),
                OutlinedButton(
                  onPressed: () async {
                    final f = await actions.removeFollower(p.id);
                    if (context.mounted) showFailure(context, f);
                  },
                  child: const Text('Decline'),
                ),
              ],
            ),
          ),
        ],
      );
    } else if (mine && kind == FollowListKind.followers) {
      trailing = PopupMenuButton<String>(
        tooltip: 'Options for ${p.label}',
        onSelected: (_) async {
          final ok = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text('Remove ${p.label} as a follower?'),
              content: const Text(
                "They won't be told, and they can ask to follow you again.",
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Remove'),
                ),
              ],
            ),
          );
          if (ok != true) return;
          final f = await actions.removeFollower(p.id);
          if (context.mounted) showFailure(context, f);
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'remove', child: Text('Remove follower')),
        ],
      );
    } else if (!isMe) {
      trailing = FollowButton(person: p, state: entry.iFollow);
    }

    return PersonTile(
      person: p,
      subtitle: pending
          ? (kind == FollowListKind.followers
                ? 'Wants to follow you'
                : 'Request sent')
          : null,
      trailing: trailing,
    );
  }
}
