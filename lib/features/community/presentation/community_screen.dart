import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../community/application/community_providers.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/router/app_gate.dart';
import 'community_widgets.dart';

/// The Community tab: rides of the people you follow, and your own.
class CommunityScreen extends ConsumerWidget {
  const CommunityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remote = ref.watch(communityRemoteProvider);
    final unread = ref.watch(unreadCountProvider).value ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Community'),
        actions: [
          if (remote != null) ...[
            IconButton(
              tooltip: 'Find riders',
              icon: const Icon(Icons.person_search_outlined),
              onPressed: () => context.go(Routes.communitySearch),
            ),
            IconButton(
              tooltip: unread == 0
                  ? 'Notifications'
                  : 'Notifications, $unread unread',
              icon: Badge(
                isLabelVisible: unread > 0,
                label: Text(unread > 99 ? '99+' : '$unread'),
                backgroundColor: GotiColors.accent,
                textColor: GotiColors.onAccent,
                child: const Icon(Icons.notifications_outlined),
              ),
              onPressed: () => context.go(Routes.notifications),
            ),
          ],
        ],
      ),
      body: remote == null ? const CommunityUnavailable() : const _Feed(),
    );
  }
}

class _Feed extends ConsumerWidget {
  const _Feed();

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(unreadCountProvider);
    await ref.read(feedProvider(null).notifier).refresh();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(feedProvider(null));
    return RefreshIndicator(
      onRefresh: () => _refresh(ref),
      child: switch (feed) {
        AsyncData(value: final s) when s.items.isEmpty => ListView(
          padding: const EdgeInsets.all(GotiSpace.lg),
          children: [
            ReadableWidth(
              child: GotiCard(
                child: EmptyState(
                  icon: Icons.groups_outlined,
                  title: 'Nothing here yet',
                  message:
                      'Rides of the people you follow appear here, with '
                      'yours. Your rides show up once they have synced.',
                  action: PrimaryButton(
                    label: 'Find riders',
                    expand: false,
                    onPressed: () => context.go(Routes.communitySearch),
                  ),
                ),
              ),
            ),
          ],
        ),
        AsyncData(value: final s) => ListView.builder(
          padding: const EdgeInsets.all(GotiSpace.lg),
          itemCount: s.items.length + 1,
          itemBuilder: (context, i) {
            if (i == s.items.length) {
              return _FeedFooter(
                hasMore: s.hasMore,
                loading: s.loadingMore,
                error: s.moreError?.message,
                onMore: () => ref.read(feedProvider(null).notifier).loadMore(),
              );
            }
            if (i == s.items.length - 3 && s.hasMore && !s.loadingMore) {
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => ref.read(feedProvider(null).notifier).loadMore(),
              );
            }
            final card = s.items[i];
            return Padding(
              padding: const EdgeInsets.only(bottom: GotiSpace.md),
              child: ReadableWidth(
                maxWidth: 640,
                child: ActivityFeedCard(card: card, line: s.lines[card.id]),
              ),
            );
          },
        ),
        AsyncError(:final error) => ListView(
          padding: const EdgeInsets.all(GotiSpace.lg),
          children: [
            ReadableWidth(
              child: GotiCard(
                child: EmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: "Couldn't load the feed",
                  message: describeError(error),
                  action: SecondaryButton(
                    label: 'Try again',
                    onPressed: () => _refresh(ref),
                  ),
                ),
              ),
            ),
          ],
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _FeedFooter extends StatelessWidget {
  const _FeedFooter({
    required this.hasMore,
    required this.loading,
    required this.onMore,
    this.error,
  });

  final bool hasMore;
  final bool loading;
  final String? error;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.all(GotiSpace.lg),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (error != null) {
      return Column(
        children: [
          Text(error!, style: GotiText.bodySecondary),
          TextButton(onPressed: onMore, child: const Text('Try again')),
        ],
      );
    }
    if (!hasMore) {
      return const Padding(
        padding: EdgeInsets.all(GotiSpace.lg),
        child: Center(child: Text("That's everything", style: GotiText.label)),
      );
    }
    return const SizedBox(height: GotiSpace.xl);
  }
}
