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
import '../../../core/units/units.dart';
import '../../auth/application/auth_providers.dart';
import '../../explore/presentation/goti_map.dart';
import '../../settings/application/settings_providers.dart';
import 'community_widgets.dart';

/// A finished activity as the community sees it: summary figures, the
/// privacy-trimmed map, photos, likes and comments.
class ActivityPostScreen extends ConsumerWidget {
  const ActivityPostScreen({required this.activityId, super.key});

  final String activityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(communityRemoteProvider) == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Activity')),
        body: const CommunityUnavailable(),
      );
    }
    final cardAsync = ref.watch(activityCardProvider(activityId));
    final me = ref.watch(currentUserIdProvider);
    final card = cardAsync.value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Activity'),
        actions: [
          if (card != null && card.author.id != me)
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (v) => showReportSheet(
                context,
                ref,
                ReportTarget(activityId: card.id, userId: card.author.id),
                what: 'this activity',
              ),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'report', child: Text('Report activity')),
              ],
            ),
        ],
      ),
      body: switch (cardAsync) {
        AsyncData(value: null) => const Center(
          child: Padding(
            padding: EdgeInsets.all(GotiSpace.lg),
            child: EmptyState(
              icon: Icons.visibility_off_outlined,
              title: 'Activity not available',
              message:
                  'It was deleted, its owner changed who can see it, or it '
                  "hasn't finished uploading.",
            ),
          ),
        ),
        AsyncData(value: final c?) => _Post(card: c, isMine: c.author.id == me),
        AsyncError(:final error) => Center(
          child: Padding(
            padding: const EdgeInsets.all(GotiSpace.lg),
            child: EmptyState(
              icon: Icons.cloud_off_outlined,
              title: "Couldn't load this activity",
              message: describeError(error),
              action: SecondaryButton(
                label: 'Try again',
                onPressed: () =>
                    ref.invalidate(activityCardProvider(activityId)),
              ),
            ),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _Post extends ConsumerWidget {
  const _Post({required this.card, required this.isMine});

  final ActivityCard card;
  final bool isMine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fmt = ref.watch(unitFormatterProvider);
    final c = card;
    return ListView(
      padding: const EdgeInsets.all(GotiSpace.lg),
      children: [
        ReadableWidth(
          maxWidth: 720,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PersonTile(
                person: c.author,
                contentPadding: EdgeInsets.zero,
                subtitle:
                    '${DateFormat('EEE d MMM y, HH:mm').format(c.startTime.toLocal())}'
                    ' · ${visibilityLabel(c.visibility)}',
              ),
              const SizedBox(height: GotiSpace.sm),
              Text(c.title, style: GotiText.headline),
              if (c.description != null &&
                  c.description!.trim().isNotEmpty) ...[
                const SizedBox(height: GotiSpace.sm),
                Text(c.description!, style: GotiText.body),
              ],
              const SizedBox(height: GotiSpace.lg),
              StatRow(
                children: [
                  StatTile(
                    label: 'Distance',
                    measure: fmt.distance(c.distanceM),
                  ),
                  StatTile(
                    label: 'Moving time',
                    measure: Measure(
                      UnitFormatter.compactDuration(
                        Duration(seconds: c.movingS),
                      ),
                      '',
                    ),
                  ),
                  StatTile(
                    label: 'Avg speed',
                    measure: fmt.speed(c.averageSpeedMps),
                  ),
                  StatTile(
                    label: 'Max speed',
                    measure: fmt.speed(c.maxSpeedMps),
                  ),
                  StatTile(
                    label: 'Elevation',
                    measure: fmt.elevation(c.elevationGainM),
                  ),
                  StatTile(
                    label: 'Elapsed',
                    measure: Measure(
                      UnitFormatter.compactDuration(
                        Duration(seconds: c.elapsedS),
                      ),
                      '',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: GotiSpace.lg),
              _SharedMap(card: c, isMine: isMine),
              if (c.photoPaths.isNotEmpty) ...[
                const SizedBox(height: GotiSpace.lg),
                PhotoStrip(paths: c.photoPaths, height: 140),
              ],
              const SizedBox(height: GotiSpace.md),
              Row(
                children: [
                  LikeButton(card: c),
                  TextButton(
                    onPressed: () => _showLikers(context, c.id),
                    child: const Text('See who liked'),
                  ),
                  const Spacer(),
                  if (isMine)
                    TextButton.icon(
                      onPressed: () => context.push(Routes.activity(c.id)),
                      icon: const Icon(Icons.insights_outlined, size: 18),
                      label: const Text('Ride details'),
                    ),
                ],
              ),
              const Divider(),
              const SizedBox(height: GotiSpace.sm),
              const SectionHeader('Comments'),
              const SizedBox(height: GotiSpace.sm),
              _Comments(activityId: c.id),
            ],
          ),
        ),
      ],
    );
  }
}

class _SharedMap extends ConsumerWidget {
  const _SharedMap({required this.card, required this.isMine});

  final ActivityCard card;
  final bool isMine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final line = ref.watch(sharedLineProvider(card.id));
    final note = isMine
        ? 'This is the map others see: your start and finish are trimmed '
              'and privacy zones are cut out, as set in Settings.'
        : 'Map as shared by ${card.author.label}.';
    return switch (line) {
      AsyncData(value: final l?) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(GotiRadius.lg),
            child: SizedBox(
              height: 260,
              child: ref.watch(mapBuilderProvider)(
                MapSpec(
                  lines: l.parts,
                  fitTo: l.points.toList(),
                  semanticLabel: 'Map of ${card.title}',
                ),
              ),
            ),
          ),
          const SizedBox(height: GotiSpace.xs),
          Text(note, style: GotiText.label),
        ],
      ),
      AsyncData() => Text(
        isMine
            ? 'No map is shared for this ride: it is too short to share '
                  'without showing where it started, or it lies inside your '
                  'privacy zones.'
            : 'No map shared for this activity.',
        style: GotiText.bodySecondary,
      ),
      AsyncError() => const Text(
        "The map couldn't be loaded.",
        style: GotiText.bodySecondary,
      ),
      _ => const SizedBox(
        height: 120,
        child: Center(child: CircularProgressIndicator()),
      ),
    };
  }
}

Future<void> _showLikers(BuildContext context, String activityId) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (context) => Consumer(
      builder: (context, ref, _) {
        final likers = ref.watch(likersProvider(activityId));
        return SafeArea(
          child: switch (likers) {
            AsyncData(value: final people) when people.isEmpty => const Padding(
              padding: EdgeInsets.all(GotiSpace.xl),
              child: Text('No likes yet.', style: GotiText.bodySecondary),
            ),
            AsyncData(value: final people) => ListView(
              shrinkWrap: true,
              children: [for (final p in people) PersonTile(person: p)],
            ),
            AsyncError(:final error) => Padding(
              padding: const EdgeInsets.all(GotiSpace.xl),
              child: Text(describeError(error)),
            ),
            _ => const Padding(
              padding: EdgeInsets.all(GotiSpace.xl),
              child: Center(child: CircularProgressIndicator()),
            ),
          },
        );
      },
    ),
  );
}

class _Comments extends ConsumerStatefulWidget {
  const _Comments({required this.activityId});

  final String activityId;

  @override
  ConsumerState<_Comments> createState() => _CommentsState();
}

class _CommentsState extends ConsumerState<_Comments> {
  final _text = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final failure = await ref
        .read(commentsProvider(widget.activityId).notifier)
        .add(_text.text);
    if (!mounted) return;
    setState(() => _sending = false);
    if (failure == null) {
      _text.clear();
    } else {
      showFailure(context, failure);
    }
  }

  Future<void> _delete(Comment c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete comment?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final failure = await ref
        .read(commentsProvider(widget.activityId).notifier)
        .delete(c);
    if (mounted) showFailure(context, failure);
  }

  @override
  Widget build(BuildContext context) {
    final comments = ref.watch(commentsProvider(widget.activityId));
    final me = ref.watch(currentUserIdProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        switch (comments) {
          AsyncData(value: final list) when list.isEmpty => const Padding(
            padding: EdgeInsets.symmetric(vertical: GotiSpace.md),
            child: Text(
              'No comments yet. Say something nice.',
              style: GotiText.bodySecondary,
            ),
          ),
          AsyncData(value: final list) => Column(
            children: [
              for (final c in list)
                _CommentTile(
                  comment: c,
                  when: socialTimeOf(ref, c.createdAt),
                  mine: c.author.id == me,
                  onDelete: c.canDelete ? () => _delete(c) : null,
                  onReport: c.author.id == me
                      ? null
                      : () => showReportSheet(
                          context,
                          ref,
                          ReportTarget(commentId: c.id, userId: c.author.id),
                          what: 'this comment',
                        ),
                ),
            ],
          ),
          AsyncError(:final error) => Text(
            describeError(error),
            style: GotiText.bodySecondary,
          ),
          _ => const Padding(
            padding: EdgeInsets.all(GotiSpace.md),
            child: Center(child: CircularProgressIndicator()),
          ),
        },
        const SizedBox(height: GotiSpace.md),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _text,
                maxLength: CommentsController.maxLength,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.newline,
                decoration: const InputDecoration(
                  labelText: 'Add a comment',
                  counterText: '',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: GotiSpace.sm),
            IconButton.filled(
              tooltip: 'Post comment',
              onPressed: _sending || _text.text.trim().isEmpty ? null : _send,
              icon: _sending
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send),
            ),
          ],
        ),
      ],
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    required this.when,
    required this.mine,
    this.onDelete,
    this.onReport,
  });

  final Comment comment;
  final String when;
  final bool mine;
  final VoidCallback? onDelete;
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) {
    final c = comment;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: GotiSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 48 dp target around the 32 dp photo.
          Semantics(
            button: true,
            label: 'Open ${c.author.label}\'s profile',
            excludeSemantics: true,
            child: InkResponse(
              onTap: () => context.push(Routes.athlete(c.author.id)),
              radius: 24,
              child: SizedBox.square(
                dimension: 48,
                child: Center(child: PersonAvatar(person: c.author, size: 32)),
              ),
            ),
          ),
          const SizedBox(width: GotiSpace.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: c.author.label,
                        style: GotiText.body.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextSpan(text: '  $when', style: GotiText.label),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Text(c.body, style: GotiText.body),
              ],
            ),
          ),
          if (onDelete != null || onReport != null)
            PopupMenuButton<String>(
              tooltip: 'Comment options',
              onSelected: (v) =>
                  v == 'delete' ? onDelete?.call() : onReport?.call(),
              itemBuilder: (_) => [
                if (onDelete != null)
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                if (onReport != null)
                  const PopupMenuItem(value: 'report', child: Text('Report')),
              ],
            ),
        ],
      ),
    );
  }
}
