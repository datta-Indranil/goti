import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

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
            child: signedIn
                ? _SignedInProfile(email: auth?.email)
                : const _GuestProfile(),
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
        const SizedBox(height: GotiSpace.xl),
        const SectionHeader('Coming in later phases'),
        const SizedBox(height: GotiSpace.sm),
        const Text(
          'Activity history, analytics, personal records, goals and data '
          'export arrive with Phase 3, after the recorder (Phase 2).',
          style: GotiText.bodySecondary,
        ),
      ],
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
