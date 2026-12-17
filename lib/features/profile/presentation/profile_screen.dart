import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../analytics/application/analytics_providers.dart';
import '../../../community/application/community_providers.dart';
import '../../community/presentation/community_widgets.dart' show plural;
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/router/app_gate.dart';
import '../../auth/application/auth_providers.dart';
import '../../settings/application/settings_providers.dart';
import '../application/profile_providers.dart';
import '../domain/profile.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authStateProvider).value;
    final signedIn = auth?.isSignedIn ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.go(Routes.settings),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(GotiSpace.lg),
        children: [
          ReadableWidth(
            maxWidth: 720,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (signedIn)
                  _SignedInProfile(email: auth?.email)
                else
                  const _GuestProfile(),
                const SizedBox(height: GotiSpace.xl),
                const _ProgressLinks(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SignedInProfile extends ConsumerWidget {
  const _SignedInProfile({this.email});

  final String? email;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(myProfileProvider);
    final needsSync = ref.watch(preferencesProvider).value?.needsSync ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        switch (profile) {
          AsyncData(value: final p?) => _ProfileHeader(profile: p),
          AsyncData() || AsyncError() => GotiCard(
            child: EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Profile not loaded yet',
              message:
                  'Signed in as ${email ?? 'your account'}. Your profile '
                  'will appear once GOTI can reach the server.',
            ),
          ),
          _ => const Padding(
            padding: EdgeInsets.all(GotiSpace.xl),
            child: Center(child: CircularProgressIndicator()),
          ),
        },
        const _SocialRow(),
        const SizedBox(height: GotiSpace.md),
        Row(
          children: [
            Icon(
              needsSync
                  ? Icons.sync_problem_outlined
                  : Icons.cloud_done_outlined,
              size: 16,
              color: needsSync ? GotiColors.warning : GotiColors.success,
            ),
            const SizedBox(width: GotiSpace.xs),
            Text(
              needsSync
                  ? 'Settings saved on this device, waiting to sync'
                  : 'Settings synced',
              style: GotiText.label,
            ),
          ],
        ),
        const SizedBox(height: GotiSpace.xl),
        SecondaryButton(
          label: 'Edit profile',
          onPressed: profile.value == null
              ? null
              : () => context.go(Routes.editProfile),
        ),
      ],
    );
  }
}

/// Followers, following and waiting requests, from the server. Hidden while
/// offline (the rest of the profile still works).
class _SocialRow extends ConsumerWidget {
  const _SocialRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final card = ref.watch(myProfileCardProvider).value;
    if (card == null) return const SizedBox.shrink();
    final id = card.person.id;
    return Padding(
      padding: const EdgeInsets.only(top: GotiSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: GotiSpace.sm,
            runSpacing: GotiSpace.xs,
            children: [
              ActionChip(
                label: Text(plural(card.followerCount, 'follower')),
                onPressed: () => context.push(Routes.followers(id)),
              ),
              ActionChip(
                label: Text('${card.followingCount} following'),
                onPressed: () => context.push(Routes.following(id)),
              ),
              ActionChip(
                avatar: const Icon(Icons.public, size: 16),
                label: const Text('As others see you'),
                onPressed: () => context.push(Routes.athlete(id)),
              ),
            ],
          ),
          if (card.pendingRequestCount > 0) ...[
            const SizedBox(height: GotiSpace.sm),
            InlineBanner(
              icon: Icons.person_add_alt_outlined,
              message:
                  '${card.pendingRequestCount} follow '
                  '${card.pendingRequestCount == 1 ? 'request' : 'requests'} '
                  'waiting',
              actionLabel: 'Review',
              onAction: () => context.push(Routes.followers(id)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Shortcuts to everything computed from the rides on this device. They
/// work the same with or without an account.
class _ProgressLinks extends ConsumerWidget {
  const _ProgressLinks();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(finishedActivitiesProvider).value?.length;
    final goals = ref.watch(goalsProvider).value?.where((g) => !g.archived);
    final earned = ref.watch(achievementsProvider).value?.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Your progress'),
        const SizedBox(height: GotiSpace.sm),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _LinkTile(
                icon: Icons.list_alt_outlined,
                title: 'Activities',
                subtitle: count == null
                    ? 'History, calendar and search'
                    : '$count ${count == 1 ? 'activity' : 'activities'}',
                route: Routes.history,
              ),
              const Divider(height: 1),
              const _LinkTile(
                icon: Icons.insights_outlined,
                title: 'Analytics',
                subtitle: 'Totals and trends from 7 days to all time',
                route: Routes.analytics,
              ),
              const Divider(height: 1),
              _LinkTile(
                icon: Icons.emoji_events_outlined,
                title: 'Records & achievements',
                subtitle: earned == null || earned == 0
                    ? 'Best efforts, personal bests, milestones'
                    : '$earned ${earned == 1 ? 'achievement' : 'achievements'} earned',
                route: Routes.records,
              ),
              const Divider(height: 1),
              _LinkTile(
                icon: Icons.flag_outlined,
                title: 'Goals',
                subtitle: goals == null || goals.isEmpty
                    ? 'Weekly, monthly and yearly targets'
                    : '${goals.length} active',
                route: Routes.goals,
              ),
              const Divider(height: 1),
              const _LinkTile(
                icon: Icons.folder_open_outlined,
                title: 'Your data',
                subtitle: 'Export, import GPX, delete',
                route: Routes.data,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LinkTile extends StatelessWidget {
  const _LinkTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.route,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String route;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: GotiColors.accent),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.go(route),
    );
  }
}

class _ProfileHeader extends ConsumerWidget {
  const _ProfileHeader({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final avatarUrl = ref
        .watch(profileRepositoryProvider)
        .avatarUrl(profile.avatarPath);

    return GotiCard(
      child: Row(
        children: [
          ProfileAvatar(
            initials: profile.initials,
            imageUrl: avatarUrl,
            size: 72,
          ),
          const SizedBox(width: GotiSpace.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profile.displayName.isEmpty
                      ? 'Unnamed rider'
                      : profile.displayName,
                  style: GotiText.title,
                ),
                if (profile.username != null)
                  Text('@${profile.username}', style: GotiText.label),
                if (profile.city != null) ...[
                  const SizedBox(height: GotiSpace.xs),
                  Text(profile.city!, style: GotiText.bodySecondary),
                ],
                if (profile.bio != null) ...[
                  const SizedBox(height: GotiSpace.sm),
                  Text(profile.bio!, style: GotiText.body),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GuestProfile extends StatelessWidget {
  const _GuestProfile();

  @override
  Widget build(BuildContext context) {
    return GotiCard(
      child: EmptyState(
        icon: Icons.person_outline,
        title: "You're using GOTI without an account",
        message:
            'Rides stay on this device. Create a free account to back them '
            'up and use GOTI on your other devices.',
        action: PrimaryButton(
          label: 'Sign in or create account',
          expand: false,
          onPressed: () => context.go(Routes.signIn),
        ),
      ),
    );
  }
}

/// Circular avatar with an initials fallback (also used when offline).
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    required this.initials,
    this.imageUrl,
    this.size = 48,
    super.key,
  });

  final String initials;
  final String? imageUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Center(
      child: Text(
        initials,
        style: GotiText.title.copyWith(
          fontSize: size * 0.36,
          color: GotiColors.textPrimary,
        ),
      ),
    );
    return Semantics(
      image: true,
      label: 'Profile photo',
      child: Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          color: GotiColors.divider,
          shape: BoxShape.circle,
        ),
        clipBehavior: Clip.antiAlias,
        child: imageUrl == null
            ? fallback
            : Image.network(
                imageUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}
