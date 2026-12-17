import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../community/application/community_providers.dart';
import '../../../community/domain/community_models.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/router/app_gate.dart';
import 'community_widgets.dart';

/// In-app notifications. There are no push notifications yet; this list is
/// fetched when it opens and when pulled down.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    // Fresh list on every visit. Opening counts as reading: the badge
    // clears, unread rows stay highlighted for this visit.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || ref.read(communityRemoteProvider) == null) return;
      ref.invalidate(notificationsProvider);
      try {
        await ref.read(notificationsProvider.future);
      } on Object {
        return; // shown by the error state
      }
      if (mounted) await ref.read(notificationsProvider.notifier).markSeen();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(communityRemoteProvider) == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Notifications')),
        body: const CommunityUnavailable(),
      );
    }
    final inbox = ref.watch(notificationsProvider);
    final anyUnread = inbox.value?.items.any((n) => n.unread) ?? false;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          TextButton(
            onPressed: anyUnread
                ? () => ref.read(notificationsProvider.notifier).markAllRead()
                : null,
            child: const Text('Mark all read'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(unreadCountProvider);
          ref.invalidate(notificationsProvider);
          await ref.read(notificationsProvider.future);
        },
        child: switch (inbox) {
          AsyncData(value: final s) when s.items.isEmpty => ListView(
            padding: const EdgeInsets.all(GotiSpace.lg),
            children: const [
              EmptyState(
                icon: Icons.notifications_none,
                title: 'No notifications',
                message:
                    'Follows, follow requests, likes and comments on your '
                    'rides show up here.',
              ),
            ],
          ),
          AsyncData(value: final s) => ListView.builder(
            itemCount: s.items.length + 1,
            itemBuilder: (context, i) {
              if (i == s.items.length) {
                return s.hasMore
                    ? Center(
                        child: TextButton(
                          onPressed: () => ref
                              .read(notificationsProvider.notifier)
                              .loadMore(),
                          child: const Text('Show older'),
                        ),
                      )
                    : const SizedBox(height: GotiSpace.xl);
              }
              return _NotificationTile(note: s.items[i]);
            },
          ),
          AsyncError(:final error) => ListView(
            padding: const EdgeInsets.all(GotiSpace.lg),
            children: [
              EmptyState(
                icon: Icons.cloud_off_outlined,
                title: "Couldn't load notifications",
                message: describeError(error),
                action: SecondaryButton(
                  label: 'Try again',
                  onPressed: () => ref.invalidate(notificationsProvider),
                ),
              ),
            ],
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

/// What a notification says, in plain words.
String notificationText(AppNotification n) {
  final who = n.actor?.label ?? 'Someone';
  final what = n.activityTitle ?? 'your activity';
  return switch (n.type) {
    NotificationType.follow => '$who started following you',
    NotificationType.followRequest => '$who asked to follow you',
    NotificationType.followAccepted => '$who approved your follow request',
    NotificationType.like => '$who liked $what',
    NotificationType.comment =>
      n.commentExcerpt == null
          ? '$who commented on $what'
          : '$who commented on $what: “${n.commentExcerpt}”',
    NotificationType.achievement => 'You earned an achievement',
    NotificationType.unknown => 'Something new happened',
  };
}

class _NotificationTile extends ConsumerStatefulWidget {
  const _NotificationTile({required this.note});

  final AppNotification note;

  @override
  ConsumerState<_NotificationTile> createState() => _NotificationTileState();
}

class _NotificationTileState extends ConsumerState<_NotificationTile> {
  bool _busy = false;

  Future<void> _answer({required bool approve}) async {
    setState(() => _busy = true);
    final failure = await ref
        .read(notificationsProvider.notifier)
        .answerRequest(widget.note, approve: approve);
    if (!mounted) return;
    setState(() => _busy = false);
    showFailure(context, failure);
  }

  void _open() {
    final n = widget.note;
    final activity = n.activityId;
    if (activity != null &&
        (n.type == NotificationType.like ||
            n.type == NotificationType.comment)) {
      unawaited(context.push(Routes.post(activity)));
    } else if (n.actor != null) {
      unawaited(context.push(Routes.athlete(n.actor!.id)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.note;
    final request = n.type == NotificationType.followRequest;
    return Material(
      color: n.unread ? GotiColors.accentMuted : Colors.transparent,
      child: ListTile(
        leading: n.actor == null
            ? const CircleAvatar(child: Icon(Icons.emoji_events_outlined))
            : PersonAvatar(person: n.actor!),
        title: Text(notificationText(n), maxLines: 3),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(socialTimeOf(ref, n.createdAt), style: GotiText.label),
            if (request && n.requestPending)
              Padding(
                padding: const EdgeInsets.only(top: GotiSpace.sm),
                child: Wrap(
                  spacing: GotiSpace.sm,
                  children: [
                    FilledButton(
                      onPressed: _busy ? null : () => _answer(approve: true),
                      child: const Text('Approve'),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : () => _answer(approve: false),
                      child: const Text('Decline'),
                    ),
                  ],
                ),
              ),
          ],
        ),
        onTap: _open,
        trailing: request && !n.requestPending
            ? const Text('Answered', style: GotiText.label)
            : null,
      ),
    );
  }
}
